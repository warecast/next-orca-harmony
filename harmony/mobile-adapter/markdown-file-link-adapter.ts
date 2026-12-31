// Markdown file-link detection and workspace-relative path resolution for chat and attachment previews.

import { fileLinkFragmentIndex } from '../../src/shared/file-links/file-link-location'

const MARKDOWN_EXTENSION_RE = /\.(?:md|markdown|mdx|mkd|mdown)$/i
const EXTERNAL_SCHEME_RE = /^[A-Za-z][A-Za-z0-9+.-]*:/
const SANDBOX_SCHEME_RE = /^sandbox:(?:\/\/)?(?=\/(?!\/))/i
const WINDOWS_DRIVE_RELATIVE_RE = /^[A-Za-z]:(?![\\/])/
const WINDOWS_DRIVE_ABS_RE = /^[A-Za-z]:[\\/]/
const HOST_SPECIAL_PREFIX_RE = /^(?:~(?:\/|$)|[A-Za-z]:)/
const ABSOLUTE_OS_ROOT_RE =
  /^\/(?:Users|home|Volumes|var|tmp|etc|opt|private|System|proc|dev|usr|bin|sbin|Library|Applications|mnt|root)(?:\/|$)/i

export type ResolvedMarkdownFileLink = {
  relativePath: string
  line: number
  column: number
  isMarkdown: boolean
}

export function isMarkdownFilePath(filePath: string): boolean {
  const cleaned = filePath.split('?')[0]?.trim() ?? ''
  const hashIdx = fileLinkFragmentIndex(cleaned)
  const withoutHash = hashIdx !== -1 ? cleaned.slice(0, hashIdx) : cleaned
  return MARKDOWN_EXTENSION_RE.test(withoutHash)
}

function decodeLinkTarget(value: string): string {
  try {
    return decodeURIComponent(value)
  } catch {
    return value
  }
}

function splitPathLineColumn(raw: string): { path: string; line: number; column: number } {
  let target = raw.trim()
  let line = 0
  let column = 0

  const hashIdx = fileLinkFragmentIndex(target)
  if (hashIdx !== -1) {
    const frag = target.slice(hashIdx + 1)
    const lineMatch = /^L(\d+)(?:C(\d+))?/i.exec(frag)
    if (lineMatch) {
      line = Number(lineMatch[1]) || 0
      column = Number(lineMatch[2]) || 0
    }
    target = target.slice(0, hashIdx)
  }

  const queryIdx = target.indexOf('?')
  if (queryIdx !== -1) {
    target = target.slice(0, queryIdx)
  }

  const colonMatch = /^(.*?):(\d+)(?::(\d+))?$/.exec(target)
  if (colonMatch && colonMatch[1]) {
    target = colonMatch[1]
    if (line === 0) {
      line = Number(colonMatch[2]) || 0
      column = Number(colonMatch[3]) || 0
    }
  }

  return { path: target, line, column }
}

function normalizeRelativeSegments(baseRelativePath: string, linkPath: string): string | null {
  const baseNormalized = baseRelativePath.replaceAll('\\', '/')
  const dirSlash = baseNormalized.lastIndexOf('/')
  const baseParts =
    dirSlash !== -1 ? baseNormalized.slice(0, dirSlash).split('/').filter(Boolean) : []
  const stack: string[] = [...baseParts]

  for (const segment of linkPath.replaceAll('\\', '/').split('/')) {
    if (!segment || segment === '.') {
      continue
    }
    if (segment === '..') {
      if (stack.length === 0) {
        return null
      }
      stack.pop()
      continue
    }
    stack.push(segment)
  }

  if (stack.length === 0) {
    return null
  }
  const normalized = stack.join('/')
  // Keep `./` when normalization would expose `~/` or drive syntax the host resolver expands outside the workspace.
  return HOST_SPECIAL_PREFIX_RE.test(normalized) ? `./${normalized}` : normalized
}

function normalizeFileUriBody(rawAfterScheme: string): string {
  const decoded = decodeLinkTarget(rawAfterScheme)
  // file://localhost/path -> /path
  const withoutLocalhost = decoded.replace(/^localhost(?=\/)/i, '')
  // file:///C:/foo -> C:/foo
  if (/^\/[A-Za-z]:[\\/]/.test(withoutLocalhost)) {
    return withoutLocalhost.slice(1)
  }
  return withoutLocalhost
}

