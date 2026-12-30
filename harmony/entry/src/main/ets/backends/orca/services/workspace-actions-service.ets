import { readResult, RpcRefusal } from '../../../protocol/reply-readers';
import { DirectTransport } from '../../../transport/direct-transport';

const FOLDER_PREFIX: string = 'folder:';
const WORKTREE_ID_PREFIX: string = 'id:';
const MAX_SAMPLE_PATHS: number = 5;

export interface AtRiskLocalFilesResult {
  count: number;
  samplePaths: string[];
  complete: boolean;
  unsupported: boolean;
  failed: boolean;
  uncommittedCount: number;
  uncommittedChecked: boolean;
}

export interface DeleteWorkspaceOptions {
  deleteBranch?: boolean;
  force?: boolean;
  runHooks?: boolean;
  allowFailedArchiveHook?: boolean;
  waitForBackgroundRemoval?: boolean;
}

export interface DeleteWorkspaceOutcome {
  accepted: boolean;
  removed: boolean;
  removing: boolean;
}

export function isFolderWorkspaceId(worktreeId: string): boolean {
  return worktreeId.startsWith(FOLDER_PREFIX);
}

export function folderIdFromWorkspaceId(worktreeId: string): string {
  return isFolderWorkspaceId(worktreeId) ? worktreeId.slice(FOLDER_PREFIX.length) : worktreeId;
}

export function formatWorktreeSelector(worktreeId: string): string {
  return worktreeId.startsWith(WORKTREE_ID_PREFIX) ? worktreeId : `${WORKTREE_ID_PREFIX}${worktreeId}`;
}

export function emptyAtRiskLocalFiles(
  unsupported: boolean = false,
  failed: boolean = false,
  complete: boolean = true
): AtRiskLocalFilesResult {
  return {
    count: 0,
    samplePaths: [],
    complete: complete,
    unsupported: unsupported,
    failed: failed,
    uncommittedCount: 0,
    uncommittedChecked: false
  };
}

function asRecord(value: Object | undefined): Record<string, Object> | null {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as Record<string, Object>;
}

function asObjectArray(value: Object | undefined): Object[] | null {
  if (!Array.isArray(value)) {
    return null;
  }
  return value as Object[];
}

export function isRpcMethodUnavailable(error: Object): boolean {
  if (error instanceof RpcRefusal) {
    const code = error.code.trim().toLowerCase();
    if (
      code === 'method_not_found' ||
      code === 'method_not_supported' ||
      code === 'unsupported' ||
      code === 'forbidden'
    ) {
      return true;
    }
    const msg = error.message.toLowerCase();
    return msg.includes('method_not_found') ||
      msg.includes('method not found') ||
      msg.includes('not supported') ||
      msg.includes('unsupported');
  }
  if (error instanceof Error) {
    const msg = error.message.toLowerCase();
    return msg.includes('method_not_found') ||
      msg.includes('method not found') ||
      msg.includes('not supported') ||
      msg.includes('unsupported');
  }
  return false;
}

export function parseAtRiskLocalFilesResult(raw: Record<string, Object>): AtRiskLocalFilesResult {
  const countVal = raw['count'];
  const count = typeof countVal === 'number' && Number.isFinite(countVal) && countVal > 0
    ? Math.floor(countVal)
    : 0;
  const samplePaths: string[] = [];
  const sampleRaw = asObjectArray(raw['samplePaths']);
  if (sampleRaw) {
    for (let i = 0; i < sampleRaw.length && samplePaths.length < MAX_SAMPLE_PATHS; i++) {
      const entry = sampleRaw[i];
      if (typeof entry === 'string' && entry.length > 0) {
        samplePaths.push(entry);
      }
    }
  }
  const completeVal = raw['complete'];
  const complete = typeof completeVal === 'boolean' ? completeVal : true;
  return {
    count: count,
    samplePaths: samplePaths,
    complete: complete,
    unsupported: false,
    failed: false,
    uncommittedCount: 0,
    uncommittedChecked: false
  };
}

function countStatusEntries(raw: Record<string, Object>): number {
  const entries = asObjectArray(raw['entries']);
  if (entries) {
    return entries.length;
  }
  const seen = new Set<string>();
  let fallbackCount = 0;
  const staged = asObjectArray(raw['staged']);
  if (staged) {
    for (let i = 0; i < staged.length; i++) {
      const rec = asRecord(staged[i]);
      const path = rec && typeof rec['path'] === 'string' ? rec['path'] : '';
      if (path) {
        seen.add(path);
      } else {
        fallbackCount++;
      }
    }
  }
  const unstaged = asObjectArray(raw['unstaged']);
  if (unstaged) {
    for (let i = 0; i < unstaged.length; i++) {
      const rec = asRecord(unstaged[i]);
      const path = rec && typeof rec['path'] === 'string' ? rec['path'] : '';
      if (path) {
        seen.add(path);
      } else {
        fallbackCount++;
      }
    }
  }
  return seen.size + fallbackCount;
}

