import type { FilePreviewKind } from './preview-format-maps'

export {
  classifyFilePreviewKind,
  extractPreviewExtension,
  inferPreviewMimeType,
  inferPreviewUtd,
  officeFormatLabel
} from './preview-format-maps'
export type { FilePreviewKind, PreviewSourceKind } from './preview-format-maps'

export {
  CODE_HIGHLIGHT_MAX_BYTES,
  computeLargeTextPageWindow,
  computeLargeTextTailOffset,
  extractHtmlRelativeAssetHrefs,
  HTML_PREVIEW_VIRTUAL_ORIGIN,
  HTML_RELATIVE_ASSET_MAX_BYTES,
  HTML_RELATIVE_ASSET_MAX_COUNT,
  inferCodeLanguage,
  isAllowedInteractiveHtmlRequestUrl,
  LARGE_TEXT_PAGE_BYTES,
  LARGE_TEXT_READ_THRESHOLD_BYTES,
  resolveSafeWorkspaceRelativeAssetPath
} from './preview-text-utils'
export type { LargeTextPageWindow } from './preview-text-utils'

export {
  classifyOpenLinkUrl,
  formatLinkResolutionErrorMessage,
  isLikelyLocalFilePathOrLink,
  normalizeWorktreeSelector,
  parseOrcaBotDeepLink,
  stripFileSchemeAndLocation,
  stripWorktreeSelectorPrefix
} from './preview-link-classifier'
export type {
  OpenLinkClassification,
  OpenLinkKind,
  ParsedOrcaBotDeepLink
} from './preview-link-classifier'

export type PreviewCacheEntryMeta = {
  path: string
  size: number
  mtime: number
}

export const MAX_IMAGE_PREVIEW_BYTES = 20 * 1024 * 1024
export const MAX_PDF_PREVIEW_BYTES = 128 * 1024 * 1024
export const MAX_OFFICE_PREVIEW_BYTES = 128 * 1024 * 1024
export const MAX_AUDIO_PREVIEW_BYTES = 64 * 1024 * 1024
export const MAX_VIDEO_PREVIEW_BYTES = 256 * 1024 * 1024

export const PREVIEW_CONFIRM_THRESHOLD_BYTES = 20 * 1024 * 1024
export const PREVIEW_CHUNK_BYTES = 384 * 1024
export const PREVIEW_CACHE_SUBDIR = 'orca-file-preview'
export const PREVIEW_CACHE_MAX_FILES = 48
export const PREVIEW_CACHE_MAX_BYTES = 256 * 1024 * 1024

export function isBinaryPreviewKind(kind: FilePreviewKind): boolean {
  return (
    kind === 'image' || kind === 'pdf' || kind === 'office' || kind === 'audio' || kind === 'video'
  )
}

export function maxPreviewBytesForKind(kind: FilePreviewKind): number {
  switch (kind) {
    case 'image':
      return MAX_IMAGE_PREVIEW_BYTES
    case 'pdf':
      return MAX_PDF_PREVIEW_BYTES
    case 'office':
      return MAX_OFFICE_PREVIEW_BYTES
    case 'audio':
      return MAX_AUDIO_PREVIEW_BYTES
    case 'video':
      return MAX_VIDEO_PREVIEW_BYTES
    default:
      return MAX_IMAGE_PREVIEW_BYTES
  }
}

export function needsDownloadConfirmation(kind: FilePreviewKind, totalBytes: number): boolean {
  if (!isBinaryPreviewKind(kind)) {
    return false
  }
  return Number.isFinite(totalBytes) && totalBytes > PREVIEW_CONFIRM_THRESHOLD_BYTES
}

export function hashPreviewCacheKey(raw: string): string {
  let hash = 2166136261
  for (let i = 0; i < raw.length; i++) {
    hash ^= raw.charCodeAt(i)
    hash = Math.imul(hash, 16777619)
  }
  return (hash >>> 0).toString(16).padStart(8, '0')
}

export function computePreviewCacheKey(
  worktreeSelector: string,
  relativePath: string,
  size: number,
  mtime: number
): string {
  return hashPreviewCacheKey(`${worktreeSelector}:${relativePath}:${size}:${mtime}`)
}

export function selectLruEvictions(
  entries: PreviewCacheEntryMeta[],
  maxFiles: number = PREVIEW_CACHE_MAX_FILES,
  maxBytes: number = PREVIEW_CACHE_MAX_BYTES
): string[] {
  if (entries.length === 0) {
    return []
  }
  let totalBytes = 0
  const sorted: PreviewCacheEntryMeta[] = []
  for (let i = 0; i < entries.length; i++) {
    totalBytes += Math.max(0, entries[i].size)
    sorted.push(entries[i])
  }
  if (sorted.length <= maxFiles && totalBytes <= maxBytes) {
    return []
  }
  sorted.sort((a: PreviewCacheEntryMeta, b: PreviewCacheEntryMeta) => a.mtime - b.mtime)
  const evicted: string[] = []
  let remainingCount = sorted.length
  for (let i = 0; i < sorted.length; i++) {
    if (remainingCount <= maxFiles && totalBytes <= maxBytes) {
      break
    }
    evicted.push(sorted[i].path)
    totalBytes -= Math.max(0, sorted[i].size)
    remainingCount -= 1
  }
  return evicted
}

export function formatByteSize(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes < 0) {
    return '0 B'
  }
  if (bytes < 1024) {
    return `${Math.round(bytes)} B`
  }
  const kb = bytes / 1024
  if (kb < 1024) {
    return `${Math.round(kb)} KB`
  }
  return `${(kb / 1024).toFixed(1)} MB`
}

export function formatMediaDurationMs(ms: number): string {
  if (!Number.isFinite(ms) || ms <= 0) {
    return '00:00'
  }
  const totalSeconds = Math.floor(ms / 1000)
  const hours = Math.floor(totalSeconds / 3600)
  const minutes = Math.floor((totalSeconds % 3600) / 60)
  const seconds = totalSeconds % 60
  const mm = minutes < 10 ? `0${minutes}` : `${minutes}`
  const ss = seconds < 10 ? `0${seconds}` : `${seconds}`
  if (hours > 0) {
    return `${hours}:${mm}:${ss}`
  }
  return `${mm}:${ss}`
}
