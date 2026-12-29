import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { t } from '../../i18n/harmony-i18n';
import { readResult } from '../../protocol/reply-readers';
import { fromBase64, fromUtf8, utf8 } from '../../security/byte-codec';
import { buildI18nParams } from '../../state/SettingsState';
import { DirectTransport } from '../../transport/direct-transport';
import {
  classifyFilePreviewKind,
  computeLargeTextPageWindow,
  computePreviewCacheKey,
  extractHtmlRelativeAssetHrefs,
  extractPreviewExtension,
  FilePreviewKind,
  formatLinkResolutionErrorMessage,
  hashPreviewCacheKey,
  HTML_RELATIVE_ASSET_MAX_BYTES,
  HTML_RELATIVE_ASSET_MAX_COUNT,
  inferPreviewMimeType,
  LARGE_TEXT_PAGE_BYTES,
  LARGE_TEXT_READ_THRESHOLD_BYTES,
  MAX_IMAGE_PREVIEW_BYTES,
  maxPreviewBytesForKind,
  needsDownloadConfirmation,
  normalizeWorktreeSelector,
  PREVIEW_CACHE_MAX_BYTES,
  PREVIEW_CACHE_MAX_FILES,
  PREVIEW_CACHE_SUBDIR,
  PREVIEW_CHUNK_BYTES,
  PreviewCacheEntryMeta,
  resolveSafeWorkspaceRelativeAssetPath,
  selectLruEvictions
} from './preview-types';

export interface CachedPreviewFile {
  localPath: string;
  fileUri: string;
  mimeType: string;
  byteLength: number;
}

export interface BinarySaveResult {
  ok: boolean;
  cancelled: boolean;
  message: string;
}

export interface RemoteBinaryFileStat {
  totalBytes: number;
  mtime: number;
  mimeType: string;
  cacheKey: string;
  finalPath: string;
}

export interface BinaryPreviewPreflightResult {
  stat: RemoteBinaryFileStat;
  cachedFile: CachedPreviewFile | null;
  requiresConfirmation: boolean;
}

export interface PreviewCacheStats {
  fileCount: number;
  totalBytes: number;
}

export interface PagedTextChunk {
  content: string;
  offset: number;
  bytesRead: number;
  totalBytes: number;
  hasPrev: boolean;
  hasNext: boolean;
  isLargePaged: boolean;
}

export interface ResolvedTerminalPreviewTarget {
  sourceKind: 'worktree' | 'terminal-artifact';
  worktreeSelector: string;
  relativePath: string;
  absolutePath: string;
  grantId: string;
  displayName: string;
}

export interface NativeChatFileContextParam {
  tabId?: string;
  sessionId?: string;
}

export interface TerminalLinkResolveOptions {
  terminalHandle?: string;
  cwd?: string;
  nativeChatContext?: NativeChatFileContextParam;
}

export type TerminalLinkResolveStatus = 'file' | 'directory' | 'not_found' | 'unsupported' | 'error';

export interface TerminalLinkResolveOutcome {
  status: TerminalLinkResolveStatus;
  target: ResolvedTerminalPreviewTarget | null;
  directoryWorktreeSelector: string;
  directoryRelativePath: string;
  directoryDisplayName: string;
  errorMessage: string;
}

export interface HtmlRelativeAsset {
  relativePath: string;
  mimeType: string;
  bytes: Uint8Array;
}

function isMethodUnavailable(error: Error): boolean {
  const msg = (error.message || '').toLowerCase();
  return msg.includes('method') || msg.includes('not found') || msg.includes('allowlist') || msg.includes('unsupported');
}

function isRpcMethodUnsupported(error: Error): boolean {
  const msg = (error.message || '').toLowerCase();
  return (
    msg.includes('method not found') ||
    msg.includes('unknown method') ||
    msg.includes('allowlist') ||
    msg.includes('method_not_found') ||
    msg.includes('not allowed')
  );
}

function ensurePreviewCacheDir(cacheDir: string): string {
  const dir = `${cacheDir}/${PREVIEW_CACHE_SUBDIR}`;
  try {
    if (!fileIo.accessSync(dir)) {
      fileIo.mkdirSync(dir, true);
    }
  } catch {
    try {
      fileIo.mkdirSync(dir, true);
    } catch {
      // Directory may already exist
    }
  }
  return dir;
}

function prunePreviewCache(dir: string): void {
  try {
    const names = fileIo.listFileSync(dir);
    if (names.length === 0) {
      return;
    }
    const entries: PreviewCacheEntryMeta[] = [];
    for (let i = 0; i < names.length; i++) {
      const name = names[i];
      if (name.startsWith('tmp-')) {
        continue;
      }
      const fullPath = `${dir}/${name}`;
      try {
        const st = fileIo.statSync(fullPath);
        entries.push({ path: fullPath, size: st.size, mtime: st.mtime });
      } catch {
        // Ignore transient entries
      }
    }
    const evicted = selectLruEvictions(entries, PREVIEW_CACHE_MAX_FILES, PREVIEW_CACHE_MAX_BYTES);
    for (let i = 0; i < evicted.length; i++) {
      try {
        fileIo.unlinkSync(evicted[i]);
      } catch {
        // Best-effort eviction
      }
    }
  } catch {
    // Best-effort cache pruning
  }
}

export function cleanupPreviewCacheTempFiles(cacheDir: string): void {
  if (!cacheDir) {
    return;
  }
  const dir = `${cacheDir}/${PREVIEW_CACHE_SUBDIR}`;
  try {
    if (!fileIo.accessSync(dir)) {
      return;
    }
    const names = fileIo.listFileSync(dir);
    for (let i = 0; i < names.length; i++) {
      if (names[i].startsWith('tmp-')) {
        try {
          fileIo.unlinkSync(`${dir}/${names[i]}`);
        } catch {
          // Best-effort temp cleanup
        }
      }
    }
    prunePreviewCache(dir);
  } catch {
    // Best-effort startup/background cleanup
  }
}

