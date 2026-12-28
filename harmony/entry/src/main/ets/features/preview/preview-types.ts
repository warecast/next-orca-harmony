export type FilePreviewKind =
  | 'image'
  | 'svg'
  | 'html'
  | 'pdf'
  | 'office'
  | 'audio'
  | 'video'
  | 'markdown'
  | 'text';

export interface PreviewCacheEntryMeta {
  path: string;
  size: number;
  mtime: number;
}

export const MAX_IMAGE_PREVIEW_BYTES = 20 * 1024 * 1024;
export const MAX_PDF_PREVIEW_BYTES = 128 * 1024 * 1024;
export const MAX_OFFICE_PREVIEW_BYTES = 128 * 1024 * 1024;
export const MAX_AUDIO_PREVIEW_BYTES = 64 * 1024 * 1024;
export const MAX_VIDEO_PREVIEW_BYTES = 256 * 1024 * 1024;

export const PREVIEW_CONFIRM_THRESHOLD_BYTES = 20 * 1024 * 1024;
export const PREVIEW_CHUNK_BYTES = 384 * 1024;
export const PREVIEW_CACHE_SUBDIR = 'orca-file-preview';
export const PREVIEW_CACHE_MAX_FILES = 48;
export const PREVIEW_CACHE_MAX_BYTES = 256 * 1024 * 1024;

export function extractPreviewExtension(filePath: string): string {
  const trimmed = filePath.trim();
  const slash = Math.max(trimmed.lastIndexOf('/'), trimmed.lastIndexOf('\\'));
  const base = slash >= 0 ? trimmed.slice(slash + 1) : trimmed;
  const dot = base.lastIndexOf('.');
  if (dot <= 0 || dot === base.length - 1) {
    return '';
  }
  const ext = base.slice(dot).toLowerCase().replace(/[^.a-z0-9]/g, '');
  return ext.length <= 12 ? ext : '';
}

export function classifyFilePreviewKind(filePath: string): FilePreviewKind {
  const ext = extractPreviewExtension(filePath);
  switch (ext) {
    case '.png':
    case '.jpg':
    case '.jpeg':
    case '.webp':
    case '.gif':
    case '.bmp':
    case '.ico':
      return 'image';
    case '.svg':
      return 'svg';
    case '.html':
    case '.htm':
      return 'html';
    case '.pdf':
      return 'pdf';
    case '.doc':
    case '.docx':
    case '.xls':
    case '.xlsx':
    case '.ppt':
    case '.pptx':
    case '.csv':
    case '.ofd':
      return 'office';
    case '.mp3':
    case '.wav':
    case '.m4a':
    case '.aac':
    case '.ogg':
    case '.oga':
    case '.flac':
    case '.opus':
      return 'audio';
    case '.mp4':
    case '.m4v':
    case '.mov':
    case '.webm':
    case '.mkv':
    case '.ts':
      return 'video';
    case '.md':
    case '.mdx':
    case '.markdown':
      return 'markdown';
    default:
      return 'text';
  }
}

export function isBinaryPreviewKind(kind: FilePreviewKind): boolean {
  return kind === 'image' || kind === 'pdf' || kind === 'office' || kind === 'audio' || kind === 'video';
}

export function maxPreviewBytesForKind(kind: FilePreviewKind): number {
  switch (kind) {
    case 'image':
      return MAX_IMAGE_PREVIEW_BYTES;
    case 'pdf':
      return MAX_PDF_PREVIEW_BYTES;
    case 'office':
      return MAX_OFFICE_PREVIEW_BYTES;
    case 'audio':
      return MAX_AUDIO_PREVIEW_BYTES;
    case 'video':
      return MAX_VIDEO_PREVIEW_BYTES;
    default:
      return MAX_IMAGE_PREVIEW_BYTES;
  }
}

export function needsDownloadConfirmation(kind: FilePreviewKind, totalBytes: number): boolean {
  if (!isBinaryPreviewKind(kind)) {
    return false;
  }
  return Number.isFinite(totalBytes) && totalBytes > PREVIEW_CONFIRM_THRESHOLD_BYTES;
}

export function inferPreviewMimeType(filePath: string): string {
  const ext = extractPreviewExtension(filePath);
  switch (ext) {
    case '.png': return 'image/png';
    case '.jpg':
    case '.jpeg': return 'image/jpeg';
    case '.webp': return 'image/webp';
    case '.gif': return 'image/gif';
    case '.bmp': return 'image/bmp';
    case '.ico': return 'image/x-icon';
    case '.svg': return 'image/svg+xml';
    case '.html':
    case '.htm': return 'text/html';
    case '.pdf': return 'application/pdf';
    case '.doc': return 'application/msword';
    case '.docx': return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    case '.xls': return 'application/vnd.ms-excel';
    case '.xlsx': return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    case '.ppt': return 'application/vnd.ms-powerpoint';
    case '.pptx': return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
    case '.csv': return 'text/csv';
    case '.ofd': return 'application/ofd';
    case '.mp3': return 'audio/mpeg';
    case '.wav': return 'audio/wav';
    case '.m4a': return 'audio/mp4';
    case '.aac': return 'audio/aac';
    case '.ogg':
    case '.oga':
    case '.opus': return 'audio/ogg';
    case '.flac': return 'audio/flac';
    case '.mp4':
    case '.m4v': return 'video/mp4';
    case '.mov': return 'video/quicktime';
    case '.webm': return 'video/webm';
    case '.mkv': return 'video/x-matroska';
    case '.ts': return 'video/mp2ts';
    case '.md':
    case '.markdown':
    case '.mdx': return 'text/markdown';
    case '.json': return 'application/json';
    default: return 'text/plain';
  }
}

