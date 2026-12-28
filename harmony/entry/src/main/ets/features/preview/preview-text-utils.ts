import { extractPreviewExtension } from './preview-format-maps'

export type LargeTextPageWindow = {
  offset: number
  length: number
  hasPrev: boolean
  hasNext: boolean
}

export const CODE_HIGHLIGHT_MAX_BYTES = 150 * 1024
export const LARGE_TEXT_READ_THRESHOLD_BYTES = 512 * 1024
export const LARGE_TEXT_PAGE_BYTES = 128 * 1024
export const HTML_RELATIVE_ASSET_MAX_BYTES = 2 * 1024 * 1024
export const HTML_RELATIVE_ASSET_MAX_COUNT = 16
export const HTML_PREVIEW_VIRTUAL_ORIGIN = 'https://orca-preview.local'

export function isAllowedInteractiveHtmlRequestUrl(requestUrl: string): boolean {
  const req = requestUrl.trim().toLowerCase()
  if (!req || req === 'about:blank' || req.startsWith('data:') || req.startsWith('blob:')) {
    return true
  }
  return false
}

export function inferCodeLanguage(filePath: string): string {
  const ext = extractPreviewExtension(filePath)
  switch (ext) {
    case '.ets':
    case '.ts':
    case '.tsx':
    case '.mts':
    case '.cts':
      return 'typescript'
    case '.js':
    case '.jsx':
    case '.mjs':
    case '.cjs':
      return 'javascript'
    case '.json':
    case '.json5':
    case '.jsonc':
      return 'json'
    case '.py':
      return 'python'
    case '.go':
      return 'go'
    case '.rs':
      return 'rust'
    case '.java':
      return 'java'
    case '.kt':
    case '.kts':
      return 'kotlin'
    case '.swift':
      return 'swift'
    case '.c':
    case '.h':
    case '.cpp':
    case '.cc':
    case '.cxx':
    case '.hpp':
      return 'cpp'
    case '.sh':
    case '.bash':
    case '.zsh':
      return 'bash'
    case '.yml':
    case '.yaml':
      return 'yaml'
    case '.toml':
      return 'toml'
    case '.xml':
    case '.xhtml':
    case '.svg':
    case '.html':
    case '.htm':
      return 'html'
    case '.css':
    case '.scss':
    case '.less':
      return 'css'
    case '.sql':
      return 'sql'
    case '.diff':
    case '.patch':
      return 'diff'
    case '.md':
    case '.mdx':
    case '.markdown':
      return 'markdown'
    default:
      return 'text'
  }
}

export function computeLargeTextPageWindow(
  totalBytes: number,
  requestedOffset: number,
  pageBytes: number = LARGE_TEXT_PAGE_BYTES
): LargeTextPageWindow {
  const safeTotal = Math.max(0, Math.floor(totalBytes))
  const safePage = Math.max(1024, Math.floor(pageBytes))
  if (safeTotal === 0) {
    return { offset: 0, length: 0, hasPrev: false, hasNext: false }
  }
  const maxOffset = Math.max(0, safeTotal - 1)
  const offset = Math.max(0, Math.min(maxOffset, Math.floor(requestedOffset)))
  const length = Math.min(safePage, safeTotal - offset)
  return {
    offset,
    length,
    hasPrev: offset > 0,
    hasNext: offset + length < safeTotal
  }
}

export function computeLargeTextTailOffset(
  totalBytes: number,
  pageBytes: number = LARGE_TEXT_PAGE_BYTES
): number {
  const safeTotal = Math.max(0, Math.floor(totalBytes))
  const safePage = Math.max(1024, Math.floor(pageBytes))
  return Math.max(0, safeTotal - safePage)
}

export function resolveSafeWorkspaceRelativeAssetPath(
  entryRelativePath: string,
  rawHref: string
): string | null {
  const href = rawHref.trim()
  if (!href || href.startsWith('#') || href.startsWith('//')) {
    return null
  }
  if (/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(href)) {
    return null
  }
  if (href.startsWith('/') || href.startsWith('\\') || /^[a-zA-Z]:[\\/]/.test(href)) {
    return null
  }
  const noHash = href.split('#')[0]
  const noQuery = noHash.split('?')[0].trim()
  if (!noQuery) {
    return null
  }
  let decoded = noQuery
  try {
    decoded = decodeURIComponent(noQuery)
  } catch {
    return null
  }
  if (decoded.includes('\0') || decoded.startsWith('/') || decoded.startsWith('\\')) {
    return null
  }

  const cleanEntry = entryRelativePath.replace(/\\/g, '/').replace(/^\/+/, '')
  const lastSlash = cleanEntry.lastIndexOf('/')
  const baseParts: string[] =
    lastSlash !== -1
      ? cleanEntry
          .slice(0, lastSlash)
          .split('/')
          .filter((s: string) => s.length > 0)
      : []
  const relParts = decoded.replace(/\\/g, '/').split('/')

  for (let i = 0; i < relParts.length; i++) {
    const seg = relParts[i]
    if (!seg || seg === '.') {
      continue
    }
    if (seg === '..') {
      if (baseParts.length === 0) {
        return null
      }
      baseParts.pop()
      continue
    }
    baseParts.push(seg)
  }
  if (baseParts.length === 0) {
    return null
  }
  return baseParts.join('/')
}

export function extractHtmlRelativeAssetHrefs(
  html: string,
  maxCount: number = HTML_RELATIVE_ASSET_MAX_COUNT
): string[] {
  if (!html) {
    return []
  }
  const results: string[] = []
  const seen = new Set<string>()
  const attrRe = /<(?:link|script|img|source)\b[^>]*?\b(?:href|src)\s*=\s*(?:"([^"]+)"|'([^']+)')/gi
  let match: RegExpExecArray | null = attrRe.exec(html)
  while (match !== null && results.length < maxCount) {
    const raw = (match[1] ?? match[2] ?? '').trim()
    if (raw && !seen.has(raw)) {
      seen.add(raw)
      results.push(raw)
    }
    match = attrRe.exec(html)
  }
  return results
}