export function getPreviewCacheStats(cacheDir: string): PreviewCacheStats {
  if (!cacheDir) {
    return { fileCount: 0, totalBytes: 0 };
  }
  const dir = `${cacheDir}/${PREVIEW_CACHE_SUBDIR}`;
  try {
    if (!fileIo.accessSync(dir)) {
      return { fileCount: 0, totalBytes: 0 };
    }
    const names = fileIo.listFileSync(dir);
    let fileCount = 0;
    let totalBytes = 0;
    for (let i = 0; i < names.length; i++) {
      try {
        const st = fileIo.statSync(`${dir}/${names[i]}`);
        if (st.size >= 0) {
          fileCount += 1;
          totalBytes += st.size;
        }
      } catch {
        // Ignore transient entries
      }
    }
    return { fileCount, totalBytes };
  } catch {
    return { fileCount: 0, totalBytes: 0 };
  }
}

export function clearPreviewCache(cacheDir: string): PreviewCacheStats {
  if (!cacheDir) {
    return { fileCount: 0, totalBytes: 0 };
  }
  const dir = `${cacheDir}/${PREVIEW_CACHE_SUBDIR}`;
  try {
    if (!fileIo.accessSync(dir)) {
      return { fileCount: 0, totalBytes: 0 };
    }
    const names = fileIo.listFileSync(dir);
    for (let i = 0; i < names.length; i++) {
      try {
        fileIo.unlinkSync(`${dir}/${names[i]}`);
      } catch {
        // Best-effort unlink
      }
    }
  } catch {
    // Best-effort clear
  }
  return getPreviewCacheStats(cacheDir);
}

function toExactArrayBuffer(bytes: Uint8Array): ArrayBuffer {
  if (bytes.byteOffset === 0 && bytes.byteLength === bytes.buffer.byteLength) {
    return bytes.buffer;
  }
  return bytes.slice().buffer;
}

function writeBytesToFile(targetPath: string, bytes: Uint8Array): void {
  let file: fileIo.File | null = null;
  try {
    file = fileIo.openSync(
      targetPath,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC
    );
    if (bytes.byteLength > 0) {
      const buf = toExactArrayBuffer(bytes);
      fileIo.writeSync(file.fd, buf);
    }
  } catch (err) {
    throw new Error((err as BusinessError).message || t('files.harmony.saveFailed'));
  } finally {
    if (file !== null) {
      try {
        fileIo.closeSync(file);
      } catch {
        // Ignore close cleanup failure
      }
    }
  }
}

export async function readWorkspaceFilePreview(
  client: DirectTransport,
  worktreeSelector: string,
  relativePath: string
): Promise<string> {
  const params: Record<string, Object> = {
    'worktree': worktreeSelector,
    'relativePath': relativePath
  };
  try {
    const res = readResult(await client.request('files.read', params));
    return typeof res['content'] === 'string' ? (res['content'] as string) : '';
  } catch {
    const res = readResult(await client.request('files.readPreview', params));
    return typeof res['content'] === 'string' ? (res['content'] as string) : '';
  }
}

export function writeTextPreviewToCache(
  cacheDir: string,
  fileName: string,
  content: string,
  mimeType: string
): CachedPreviewFile {
  const dir = ensurePreviewCacheDir(cacheDir);
  const ext = extractPreviewExtension(fileName) || '.txt';
  const key = hashPreviewCacheKey(`${fileName}:${content.length}:${Date.now()}`);
  const localPath = `${dir}/txt-${key}${ext}`;
  const bytes = utf8(content);
  writeBytesToFile(localPath, bytes);
  prunePreviewCache(dir);
  return {
    localPath,
    fileUri: fileUri.getUriFromPath(localPath),
    mimeType,
    byteLength: bytes.byteLength
  };
}

export async function preflightWorkspaceBinaryFile(
  client: DirectTransport,
  worktreeSelector: string,
  relativePath: string,
  cacheDir: string,
  kind?: FilePreviewKind,
  maxBytesOverride?: number,
  isCancelled?: () => boolean
): Promise<BinaryPreviewPreflightResult> {
  const resolvedKind = kind ?? classifyFilePreviewKind(relativePath);
  const maxBytes = maxBytesOverride ?? maxPreviewBytesForKind(resolvedKind);
  const params: Record<string, Object> = {
    'worktree': worktreeSelector,
    'relativePath': relativePath
  };
  let statRes: Record<string, Object>;
  try {
    statRes = readResult(await client.request('files.stat', params));
  } catch (err) {
    const errorObj = err as Error;
    if (isMethodUnavailable(errorObj)) {
      throw new Error(t('files.harmony.hostOutdatedForMedia'));
    }
    throw errorObj;
  }
  if (isCancelled && isCancelled()) {
    throw new Error('cancelled');
  }

  const isDirectory = statRes['isDirectory'] === true;
  const totalBytes = typeof statRes['size'] === 'number' ? (statRes['size'] as number) : 0;
  const mtime = typeof statRes['mtime'] === 'number' ? (statRes['mtime'] as number) : 0;
  if (isDirectory || totalBytes <= 0) {
    throw new Error(t('files.harmony.emptyBinaryFile'));
  }
  if (totalBytes > maxBytes) {
    const limitMb = Math.max(1, Math.round(maxBytes / (1024 * 1024)));
    throw new Error(t('files.harmony.fileTooLarge', buildI18nParams('limitMb', limitMb)));
  }

  const mimeType = inferPreviewMimeType(relativePath);
  const dir = ensurePreviewCacheDir(cacheDir);
  const ext = extractPreviewExtension(relativePath);
  const cacheKey = computePreviewCacheKey(worktreeSelector, relativePath, totalBytes, mtime);
  const finalPath = `${dir}/bin-${cacheKey}${ext}`;
  const stat: RemoteBinaryFileStat = {
    totalBytes,
    mtime,
    mimeType,
    cacheKey,
    finalPath
  };

  try {
    if (fileIo.accessSync(finalPath)) {
      const existingStat = fileIo.statSync(finalPath);
      if (existingStat.size === totalBytes) {
        return {
          stat,
          cachedFile: {
            localPath: finalPath,
            fileUri: fileUri.getUriFromPath(finalPath),
            mimeType,
            byteLength: totalBytes
          },
          requiresConfirmation: false
        };
      }
    }
  } catch {
    // Cache miss; proceed to download or confirmation
  }

  return {
    stat,
    cachedFile: null,
    requiresConfirmation: needsDownloadConfirmation(resolvedKind, totalBytes)
  };
}

