import {
  buildGitBranchCompareArgv,
  buildGitBranchDiffArgv,
  buildGitCommitCompareArgv,
  buildGitCommitDiffArgv,
  buildGitDiffArgv,
  buildGitLocalBranchesArgv,
  buildGitLogArgv,
  buildGitRemoteOriginArgv,
  buildGitShowToplevelArgv,
  buildGitStatusArgv,
  parseGitDiffNumstat,
  parseGitLogOutput,
  parseGitRemoteOriginUrl,
  parseGitStatusPorcelainV2
} from './git-cli-parser';
import {
  GitBranchCompareSnapshot,
  GitCommitCompareSnapshot,
  GitHistoryPage,
  GitStatusSnapshot,
  READ_ONLY_SOURCE_CONTROL_CAPABILITIES,
  SourceControlCapabilities
} from './source-control-port';
import { SourceControlPort } from './source-control-port-runtime';
import {
  sshNativeGitRead,
  SshNativeGitReadRequest,
  SshNativeGitReadResult
} from './ssh-native-bridge';

export type SshGitReadExecutor = (
  request: SshNativeGitReadRequest
) => Promise<SshNativeGitReadResult>;

export interface SshSourceControlAdapterOptions {
  hostLabel: string;
  cwd: string;
  getBridgeId: () => string;
  isConnected: () => boolean;
  gitRead?: SshGitReadExecutor;
}

/** Read-only SourceControlPort backed by the native Go SSH git allowlist bridge (tmux/SSH/Rex). */
export class SshSourceControlAdapter implements SourceControlPort {
  private readonly hostLabel: string;
  private readonly cwd: string;
  private readonly getBridgeId: () => string;
  private readonly checkConnected: () => boolean;
  private readonly gitRead: SshGitReadExecutor;

  constructor(options: SshSourceControlAdapterOptions) {
    this.hostLabel = options.hostLabel;
    this.cwd = options.cwd;
    this.getBridgeId = options.getBridgeId;
    this.checkConnected = options.isConnected;
    this.gitRead = options.gitRead ?? sshNativeGitRead;
  }

  private async runGit(argv: string[]): Promise<string> {
    if (!this.checkConnected()) {
      throw new Error('SSH host is disconnected');
    }
    const bridgeId = this.getBridgeId().trim();
    if (!bridgeId) {
      throw new Error('SSH bridge is unavailable');
    }
    const cleanCwd = this.cwd.trim();
    if (!cleanCwd) {
      throw new Error('Terminal working directory is unavailable');
    }
    const req: SshNativeGitReadRequest = {
      bridgeId,
      cwd: cleanCwd,
      args: argv
    };
    const res = await this.gitRead(req);
    if (!res.ok) {
      throw new Error(res.error || res.errorCode || 'SSH git read failed');
    }
    if (res.exitCode !== 0) {
      const msg = res.stderr.trim() || res.stdout.trim() || `git exited with status ${res.exitCode}`;
      throw new Error(msg);
    }
    return res.stdout;
  }

  isConnected(): boolean {
    return (
      this.checkConnected() &&
      this.getBridgeId().trim().length > 0 &&
      this.cwd.trim().length > 0
    );
  }

  getHostLabel(): string {
    return this.hostLabel;
  }

  getCapabilities(): SourceControlCapabilities {
    return READ_ONLY_SOURCE_CONTROL_CAPABILITIES;
  }

  async resolveRepoRoot(): Promise<string> {
    const stdout = await this.runGit(buildGitShowToplevelArgv());
    return stdout.trim();
  }

  async loadStatus(): Promise<GitStatusSnapshot> {
    const stdout = await this.runGit(buildGitStatusArgv());
    return parseGitStatusPorcelainV2(stdout);
  }

  async loadDiff(filePath: string, staged: boolean): Promise<string> {
    return this.runGit(buildGitDiffArgv(filePath, staged));
  }

  async setFileStaged(_filePath: string, _staged: boolean): Promise<void> {
    throw new Error('Read-only source control backend');
  }

