const POSIX_HOME_RE = /^\/(?:Users|home)\/[^/]+(?=\/|$)/
const WIN_HOME_RE = /^[A-Za-z]:\\Users\\[^\\]+(?=\\|$)/

function splitPathKeepingStyle(raw: string): {
  isWin: boolean
  prefix: string
  segments: string[]
} {
  const trimmed = raw.trim()
  if (trimmed.length === 0) {
    return { isWin: false, prefix: '', segments: [] }
  }
  if (WIN_HOME_RE.test(trimmed)) {
    const rest = trimmed.replace(WIN_HOME_RE, '')
    const parts = rest.split(/\\+/).filter((p: string) => p.length > 0)
    return { isWin: true, prefix: '~', segments: parts }
  }
  if (POSIX_HOME_RE.test(trimmed)) {
    const rest = trimmed.replace(POSIX_HOME_RE, '')
    const parts = rest.split(/\/+/).filter((p: string) => p.length > 0)
    return { isWin: false, prefix: '~', segments: parts }
  }
  const winDriveMatch = /^([A-Za-z]:)\\(.*)$/.exec(trimmed)
  if (winDriveMatch) {
    const parts = winDriveMatch[2].split(/\\+/).filter((p: string) => p.length > 0)
    return { isWin: true, prefix: winDriveMatch[1], segments: parts }
  }
  if (trimmed.startsWith('~/')) {
    const parts = trimmed
      .slice(2)
      .split(/\/+/)
      .filter((p: string) => p.length > 0)
    return { isWin: false, prefix: '~', segments: parts }
  }
  if (trimmed.startsWith('~\\')) {
    const parts = trimmed
      .slice(2)
      .split(/\\+/)
      .filter((p: string) => p.length > 0)
    return { isWin: true, prefix: '~', segments: parts }
  }
  if (trimmed.startsWith('/')) {
    const parts = trimmed.split(/\/+/).filter((p: string) => p.length > 0)
    return { isWin: false, prefix: '/', segments: parts }
  }
  const isWin = trimmed.includes('\\') && !trimmed.includes('/')
  const parts = trimmed.split(isWin ? /\\+/ : /\/+/).filter((p: string) => p.length > 0)
  return { isWin, prefix: '', segments: parts }
}

function joinPathParts(isWin: boolean, prefix: string, segments: string[]): string {
  const sep = isWin ? '\\' : '/'
  if (prefix === '/') {
    return `/${segments.join('/')}`
  }
  if (prefix.length > 0) {
    return segments.length > 0 ? `${prefix}${sep}${segments.join(sep)}` : prefix
  }
  return segments.join(sep)
}

function abbreviateSegment(segment: string): string {
  if (segment.length <= 1) {
    return segment
  }
  if (segment.startsWith('.') && segment.length > 2) {
    return segment.slice(0, 2)
  }
  return segment.charAt(0)
}

export function abbreviateWorkspacePath(rawPath: string, maxFullLength: number = 28): string {
  const trimmed = rawPath.trim()
  if (trimmed.length === 0) {
    return ''
  }
  const parsed = splitPathKeepingStyle(trimmed)
  if (parsed.segments.length === 0) {
    return parsed.prefix || trimmed
  }
  const normalized = joinPathParts(parsed.isWin, parsed.prefix, parsed.segments)
  if (normalized.length <= maxFullLength || parsed.segments.length <= 2) {
    return normalized
  }
  const out: string[] = []
  for (let i = 0; i < parsed.segments.length - 1; i++) {
    out.push(abbreviateSegment(parsed.segments[i]))
  }
  const lastIdx = parsed.segments.length - 1
  out.push(parsed.segments[lastIdx] ?? '')
  return joinPathParts(parsed.isWin, parsed.prefix, out)
}
