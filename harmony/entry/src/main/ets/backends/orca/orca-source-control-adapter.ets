import {
  FULL_SOURCE_CONTROL_CAPABILITIES,
  GitBranchCompareSnapshot,
  GitCommitCompareSnapshot,
  GitHistoryPage,
  GitStatusSnapshot,
  SourceControlCapabilities
} from '../core/source-control-port';
import { SourceControlPort } from '../core/source-control-port-runtime';
import { DirectTransport } from '../../transport/direct-transport';
import { OrcaBackendStore } from './orca-backend-store';
import {
  bulkStageGitFiles,
  bulkUnstageGitFiles,
  commitGitChanges,
  fastForwardGitBranch,
  fetchGitRemote,
  loadGitBranchCompare,
  loadGitBranchDiff,
  loadGitCommitCompare,
  loadGitCommitDiff,
  loadGitDiff,
  loadGitHistory,
  loadGitLocalBranches,
  loadGitStatus,
  pullGitBranch,
  pushGitBranch,
  setGitFileStaged
} from './services/workspace-tools-service';

interface OrcaGitContext {
  client: DirectTransport;
  workspaceId: string;
}

export class OrcaSourceControlAdapter implements SourceControlPort {
  private readonly store: OrcaBackendStore;
  private readonly hostId: string;
  private readonly workspaceId: string;

  constructor(store: OrcaBackendStore, hostId: string, workspaceId: string) {
    this.store = store;
    this.hostId = hostId;
    this.workspaceId = workspaceId;
  }

  private effectiveHostId(): string {
    return this.hostId || this.store.currentHost?.id || '';
  }

  private effectiveWorkspaceId(): string {
    return this.workspaceId || this.store.selectedWorkspace || this.store.workspaces[0]?.id || '';
  }

  private requireClient(): OrcaGitContext {
    const hId = this.effectiveHostId();
    const wId = this.effectiveWorkspaceId();
    if (!hId || !wId || !this.store.service) {
      throw new Error('Source control host is unavailable');
    }
    const execHost = this.store.catalogStore.effectiveExecutionHostForWorkspace(hId, wId);
    const ctx: OrcaGitContext = {
      client: this.store.service.scopedClient(hId, execHost),
      workspaceId: wId
    };
    return ctx;
  }

  isConnected(): boolean {
    const hId = this.effectiveHostId();
    const wId = this.effectiveWorkspaceId();
    return Boolean(hId && wId && this.store.service);
  }

  getHostLabel(): string {
    return this.store.currentHost?.name || this.effectiveHostId();
  }

  getCapabilities(): SourceControlCapabilities {
    return FULL_SOURCE_CONTROL_CAPABILITIES;
  }

  async loadStatus(): Promise<GitStatusSnapshot> {
    const ctx = this.requireClient();
    return loadGitStatus(ctx.client, ctx.workspaceId);
  }

  async loadDiff(filePath: string, staged: boolean): Promise<string> {
    const ctx = this.requireClient();
    return loadGitDiff(ctx.client, ctx.workspaceId, filePath, staged);
  }

  async setFileStaged(filePath: string, staged: boolean): Promise<void> {
    const ctx = this.requireClient();
    await setGitFileStaged(ctx.client, ctx.workspaceId, filePath, staged);
  }

  async bulkStage(paths: string[], scopeAll: boolean): Promise<void> {
    const ctx = this.requireClient();
    await bulkStageGitFiles(ctx.client, ctx.workspaceId, paths, scopeAll);
  }

  async bulkUnstage(paths: string[]): Promise<void> {
    const ctx = this.requireClient();
    await bulkUnstageGitFiles(ctx.client, ctx.workspaceId, paths);
  }

  async fetchRemote(): Promise<void> {
    const ctx = this.requireClient();
    await fetchGitRemote(ctx.client, ctx.workspaceId);
  }

  async pullBranch(): Promise<void> {
    const ctx = this.requireClient();
    await pullGitBranch(ctx.client, ctx.workspaceId);
  }

  async fastForwardBranch(): Promise<void> {
    const ctx = this.requireClient();
    await fastForwardGitBranch(ctx.client, ctx.workspaceId);
  }

  async pushBranch(publish: boolean): Promise<void> {
    const ctx = this.requireClient();
    await pushGitBranch(ctx.client, ctx.workspaceId, publish);
  }

  async commitChanges(message: string): Promise<void> {
    const ctx = this.requireClient();
    await commitGitChanges(ctx.client, ctx.workspaceId, message);
  }

  async loadHistory(limit: number, skip: number, baseRef?: string): Promise<GitHistoryPage> {
    const ctx = this.requireClient();
    return loadGitHistory(ctx.client, ctx.workspaceId, limit, skip, baseRef);
  }

  async loadCommitCompare(commitId: string): Promise<GitCommitCompareSnapshot> {
    const ctx = this.requireClient();
    return loadGitCommitCompare(ctx.client, ctx.workspaceId, commitId);
  }

  async loadCommitDiff(
    commitOid: string,
    parentOid: string,
    filePath: string,
    oldPath?: string
  ): Promise<string> {
    const ctx = this.requireClient();
    return loadGitCommitDiff(ctx.client, ctx.workspaceId, commitOid, parentOid, filePath, oldPath);
  }

  async loadLocalBranches(): Promise<string[]> {
    const ctx = this.requireClient();
    return loadGitLocalBranches(ctx.client, ctx.workspaceId);
  }

  async loadBranchCompare(baseRef: string): Promise<GitBranchCompareSnapshot> {
    const ctx = this.requireClient();
    return loadGitBranchCompare(ctx.client, ctx.workspaceId, baseRef);
  }

  async loadBranchDiff(
    mergeBase: string,
    headOid: string,
    filePath: string,
    oldPath?: string,
    baseRef?: string,
    baseOid?: string
  ): Promise<string> {
    const ctx = this.requireClient();
    return loadGitBranchDiff(
      ctx.client,
      ctx.workspaceId,
      mergeBase,
      headOid,
      filePath,
      oldPath,
      baseRef,
      baseOid
    );
  }
}