export async function downloadWorkspaceBinaryFile(
  client: DirectTransport,
  worktreeSelector: string,
  relativePath: string,
  cacheDir: string,
  maxBytes: number,
  onProgress?: (loadedBytes: number, totalBytes: number) => void,
  isCancelled?: () => boolean,
  verifiedStat?: RemoteBinaryFileStat
): Promise<CachedPreviewFile> {
  let stat: RemoteBinaryFileStat;
  if (verifiedStat) {
    stat = verifiedStat;
  } else {
    const preflight = await preflightWorkspaceBinaryFile(
      client,
      worktreeSelector,
      relativePath,
      cacheDir,
      undefined,
      maxBytes,
      isCancelled
    );
    if (preflight.cachedFile) {
      if (onProgress) {
        onProgress(preflight.cachedFile.byteLength, preflight.cachedFile.byteLength);
      }
      return preflight.cachedFile;
    }
    stat = preflight.stat;
  }

  const dir = ensurePreviewCacheDir(cacheDir);
  const ext = extractPreviewExtension(relativePath);
  const tempPath = `${dir}/tmp-${stat.cacheKey}-${Date.now()}${ext}`;
  let outFile: fileIo.File | null = null;
  let closed = false;
  try {
    outFile = fileIo.openSync(
      tempPath,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC
    );
    let offset = 0;
    if (onProgress) {
      onProgress(0, stat.totalBytes);
    }
    while (offset < stat.totalBytes) {
      if (isCancelled && isCancelled()) {
        throw new Error('cancelled');
      }
      const length = Math.min(PREVIEW_CHUNK_BYTES, stat.totalBytes - offset);
      const chunkParams: Record<string, Object> = {
        'worktree': worktreeSelector,
        'relativePath': relativePath,
        'offset': offset,
        'length': length
      };
      const chunkRes = readResult(await client.request('files.readChunk', chunkParams));
      if (isCancelled && isCancelled()) {
        throw new Error('cancelled');
      }
      const b64 = typeof chunkRes['contentBase64'] === 'string' ? (chunkRes['contentBase64'] as string) : '';
      const bytesRead = typeof chunkRes['bytesRead'] === 'number' ? (chunkRes['bytesRead'] as number) : 0;
      if (!b64 || bytesRead <= 0) {
        throw new Error(t('files.harmony.readFailed'));
      }
      const bytes = fromBase64(b64);
      if (bytes.byteLength !== bytesRead || bytes.byteLength > length) {
        throw new Error(t('files.harmony.readFailed'));
      }
      if (bytes.byteLength > 0) {
        fileIo.writeSync(outFile.fd, toExactArrayBuffer(bytes));
      }
      offset += bytes.byteLength;
      if (onProgress) {
        onProgress(Math.min(offset, stat.totalBytes), stat.totalBytes);
      }
      if (chunkRes['eof'] === true) {
        break;
      }
    }
    fileIo.closeSync(outFile);
    closed = true;

    const writtenStat = fileIo.statSync(tempPath);
    if (writtenStat.size !== stat.totalBytes) {
      throw new Error(t('files.harmony.readFailed'));
    }

    try {
      if (fileIo.accessSync(stat.finalPath)) {
        fileIo.unlinkSync(stat.finalPath);
      }
    } catch {
      // Ignore pre-existing cleanup error
    }
    fileIo.renameSync(tempPath, stat.finalPath);
    prunePreviewCache(dir);
    return {
      localPath: stat.finalPath,
      fileUri: fileUri.getUriFromPath(stat.finalPath),
      mimeType: stat.mimeType,
      byteLength: stat.totalBytes
    };
  } catch (err) {
    if (!closed && outFile !== null) {
      try {
        fileIo.closeSync(outFile);
      } catch {
        // Ignore close failure
      }
    }
    try {
      if (fileIo.accessSync(tempPath)) {
        fileIo.unlinkSync(tempPath);
      }
    } catch {
      // Ignore temp cleanup failure
    }
    throw err as Error;
  }
}

export async function readWorkspaceImagePreview(
  client: DirectTransport,
  worktreeSelector: string,
  relativePath: string,
  cacheDir: string,
  onProgress?: (loadedBytes: number, totalBytes: number) => void,
  isCancelled?: () => boolean
): Promise<CachedPreviewFile> {
  const params: Record<string, Object> = {
    'worktree': worktreeSelector,
    'relativePath': relativePath
  };
  try {
    const res = readResult(await client.request('files.readPreview', params));
    if (isCancelled && isCancelled()) {
      throw new Error('cancelled');
    }
    const content = typeof res['content'] === 'string' ? (res['content'] as string) : '';
    const isImage = res['isImage'] === true;
    const mimeType = typeof res['mimeType'] === 'string' && (res['mimeType'] as string).length > 0
      ? (res['mimeType'] as string)
      : inferPreviewMimeType(relativePath);
    if (isImage && content.length > 0) {
      const bytes = fromBase64(content);
      const dir = ensurePreviewCacheDir(cacheDir);
      const ext = extractPreviewExtension(relativePath) || '.png';
      const key = hashPreviewCacheKey(`${worktreeSelector}:${relativePath}:${bytes.byteLength}`);
      const localPath = `${dir}/img-${key}${ext}`;
      writeBytesToFile(localPath, bytes);
      prunePreviewCache(dir);
      return {
        localPath,
        fileUri: fileUri.getUriFromPath(localPath),
        mimeType,
        byteLength: bytes.byteLength
      };
    }
  } catch (err) {
    const msg = ((err as Error).message || '').toLowerCase();
    if (msg === 'cancelled') {
      throw err as Error;
    }
    // Fall back to chunked binary download for larger images or hosts requiring files.readChunk
  }
  return await downloadWorkspaceBinaryFile(
    client,
    worktreeSelector,
    relativePath,
    cacheDir,
    MAX_IMAGE_PREVIEW_BYTES,
    onProgress,
    isCancelled
  );
}