export function readNotificationMutesFromUi(
  uiEnvelope: Record<string, Object> | undefined
): Map<string, boolean> {
  const mutes: Map<string, boolean> = new Map();
  if (!uiEnvelope) {
    return mutes;
  }
  const nestedUi = asRecord(uiEnvelope['ui']);
  const source = nestedUi ?? uiEnvelope;
  const rawMap = asRecord(source['notificationsMutedByWorktree']);
  if (!rawMap) {
    return mutes;
  }
  const keys = Object.keys(rawMap);
  for (let i = 0; i < keys.length; i++) {
    const key = keys[i];
    if (rawMap[key] === true) {
      mutes.set(key, true);
    }
  }
  return mutes;
}

export function hasNotificationMutesInUi(
  uiEnvelope: Record<string, Object> | undefined
): boolean {
  if (!uiEnvelope) {
    return false;
  }
  const nestedUi = asRecord(uiEnvelope['ui']);
  const source = nestedUi ?? uiEnvelope;
  return asRecord(source['notificationsMutedByWorktree']) !== null;
}

function buildUpdatedMutesRecord(
  base: Map<string, boolean>,
  worktreeId: string,
  muted: boolean
): Record<string, Object> {
  const next: Record<string, Object> = {};
  base.forEach((value: boolean, key: string) => {
    if (value && key !== worktreeId) {
      next[key] = true;
    }
  });
  if (muted) {
    next[worktreeId] = true;
  }
  return next;
}

function cloneMutesWithToggle(
  base: Map<string, boolean>,
  worktreeId: string,
  muted: boolean
): Map<string, boolean> {
  const next: Map<string, boolean> = new Map();
  base.forEach((value: boolean, key: string) => {
    if (value && key !== worktreeId) {
      next.set(key, true);
    }
  });
  if (muted) {
    next.set(worktreeId, true);
  }
  return next;
}

export async function renameWorkspaceOnClient(
  client: DirectTransport,
  worktreeId: string,
  displayName: string
): Promise<void> {
  const trimmed = displayName.trim();
  if (isFolderWorkspaceId(worktreeId)) {
    const updates: Record<string, Object> = {
      'name': trimmed
    };
    const params: Record<string, Object> = {
      'folderWorkspaceId': folderIdFromWorkspaceId(worktreeId),
      'updates': updates
    };
    readResult(await client.request('folderWorkspace.update', params));
    return;
  }
  const params: Record<string, Object> = {
    'worktree': formatWorktreeSelector(worktreeId),
    'displayName': trimmed
  };
  readResult(await client.request('worktree.set', params));
}

export async function checkAtRiskLocalFilesOnClient(
  client: DirectTransport,
  worktreeId: string
): Promise<AtRiskLocalFilesResult> {
  if (!worktreeId || isFolderWorkspaceId(worktreeId)) {
    return emptyAtRiskLocalFiles(false, false, true);
  }
  const params: Record<string, Object> = {
    'worktree': formatWorktreeSelector(worktreeId)
  };
  const ignoredTask = (async (): Promise<AtRiskLocalFilesResult> => {
    try {
      const res = readResult(await client.request('git.atRiskLocalFiles', params));
      return parseAtRiskLocalFilesResult(res);
    } catch (error) {
      if (isRpcMethodUnavailable(error instanceof Error ? error : new Error(String(error)))) {
        return emptyAtRiskLocalFiles(true, false, true);
      }
      return emptyAtRiskLocalFiles(false, true, false);
    }
  })();

  const statusTask = (async (): Promise<number | null> => {
    try {
      const res = readResult(await client.request('git.status', params));
      if (typeof res['readError'] === 'string' && res['readError'].length > 0) {
        return null;
      }
      return countStatusEntries(res);
    } catch {
      return null;
    }
  })();

  const results = await Promise.all([ignoredTask, statusTask]);
  const ignored = results[0];
  const uncommitted = results[1];
  return {
    count: ignored.count,
    samplePaths: ignored.samplePaths,
    complete: ignored.complete,
    unsupported: ignored.unsupported,
    failed: ignored.failed,
    uncommittedCount: uncommitted !== null ? uncommitted : 0,
    uncommittedChecked: uncommitted !== null
  };
}

