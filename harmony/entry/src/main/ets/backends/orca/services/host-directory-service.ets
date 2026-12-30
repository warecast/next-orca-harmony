import { tDynamic } from '../../../i18n/harmony-i18n';
import { readResult, RpcRefusal, RpcResponse } from '../../../protocol/reply-readers';
import { DirectTransport } from '../../../transport/direct-transport';

export type HostDirectoryPathFlavor = 'posix' | 'win32';

export interface HostDirectoryEntry {
  name: string;
  path: string;
  isDirectory: boolean;
  isGitRepo: boolean;
}

export interface HostDirectoryListing {
  currentPath: string;
  parentPath: string | null;
  pathFlavor: HostDirectoryPathFlavor;
  entries: HostDirectoryEntry[];
  isDriveList: boolean;
  isGitRepo: boolean;
  usedFallback: boolean;
}

export interface HostDirectoryReadOptions {
  markGitRepos?: boolean;
  fallbackWorktree?: string;
  fallbackRootPath?: string;
}

const DRIVE_ANCHOR_RE = /^[A-Za-z]:([\\/]|$)/;
const DRIVE_ROOT_RE = /^[A-Za-z]:[\\/]?$/;
const READ_DIR_FALLBACK_LIMIT = 200;
const NAME_COLLATOR = new Intl.Collator('en', { numeric: true });

export function isHostDrivePath(pathValue: string): boolean {
  return DRIVE_ANCHOR_RE.test(pathValue);
}

export function isHostDriveRoot(pathValue: string): boolean {
  return DRIVE_ROOT_RE.test(pathValue);
}

export function hostDriveRootOf(pathValue: string): string {
  return `${pathValue.charAt(0).toUpperCase()}:\\`;
}

function splitDriveSegments(pathValue: string): string[] {
  const raw = pathValue.slice(2).split(/[\\/]/);
  const segments: string[] = [];
  for (let i = 0; i < raw.length; i++) {
    if (raw[i].length > 0) {
      segments.push(raw[i]);
    }
  }
  return segments;
}

export function joinHostBrowsePath(
  resolvedPath: string,
  name: string,
  pathFlavor: HostDirectoryPathFlavor = 'posix'
): string {
  if (pathFlavor === 'win32' && resolvedPath === '/' && isHostDrivePath(name)) {
    return hostDriveRootOf(name);
  }
  if (pathFlavor === 'win32' && isHostDrivePath(resolvedPath)) {
    const trimmed = resolvedPath.replace(/[\\/]+$/, '');
    return `${trimmed}\\${name}`;
  }
  if (resolvedPath === '/' || resolvedPath === '') {
    return `/${name}`;
  }
  const normalizedBase = resolvedPath.replace(/\/+$/, '');
  return `${normalizedBase}/${name}`;
}

export function parentHostBrowsePath(
  resolvedPath: string,
  pathFlavor: HostDirectoryPathFlavor = 'posix'
): string | null {
  if (!resolvedPath || resolvedPath === '/') {
    return null;
  }
  if (pathFlavor === 'win32' && isHostDrivePath(resolvedPath)) {
    if (isHostDriveRoot(resolvedPath)) {
      return '/';
    }
    const driveRoot = hostDriveRootOf(resolvedPath);
    const segments = splitDriveSegments(resolvedPath);
    if (segments.length <= 1) {
      return driveRoot;
    }
    return `${driveRoot}${segments.slice(0, -1).join('\\')}`;
  }
  const stripped = resolvedPath.replace(/\/+$/, '');
  if (!stripped || stripped === '/') {
    return null;
  }
  const parent = stripped.replace(/\/[^/]+$/, '');
  const resolvedParent = parent || '/';
  return resolvedParent === resolvedPath ? null : resolvedParent;
}

