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

export type PreviewSourceKind = 'worktree' | 'terminal-artifact' | 'attachment' | 'local-uri';

export interface PreviewCacheEntryMeta {
  path: string;
  size: number;
  mtime: number;
}

export interface LargeTextPageWindow {
  offset: number;
  length: number;
  hasPrev: boolean;
  hasNext: boolean;
}

export const MAX_IMAGE_PREVIEW_BYTES = 20 * 1024 * 1024;
export const MAX_PDF_PREVIEW_BYTES = 128 * 1024 * 1024;
export const MAX_OFFICE_PREVIEW_BYTES = 128 * 1024 * 1024;
export const MAX_AUDIO_PREVIEW_BYTES = 64 * 1024 * 1024;
export const MAX_VIDEO_PREVIEW_BYTES = 256 * 1024 * 1024;

export const CODE_HIGHLIGHT_MAX_BYTES = 150 * 1024;
export const LARGE_TEXT_READ_THRESHOLD_BYTES = 512 * 1024;
export const LARGE_TEXT_PAGE_BYTES = 128 * 1024;
export const HTML_RELATIVE_ASSET_MAX_BYTES = 2 * 1024 * 1024;
export const HTML_RELATIVE_ASSET_MAX_COUNT = 16;
export const HTML_PREVIEW_VIRTUAL_ORIGIN = 'https://orca-preview.local';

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

export function inferCodeLanguage(filePath: string): string {
  const ext = extractPreviewExtension(filePath);
  switch (ext) {
    case '.ets':
    case '.ts':
    case '.tsx':
    case '.mts':
    case '.cts':
      return 'typescript';
    case '.js':
    case '.jsx':
    case '.mjs':
    case '.cjs':
      return 'javascript';
    case '.json':
    case '.json5':
    case '.jsonc':
      return 'json';
    case '.py':
      return 'python';
    case '.go':
      return 'go';
    case '.rs':
      return 'rust';
    case '.java':
      return 'java';
    case '.kt':
    case '.kts':
      return 'kotlin';
    case '.swift':
      return 'swift';
    case '.c':
    case '.h':
    case '.cpp':
    case '.cc':
    case '.cxx':
    case '.hpp':
      return 'cpp';
    case '.sh':
    case '.bash':
    case '.zsh':
      return 'bash';
    case '.yml':
    case '.yaml':
      return 'yaml';
    case '.toml':
      return 'toml';
    case '.xml':
    case '.xhtml':
    case '.svg':
    case '.html':
    case '.htm':
      return 'html';
    case '.css':
    case '.scss':
    case '.less':
      return 'css';
    case '.sql':
      return 'sql';
    case '.diff':
    case '.patch':
      return 'diff';
    case '.md':
    case '.mdx':
    case '.markdown':
      return 'markdown';
    default:
      return 'text';
  }
}

export function computeLargeTextPageWindow(
  totalBytes: number,
  requestedOffset: number,
  pageBytes: number = LARGE_TEXT_PAGE_BYTES
): LargeTextPageWindow {
  const safeTotal = Math.max(0, Math.floor(totalBytes));
  const safePage = Math.max(1024, Math.floor(pageBytes));
  if (safeTotal === 0) {
    return { offset: 0, length: 0, hasPrev: false, hasNext: false };
  }
  const maxOffset = Math.max(0, safeTotal - 1);
  const offset = Math.max(0, Math.min(maxOffset, Math.floor(requestedOffset)));
  const length = Math.min(safePage, safeTotal - offset);
  return {
    offset,
    length,
    hasPrev: offset > 0,
    hasNext: offset + length < safeTotal
  };
}

export function computeLargeTextTailOffset(
  totalBytes: number,
  pageBytes: number = LARGE_TEXT_PAGE_BYTES
): number {
  const safeTotal = Math.max(0, Math.floor(totalBytes));
  const safePage = Math.max(1024, Math.floor(pageBytes));
  return Math.max(0, safeTotal - safePage);
}