export async function deleteWorkspaceOnClient(
  client: DirectTransport,
  worktreeId: string,
  options?: DeleteWorkspaceOptions
): Promise<DeleteWorkspaceOutcome> {
  if (isFolderWorkspaceId(worktreeId)) {
    const params: Record<string, Object> = {
      'folderWorkspaceId': folderIdFromWorkspaceId(worktreeId)
    };
    if (options?.runHooks !== undefined) {
      params['runHooks'] = options.runHooks;
    }
    if (options?.allowFailedArchiveHook !== undefined) {
      params['allowFailedArchiveHook'] = options.allowFailedArchiveHook;
    }
    readResult(await client.request('folderWorkspace.delete', params));
    return {
      accepted: true,
      removed: true,
      removing: false
    };
  }
  const params: Record<string, Object> = {
    'worktree': formatWorktreeSelector(worktreeId)
  };
  if (options?.deleteBranch !== undefined) {
    params['deleteBranch'] = options.deleteBranch;
  }
  if (options?.force !== undefined) {
    params['force'] = options.force;
  }
  if (options?.runHooks !== undefined) {
    params['runHooks'] = options.runHooks;
  }
  if (options?.allowFailedArchiveHook !== undefined) {
    params['allowFailedArchiveHook'] = options.allowFailedArchiveHook;
  }
  if (options?.waitForBackgroundRemoval !== undefined) {
    params['waitForBackgroundRemoval'] = options.waitForBackgroundRemoval;
  }
  const res = readResult(await client.request('worktree.rm', params));
  const removing = res['removing'] === true;
  const removed = typeof res['removed'] === 'boolean' ? res['removed'] : !removing;
  return {
    accepted: true,
    removed: removed,
    removing: removing
  };
}

export async function setWorkspaceNotificationMutedOnClient(
  client: DirectTransport,
  worktreeId: string,
  muted: boolean,
  currentMutes?: Map<string, boolean>
): Promise<Map<string, boolean>> {
  const base = currentMutes ?? new Map<string, boolean>();
  const atomicParams: Record<string, Object> = {
    'worktreeId': worktreeId,
    'muted': muted
  };
  try {
    const res = readResult(await client.request('ui.setWorkspaceNotificationMuted', atomicParams));
    if (hasNotificationMutesInUi(res)) {
      return readNotificationMutesFromUi(res);
    }
    return cloneMutesWithToggle(base, worktreeId, muted);
  } catch (error) {
    const errObj = error instanceof Error ? error : new Error(String(error));
    if (!isRpcMethodUnavailable(errObj)) {
      throw error instanceof Error ? error : new Error(String(error));
    }
    // Fallback for older desktops lacking ui.setWorkspaceNotificationMuted
    const uiRes = readResult(await client.request('ui.get'));
    const freshMutes = readNotificationMutesFromUi(uiRes);
    const nextRecord = buildUpdatedMutesRecord(freshMutes, worktreeId, muted);
    const writeParams: Record<string, Object> = {
      'notificationsMutedByWorktree': nextRecord
    };
    const written = readResult(await client.request('ui.set', writeParams));
    if (hasNotificationMutesInUi(written)) {
      return readNotificationMutesFromUi(written);
    }
    return cloneMutesWithToggle(freshMutes, worktreeId, muted);
  }
}

export function buildAtRiskSummaryText(result: AtRiskLocalFilesResult): string {
  const parts: string[] = [];
  if (result.uncommittedCount > 0) {
    parts.push(
      result.uncommittedCount === 1
        ? '1 uncommitted change'
        : `${result.uncommittedCount} uncommitted changes`
    );
  }
  if (result.count > 0) {
    parts.push(
      result.count === 1
        ? '1 ignored local file'
        : `${result.count} ignored local files`
    );
  }
  if (parts.length === 0) {
    return '';
  }
  return `${parts.join(' and ')} will be lost`;
}

export function buildAtRiskDetailText(result: AtRiskLocalFilesResult): string {
  if (result.samplePaths.length === 0) {
    if (result.count === 0 && !result.complete && !result.unsupported && !result.failed) {
      return 'Ignored files could not be fully checked';
    }
    return '';
  }
  const names = result.samplePaths.join(', ');
  if (!result.complete) {
    return `${names} and more`;
  }
  const remaining = result.count - result.samplePaths.length;
  return remaining > 0 ? `${names} +${remaining}` : names;
}