export function hostFolderBaseName(
  resolvedPath: string,
  pathFlavor: HostDirectoryPathFlavor = 'posix'
): string {
  if (!resolvedPath) {
    return '';
  }
  if (pathFlavor === 'win32' && isHostDrivePath(resolvedPath)) {
    if (isHostDriveRoot(resolvedPath)) {
      return hostDriveRootOf(resolvedPath);
    }
    const segments = splitDriveSegments(resolvedPath);
    return segments.length > 0 ? segments[segments.length - 1] : resolvedPath;
  }
  const stripped = resolvedPath.replace(/\/+$/, '');
  if (!stripped) {
    return '/';
  }
  const parts = stripped.split('/');
  return parts[parts.length - 1] || resolvedPath;
}

export function formatHostHomeRelativePath(
  targetPath: string,
  homePath: string | null,
  pathFlavor: HostDirectoryPathFlavor = 'posix'
): string {
  if (!homePath) {
    return targetPath;
  }
  if (pathFlavor === 'win32' && isHostDrivePath(homePath) && isHostDrivePath(targetPath)) {
    const homeRoot = hostDriveRootOf(homePath);
    const targetRoot = hostDriveRootOf(targetPath);
    if (homeRoot !== targetRoot) {
      return targetPath;
    }
    const homeSegs = splitDriveSegments(homePath);
    const targetSegs = splitDriveSegments(targetPath);
    if (targetSegs.length < homeSegs.length) {
      return targetPath;
    }
    for (let i = 0; i < homeSegs.length; i++) {
      if (homeSegs[i].toLowerCase() !== targetSegs[i].toLowerCase()) {
        return targetPath;
      }
    }
    if (targetSegs.length === homeSegs.length) {
      return '~';
    }
    return `~\\${targetSegs.slice(homeSegs.length).join('\\')}`;
  }
  const normHome = homePath.replace(/\/+$/, '');
  const normTarget = targetPath === '/' ? '/' : targetPath.replace(/\/+$/, '');
  if (!normHome || normTarget === normHome) {
    return normHome ? '~' : targetPath;
  }
  if (normTarget.startsWith(`${normHome}/`)) {
    return `~/${normTarget.slice(normHome.length + 1)}`;
  }
  return targetPath;
}

export function compareHostDirEntries(a: HostDirectoryEntry, b: HostDirectoryEntry): number {
  if (a.isDirectory !== b.isDirectory) {
    return a.isDirectory ? -1 : 1;
  }
  const primary = NAME_COLLATOR.compare(a.name, b.name);
  if (primary !== 0) {
    return primary;
  }
  return a.name < b.name ? -1 : (a.name > b.name ? 1 : 0);
}

export function sortHostDirectoryEntries(entries: HostDirectoryEntry[]): HostDirectoryEntry[] {
  const copy = entries.slice();
  copy.sort(compareHostDirEntries);
  return copy;
}

export function filterVisibleHostDirectories(
  entries: HostDirectoryEntry[],
  showHidden: boolean = false
): HostDirectoryEntry[] {
  const filtered: HostDirectoryEntry[] = [];
  for (let i = 0; i < entries.length; i++) {
    const entry = entries[i];
    if (!entry.isDirectory) {
      continue;
    }
    if (!showHidden && entry.name.startsWith('.')) {
      continue;
    }
    filtered.push(entry);
  }
  return filtered;
}

export function isBrowseMethodNotFound(err: Object): boolean {
  if (err instanceof RpcRefusal) {
    const code = err.code.toLowerCase();
    if (
      code === 'method_not_found' ||
      code === 'method_not_supported' ||
      code === 'unknown_method' ||
      code === 'unsupported'
    ) {
      return true;
    }
  }
  const message = err instanceof Error ? err.message.toLowerCase() : String(err).toLowerCase();
  return (
    message.includes('method_not_found') ||
    message.includes('method not found') ||
    message.includes('unknown method') ||
    message.includes('method_not_supported') ||
    message.includes('method not supported') ||
    message.includes('not allowlisted')
  );
}

function detectPathFlavor(rawFlavor: Object | undefined, samplePath: string): HostDirectoryPathFlavor {
  if (rawFlavor === 'win32') {
    return 'win32';
  }
  if (rawFlavor === 'posix') {
    return 'posix';
  }
  return isHostDrivePath(samplePath) ? 'win32' : 'posix';
}