export function resolveSafeWorkspaceRelativeAssetPath(
  entryRelativePath: string,
  rawHref: string
): string | null {
  const href = rawHref.trim();
  if (!href || href.startsWith('#') || href.startsWith('//')) {
    return null;
  }
  // Reject explicit URI schemes (http:, https:, file:, data:, javascript:, blob:, mailto:, etc.)
  if (/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(href)) {
    return null;
  }
  // Reject rooted paths and Windows drive paths
  if (href.startsWith('/') || href.startsWith('\\') || /^[a-zA-Z]:[\\/]/.test(href)) {
    return null;
  }
  const noHash = href.split('#')[0];
  const noQuery = noHash.split('?')[0].trim();
  if (!noQuery) {
    return null;
  }
  let decoded = noQuery;
  try {
    decoded = decodeURIComponent(noQuery);
  } catch {
    return null;
  }
  if (decoded.includes('\0') || decoded.startsWith('/') || decoded.startsWith('\\')) {
    return null;
  }

  const cleanEntry = entryRelativePath.replace(/\\/g, '/').replace(/^\/+/, '');
  const lastSlash = cleanEntry.lastIndexOf('/');
  const baseParts: string[] = lastSlash >= 0 ? cleanEntry.slice(0, lastSlash).split('/').filter((s: string) => s.length > 0) : [];
  const relParts = decoded.replace(/\\/g, '/').split('/');

  for (let i = 0; i < relParts.length; i++) {
    const seg = relParts[i];
    if (!seg || seg === '.') {
      continue;
    }
    if (seg === '..') {
      if (baseParts.length === 0) {
        return null;
      }
      baseParts.pop();
      continue;
    }
    baseParts.push(seg);
  }
  if (baseParts.length === 0) {
    return null;
  }
  return baseParts.join('/');
}

export function extractHtmlRelativeAssetHrefs(
  html: string,
  maxCount: number = HTML_RELATIVE_ASSET_MAX_COUNT
): string[] {
  if (!html) {
    return [];
  }
  const results: string[] = [];
  const seen = new Set<string>();
  const attrRe = /<(?:link|script|img|source)\b[^>]*?\b(?:href|src)\s*=\s*(?:"([^"]+)"|'([^']+)')/gi;
  let match: RegExpExecArray | null = attrRe.exec(html);
  while (match !== null && results.length < maxCount) {
    const raw = (match[1] ?? match[2] ?? '').trim();
    if (raw && !seen.has(raw)) {
      seen.add(raw);
      results.push(raw);
    }
    match = attrRe.exec(html);
  }
  return results;
}

export type OpenLinkKind =
  | 'http'
  | 'orca'
  | 'bot-item'
  | 'bot-chat'
  | 'bot'
  | 'conversation'
  | 'worktree'
  | 'anchor'
  | 'external-scheme'
  | 'local-file'
  | 'unknown';

export interface OpenLinkClassification {
  kind: OpenLinkKind;
  normalizedUrl: string;
  targetId: string;
  secondaryId: string;
}

export interface ParsedOrcaBotDeepLink {
  botIdOrHandle: string;
  conversation: string;
  botItemNumber: number;
}

export function parseOrcaBotDeepLink(rawUrl: string): ParsedOrcaBotDeepLink | null {
  const unwrapped = unwrapAngleBrackets(rawUrl);
  if (!unwrapped || !unwrapped.toLowerCase().startsWith('orca://')) {
    return null;
  }
  const rest = unwrapped.slice('orca://'.length);
  const hashIdx = rest.indexOf('#');
  const withoutHash = hashIdx >= 0 ? rest.slice(0, hashIdx) : rest;
  const queryIdx = withoutHash.indexOf('?');
  const pathPart = queryIdx >= 0 ? withoutHash.slice(0, queryIdx) : withoutHash;
  const queryPart = queryIdx >= 0 ? withoutHash.slice(queryIdx + 1) : '';
  const segments = pathPart.split('/').filter((s: string) => s.length > 0);
  if (segments.length < 2 || segments[0].toLowerCase() !== 'bot') {
    return null;
  }
  const botIdOrHandle = safeDecodeUriSegment(segments[1]).trim();
  if (!botIdOrHandle) {
    return null;
  }
  let conversation = '';
  let botItemNumber = 0;
  if (queryPart) {
    const pairs = queryPart.split('&');
    for (let i = 0; i < pairs.length; i++) {
      const eq = pairs[i].indexOf('=');
      if (eq <= 0) {
        continue;
      }
      const key = safeDecodeUriSegment(pairs[i].slice(0, eq)).trim().toLowerCase();
      const val = safeDecodeUriSegment(pairs[i].slice(eq + 1)).trim();
      if (key === 'conversation' || key === 'chat' || key === 'chatid' || key === 'session') {
        conversation = val;
      } else if (key === 'botitem' || key === 'item') {
        const parsed = Number(val);
        if (Number.isInteger(parsed) && parsed > 0) {
          botItemNumber = parsed;
        }
      }
    }
  }
  return {
    botIdOrHandle,
    conversation,
    botItemNumber
  };
}

