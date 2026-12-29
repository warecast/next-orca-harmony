import { decodeHtmlEntities } from '../text/html-entities'

// Code spans stand aside as numbered placeholders, so marks around them still pair. Built at runtime:
// a literal control or private-use character in source is rewritten raw by the formatter and bundler.
const OPEN = String.fromCharCode(1)
const CLOSE = String.fromCharCode(2)
const PLACEHOLDER = new RegExp(`${OPEN}(\\d+)${CLOSE}`, 'g')
const DELIMITERS = new RegExp(`[${OPEN}${CLOSE}]`, 'g')

/** One line of Markdown as plain words: no `**`, `#`, list marks, code ticks, tilde fences or link
 *  syntax. Visible HTML entities decode once; code spans keep their contents as written. */
export function markdownPlainLine(line: string): string {
  const spans: string[] = []
  // The delimiters are dropped from the input first, so only real code spans become placeholders.
  const stripped = line
    .replace(DELIMITERS, '')
    .replace(/`([^`]*)`/g, (_, code: string) => `${OPEN}${spans.push(code) - 1}${CLOSE}`)
    .trim()
    .replace(/^(~{3,})[a-zA-Z0-9_+-]*\s+([\s\S]*?)\s+\1$/, '$2')
    .replace(/^~{3,}[a-zA-Z0-9_+-]*(?:\s+|$)/, '')
    .replace(/\s+~{3,}$/, '')
    .replace(/^(#{1,6}|>|[-*+]|\d+[.)])(?:\s+|$)/, '')
    .replace(/!?\[([^\]]*)\]\([^)]*\)/g, '$1')
    .replace(/(\*\*|__)(.+?)\1/g, '$2')
    .replace(/(^|[^\w*])[*_]([^*_\s][^*_]*?)[*_](?=[^\w*]|$)/g, '$1$2')
  return decodeHtmlEntities(stripped)
    .replace(PLACEHOLDER, (_, index: string) => spans[Number(index)] ?? '')
    .trim()
}
