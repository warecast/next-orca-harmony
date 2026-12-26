import { parseInlineMarkdown } from './markdown-inline'
import type { MdInlineSpanKind, MdListItem } from './markdown-inline'

export type MdSelectableListSpanKind = MdInlineSpanKind | 'marker'

export type MdSelectableListSpan = {
  kind: MdSelectableListSpanKind
  text: string
  url: string
  bold?: boolean
  orderedMarker?: boolean
}

export type MdSelectableListModel = {
  spans: MdSelectableListSpan[]
  plainText: string
}

export function buildSelectableListModel(listItems: readonly MdListItem[]): MdSelectableListModel {
  const spans: MdSelectableListSpan[] = []
  let plainText = ''
  for (let i = 0; i < listItems.length; i++) {
    const item = listItems[i]
    if (i > 0) {
      spans.push({ kind: 'text', text: '\n', url: '' })
      plainText += '\n'
    }
    if (item.indent > 0) {
      const indentPrefix = '  '.repeat(item.indent)
      spans.push({ kind: 'text', text: indentPrefix, url: '' })
      plainText += indentPrefix
    }
    const markerText = `${item.marker} `
    spans.push({ kind: 'marker', text: markerText, url: '', orderedMarker: item.ordered })
    plainText += markerText
    const itemSpans = parseInlineMarkdown(item.text)
    for (let s = 0; s < itemSpans.length; s++) {
      const span = itemSpans[s]
      spans.push({
        kind: span.kind,
        text: span.text,
        url: span.url,
        bold: span.bold
      })
      plainText += span.text
    }
  }
  return { spans, plainText }
}
