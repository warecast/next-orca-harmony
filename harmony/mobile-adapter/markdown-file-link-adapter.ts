// Markdown file-link detection and workspace-relative path resolution for chat and attachment previews.

const MARKDOWN_EXTENSION_RE = /\.(?:md|markdown|mdx|mkd|mdown)$/i
const EXTERNAL_SCHEME_RE = /^[A-Za-z][A-Za-z0-9+.-]*:/
const WINDOWS_DRIVE_RELATIVE_RE = /^[A-Za-z]:(?![\\/])/
const WINDOWS_DRIVE_ABS_RE = /^[A-Za-z]:[\\/]/
const HOST_SPECIAL_PREFIX_RE = /^(?:~(?:\/|$)|[A-Za-z]:)/

export type ResolvedMarkdownFileLink = {
  relativePath: string
  line: number
  column: number
  isMarkdown: boolean
}

export function isMarkdownFilePath(filePath: string): boolean {
  const cleaned = filePath.split('#')[0]?.split('?')[0]?.trim() ?? ''
  return MARKDOWN_EXTENSION_RE.test(cleaned)
}

function splitPathLineColumn(raw: string): { path: string; line: number; column: number } {
  let target = raw.trim()
  let line = 0
  let column = 0

  const hashIdx = target.indexOf('#')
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

export function resolveMarkdownFileLinkTarget(
  rawUrl: string,
  currentRelativePath: string,
  fromChatAttachment: boolean
): ResolvedMarkdownFileLink | null {
  let trimmed = rawUrl.trim()
  if (!trimmed || trimmed.startsWith('#') || trimmed.includes('\0')) {
    return null
  }
  if (/^file:\/\//i.test(trimmed)) {
    try {
      trimmed = decodeURIComponent(trimmed.replace(/^file:\/\//i, ''))
    } catch {
      trimmed = trimmed.replace(/^file:\/\//i, '')
    }
  } else if (EXTERNAL_SCHEME_RE.test(trimmed) && !WINDOWS_DRIVE_ABS_RE.test(trimmed)) {
    // Reject http:, https:, mailto:, or Windows drive-relative paths like C:foo.
    return null
  }

  const { path, line, column } = splitPathLineColumn(trimmed)
  if (
    !path ||
    path.includes('\0') ||
    /^[\\/]/.test(path) ||
    /^~[\\/]/.test(path) ||
    WINDOWS_DRIVE_RELATIVE_RE.test(path) ||
    WINDOWS_DRIVE_ABS_RE.test(path)
  ) {
    return null
  }

  // Chat attachments live in Orca's internal store, so relative links resolve against the chat's workspace root.
  const base = fromChatAttachment ? '' : currentRelativePath
  const relativePath = normalizeRelativeSegments(base, path)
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
