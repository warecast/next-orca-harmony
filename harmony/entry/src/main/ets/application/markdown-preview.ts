const CALLOUT_KINDS = new Set<string>(['note', 'tip', 'important', 'warning', 'caution'])
const QUOTED_LINE_RE = /^ {0,3}>/
const QUOTED_BLANK_RE = /^ {0,3}>[ \t]*$/
const QUOTED_WORDS_RE = /^ {0,3}>[^\p{L}\p{N}]*[\p{L}\p{N}]/u
const QUOTED_CONTENT_RE = /^ {0,3}>(\t| ?)(.*)$/
const SETEXT_UNDERLINE_RE = /^ {0,3}(?:=+|-+)[ \t]*$/
const CALLOUT_MARKER_RE = /^>(?:\t| {1,4})\[!([a-z]+)\][ \t]*$/i

function interruptsParagraphLine(content: string): boolean {
  const trimmed = content.replace(/^ {1,3}(?! )/, '')
  return (
    /^#{1,6}(?:[ \t]|$)/.test(trimmed) ||
    trimmed.startsWith('>') ||
    /^(?:```|~~~)/.test(trimmed) ||
    /^(?:[-+*]|\d+[.)])[ \t]+/.test(trimmed) ||
    /^(?:(?:\*[ \t]*){3,}|(?:-[ \t]*){3,}|(?:_[ \t]*){3,})$/.test(trimmed)
  )
}

function isQuotedSetextHeading(lines: string[], start: number): boolean {
  for (let index = start; index < lines.length; index += 1) {
    const quoted = QUOTED_CONTENT_RE.exec(lines[index])
    const content = quoted ? (quoted[1] === '\t' ? '  ' : '') + quoted[2] : ''
    if (SETEXT_UNDERLINE_RE.test(content)) {
      return true
    }
    if (!content.trim() || interruptsParagraphLine(content)) {
      return false
    }
  }
  return false
}

/**
 * Returns true when `lines[index]` is a standalone GitHub alert marker (`> [!NOTE]`, etc.)
 * whose body starts on the next non-blank quoted line and is not underlined into a Setext heading.
 */
export function isGitHubCalloutMarker(lines: string[], index: number): boolean {
  const match = CALLOUT_MARKER_RE.exec(lines[index] ?? '')
  if (!match) {
    return false
  }
  const kind = match[1].toLowerCase()
  if (!CALLOUT_KINDS.has(kind)) {
    return false
  }
  const prevLine = index > 0 ? lines[index - 1] : ''
  if (QUOTED_LINE_RE.test(prevLine)) {
    return false
  }
  let next = index + 1
  while (next < lines.length && QUOTED_BLANK_RE.test(lines[next])) {
    next += 1
  }
  if (next >= lines.length || !QUOTED_WORDS_RE.test(lines[next])) {
    return false
  }
  return next > index + 1 || !isQuotedSetextHeading(lines, next)
}

/** Strips common Markdown syntax so single/two-line list previews render clean plain text. */
export function stripMarkdownPreview(raw: string): string {
  if (!raw) {
    return ''
  }
  const lines = raw.split(/\r?\n/)
  const cleanedLines: string[] = []
  for (let i = 0; i < lines.length; i++) {
    if (isGitHubCalloutMarker(lines, i)) {
      continue
    }
    let line = lines[i].trim()
    if (!line) {
      continue
    }
    if (line.startsWith('```') || /^\|?[\s:-]+(?:\|[\s:-]+)+\|?$/.test(line)) {
      continue
    }
    line = line.replace(/^#{1,6}\s+/, '')
    line = line.replace(/^(?:>\s*)+/, '')
    if (line.includes('|')) {
      line = line
        .replace(/^\|\s*/, '')
        .replace(/\s*\|$/, '')
        .replace(/\s*\|\s*/g, ' · ')
    }
    line = line.replace(/!\[([^\]]*)\]\([^)]*\)/g, '$1')
    line = line.replace(/\[([^\]]+)\]\([^)]*\)/g, '$1')
    line = line.replace(/`+([^`]*)`+/g, '$1')
    line = line.replace(/\*\*([^*]+)\*\*/g, '$1')
    line = line.replace(/__([^_]+)__/g, '$1')
    line = line.replace(/~~([^~]+)~~/g, '$1')
    line = line.replace(/(^|[\s(])\*([^*\n]+)\*(?=[\s).,!?;:]|$)/g, '$1$2')
    line = line.replace(/(^|[\s(])_([^_\n]+)_(?=[\s).,!?;:]|$)/g, '$1$2')
    line = line.replace(/`/g, '')
    line = line.replace(/\s+/g, ' ').trim()
    if (line) {
      cleanedLines.push(line)
    }
  }
  return cleanedLines.join(' ').replace(/\s+/g, ' ').trim()
}
