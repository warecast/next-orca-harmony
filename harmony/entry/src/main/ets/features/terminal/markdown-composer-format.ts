export type MarkdownFormatAction = 'code-block' | 'inline-code' | 'bullet' | 'quote' | 'heading'

export type MarkdownEditResult = {
  readonly text: string
  readonly selectionStart: number
  readonly selectionEnd: number
}

export type MarkdownDraftMetrics = {
  readonly lines: number
  readonly chars: number
}

function clampSelection(length: number, start: number, end: number): [number, number] {
  const safeStart = start < 0 ? length : Math.max(0, Math.min(length, start))
  const safeEnd = end < 0 ? safeStart : Math.max(0, Math.min(length, end))
  return safeStart <= safeEnd ? [safeStart, safeEnd] : [safeEnd, safeStart]
}

export function insertTextAtSelection(
  text: string,
  selStart: number,
  selEnd: number,
  inserted: string
): MarkdownEditResult {
  const range = clampSelection(text.length, selStart, selEnd)
  const start = range[0]
  const end = range[1]
  const next = text.slice(0, start) + inserted + text.slice(end)
  const caret = start + inserted.length
  return {
    text: next,
    selectionStart: caret,
    selectionEnd: caret
  }
}

function applyLinePrefix(
  text: string,
  start: number,
  end: number,
  prefix: string
): MarkdownEditResult {
  const lineStart = text.lastIndexOf('\n', start > 0 ? start - 1 : 0) + 1
  const effectiveLineStart = start === 0 ? 0 : lineStart
  const before = text.slice(0, effectiveLineStart)
  const block = text.slice(effectiveLineStart, end)
  const after = text.slice(end)
  const lines = block.split('\n')
  const prefixedLines: string[] = []
  for (let i = 0; i < lines.length; i++) {
    prefixedLines.push(prefix + lines[i])
  }
  const replaced = prefixedLines.join('\n')
  const nextText = before + replaced + after
  if (start === end) {
    const nextCaret = start + prefix.length
    return {
      text: nextText,
      selectionStart: nextCaret,
      selectionEnd: nextCaret
    }
  }
  return {
    text: nextText,
    selectionStart: start + prefix.length,
    selectionEnd: end + prefix.length * lines.length
  }
}

export function applyMarkdownFormat(
  text: string,
  selStart: number,
  selEnd: number,
  action: MarkdownFormatAction
): MarkdownEditResult {
  const range = clampSelection(text.length, selStart, selEnd)
  const start = range[0]
  const end = range[1]
  const selected = text.slice(start, end)

  if (action === 'inline-code') {
    if (selected.length === 0) {
      const next = `${text.slice(0, start)}\`\`${text.slice(end)}`
      return {
        text: next,
        selectionStart: start + 1,
        selectionEnd: start + 1
      }
    }
    const wrapped = `\`${selected}\``
    const next = text.slice(0, start) + wrapped + text.slice(end)
    return {
      text: next,
      selectionStart: start + 1,
      selectionEnd: start + 1 + selected.length
    }
  }

  if (action === 'code-block') {
    const needsLeadingNewline = start > 0 && text.charAt(start - 1) !== '\n'
    const leading = needsLeadingNewline ? '\n' : ''
    const open = `${leading}\`\`\`\n`
    const close = '\n```'
    if (selected.length === 0) {
      const next = text.slice(0, start) + open + close + text.slice(end)
      const caret = start + open.length
      return {
        text: next,
        selectionStart: caret,
        selectionEnd: caret
      }
    }
    const next = text.slice(0, start) + open + selected + close + text.slice(end)
    return {
      text: next,
      selectionStart: start + open.length,
      selectionEnd: start + open.length + selected.length
    }
  }

  if (action === 'bullet') {
    return applyLinePrefix(text, start, end, '- ')
  }
  if (action === 'quote') {
    return applyLinePrefix(text, start, end, '> ')
  }
  return applyLinePrefix(text, start, end, '## ')
}

export function summarizeDraftMetrics(text: string): MarkdownDraftMetrics {
  if (text.length === 0) {
    return { lines: 0, chars: 0 }
  }
  let lines = 1
  for (let i = 0; i < text.length; i++) {
    if (text.charCodeAt(i) === 10) {
      lines += 1
    }
  }
  return { lines: lines, chars: text.length }
}

export function extractDraftPreviewLine(text: string, maxChars: number = 56): string {
  const trimmed = text.trim()
  if (trimmed.length === 0) {
    return ''
  }
  const singleLine = trimmed.replace(/\s+/g, ' ')
  if (singleLine.length <= maxChars) {
    return singleLine
  }
  return `${singleLine.slice(0, Math.max(1, maxChars - 1))}…`
}