  async bulkStage(_paths: string[], _scopeAll: boolean): Promise<void> {
    throw new Error('Read-only source control backend');
  }

  async bulkUnstage(_paths: string[]): Promise<void> {
    throw new Error('Read-only source control backend');
  }

  async fetchRemote(): Promise<void> {
    throw new Error('Read-only source control backend');
  }

  async pullBranch(): Promise<void> {
    throw new Error('Read-only source control backend');
  }

  async fastForwardBranch(): Promise<void> {
    throw new Error('Read-only source control backend');
  }

  async pushBranch(_publish: boolean): Promise<void> {
    throw new Error('Read-only source control backend');
  }

  async commitChanges(_message: string): Promise<void> {
    throw new Error('Read-only source control backend');
  }

  async loadHistory(limit: number, skip: number, _baseRef?: string): Promise<GitHistoryPage> {
    const stdout = await this.runGit(buildGitLogArgv(limit, skip));
    return parseGitLogOutput(stdout, limit, skip);
  }

  async loadCommitCompare(commitId: string): Promise<GitCommitCompareSnapshot> {
    const stdout = await this.runGit(buildGitCommitCompareArgv(commitId));
    const entries = parseGitDiffNumstat(stdout);
    const snapshot: GitCommitCompareSnapshot = {
      commitOid: commitId.trim(),
      parentOid: '',
      status: 'ready',
      changedFiles: entries.length,
      entries,
      errorMessage: ''
    };
    return snapshot;
  }

  async loadCommitDiff(
    commitOid: string,
    parentOid: string,
    filePath: string,
    oldPath?: string
  ): Promise<string> {
    return this.runGit(buildGitCommitDiffArgv(commitOid, parentOid, filePath, oldPath));
  }

  async loadLocalBranches(): Promise<string[]> {
    try {
      const stdout = await this.runGit(buildGitLocalBranchesArgv());
      const branches: string[] = [];
      const lines = stdout.split(/\r?\n/);
      for (let i = 0; i < lines.length; i++) {
        const clean = lines[i].trim();
        if (clean.length > 0) {
          branches.push(clean);
        }
      }
      return branches;
    } catch {
      return [];
    }
  }

  async loadBranchCompare(baseRef: string): Promise<GitBranchCompareSnapshot> {
    const cleanBase = baseRef.trim();
    const diffOut = await this.runGit(buildGitBranchCompareArgv(cleanBase));
    const entries = parseGitDiffNumstat(diffOut);
    let headOid = '';
    let baseOid = '';
    let mergeBase = '';
    try {
      headOid = (await this.runGit(['git', 'rev-parse', 'HEAD'])).trim();
      baseOid = (await this.runGit(['git', 'rev-parse', cleanBase])).trim();
      mergeBase = (await this.runGit(['git', 'merge-base', cleanBase, 'HEAD'])).trim();
    } catch {
      // Keep empty OIDs if ref resolution fails
    }
    const snapshot: GitBranchCompareSnapshot = {
      baseRef: cleanBase,
      compareRef: 'HEAD',
      baseOid,
      headOid,
      mergeBase,
      status: 'ready',
      changedFiles: entries.length,
      commitsAhead: 0,
      commitsBehind: 0,
      entries,
      errorMessage: ''
    };
    return snapshot;
  }

  async loadBranchDiff(
    mergeBase: string,
    headOid: string,
    filePath: string,
    oldPath?: string,
    _baseRef?: string,
    _baseOid?: string
  ): Promise<string> {
    return this.runGit(buildGitBranchDiffArgv(mergeBase, headOid, filePath, oldPath));
  }

  async loadRemoteOriginUrl(): Promise<string | null> {
    try {
      const stdout = await this.runGit(buildGitRemoteOriginArgv());
      const parsed = parseGitRemoteOriginUrl(stdout);
      return parsed ? parsed.rawUrl : null;
    } catch {
      return null;
    }
  }
}
