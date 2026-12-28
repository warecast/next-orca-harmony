import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { t } from '../../i18n/harmony-i18n';
import { readResult } from '../../protocol/reply-readers';
import { fromBase64, utf8 } from '../../security/byte-codec';
import { buildI18nParams } from '../../state/SettingsState';
import { DirectTransport } from '../../transport/direct-transport';
import {
  classifyFilePreviewKind,
  computePreviewCacheKey,
  extractPreviewExtension,
  FilePreviewKind,
  hashPreviewCacheKey,
  inferPreviewMimeType,
  MAX_IMAGE_PREVIEW_BYTES,
  maxPreviewBytesForKind,
  needsDownloadConfirmation,
  PREVIEW_CACHE_MAX_BYTES,
  PREVIEW_CACHE_MAX_FILES,
  PREVIEW_CACHE_SUBDIR,
  PREVIEW_CHUNK_BYTES,
  PreviewCacheEntryMeta,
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

function isMethodUnavailable(error: Error): boolean {
  const msg = (error.message || '').toLowerCase();
  return msg.includes('method') || msg.includes('not found') || msg.includes('allowlist') || msg.includes('unsupported');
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
