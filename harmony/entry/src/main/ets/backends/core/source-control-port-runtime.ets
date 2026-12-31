import {
  GitBranchCompareSnapshot,
  GitCommitCompareSnapshot,
  GitHistoryPage,
  GitStatusSnapshot,
  SourceControlCapabilities
} from './source-control-port';

/** Protocol-agnostic workspace Git port shared across Orca and future SSH/Herdr/tmux/Rex adapters. */
export interface SourceControlPort {
  isConnected(): boolean;
  getHostLabel(): string;
  getCapabilities(): SourceControlCapabilities;
  loadStatus(): Promise<GitStatusSnapshot>;
  loadDiff(filePath: string, staged: boolean): Promise<string>;
  setFileStaged(filePath: string, staged: boolean): Promise<void>;
  bulkStage(paths: string[], scopeAll: boolean): Promise<void>;
  bulkUnstage(paths: string[]): Promise<void>;
  fetchRemote(): Promise<void>;
  pullBranch(): Promise<void>;
  fastForwardBranch(): Promise<void>;
  pushBranch(publish: boolean): Promise<void>;
  commitChanges(message: string): Promise<void>;
  loadHistory(limit: number, skip: number, baseRef?: string): Promise<GitHistoryPage>;
  loadCommitCompare(commitId: string): Promise<GitCommitCompareSnapshot>;
  loadCommitDiff(
    commitOid: string,
    parentOid: string,
    filePath: string,
    oldPath?: string
  ): Promise<string>;
  loadLocalBranches(): Promise<string[]>;
  loadBranchCompare(baseRef: string): Promise<GitBranchCompareSnapshot>;
  loadBranchDiff(
    mergeBase: string,
    headOid: string,
    filePath: string,
    oldPath?: string,
    baseRef?: string,
    baseOid?: string
  ): Promise<string>;
  loadRemoteOriginUrl?(): Promise<string | null>;
}