function stripWorkspaceRootPrefix(rawPath: string, workspaceRootPath?: string): string | null {
  const rootRaw = (workspaceRootPath ?? '').trim()
  if (!rootRaw) {
    return null
  }
  const normalizedPath = rawPath.replaceAll('\\', '/')
  const normalizedRoot = rootRaw.replaceAll('\\', '/').replace(/\/+$/, '')
  if (!normalizedRoot) {
    return null
  }
  const isWindows = WINDOWS_DRIVE_ABS_RE.test(normalizedRoot)
  const cmpPath = isWindows ? normalizedPath.toLowerCase() : normalizedPath
  const cmpRoot = isWindows ? normalizedRoot.toLowerCase() : normalizedRoot
  if (!cmpPath.startsWith(`${cmpRoot}/`)) {
    return null
  }
  return normalizedPath.slice(normalizedRoot.length + 1)
}

/** Extracts an absolute/home host filesystem path from `file://` or absolute links for server-side resolution. */
export function extractHostFileLinkPath(rawUrl: string): string | null {
  let trimmed = rawUrl.trim()
  if (trimmed.startsWith('<') && trimmed.endsWith('>') && trimmed.length > 2) {
    trimmed = trimmed.slice(1, -1).trim()
  }
  if (!trimmed || trimmed.startsWith('#') || trimmed.includes('\0')) {
    return null
  }
  let explicitFile = false
  if (/^file:\/\//i.test(trimmed)) {
    explicitFile = true
    trimmed = normalizeFileUriBody(trimmed.replace(/^file:\/\//i, ''))
  } else if (SANDBOX_SCHEME_RE.test(trimmed)) {
    return null
  } else if (EXTERNAL_SCHEME_RE.test(trimmed) && !WINDOWS_DRIVE_ABS_RE.test(trimmed)) {
    return null
  } else if (trimmed.includes('%')) {
    trimmed = decodeLinkTarget(trimmed)
  }
  const { path } = splitPathLineColumn(trimmed)
  if (!path || path.includes('\0') || path.startsWith('//')) {
    return null
  }
  if (
    explicitFile ||
    path.startsWith('/') ||
    /^~[\\/]/.test(path) ||
    WINDOWS_DRIVE_ABS_RE.test(path)
  ) {
    return path
  }
  return null
}

export function resolveMarkdownFileLinkTarget(
  rawUrl: string,
  currentRelativePath: string,
  fromChatAttachment: boolean,
  workspaceRootPath?: string
): ResolvedMarkdownFileLink | null {
  let trimmed = rawUrl.trim()
  if (trimmed.startsWith('<') && trimmed.endsWith('>') && trimmed.length > 2) {
    trimmed = trimmed.slice(1, -1).trim()
  }
  if (!trimmed || trimmed.startsWith('#') || trimmed.includes('\0')) {
    return null
  }
  let explicitScheme = false
  if (/^file:\/\//i.test(trimmed)) {
    explicitScheme = true
    trimmed = normalizeFileUriBody(trimmed.replace(/^file:\/\//i, ''))
  } else if (SANDBOX_SCHEME_RE.test(trimmed)) {
    explicitScheme = true
    trimmed = decodeLinkTarget(trimmed.replace(SANDBOX_SCHEME_RE, ''))
  } else if (EXTERNAL_SCHEME_RE.test(trimmed) && !WINDOWS_DRIVE_ABS_RE.test(trimmed)) {
    // Reject http:, https:, mailto:, or Windows drive-relative paths like C:foo.
    return null
  } else if (trimmed.includes('%')) {
    trimmed = decodeLinkTarget(trimmed)
  }

  const { path, line, column } = splitPathLineColumn(trimmed)
  if (!path || path.includes('\0') || WINDOWS_DRIVE_RELATIVE_RE.test(path)) {
    return null
  }

  const insideWorkspace = stripWorkspaceRootPrefix(path, workspaceRootPath)
  if (insideWorkspace !== null) {
    const relativePath = normalizeRelativeSegments('', insideWorkspace)
    if (!relativePath) {
      return null
    }
    return {
      relativePath,
      line,
      column,
      isMarkdown: isMarkdownFilePath(relativePath)
    }
  }

  if (/^~[\\/]/.test(path) || WINDOWS_DRIVE_ABS_RE.test(path)) {
    return null
  }

  const isSingleLeadingSlash =
    path.startsWith('/') && !path.startsWith('//') && !ABSOLUTE_OS_ROOT_RE.test(path)
  if (
    /^[\\/]/.test(path) &&
    !(isSingleLeadingSlash && (!explicitScheme || SANDBOX_SCHEME_RE.test(rawUrl.trim())))
  ) {
    return null
  }

  // Root-relative links (`/docs/guide.md`) and chat attachments resolve from the workspace root.
  const base = fromChatAttachment || isSingleLeadingSlash ? '' : currentRelativePath
  const linkPath = isSingleLeadingSlash ? path.slice(1) : path
  const relativePath = normalizeRelativeSegments(base, linkPath)
  if (!relativePath) {
    return null
  }
  return {
    relativePath,
    line,
    column,
    isMarkdown: isMarkdownFilePath(relativePath)
  }
}
