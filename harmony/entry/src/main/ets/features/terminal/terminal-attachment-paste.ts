export const TERMINAL_CLIPBOARD_UPLOAD_MAX_BYTES = 18 * 1024 * 1024
export const TERMINAL_CLIPBOARD_UPLOAD_MAX_BASE64_CHARS = 24 * 1024 * 1024
export const TERMINAL_CLIPBOARD_UPLOAD_CHUNK_BASE64_CHARS = 192 * 1024
export const TERMINAL_CLIPBOARD_SINGLE_FRAME_FALLBACK_BASE64_CHARS = 256 * 1024

export type ClipboardUploadChunk = {
  readonly offset: number
  readonly contentBase64: string
}

const DATA_URL_PREFIX_RE = /^data:[^;,\s]+;base64,/i
const BASE64_PATTERN = /^[A-Za-z0-9+/]*={0,2}$/
const POSIX_RAW_IMAGE_DROP_UNSAFE_RE = /[ "'`$;&|<>(){}[\]*?!#\\]/
const WINDOWS_RAW_IMAGE_DROP_UNSAFE_RE = /[ "'`$;&|<>(){}[\]*?!#^%]/
const IMAGE_ATTACHMENT_AGENTS: readonly string[] = [
  'claude',
  'openclaude',
  'codex',
  'gemini',
  'cursor',
  'copilot',
  'droid',
  'grok'
]

export function normalizeClipboardUploadBase64(data: string): string {
  const contentBase64 = data.replace(DATA_URL_PREFIX_RE, '').replace(/\s+/g, '')
  if (contentBase64.length === 0) {
    throw new Error('Clipboard attachment is empty')
  }
  if (contentBase64.length > TERMINAL_CLIPBOARD_UPLOAD_MAX_BASE64_CHARS) {
    throw new Error('Clipboard image is too large')
  }
  if (contentBase64.length % 4 === 1 || !BASE64_PATTERN.test(contentBase64)) {
    throw new Error('Clipboard image content must be base64')
  }
  return contentBase64
}

export function sliceClipboardUploadChunks(
  contentBase64: string,
  chunkSize: number = TERMINAL_CLIPBOARD_UPLOAD_CHUNK_BASE64_CHARS
): ClipboardUploadChunk[] {
  const safeChunkSize = Math.max(4, Math.floor(chunkSize / 4) * 4)
  const chunks: ClipboardUploadChunk[] = []
  for (let offset = 0; offset < contentBase64.length; offset += safeChunkSize) {
    chunks.push({
      offset,
      contentBase64: contentBase64.slice(offset, offset + safeChunkSize)
    })
  }
  return chunks
}

function isWindowsAbsolutePathLike(filePath: string): boolean {
  return /^[A-Za-z]:[\\/]/.test(filePath)
}

function hasControlByte(text: string): boolean {
  for (let i = 0; i < text.length; i += 1) {
    const code = text.charCodeAt(i)
    if (code < 0x20 || code === 0x7f) {
      return true
    }
  }
  return false
}

function backslashEscapePosixPath(filePath: string): string {
  return filePath.replace(/[^a-zA-Z0-9_./@:\-\u0080-\uffff]/g, '\\$&')
}

// Windows CommandLineToArgvW quoting: double backslashes before quotes or end-of-string.
function escapeWindowsPath(filePath: string): string {
  const escaped = filePath.replace(
    /(\\*)"|(\\+)$/g,
    (
      _match: string,
      slashesBeforeQuote: string | undefined,
      trailingSlashes: string | undefined
    ): string => {
      if (trailingSlashes !== undefined) {
        return `${trailingSlashes}${trailingSlashes}`
      }
      const slashes = slashesBeforeQuote ?? ''
      return `${slashes}${slashes}\\"`
    }
  )
  return `"${escaped}"`
}

function formatTerminalDropPasteText(filePath: string): string {
  if (hasControlByte(filePath)) {
    return filePath
  }
  const isWindows = isWindowsAbsolutePathLike(filePath)
  const unsafeRe = isWindows ? WINDOWS_RAW_IMAGE_DROP_UNSAFE_RE : POSIX_RAW_IMAGE_DROP_UNSAFE_RE
  if (!unsafeRe.test(filePath)) {
    return filePath
  }
  return isWindows ? escapeWindowsPath(filePath) : backslashEscapePosixPath(filePath)
}

function formatFileMentionPath(filePath: string): string {
  if (!/[\s@]/.test(filePath) && !/^["']/.test(filePath)) {
    return `@${filePath}`
  }
  if (!filePath.includes('"')) {
    return `@"${filePath}"`
  }
  if (!filePath.includes("'")) {
    return `@'${filePath}'`
  }
  return `@"${filePath.replace(/[\\"]/g, '\\$&')}"`
}

function pathToFileUri(filePath: string): string {
  const normalized = filePath.replace(/\\/g, '/')
  const prefixed = normalized.startsWith('/') ? normalized : `/${normalized}`
  return `file://${encodeURI(prefixed).replace(/#/g, '%23').replace(/\?/g, '%3F')}`
}

function isAttachmentAgent(agent: string): boolean {
  return IMAGE_ATTACHMENT_AGENTS.includes(agent)
}

function bracketPaste(text: string): string {
  return `\x1b[200~${text.split('\x1b').join('\u241b')}\x1b[201~`
}

export function buildTerminalAttachmentPastePayload(
  filePath: string,
  agent?: string | null
): string {
  const id = (agent ?? '').trim().toLowerCase()
  if (!id || id === 'unknown' || id === 'codex') {
    return bracketPaste(formatTerminalDropPasteText(filePath))
  }
  if (isAttachmentAgent(id)) {
    return bracketPaste(filePath)
  }
  if (
    id === 'omp' &&
    /[\s@]/.test(filePath) &&
    filePath.includes('"') &&
    filePath.includes("'") &&
    (filePath.startsWith('/') || isWindowsAbsolutePathLike(filePath))
  ) {
    return bracketPaste(`@"${pathToFileUri(filePath)}"`)
  }
  return bracketPaste(formatFileMentionPath(filePath))
}

export function buildTerminalAttachmentPasteWrites(
  paths: readonly string[],
  agent?: string | null
): string[] {
  const id = (agent ?? '').trim().toLowerCase()
  const attachmentMode = isAttachmentAgent(id)
  const writes: string[] = []
  for (let i = 0; i < paths.length; i += 1) {
    const framed = buildTerminalAttachmentPastePayload(paths[i], id)
    const needsSpace = attachmentMode ? i === paths.length - 1 : true
    writes.push(needsSpace ? `${framed} ` : framed)
  }
  return writes
}