function parseEntryList(
  rawList: Object[],
  basePath: string,
  pathFlavor: HostDirectoryPathFlavor
): HostDirectoryEntry[] {
  const entries: HostDirectoryEntry[] = [];
  const seen = new Set<string>();
  for (let i = 0; i < rawList.length; i++) {
    const item = rawList[i];
    if (!item || typeof item !== 'object' || Array.isArray(item)) {
      continue;
    }
    const rec = item as Record<string, Object>;
    const rawName = rec['name'];
    if (typeof rawName !== 'string' || rawName.length === 0 || rawName === '.' || rawName === '..') {
      continue;
    }
    if (seen.has(rawName)) {
      continue;
    }
    seen.add(rawName);
    const isDirectory = rec['isDirectory'] === true || rec['type'] === 'directory' || rec['isDir'] === true;
    const isGitRepo = rec['isGitRepo'] === true;
    entries.push({
      name: rawName,
      path: joinHostBrowsePath(basePath, rawName, pathFlavor),
      isDirectory,
      isGitRepo
    });
  }
  return sortHostDirectoryEntries(entries);
}

function parseBrowseServerDirReply(reply: RpcResponse, fallbackPath: string): HostDirectoryListing {
  const result = readResult(reply);
  const rawResolved = result['resolvedPath'];
  const resolvedPath = typeof rawResolved === 'string' && rawResolved.length > 0 ? rawResolved : fallbackPath;
  const pathFlavor = detectPathFlavor(result['pathFlavor'], resolvedPath);
  const rawEntries = result['entries'];
  const list = Array.isArray(rawEntries) ? (rawEntries as Object[]) : [];
  const entries = parseEntryList(list, resolvedPath, pathFlavor);
  const isDriveList = pathFlavor === 'win32' && resolvedPath === '/';
  const parentPath = isDriveList ? null : parentHostBrowsePath(resolvedPath, pathFlavor);
  return {
    currentPath: resolvedPath,
    parentPath,
    pathFlavor,
    entries,
    isDriveList,
    isGitRepo: result['isGitRepo'] === true,
    usedFallback: false
  };
}

function extractReadDirArray(reply: RpcResponse): Object[] {
  if (!reply.ok) {
    throw new RpcRefusal(
      reply.error?.message || tDynamic('transport.reply.desktopRefused', undefined, 'Desktop refused the request'),
      reply.error?.code || 'refused'
    );
  }
  const raw = reply.result;
  if (!raw || typeof raw !== 'object') {
    throw new RpcRefusal(
      tDynamic('transport.reply.invalidReply', undefined, 'Invalid reply from host'),
      'invalid_reply'
    );
  }
  if (Array.isArray(raw)) {
    return raw as Object[];
  }
  const rec = raw as Record<string, Object>;
  if (rec['ok'] === false) {
    const inner = rec['error'] as Record<string, Object> | undefined;
    const message = inner && typeof inner['message'] === 'string'
      ? (inner['message'] as string)
      : tDynamic('transport.reply.notAccepted', undefined, 'Request not accepted');
    const code = inner && typeof inner['code'] === 'string' ? (inner['code'] as string) : 'refused';
    throw new RpcRefusal(message, code);
  }
  const entries = rec['entries'] ?? rec['files'];
  return Array.isArray(entries) ? (entries as Object[]) : [];
}