export async function saveCachedFileWithPicker(
  context: common.UIAbilityContext | null,
  localPath: string,
  suggestedFileName: string
): Promise<BinarySaveResult> {
  if (!context) {
    return { ok: false, cancelled: false, message: t('files.harmony.saveFailed') };
  }
  try {
    const documentPicker = new picker.DocumentViewPicker(context);
    const saveOptions = new picker.DocumentSaveOptions();
    saveOptions.newFileNames = [suggestedFileName || 'orca-file'];
    const uris = await documentPicker.save(saveOptions);
    if (!uris || uris.length === 0) {
      return { ok: false, cancelled: true, message: t('files.harmony.saveCancelled') };
    }
    const targetUri = uris[0];
    const srcFile = fileIo.openSync(localPath, fileIo.OpenMode.READ_ONLY);
    const dstFile = fileIo.openSync(targetUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
    try {
      const chunkBuf = new ArrayBuffer(64 * 1024);
      while (true) {
        const readLen = fileIo.readSync(srcFile.fd, chunkBuf);
        if (readLen <= 0) {
          break;
        }
        const writeBuf = readLen === chunkBuf.byteLength ? chunkBuf : chunkBuf.slice(0, readLen);
        fileIo.writeSync(dstFile.fd, writeBuf);
      }
    } finally {
      try { fileIo.closeSync(srcFile); } catch {}
      try { fileIo.closeSync(dstFile); } catch {}
    }
    return { ok: true, cancelled: false, message: t('files.harmony.savedFile') };
  } catch (err) {
    const error = err as BusinessError;
    return {
      ok: false,
      cancelled: false,
      message: error.message || t('files.harmony.saveFailed')
    };
  }
}

export async function readWorkspaceTextWithPaging(
  client: DirectTransport,
  worktreeSelector: string,
  relativePath: string,
  requestedOffset: number = 0,
  pageBytes: number = LARGE_TEXT_PAGE_BYTES
): Promise<PagedTextChunk> {
  let totalBytes = -1;
  try {
    const statParams: Record<string, Object> = {
      'worktree': worktreeSelector,
      'relativePath': relativePath
    };
    const statRes = readResult(await client.request('files.stat', statParams));
    if (statRes['isDirectory'] === true) {
      throw new Error(t('files.harmony.unableToOpenFile'));
    }
    if (typeof statRes['size'] === 'number') {
      totalBytes = statRes['size'] as number;
    }
  } catch {
    totalBytes = -1;
  }

  if (totalBytes >= 0 && totalBytes > LARGE_TEXT_READ_THRESHOLD_BYTES) {
    const win = computeLargeTextPageWindow(totalBytes, requestedOffset, pageBytes);
    const chunkParams: Record<string, Object> = {
      'worktree': worktreeSelector,
      'relativePath': relativePath,
      'offset': win.offset,
      'length': Math.min(PREVIEW_CHUNK_BYTES, win.length)
    };
    const chunkRes = readResult(await client.request('files.readChunk', chunkParams));
    const b64 = typeof chunkRes['contentBase64'] === 'string' ? (chunkRes['contentBase64'] as string) : '';
    const bytes = b64 ? fromBase64(b64) : new Uint8Array(0);
    const decoded = bytes.byteLength > 0 ? fromUtf8(bytes) : '';
    return {
      content: decoded,
      offset: win.offset,
      bytesRead: bytes.byteLength,
      totalBytes,
      hasPrev: win.hasPrev,
      hasNext: win.offset + bytes.byteLength < totalBytes,
      isLargePaged: true
    };
  }

  const content = await readWorkspaceFilePreview(client, worktreeSelector, relativePath);
  const measured = totalBytes >= 0 ? totalBytes : utf8(content).byteLength;
  return {
    content,
    offset: 0,
    bytesRead: measured,
    totalBytes: measured,
    hasPrev: false,
    hasNext: false,
    isLargePaged: false
  };
}

function emptyLinkResolveOutcome(
  status: TerminalLinkResolveStatus,
  errorMessage: string = ''
): TerminalLinkResolveOutcome {
  return {
    status,
    target: null,
    directoryWorktreeSelector: '',
    directoryRelativePath: '',
    directoryDisplayName: '',
    errorMessage
  };
}

export async function resolveTerminalLinkDetailed(
  client: DirectTransport,
  worktreeSelector: string,
  pathText: string,
  options?: TerminalLinkResolveOptions
): Promise<TerminalLinkResolveOutcome> {
  const cleanText = pathText.trim();
  const normalizedSelector = normalizeWorktreeSelector(worktreeSelector);
  if (!cleanText || !normalizedSelector) {
    return emptyLinkResolveOutcome('not_found');
  }
  try {
    const params: Record<string, Object> = {
      'worktree': normalizedSelector,
      'pathText': cleanText,
      'crossWorkspace': true
    };
    const termHandle = options?.terminalHandle?.trim() ?? '';
    if (termHandle) {
      params['terminal'] = termHandle;
    }
    const cwd = options?.cwd?.trim() ?? '';
    if (cwd) {
      params['cwd'] = cwd;
    }
    const chatTabId = options?.nativeChatContext?.tabId?.trim() ?? '';
    const chatSessionId = options?.nativeChatContext?.sessionId?.trim() ?? '';
    if (chatTabId || chatSessionId) {
      const ctx: Record<string, Object> = {};
      if (chatTabId) {
        ctx['tabId'] = chatTabId;
      }
      if (chatSessionId) {
        ctx['sessionId'] = chatSessionId;
      }
      params['nativeChatContext'] = ctx;
    }

    const res = readResult(await client.request('files.resolveTerminalPath', params));
    const rawResolvedWt = typeof res['worktree'] === 'string' ? (res['worktree'] as string).trim() : '';
    const resolvedWorktree = rawResolvedWt ? normalizeWorktreeSelector(rawResolvedWt) : normalizedSelector;
    const effectiveWorktree = resolvedWorktree || normalizedSelector;

    if (res['exists'] !== true) {
      return emptyLinkResolveOutcome('not_found');
    }
    if (res['isDirectory'] === true) {
      const relDir = typeof res['relativePath'] === 'string' ? (res['relativePath'] as string) : '';
      const absDir = typeof res['absolutePath'] === 'string' ? (res['absolutePath'] as string) : cleanText;
      const parts = (relDir || absDir).replace(/\\/g, '/').replace(/\/+$/, '').split('/');
      const displayName = parts[parts.length - 1] || absDir;
      return {
        status: 'directory',
        target: null,
        directoryWorktreeSelector: effectiveWorktree,
        directoryRelativePath: relDir,
        directoryDisplayName: displayName,
        errorMessage: ''
      };
    }

    const openTarget = res['openTarget'] as Record<string, Object> | undefined;
    if (openTarget && openTarget['kind'] === 'absolute-file') {
      const absolutePath = typeof openTarget['absolutePath'] === 'string' ? (openTarget['absolutePath'] as string) : '';
      const grantId = typeof openTarget['grantId'] === 'string' ? (openTarget['grantId'] as string) : '';
      if (absolutePath && grantId) {
        const parts = absolutePath.replace(/\\/g, '/').split('/');
        return {
          status: 'file',
          target: {
            sourceKind: 'terminal-artifact',
            worktreeSelector: effectiveWorktree,
            relativePath: '',
            absolutePath,
            grantId,
            displayName: parts[parts.length - 1] || absolutePath
          },
          directoryWorktreeSelector: '',
          directoryRelativePath: '',
          directoryDisplayName: '',
          errorMessage: ''
        };
      }
    }
    const rel = openTarget && openTarget['kind'] === 'worktree-file' && typeof openTarget['relativePath'] === 'string'
      ? (openTarget['relativePath'] as string)
      : (typeof res['relativePath'] === 'string' ? (res['relativePath'] as string) : '');
    if (rel) {
      const parts = rel.replace(/\\/g, '/').split('/');
      return {
        status: 'file',
        target: {
          sourceKind: 'worktree',
          worktreeSelector: effectiveWorktree,
          relativePath: rel,
          absolutePath: '',
          grantId: '',
          displayName: parts[parts.length - 1] || rel
        },
        directoryWorktreeSelector: '',
        directoryRelativePath: '',
        directoryDisplayName: '',
        errorMessage: ''
      };
    }
    return emptyLinkResolveOutcome('not_found');
  } catch (err) {
    const errorObj = err as Error;
    if (isRpcMethodUnsupported(errorObj)) {
      return emptyLinkResolveOutcome('unsupported');
    }
    return emptyLinkResolveOutcome('error', formatLinkResolutionErrorMessage(errorObj.message || ''));
  }
}

export async function resolveTerminalLinkToPreviewTarget(
  client: DirectTransport,
  worktreeSelector: string,
  pathText: string,
  options?: TerminalLinkResolveOptions
): Promise<ResolvedTerminalPreviewTarget | null> {
  const outcome = await resolveTerminalLinkDetailed(client, worktreeSelector, pathText, options);
  return outcome.status === 'file' ? outcome.target : null;
}

export async function readTerminalArtifactText(
  client: DirectTransport,
  worktreeSelector: string,
  absolutePath: string,
  grantId: string,
  requestedOffset: number = 0,
  pageBytes: number = LARGE_TEXT_PAGE_BYTES
): Promise<PagedTextChunk> {
  const baseParams: Record<string, Object> = {
    'worktree': worktreeSelector,
    'absolutePath': absolutePath,
    'grantId': grantId
  };
  let totalBytes = -1;
  try {
    const statRes = readResult(await client.request('files.statTerminalArtifact', baseParams));
    if (typeof statRes['size'] === 'number') {
      totalBytes = statRes['size'] as number;
    }
  } catch {
    totalBytes = -1;
  }

  if (totalBytes > LARGE_TEXT_READ_THRESHOLD_BYTES) {
    const win = computeLargeTextPageWindow(totalBytes, requestedOffset, pageBytes);
    const chunkParams: Record<string, Object> = {
      'worktree': worktreeSelector,
      'absolutePath': absolutePath,
      'grantId': grantId,
      'offset': win.offset,
      'length': Math.min(PREVIEW_CHUNK_BYTES, win.length)
    };
    const chunkRes = readResult(await client.request('files.readTerminalArtifactChunk', chunkParams));
    const b64 = typeof chunkRes['contentBase64'] === 'string' ? (chunkRes['contentBase64'] as string) : '';
    const bytes = b64 ? fromBase64(b64) : new Uint8Array(0);
    return {
      content: bytes.byteLength > 0 ? fromUtf8(bytes) : '',
      offset: win.offset,
      bytesRead: bytes.byteLength,
      totalBytes,
      hasPrev: win.hasPrev,
      hasNext: win.offset + bytes.byteLength < totalBytes,
      isLargePaged: true
    };
  }

  const res = readResult(await client.request('files.readTerminalArtifact', baseParams));
  const content = typeof res['content'] === 'string' ? (res['content'] as string) : '';
  const measured = totalBytes >= 0 ? totalBytes : utf8(content).byteLength;
  return {
    content,
    offset: 0,
    bytesRead: measured,
    totalBytes: measured,
    hasPrev: false,
    hasNext: false,
    isLargePaged: false
  };
}

export async function preflightTerminalArtifactBinary(
  client: DirectTransport,
  worktreeSelector: string,
  absolutePath: string,
  grantId: string,
  cacheDir: string,
  kind?: FilePreviewKind,
  maxBytesOverride?: number,
  isCancelled?: () => boolean
): Promise<BinaryPreviewPreflightResult> {
  const resolvedKind = kind ?? classifyFilePreviewKind(absolutePath);
  const maxBytes = maxBytesOverride ?? maxPreviewBytesForKind(resolvedKind);
  const params: Record<string, Object> = {
    'worktree': worktreeSelector,
    'absolutePath': absolutePath,
    'grantId': grantId
  };
  let statRes: Record<string, Object>;
  try {
    statRes = readResult(await client.request('files.statTerminalArtifact', params));
  } catch (err) {
    const errorObj = err as Error;
    if (isMethodUnavailable(errorObj)) {
      throw new Error(t('files.harmony.hostOutdatedForMedia'));
    }
    throw errorObj;
  }
  if (isCancelled && isCancelled()) {
    throw new Error('cancelled');
  }
  const totalBytes = typeof statRes['size'] === 'number' ? (statRes['size'] as number) : 0;
  const mtime = typeof statRes['mtime'] === 'number' ? (statRes['mtime'] as number) : 0;
  if (statRes['isDirectory'] === true || totalBytes <= 0) {
    throw new Error(t('files.harmony.emptyBinaryFile'));
  }
  if (totalBytes > maxBytes) {
    const limitMb = Math.max(1, Math.round(maxBytes / (1024 * 1024)));
    throw new Error(t('files.harmony.fileTooLarge', buildI18nParams('limitMb', limitMb)));
  }

  const mimeType = inferPreviewMimeType(absolutePath);
  const dir = ensurePreviewCacheDir(cacheDir);
  const ext = extractPreviewExtension(absolutePath);
  const cacheKey = computePreviewCacheKey(`artifact:${worktreeSelector}`, absolutePath, totalBytes, mtime);
  const finalPath = `${dir}/bin-${cacheKey}${ext}`;
  const stat: RemoteBinaryFileStat = {
    totalBytes,
    mtime,
    mimeType,
    cacheKey,
    finalPath
  };
  try {
    if (fileIo.accessSync(finalPath)) {
      const existingStat = fileIo.statSync(finalPath);
      if (existingStat.size === totalBytes) {
        return {
          stat,
          cachedFile: {
            localPath: finalPath,
            fileUri: fileUri.getUriFromPath(finalPath),
            mimeType,
            byteLength: totalBytes
          },
          requiresConfirmation: false
        };
      }
    }
  } catch {
    // Cache miss
  }
  return {
    stat,
    cachedFile: null,
    requiresConfirmation: needsDownloadConfirmation(resolvedKind, totalBytes)
  };
}

export async function downloadTerminalArtifactBinary(
  client: DirectTransport,
  worktreeSelector: string,
  absolutePath: string,
  grantId: string,
  cacheDir: string,
  maxBytes: number,
  onProgress?: (loadedBytes: number, totalBytes: number) => void,
  isCancelled?: () => boolean,
  verifiedStat?: RemoteBinaryFileStat
): Promise<CachedPreviewFile> {
  let stat: RemoteBinaryFileStat;
  if (verifiedStat) {
    stat = verifiedStat;
  } else {
    const preflight = await preflightTerminalArtifactBinary(
      client,
      worktreeSelector,
      absolutePath,
      grantId,
      cacheDir,
      undefined,
      maxBytes,
      isCancelled
    );
    if (preflight.cachedFile) {
      if (onProgress) {
        onProgress(preflight.cachedFile.byteLength, preflight.cachedFile.byteLength);
      }
      return preflight.cachedFile;
    }
    stat = preflight.stat;
  }

  const dir = ensurePreviewCacheDir(cacheDir);
  const ext = extractPreviewExtension(absolutePath);
  const tempPath = `${dir}/tmp-${stat.cacheKey}-${Date.now()}${ext}`;
  let outFile: fileIo.File | null = null;
  let closed = false;
  try {
    outFile = fileIo.openSync(
      tempPath,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC
    );
    let offset = 0;
    if (onProgress) {
      onProgress(0, stat.totalBytes);
    }
    while (offset < stat.totalBytes) {
      if (isCancelled && isCancelled()) {
        throw new Error('cancelled');
      }
      const length = Math.min(PREVIEW_CHUNK_BYTES, stat.totalBytes - offset);
      const chunkParams: Record<string, Object> = {
        'worktree': worktreeSelector,
        'absolutePath': absolutePath,
        'grantId': grantId,
        'offset': offset,
        'length': length
      };
      const chunkRes = readResult(await client.request('files.readTerminalArtifactChunk', chunkParams));
      if (isCancelled && isCancelled()) {
        throw new Error('cancelled');
      }
      const b64 = typeof chunkRes['contentBase64'] === 'string' ? (chunkRes['contentBase64'] as string) : '';
      const bytesRead = typeof chunkRes['bytesRead'] === 'number' ? (chunkRes['bytesRead'] as number) : 0;
      if (!b64 || bytesRead <= 0) {
        throw new Error(t('files.harmony.readFailed'));
      }
      const bytes = fromBase64(b64);
      if (bytes.byteLength !== bytesRead || bytes.byteLength > length) {
        throw new Error(t('files.harmony.readFailed'));
      }
      if (bytes.byteLength > 0) {
        fileIo.writeSync(outFile.fd, toExactArrayBuffer(bytes));
      }
      offset += bytes.byteLength;
      if (onProgress) {
        onProgress(Math.min(offset, stat.totalBytes), stat.totalBytes);
      }
      if (chunkRes['eof'] === true) {
        break;
      }
    }
    fileIo.closeSync(outFile);
    closed = true;
    try {
      if (fileIo.accessSync(stat.finalPath)) {
        fileIo.unlinkSync(stat.finalPath);
      }
    } catch {}
    fileIo.renameSync(tempPath, stat.finalPath);
    prunePreviewCache(dir);
    return {
      localPath: stat.finalPath,
      fileUri: fileUri.getUriFromPath(stat.finalPath),
      mimeType: stat.mimeType,
      byteLength: stat.totalBytes
    };
  } catch (err) {
    if (!closed && outFile !== null) {
      try { fileIo.closeSync(outFile); } catch {}
    }
    try {
      if (fileIo.accessSync(tempPath)) {
        fileIo.unlinkSync(tempPath);
      }
    } catch {}
    throw err as Error;
  }
}

export async function readChatAttachmentText(
  client: DirectTransport,
  attachmentPath: string,
  requestedOffset: number = 0,
  pageBytes: number = LARGE_TEXT_PAGE_BYTES
): Promise<PagedTextChunk> {
  const safeOffset = Math.max(0, Math.floor(requestedOffset));
  try {
    const chunkParams: Record<string, Object> = {
      'path': attachmentPath,
      'offset': safeOffset,
      'length': Math.min(PREVIEW_CHUNK_BYTES, pageBytes)
    };
    const res = readResult(await client.request('agentSessionAttachment.readTextChunk', chunkParams));
    const text = typeof res['content'] === 'string'
      ? (res['content'] as string)
      : (typeof res['text'] === 'string' ? (res['text'] as string) : '');
    const totalBytes = typeof res['totalBytes'] === 'number'
      ? (res['totalBytes'] as number)
      : (typeof res['size'] === 'number' ? (res['size'] as number) : utf8(text).byteLength);
    const bytesRead = typeof res['bytesRead'] === 'number'
      ? (res['bytesRead'] as number)
      : utf8(text).byteLength;
    const eof = res['eof'] === true || safeOffset + bytesRead >= totalBytes;
    return {
      content: text,
      offset: safeOffset,
      bytesRead,
      totalBytes,
      hasPrev: safeOffset > 0,
      hasNext: !eof,
      isLargePaged: totalBytes > LARGE_TEXT_READ_THRESHOLD_BYTES || safeOffset > 0 || !eof
    };
  } catch {
    const readParams: Record<string, Object> = { 'path': attachmentPath };
    const raw = readResult(await client.request('agentSessionAttachment.read', readParams));
    const text = typeof raw['content'] === 'string' && raw['isBinary'] !== true
      ? (raw['content'] as string)
      : '';
    const b64 = typeof raw['base64'] === 'string'
      ? (raw['base64'] as string)
      : (typeof raw['contentBase64'] === 'string' ? (raw['contentBase64'] as string) : '');
    const decoded = text || (b64 ? fromUtf8(fromBase64(b64)) : '');
    const measured = utf8(decoded).byteLength;
    return {
      content: decoded,
      offset: 0,
      bytesRead: measured,
      totalBytes: measured,
      hasPrev: false,
      hasNext: false,
      isLargePaged: false
    };
  }
}

export async function downloadChatAttachmentBinary(
  client: DirectTransport,
  worktreeSelector: string,
  attachmentPath: string,
  fileName: string,
  cacheDir: string
): Promise<CachedPreviewFile> {
  const dir = ensurePreviewCacheDir(cacheDir);
  const ext = extractPreviewExtension(fileName || attachmentPath) || '.bin';
  let base64 = '';
  let mimeType = inferPreviewMimeType(fileName || attachmentPath);

  try {
    const attachParams: Record<string, Object> = { 'path': attachmentPath };
    const raw = readResult(await client.request('agentSessionAttachment.read', attachParams));
    const rawMime = typeof raw['mimeType'] === 'string' ? (raw['mimeType'] as string).trim() : '';
    if (rawMime) {
      mimeType = rawMime;
    }
    const directB64 = typeof raw['base64'] === 'string'
      ? (raw['base64'] as string)
      : (typeof raw['contentBase64'] === 'string'
        ? (raw['contentBase64'] as string)
        : (typeof raw['content'] === 'string' && raw['isBinary'] === true ? (raw['content'] as string) : ''));
    if (directB64) {
      base64 = directB64;
    } else if (typeof raw['dataUri'] === 'string' && (raw['dataUri'] as string).includes(';base64,')) {
      base64 = (raw['dataUri'] as string).split(';base64,')[1] || '';
    }
  } catch {
    // Fall through to files.readChatImage for images
  }

  if (!base64 && classifyFilePreviewKind(fileName || attachmentPath) === 'image') {
    const imgParams: Record<string, Object> = { 'path': attachmentPath };
    if (worktreeSelector) {
      imgParams['worktree'] = worktreeSelector.startsWith('id:') ? worktreeSelector : `id:${worktreeSelector}`;
    }
    const imgRaw = readResult(await client.request('files.readChatImage', imgParams));
    const rawMime = typeof imgRaw['mimeType'] === 'string' ? (imgRaw['mimeType'] as string).trim() : '';
    if (rawMime) {
      mimeType = rawMime;
    }
    base64 = typeof imgRaw['content'] === 'string'
      ? (imgRaw['content'] as string)
      : (typeof imgRaw['contentBase64'] === 'string' ? (imgRaw['contentBase64'] as string) : '');
  }

  if (!base64) {
    throw new Error(t('files.harmony.readFailed'));
  }

  const bytes = fromBase64(base64);
  if (bytes.byteLength <= 0) {
    throw new Error(t('files.harmony.emptyBinaryFile'));
  }
  const key = hashPreviewCacheKey(`attach:${attachmentPath}:${bytes.byteLength}`);
  const localPath = `${dir}/att-${key}${ext}`;
  writeBytesToFile(localPath, bytes);
  prunePreviewCache(dir);
  return {
    localPath,
    fileUri: fileUri.getUriFromPath(localPath),
    mimeType,
    byteLength: bytes.byteLength
  };
}

export function stageLocalUriForPreview(
  localUri: string,
  fileName: string,
  cacheDir: string
): CachedPreviewFile {
  const dir = ensurePreviewCacheDir(cacheDir);
  const ext = extractPreviewExtension(fileName || localUri) || '.bin';
  const key = hashPreviewCacheKey(`local:${localUri}:${Date.now()}`);
  const targetPath = `${dir}/loc-${key}${ext}`;
  let srcFile: fileIo.File | null = null;
  let dstFile: fileIo.File | null = null;
  let totalBytes = 0;
  try {
    srcFile = fileIo.openSync(localUri, fileIo.OpenMode.READ_ONLY);
    dstFile = fileIo.openSync(
      targetPath,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC
    );
    const chunkBuf = new ArrayBuffer(64 * 1024);
    while (true) {
      const readLen = fileIo.readSync(srcFile.fd, chunkBuf);
      if (readLen <= 0) {
        break;
      }
      const writeBuf = readLen === chunkBuf.byteLength ? chunkBuf : chunkBuf.slice(0, readLen);
      fileIo.writeSync(dstFile.fd, writeBuf);
      totalBytes += readLen;
    }
  } catch (err) {
    throw new Error((err as BusinessError).message || t('files.harmony.readFailed'));
  } finally {
    if (srcFile !== null) {
      try { fileIo.closeSync(srcFile); } catch {}
    }
    if (dstFile !== null) {
      try { fileIo.closeSync(dstFile); } catch {}
    }
  }
  prunePreviewCache(dir);
  return {
    localPath: targetPath,
    fileUri: fileUri.getUriFromPath(targetPath),
    mimeType: inferPreviewMimeType(fileName || localUri),
    byteLength: totalBytes
  };
}

export function readLocalUriText(localUri: string, maxBytes: number = LARGE_TEXT_READ_THRESHOLD_BYTES): PagedTextChunk {
  let srcFile: fileIo.File | null = null;
  try {
    srcFile = fileIo.openSync(localUri, fileIo.OpenMode.READ_ONLY);
    const buf = new ArrayBuffer(Math.min(maxBytes, LARGE_TEXT_PAGE_BYTES));
    const readLen = fileIo.readSync(srcFile.fd, buf);
    const bytes = readLen > 0 ? new Uint8Array(buf.slice(0, readLen)) : new Uint8Array(0);
    return {
      content: bytes.byteLength > 0 ? fromUtf8(bytes) : '',
      offset: 0,
      bytesRead: bytes.byteLength,
      totalBytes: bytes.byteLength,
      hasPrev: false,
      hasNext: false,
      isLargePaged: false
    };
  } catch (err) {
    throw new Error((err as BusinessError).message || t('files.harmony.readFailed'));
  } finally {
    if (srcFile !== null) {
      try { fileIo.closeSync(srcFile); } catch {}
    }
  }
}

export async function prefetchHtmlRelativeAssets(
  client: DirectTransport,
  worktreeSelector: string,
  entryRelativePath: string,
  htmlContent: string,
  isCancelled?: () => boolean
): Promise<Map<string, HtmlRelativeAsset>> {
  const assets = new Map<string, HtmlRelativeAsset>();
  const hrefs = extractHtmlRelativeAssetHrefs(htmlContent, HTML_RELATIVE_ASSET_MAX_COUNT);
  for (let i = 0; i < hrefs.length; i++) {
    if (isCancelled && isCancelled()) {
      break;
    }
    const relPath = resolveSafeWorkspaceRelativeAssetPath(entryRelativePath, hrefs[i]);
    if (!relPath || assets.has(relPath)) {
      continue;
    }
    try {
      const asset = await loadSingleHtmlRelativeAsset(client, worktreeSelector, entryRelativePath, relPath);
      if (asset !== null) {
        assets.set(relPath, asset);
      }
    } catch {
      // Best-effort asset fetch; missing asset stays blocked
    }
  }
  return assets;
}

async function loadSingleHtmlRelativeAsset(
  client: DirectTransport,
  worktreeSelector: string,
  entryRelativePath: string,
  relativePath: string
): Promise<HtmlRelativeAsset | null> {
  const mimeType = inferAssetMimeType(relativePath);
  try {
    const slashIdx = entryRelativePath.lastIndexOf('/');
    const entryDir = slashIdx > 0 ? entryRelativePath.slice(0, slashIdx) : '';
    const docParams: Record<string, Object> = {
      'worktree': worktreeSelector,
      'relativePath': relativePath,
      'entryRelativePath': entryRelativePath,
      'implicitRootRelativePath': entryDir,
      'authorizedRootRelativePaths': []
    };
    const res = readResult(await client.request('files.readDocPreview', docParams));
    const isBinary = res['isBinary'] === true || res['encoding'] === 'base64';
    const content = typeof res['content'] === 'string'
      ? (res['content'] as string)
      : (typeof res['contentBase64'] === 'string' ? (res['contentBase64'] as string) : '');
    if (content) {
      const bytes = isBinary ? fromBase64(content) : utf8(content);
      if (bytes.byteLength > 0 && bytes.byteLength <= HTML_RELATIVE_ASSET_MAX_BYTES) {
        return { relativePath, mimeType, bytes };
      }
    }
  } catch {
    // Fall back to files.stat + files.readChunk
  }

  try {
    const statParams: Record<string, Object> = {
      'worktree': worktreeSelector,
      'relativePath': relativePath
    };
    const statRes = readResult(await client.request('files.stat', statParams));
    const total = typeof statRes['size'] === 'number' ? (statRes['size'] as number) : 0;
    if (statRes['isDirectory'] === true || total <= 0 || total > HTML_RELATIVE_ASSET_MAX_BYTES) {
      return null;
    }
    const chunks: Uint8Array[] = [];
    let offset = 0;
    while (offset < total) {
      const len = Math.min(PREVIEW_CHUNK_BYTES, total - offset);
      const chunkParams: Record<string, Object> = {
        'worktree': worktreeSelector,
        'relativePath': relativePath,
        'offset': offset,
        'length': len
      };
      const chunkRes = readResult(await client.request('files.readChunk', chunkParams));
      const b64 = typeof chunkRes['contentBase64'] === 'string' ? (chunkRes['contentBase64'] as string) : '';
      if (!b64) {
        return null;
      }
      const part = fromBase64(b64);
      if (part.byteLength === 0) {
        break;
      }
      chunks.push(part);
      offset += part.byteLength;
      if (chunkRes['eof'] === true) {
        break;
      }
    }
    const combined = new Uint8Array(offset);
    let cursor = 0;
    for (let i = 0; i < chunks.length; i++) {
      combined.set(chunks[i], cursor);
      cursor += chunks[i].byteLength;
    }
    return { relativePath, mimeType, bytes: combined };
  } catch {
    return null;
  }
}

function inferAssetMimeType(filePath: string): string {
  const ext = extractPreviewExtension(filePath);
  if (ext === '.css') { return 'text/css'; }
  if (ext === '.js' || ext === '.mjs') { return 'application/javascript'; }
  if (ext === '.json') { return 'application/json'; }
  if (ext === '.woff2') { return 'font/woff2'; }
  if (ext === '.woff') { return 'font/woff'; }
  if (ext === '.ttf') { return 'font/ttf'; }
  return inferPreviewMimeType(filePath);
}
