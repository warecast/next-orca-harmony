// Hide streaming previews once the matching transcript row arrives, using normalized whitespace matching.

const WHITESPACE_COLLAPSE_NEEDED = /[^\S ]| {2}/

function collapseWhitespace(value: string): string {
  return WHITESPACE_COLLAPSE_NEEDED.test(value) ? value.replace(/\s+/g, ' ').trim() : value.trim()
}

export type ChatStreamingRowSummary = {
  role: string
  text: string
  pending?: boolean
  hasTools?: boolean
}

// Match status-normalized or single-line previews; only extend an active trailing reply, never one closed by tools or user turns.
function replyCoversPreview(
  rowText: string,
  preview: string,
  allowExtendingPrefix: boolean
): boolean {
  const trimmedRow = rowText.trim()
  if (!trimmedRow) {
    return false
  }
  if (trimmedRow.includes(preview)) {
    return true
  }
  if (allowExtendingPrefix && preview.startsWith(trimmedRow)) {
    return true
  }
  const normalizedRow = collapseWhitespace(trimmedRow)
  const normalizedPreview = collapseWhitespace(preview)
  if (!normalizedPreview) {
    return true
  }
  if (normalizedRow.includes(normalizedPreview)) {
    return true
  }
  if (allowExtendingPrefix && normalizedPreview.startsWith(normalizedRow)) {
    return true
  }
  return false
}

export function deriveChatStreamingPreview(
  rows: readonly ChatStreamingRowSummary[],
  previewText: string,
  working: boolean,
  previewIsToolOutput: boolean
): string {
  if (!working || previewIsToolOutput) {
    return ''
  }
  const text = previewText.trim()
  if (!text) {
    return ''
  }
  let isLatestNonPending = true
  for (let i = rows.length - 1; i >= 0; i--) {
    const row = rows[i]
    if (!row || row.pending) {
      continue
    }
    if (row.role === 'user') {
      return text
    }
    if (row.role === 'assistant') {
      const trimmed = row.text.trim()
      if (trimmed.length > 0) {
        const allowExtending = isLatestNonPending && !row.hasTools
        return replyCoversPreview(trimmed, text, allowExtending) ? '' : text
      }
    }
    isLatestNonPending = false
  }
  return text
}