export function normalizeWorktreeSelector(raw: string): string {
  const trimmed = (raw || '').trim();
  if (!trimmed || trimmed === 'global-floating-terminal') {
    return '';
  }
  const lower = trimmed.toLowerCase();
  if (lower.startsWith('bot:') || lower.startsWith('id:bot:')) {
    return '';
  }
  if (lower.startsWith('id:folder:')) {
    const rest = trimmed.slice(3);
    return rest.length > 'folder:'.length ? rest : '';
  }
  if (trimmed.startsWith('folder:')) {
    return trimmed.length > 'folder:'.length ? trimmed : '';
  }
  if (trimmed.startsWith('id:')) {
    return trimmed.length > 3 ? trimmed : '';
  }
  return `id:${trimmed}`;
}

export function stripWorktreeSelectorPrefix(selector: string): string {
  const trimmed = (selector || '').trim();
  if (trimmed.startsWith('id:')) {
    return trimmed.slice(3);
  }
  return trimmed;
}

function unwrapAngleBrackets(raw: string): string {
  const trimmed = (raw || '').trim();
  if (trimmed.startsWith('<') && trimmed.endsWith('>') && trimmed.length > 2) {
    return trimmed.slice(1, -1).trim();
  }
  return trimmed;
}

function safeDecodeUriSegment(raw: string): string {
  if (!raw.includes('%')) {
    return raw;
  }
  try {
    return decodeURIComponent(raw);
  } catch {
    return raw;
  }
}