export function inferPreviewUtd(filePath: string): string {
  const ext = extractPreviewExtension(filePath);
  switch (ext) {
    case '.pdf': return 'com.adobe.pdf';
    case '.doc': return 'com.microsoft.word.doc';
    case '.docx': return 'org.openxmlformats.wordprocessingml.document';
    case '.xls': return 'com.microsoft.excel.xls';
    case '.xlsx': return 'org.openxmlformats.spreadsheetml.sheet';
    case '.ppt': return 'com.microsoft.powerpoint.ppt';
    case '.pptx': return 'org.openxmlformats.presentationml.presentation';
    case '.csv': return 'general.comma-separated-values-text';
    case '.ofd': return 'general.ofd';
    case '.mp3': return 'general.mp3';
    case '.wav': return 'com.microsoft.waveform-audio';
    case '.m4a': return 'general.mpeg-4-audio';
    case '.aac': return 'general.aac';
    case '.ogg':
    case '.oga':
    case '.opus': return 'general.ogg';
    case '.flac': return 'general.flac';
    case '.mp4':
    case '.m4v': return 'general.mpeg-4';
    case '.mov': return 'com.apple.quicktime-movie';
    case '.webm': return 'general.webm';
    case '.mkv': return 'general.mkv';
    case '.ts': return 'general.mpeg-2-transport-stream';
    case '.html':
    case '.htm': return 'general.html';
    case '.svg': return 'general.svg';
    case '.png': return 'general.png';
    case '.jpg':
    case '.jpeg': return 'general.jpeg';
    case '.webp': return 'general.webp';
    case '.gif': return 'general.gif';
    default: return 'general.plain-text';
  }
}

export function officeFormatLabel(filePath: string): string {
  const ext = extractPreviewExtension(filePath);
  switch (ext) {
    case '.doc':
    case '.docx':
      return 'Word';
    case '.xls':
    case '.xlsx':
      return 'Excel';
    case '.ppt':
    case '.pptx':
      return 'PowerPoint';
    case '.csv':
      return 'CSV';
    case '.ofd':
      return 'OFD';
    default:
      return 'Office';
  }
}

export function hashPreviewCacheKey(raw: string): string {
  let hash = 2166136261;
  for (let i = 0; i < raw.length; i++) {
    hash ^= raw.charCodeAt(i);
    hash = Math.imul(hash, 16777619);
  }
  return (hash >>> 0).toString(16).padStart(8, '0');
}

export function computePreviewCacheKey(
  worktreeSelector: string,
  relativePath: string,
  size: number,
  mtime: number
): string {
  return hashPreviewCacheKey(`${worktreeSelector}:${relativePath}:${size}:${mtime}`);
}

export function selectLruEvictions(
  entries: PreviewCacheEntryMeta[],
  maxFiles: number = PREVIEW_CACHE_MAX_FILES,
  maxBytes: number = PREVIEW_CACHE_MAX_BYTES
): string[] {
  if (entries.length === 0) {
    return [];
  }
  let totalBytes = 0;
  const sorted: PreviewCacheEntryMeta[] = [];
  for (let i = 0; i < entries.length; i++) {
    totalBytes += Math.max(0, entries[i].size);
    sorted.push(entries[i]);
  }
  if (sorted.length <= maxFiles && totalBytes <= maxBytes) {
    return [];
  }
  sorted.sort((a: PreviewCacheEntryMeta, b: PreviewCacheEntryMeta) => a.mtime - b.mtime);
  const evicted: string[] = [];
  let remainingCount = sorted.length;
  for (let i = 0; i < sorted.length; i++) {
    if (remainingCount <= maxFiles && totalBytes <= maxBytes) {
      break;
    }
    evicted.push(sorted[i].path);
    totalBytes -= Math.max(0, sorted[i].size);
    remainingCount -= 1;
  }
  return evicted;
}

export function formatByteSize(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes < 0) {
    return '0 B';
  }
  if (bytes < 1024) {
    return `${Math.round(bytes)} B`;
  }
  const kb = bytes / 1024;
  if (kb < 1024) {
    return `${Math.round(kb)} KB`;
  }
  return `${(kb / 1024).toFixed(1)} MB`;
}

export function formatMediaDurationMs(ms: number): string {
  if (!Number.isFinite(ms) || ms <= 0) {
    return '00:00';
  }
  const totalSeconds = Math.floor(ms / 1000);
  const hours = Math.floor(totalSeconds / 3600);
  const minutes = Math.floor((totalSeconds % 3600) / 60);
  const seconds = totalSeconds % 60;
  const mm = minutes < 10 ? `0${minutes}` : `${minutes}`;
  const ss = seconds < 10 ? `0${seconds}` : `${seconds}`;
  if (hours > 0) {
    return `${hours}:${mm}:${ss}`;
  }
  return `${mm}:${ss}`;
}

export function isAllowedInteractiveHtmlRequestUrl(requestUrl: string): boolean {
  const req = requestUrl.trim().toLowerCase();
  if (!req || req === 'about:blank' || req.startsWith('data:') || req.startsWith('blob:')) {
    return true;
  }
  return false;
}