function computeRelativePathInsideRoot(
  rootPath: string,
  targetPath: string,
  pathFlavor: HostDirectoryPathFlavor
): string | null {
  if (pathFlavor === 'win32' && isHostDrivePath(rootPath) && isHostDrivePath(targetPath)) {
    if (hostDriveRootOf(rootPath) !== hostDriveRootOf(targetPath)) {
      return null;
    }
    const rootSegs = splitDriveSegments(rootPath);
    const targetSegs = splitDriveSegments(targetPath);
    if (targetSegs.length < rootSegs.length) {
      return null;
    }
    for (let i = 0; i < rootSegs.length; i++) {
      if (rootSegs[i].toLowerCase() !== targetSegs[i].toLowerCase()) {
        return null;
      }
    }
    return targetSegs.slice(rootSegs.length).join('/');
  }
  const normRoot = rootPath.replace(/\/+$/, '');
  const normTarget = targetPath === '/' ? '/' : targetPath.replace(/\/+$/, '');
  if (!normRoot || normTarget === normRoot) {
    return '';
  }
  if (normTarget.startsWith(`${normRoot}/`)) {
    return normTarget.slice(normRoot.length + 1);
  }
  return null;
}

async function readHostDirectoryViaFallback(
  client: DirectTransport,
  normalizedTarget: string,
  options: HostDirectoryReadOptions | undefined,
  originalError: Error
): Promise<HostDirectoryListing> {
  const worktree = (options?.fallbackWorktree ?? '').trim();
  const rootPath = (options?.fallbackRootPath ?? '').trim();
  const pathFlavor = detectPathFlavor(undefined, rootPath || normalizedTarget);

  if (worktree.length > 0) {
    const selector = worktree.startsWith('id:') ? worktree : `id:${worktree}`;
    let relativePath = '';
    if (normalizedTarget !== '' && normalizedTarget !== '~') {
      if (rootPath.length > 0) {
        const inside = computeRelativePathInsideRoot(rootPath, normalizedTarget, pathFlavor);
        if (inside === null) {
          throw originalError;
        }
        relativePath = inside;
      } else if (!normalizedTarget.startsWith('/') && !isHostDrivePath(normalizedTarget)) {
        relativePath = normalizedTarget;
      }
    }
    const params: Record<string, Object> = {
      'worktree': selector,
      'relativePath': relativePath,
      'limit': READ_DIR_FALLBACK_LIMIT
    };
    const reply = await client.request('files.readDir', params);
    const rawEntries = extractReadDirArray(reply);
    const basePath = rootPath.length > 0
      ? (relativePath.length > 0 ? joinHostBrowsePath(rootPath, relativePath, pathFlavor) : rootPath)
      : (relativePath.length > 0 ? relativePath : '/');
    const entries = parseEntryList(rawEntries, basePath, pathFlavor);
    const parentPath = relativePath.length === 0 ? null : parentHostBrowsePath(basePath, pathFlavor);
    return {
      currentPath: basePath,
      parentPath,
      pathFlavor,
      entries,
      isDriveList: false,
      isGitRepo: false,
      usedFallback: true
    };
  }

  const params: Record<string, Object> = {
    'path': normalizedTarget,
    'limit': READ_DIR_FALLBACK_LIMIT
  };
  const reply = await client.request('files.readDir', params);
  const rawEntries = extractReadDirArray(reply);
  const entries = parseEntryList(rawEntries, normalizedTarget, pathFlavor);
  return {
    currentPath: normalizedTarget,
    parentPath: parentHostBrowsePath(normalizedTarget, pathFlavor),
    pathFlavor,
    entries,
    isDriveList: false,
    isGitRepo: false,
    usedFallback: true
  };
}

export async function readHostDirectory(
  client: DirectTransport,
  targetPath: string = '~',
  options?: HostDirectoryReadOptions
): Promise<HostDirectoryListing> {
  const normalizedTarget = targetPath.trim() || '~';
  const params: Record<string, Object> = {
    'path': normalizedTarget
  };
  if (options?.markGitRepos === true) {
    params['markGitRepos'] = true;
  }

  try {
    const reply = await client.request('files.browseServerDir', params);
    return parseBrowseServerDirReply(reply, normalizedTarget);
  } catch (err) {
    const caught: Error = err instanceof Error ? err : new Error(String(err));
    if (!isBrowseMethodNotFound(caught)) {
      throw caught;
    }
    return await readHostDirectoryViaFallback(client, normalizedTarget, options, caught);
  }
}