function stripSchemePayload(unwrapped: string, prefixLen: number): string {
  let payload = unwrapped.slice(prefixLen);
  if (payload.startsWith('//')) {
    payload = payload.slice(2);
  }
  const cutIdx = payload.search(/[?#]/);
  if (cutIdx >= 0) {
    payload = payload.slice(0, cutIdx);
  }
  return safeDecodeUriSegment(payload.replace(/^\/+|\/+$/g, '').trim());
}

export function stripFileSchemeAndLocation(raw: string): string {
  let value = unwrapAngleBrackets(raw);
  if (!value) {
    return '';
  }
  const lower = value.toLowerCase();
  if (lower.startsWith('file://localhost/')) {
    value = value.slice('file://localhost'.length);
    value = safeDecodeUriSegment(value);
  } else if (lower.startsWith('file://')) {
    value = value.slice('file://'.length);
    value = safeDecodeUriSegment(value);
  } else if (/^sandbox:(?:\/\/)?(?=\/(?!\/))/i.test(value)) {
    value = value.replace(/^sandbox:(?:\/\/)?/i, '');
    value = safeDecodeUriSegment(value);
  } else if (value.includes('%')) {
    value = safeDecodeUriSegment(value);
  }
  // Windows file:///C:/path -> C:/path
  if (/^\/[a-zA-Z]:[\\/]/.test(value)) {
    value = value.slice(1);
  }
  // Strip optional #fragment (e.g. #L10-L20, #L10C2), ?query, and trailing :line[:col]
  const hashIdx = value.indexOf('#');
  if (hashIdx >= 0) {
    value = value.slice(0, hashIdx);
  }
  const queryIdx = value.indexOf('?');
  if (queryIdx >= 0) {
    value = value.slice(0, queryIdx);
  }
  value = value.replace(/:\d+(?::\d+)?$/, '');
  return value.trim();
}

export function classifyOpenLinkUrl(raw: string): OpenLinkClassification {
  const unwrapped = unwrapAngleBrackets(raw);
  if (!unwrapped) {
    return { kind: 'unknown', normalizedUrl: '', targetId: '', secondaryId: '' };
  }
  if (unwrapped.startsWith('#')) {
    return { kind: 'anchor', normalizedUrl: unwrapped, targetId: unwrapped.slice(1), secondaryId: '' };
  }
  const lower = unwrapped.toLowerCase();
  if (lower.startsWith('http://') || lower.startsWith('https://')) {
    return { kind: 'http', normalizedUrl: unwrapped, targetId: '', secondaryId: '' };
  }
  if (lower.startsWith('orca://')) {
    return { kind: 'orca', normalizedUrl: unwrapped, targetId: '', secondaryId: '' };
  }
  // Bot item reference: `[title](item:91)` or `item://91`
  const itemMatch = /^item:(?:\/\/)?([1-9]\d{0,9})(?:[/?#].*)?$/i.exec(unwrapped);
  if (itemMatch) {
    return { kind: 'bot-item', normalizedUrl: unwrapped, targetId: itemMatch[1], secondaryId: '' };
  }
  // Bot chat mention/link: `bot-chat:<botId>/<chatId>` or `bot-chat:<chatId>`
  if (lower.startsWith('bot-chat:')) {
    const payload = stripSchemePayload(unwrapped, 'bot-chat:'.length);
    const slashIdx = payload.indexOf('/');
    if (slashIdx > 0) {
      return {
        kind: 'bot-chat',
        normalizedUrl: unwrapped,
        targetId: payload.slice(0, slashIdx).trim(),
        secondaryId: payload.slice(slashIdx + 1).trim()
      };
    }
    return { kind: 'bot-chat', normalizedUrl: unwrapped, targetId: '', secondaryId: payload };
  }
  // Bot mention/link: `bot:<botId>`, `bot:<botId>@<server>`, `bot://<botId>`
  if (lower.startsWith('bot:')) {
    const payload = stripSchemePayload(unwrapped, 'bot:'.length);
    const atIdx = payload.indexOf('@');
    const botId = atIdx > 0 ? payload.slice(0, atIdx).trim() : payload;
    const serverRef = atIdx > 0 ? payload.slice(atIdx + 1).trim() : '';
    return { kind: 'bot', normalizedUrl: unwrapped, targetId: botId, secondaryId: serverRef };
  }
  // Sub-session / conversation / dispatch / worker / chat / thread links (always handled in-app)
  const sessionSchemeMatch = /^(conversation|session|chat|thread|dispatch|worker|agent-session):/i.exec(unwrapped);
  if (sessionSchemeMatch) {
    const scheme = sessionSchemeMatch[1].toLowerCase();
    const id = stripSchemePayload(unwrapped, sessionSchemeMatch[0].length);
    return { kind: 'conversation', normalizedUrl: unwrapped, targetId: id, secondaryId: scheme };
  }
  // Worktree / folder workspace links
  if (lower.startsWith('worktree:') || lower.startsWith('folder:')) {
    const isFolder = lower.startsWith('folder:');
    const payload = stripSchemePayload(unwrapped, isFolder ? 'folder:'.length : 'worktree:'.length);
    const selector = isFolder ? `folder:${payload}` : normalizeWorktreeSelector(payload);
    return { kind: 'worktree', normalizedUrl: unwrapped, targetId: selector, secondaryId: payload };
  }
  if (lower.startsWith('javascript:') || lower.startsWith('vbscript:') || lower.startsWith('data:')) {
    return { kind: 'unknown', normalizedUrl: unwrapped, targetId: '', secondaryId: '' };
  }
  if (lower.startsWith('file://') || /^sandbox:(?:\/\/)?(?=\/(?!\/))/i.test(unwrapped)) {
    return { kind: 'local-file', normalizedUrl: unwrapped, targetId: '', secondaryId: '' };
  }
  if (/^[a-zA-Z]:[\\/]/.test(unwrapped)) {
    return { kind: 'local-file', normalizedUrl: unwrapped, targetId: '', secondaryId: '' };
  }
  // Only true OS-handled communication schemes may invoke system openLink (never arbitrary custom schemes)
  if (lower.startsWith('mailto:') || lower.startsWith('tel:') || lower.startsWith('sms:')) {
    return { kind: 'external-scheme', normalizedUrl: unwrapped, targetId: '', secondaryId: '' };
  }
  // Any other custom scheme MUST NOT fall through to system openLink (prevents HarmonyOS "No options to open with")
  if (/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(unwrapped)) {
    // Allow bare `README.md:12` / `file.ts:10:2` file-location syntax before rejecting unknown schemes
    if (/^[^\s:/\\?#]+\.[a-zA-Z0-9_+-]+:\d+(?::\d+)?$/.test(unwrapped)) {
      return { kind: 'local-file', normalizedUrl: unwrapped, targetId: '', secondaryId: '' };
    }
    return { kind: 'unknown', normalizedUrl: unwrapped, targetId: '', secondaryId: '' };
  }
  if (
    unwrapped.startsWith('/') ||
    unwrapped.startsWith('./') ||
    unwrapped.startsWith('../') ||
    unwrapped.startsWith('~/')
  ) {
    return { kind: 'local-file', normalizedUrl: unwrapped, targetId: '', secondaryId: '' };
  }
  const cleaned = stripFileSchemeAndLocation(unwrapped);
  if (extractPreviewExtension(cleaned).length > 0 && !/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(cleaned)) {
    return { kind: 'local-file', normalizedUrl: unwrapped, targetId: '', secondaryId: '' };
  }
  return { kind: 'unknown', normalizedUrl: unwrapped, targetId: '', secondaryId: '' };
}

export function isLikelyLocalFilePathOrLink(raw: string): boolean {
  return classifyOpenLinkUrl(raw).kind === 'local-file';
}

export function formatLinkResolutionErrorMessage(rawError: string): string {
  const msg = (rawError || '').trim();
  if (!msg) {
    return '';
  }
  if (/\n|\bat \S+ \(|\(node:|\b[a-z][a-z0-9_]*_(error|not_found|failed|unavailable)\b/i.test(msg)) {
    return '';
  }
  if (msg.length > 160) {
    return msg.slice(0, 157) + '...';
  }
  return msg;
}

