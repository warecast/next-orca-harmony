import {
  isDiffContinuationLine,
  isDiffStartLine,
  stripTerminalControlChars
} from './terminal-transcript-cleaner'

export type TerminalEntityKind = 'url' | 'path' | 'command' | 'code' | 'error'

export type TerminalEntityItem = {
  kind: TerminalEntityKind
  value: string
  label: string
  line?: number
  column?: number
}

export type TerminalEntityGroup = {
  kind: TerminalEntityKind
  items: TerminalEntityItem[]
}

const ENTITY_ORDER: TerminalEntityKind[] = ['url', 'path', 'command', 'code', 'error']
const URL_RE = /https?:\/\/[^\s<>"'`]+/g
const FENCE_OPEN_RE = /^ {0,3}(`{3,}|~{3,})(.*)$/
const PATH_RE =
  /(?:^|[\s"'`([=,:])((?:\.\.?\/[A-Za-z0-9._/-]+|\/[A-Za-z0-9._/-]+|[A-Za-z0-9._-]+(?:\/[A-Za-z0-9._-]+)+)(?::(\d+)(?::(\d+))?)?)/g
const DIFF_HEADER_RE = /^(?:diff --git |@@ |\+\+\+ |--- )/
const ERROR_LINE_RE =
  /\b(?:(?:Type|Reference|Syntax|Range|URI|Eval|Aggregate|Assertion)?Error:|FATAL:|ERROR:|ERR!|panic:|panicked at|FAILED|FAIL\s+|ENOENT|EACCES|ECONNREFUSED|ETIMEDOUT|Exception:|Traceback \(most recent call last\):|error TS\d+|error\[E\d+\])/
const STACK_FRAME_RE = /^\s*at\s+\S.*(?:\([^)]+\)|:\d+(?::\d+)?)\s*$/
const PROMPT_COMMAND_RE = /^\$\s+(.+)$/
const COMMAND_PREFIX_RE =
  /^(?:git|pnpm|npm|npx|yarn|node|bun|deno|cargo|rustc|docker|podman|kubectl|hdc|hvigorw|ssh|scp|rsync|curl|python3?|pytest|make|cmake|rg|grep|ls|cd|cat|rm|cp|mv|mkdir|touch|chmod|echo|export|tailscale|tmux|claude|codex)\s+/
const GO_COMMAND_RE =
  /^go\s+(?:build|test|run|mod|get|install|vet|fmt|env|version|list|doc|clean|generate|work|tool|help)\b/
const TRAILING_URL_PUNCT = new Set<string>([
  '.',
  ',',
  ';',
  ':',
  '!',
  '?',
  "'",
  '"',
  '`',
  '>',
  '}',
  ']'
])

function truncateLabel(text: string, maxLen: number = 72): string {
  const oneLine = text.replace(/\s+/g, ' ').trim()
  return oneLine.length <= maxLen ? oneLine : `${oneLine.slice(0, maxLen - 1)}…`
}

function trimUrlTrailingPunctuation(raw: string): string {
  let url = raw.trim()
  while (url.length > 0) {
    const last = url.slice(-1)
    if (TRAILING_URL_PUNCT.has(last)) {
      url = url.slice(0, -1)
    } else if (last === ')' && url.split(')').length > url.split('(').length) {
      url = url.slice(0, -1)
    } else {
      break
    }
  }
  return url
}

function isLikelyFilePath(candidate: string): boolean {
  const withoutLoc = candidate.replace(/:\d+(?::\d+)?$/, '')
  if (
    candidate.length < 2 ||
    /^(?:\/|\.\.?\/|\/\/.*)$/.test(withoutLoc) ||
    withoutLoc.includes('://') ||
    /^\d+(?:\/\d+)+$/.test(withoutLoc)
  ) {
    return false
  }
  if (withoutLoc.length !== candidate.length) {
    return true
  }
  const basename = withoutLoc.slice(withoutLoc.lastIndexOf('/') + 1)
  const hasExtension = basename.length > 0 && /\.[A-Za-z0-9]{1,10}$/.test(basename)
  if (withoutLoc.startsWith('/')) {
    // Reject single-segment slash commands like "/requirements-to-plan" unless they have an extension.
    return withoutLoc.includes('/', 1) || hasExtension
  }
  return withoutLoc.startsWith('./') || withoutLoc.startsWith('../')
    ? /[A-Za-z0-9_-]/.test(withoutLoc)
    : hasExtension
}

function isWrappedPathFragment(
  lines: string[],
  idx: number,
  matchIndex: number,
  raw: string
): boolean {
  if (idx <= 0 || matchIndex !== 0 || /^(?:\.{0,2}\/)/.test(raw)) {
    return false
  }
  const prev = lines[idx - 1]
  if (!prev || /\s$/.test(prev) || !prev.includes('/') || DIFF_HEADER_RE.test(prev)) {
    return false
  }
  const prevTail = prev.slice(prev.lastIndexOf(' ') + 1)
  // A complete path on the previous line ends with a file extension or line location; a wrapped one ends mid-segment.
  return /[A-Za-z0-9._/-]$/.test(prev) && !/(?:\.[A-Za-z0-9]{1,10}|:\d+(?::\d+)?)$/.test(prevTail)
}

function matchCommand(line: string): string | null {
  const trimmed = line.trim()
  if (!trimmed || DIFF_HEADER_RE.test(line)) {
    return null
  }
  const promptMatch = PROMPT_COMMAND_RE.exec(trimmed)
  if (promptMatch) {
    return promptMatch[1].trim() || null
  }
  return COMMAND_PREFIX_RE.test(trimmed) || GO_COMMAND_RE.test(trimmed) ? trimmed : null
}

function addUniqueItem(
  buckets: Map<TerminalEntityKind, TerminalEntityItem[]>,
  seen: Map<TerminalEntityKind, Set<string>>,
  item: TerminalEntityItem
): void {
  const set = seen.get(item.kind) ?? new Set<string>()
  seen.set(item.kind, set)
  if (set.has(item.value)) {
    return
  }
  set.add(item.value)
  const list = buckets.get(item.kind) ?? []
  buckets.set(item.kind, list)
  list.push(item)
}

function addUrl(
  rawUrl: string,
  buckets: Map<TerminalEntityKind, TerminalEntityItem[]>,
  seen: Map<TerminalEntityKind, Set<string>>
): void {
  const clean = trimUrlTrailingPunctuation(rawUrl)
  if ((clean.startsWith('http://') || clean.startsWith('https://')) && clean.length > 8) {
    addUniqueItem(buckets, seen, { kind: 'url', value: clean, label: truncateLabel(clean, 68) })
  }
}

function collectCodeBlocks(
  lines: string[],
  buckets: Map<TerminalEntityKind, TerminalEntityItem[]>,
  seen: Map<TerminalEntityKind, Set<string>>
): Set<number> {
  const codeLines = new Set<number>()
  let i = 0
  while (i < lines.length) {
    const fence = FENCE_OPEN_RE.exec(lines[i])
    if (fence) {
      const start = i
      let end = i
      codeLines.add(start)
      i += 1
      while (i < lines.length) {
        const close = FENCE_OPEN_RE.exec(lines[i])
        codeLines.add(i)
        end = i
        i += 1
        if (
          close &&
          close[1][0] === fence[1][0] &&
          close[1].length >= fence[1].length &&
          close[2].trim().length === 0
        ) {
          break
        }
      }
      const block = lines
        .slice(start, end + 1)
        .join('\n')
        .trimEnd()
      addUniqueItem(buckets, seen, {
        kind: 'code',
        value: block,
        label: truncateLabel(fence[2].trim() || block, 64)
      })
      continue
    }
    if (isDiffStartLine(lines, i)) {
      const start = i
      i += 1
      while (i < lines.length && isDiffContinuationLine(lines[i])) {
        i += 1
      }
      for (let j = start; j < i; j += 1) {
        codeLines.add(j)
      }
      const block = lines.slice(start, i).join('\n').trimEnd()
      addUniqueItem(buckets, seen, {
        kind: 'code',
        value: block,
        label: truncateLabel(lines[start], 68)
      })
      continue
    }
    i += 1
  }
  return codeLines
}

export function extractTerminalEntities(text: string, osc8Links?: string[]): TerminalEntityGroup[] {
  const buckets = new Map<TerminalEntityKind, TerminalEntityItem[]>()
  const seen = new Map<TerminalEntityKind, Set<string>>()
  if (osc8Links) {
    for (const link of osc8Links) {
      addUrl(link, buckets, seen)
    }
  }
  const lines = stripTerminalControlChars(text).split('\n')
  const codeLines = collectCodeBlocks(lines, buckets, seen)
  for (let idx = 0; idx < lines.length; idx += 1) {
    const line = lines[idx]
    if (line.trim().length === 0) {
      continue
    }
    URL_RE.lastIndex = 0
    let urlMatch = URL_RE.exec(line)
    while (urlMatch !== null) {
      addUrl(urlMatch[0], buckets, seen)
      urlMatch = URL_RE.exec(line)
    }
    // Mask URLs and strip git diff a//b/ prefixes so paths stay clean and clickable.
    let pathScanLine = line.replace(URL_RE, ' ')
    if (/^(?:diff --git |--- |\+\+\+ )/.test(pathScanLine)) {
      pathScanLine = pathScanLine.replace(/(^|\s)[ab]\//g, '$1')
    }
    PATH_RE.lastIndex = 0
    let pathMatch = PATH_RE.exec(pathScanLine)
    while (pathMatch !== null) {
      const raw = pathMatch[1].replace(/[.,;:'")\]>}]+$/, '')
      if (isLikelyFilePath(raw) && !isWrappedPathFragment(lines, idx, pathMatch.index, raw)) {
        const item: TerminalEntityItem = { kind: 'path', value: raw, label: truncateLabel(raw, 68) }
        if (pathMatch[2]) {
          item.line = Number.parseInt(pathMatch[2], 10)
        }
        if (pathMatch[3]) {
          item.column = Number.parseInt(pathMatch[3], 10)
        }
        addUniqueItem(buckets, seen, item)
      }
      pathMatch = PATH_RE.exec(pathScanLine)
    }
    if (!codeLines.has(idx) || !isDiffContinuationLine(line)) {
      const cmd = matchCommand(line)
      if (cmd !== null) {
        addUniqueItem(buckets, seen, { kind: 'command', value: cmd, label: truncateLabel(cmd, 68) })
      }
    }
    const trimmed = line.trim()
    if (ERROR_LINE_RE.test(trimmed) || STACK_FRAME_RE.test(line)) {
      addUniqueItem(buckets, seen, {
        kind: 'error',
        value: trimmed,
        label: truncateLabel(trimmed, 72)
      })
    }
  }
  const groups: TerminalEntityGroup[] = []
  for (const kind of ENTITY_ORDER) {
    const items = buckets.get(kind)
    if (items && items.length > 0) {
      groups.push({ kind, items })
    }
  }
  return groups
}

function chooseFence(content: string): string {
  let maxRun = 2
  for (const match of content.matchAll(/`+/g)) {
    maxRun = Math.max(maxRun, match[0].length)
  }
  return '`'.repeat(maxRun + 1)
}

export function formatQuoteForComposer(text: string, kind?: TerminalEntityKind): string {
  const trimmed = stripTerminalControlChars(text).replace(/^\n+|\n+$/g, '')
  if (!trimmed.trim()) {
    return ''
  }
  if (kind === 'code') {
    if (FENCE_OPEN_RE.test(trimmed.split('\n')[0])) {
      return trimmed
    }
    const lang = trimmed.split('\n').some((line) => DIFF_HEADER_RE.test(line)) ? 'diff' : ''
    const fence = chooseFence(trimmed)
    return `${fence}${lang}\n${trimmed}\n${fence}`
  }
  if (kind === 'command') {
    const fence = chooseFence(trimmed)
    return `${fence}sh\n${trimmed.trim()}\n${fence}`
  }
  if (kind === 'path' && !trimmed.trim().includes('\n')) {
    return `> \`${trimmed.trim()}\``
  }
  if (kind === 'url') {
    return `> ${trimmed.trim()}`
  }
  return trimmed
    .split('\n')
    .map((line) => (line.length === 0 ? '>' : `> ${line}`))
    .join('\n')
}
