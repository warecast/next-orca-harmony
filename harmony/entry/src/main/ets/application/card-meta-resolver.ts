import { getCardMetaRows } from './card-meta-host-slots'
import type {
  CardMetaField,
  CardMetaRowSlots,
  CardMetaSlotTarget,
  CardMetaSlotToken,
  CardMetaSlotsConfig,
  CardMetaValues,
  CompactCardMetaSummary,
  ResolvedCardMetaRows,
  ResolvedCardMetaSlots
} from './card-meta-slots-types'

const KNOWN_AGENT_PREFIXES: readonly string[] = [
  'claude',
  'codex',
  'antigravity',
  'agy',
  'gemini',
  'opencode',
  'cursor',
  'aider',
  'copilot',
  'qoder',
  'amp',
  'droid'
]

export function stripAgentPrefixFromTitle(title: string, agentName?: string): string {
  const trimmed = title.trim()
  if (!trimmed) {
    return ''
  }
  const candidates: string[] = []
  const cleanAgent = (agentName ?? '').trim().toLowerCase()
  if (cleanAgent.length > 0) {
    candidates.push(cleanAgent)
  }
  for (let i = 0; i < KNOWN_AGENT_PREFIXES.length; i++) {
    if (!candidates.includes(KNOWN_AGENT_PREFIXES[i])) {
      candidates.push(KNOWN_AGENT_PREFIXES[i])
    }
  }
  const bracketMatch = /^\[([^\]]+)\]\s*(.+)$/.exec(trimmed)
  if (bracketMatch) {
    const head = bracketMatch[1].trim().toLowerCase()
    if (candidates.includes(head) && bracketMatch[2].trim().length > 0) {
      return bracketMatch[2].trim()
    }
  }
  const sepMatch = /^([^:：|·—-]+?)\s*(?:[:：|·—-])\s*(.+)$/.exec(trimmed)
  if (sepMatch) {
    const head = sepMatch[1].trim().toLowerCase()
    if (candidates.includes(head) && sepMatch[2].trim().length > 0) {
      return sepMatch[2].trim()
    }
  }
  return trimmed
}

function formatPrLabel(raw: string): string {
  const trimmed = raw.trim()
  if (!trimmed) {
    return ''
  }
  return trimmed.startsWith('PR') || trimmed.startsWith('#') ? trimmed : `#${trimmed}`
}

function extractBaseDirName(rawPath: string): string {
  const clean = rawPath.trim().replace(/[\\/]+$/, '')
  if (!clean) {
    return ''
  }
  const parts = clean.split(/[\\/]/)
  // oxlint-disable-next-line unicorn/prefer-at -- ArkTS targets pre-ES2022 without Array.prototype.at.
  return parts[parts.length - 1] ?? ''
}

function textToken(field: CardMetaField, raw: string): CardMetaSlotToken | null {
  const text = raw.trim()
  return text.length > 0 ? { field, kind: 'text', text, statusState: '', solid: false } : null
}

function formatTagValue(tags: string[] | undefined): string {
  if (!tags || tags.length === 0) {
    return ''
  }
  const cleanTags: string[] = []
  for (let i = 0; i < tags.length; i++) {
    const tag = tags[i].trim()
    if (tag.length > 0) {
      cleanTags.push(tag)
    }
  }
  return cleanTags.join(' · ')
}

function tokenForField(field: CardMetaField, values: CardMetaValues): CardMetaSlotToken | null {
  if (field === 'host') {
    return textToken('host', values.host ?? '')
  }
  if (field === 'cwd') {
    return textToken('cwd', values.cwd ?? '')
  }
  if (field === 'workspace') {
    return textToken('workspace', (values.workspace ?? '').trim() || (values.repo ?? ''))
  }
  if (field === 'repo') {
    return textToken('repo', (values.repo ?? '').trim() || (values.workspace ?? ''))
  }
  if (field === 'directory') {
    const dir =
      (values.directory ?? '').trim() ||
      extractBaseDirName(values.path ?? '') ||
      extractBaseDirName(values.cwd ?? '')
    return textToken('directory', dir)
  }
  if (field === 'path') {
    return textToken('path', (values.path ?? '').trim() || (values.cwd ?? ''))
  }
  if (field === 'tab') {
    return textToken('tab', values.tab ?? '')
  }
  if (field === 'pane') {
    return textToken('pane', values.pane ?? '')
  }
  if (field === 'agent') {
    return textToken('agent', values.agent ?? '')
  }
  if (field === 'terminal_title') {
    return textToken('terminal_title', values.terminalTitle ?? '')
  }
  if (field === 'clean_title') {
    return textToken(
      'clean_title',
      stripAgentPrefixFromTitle((values.terminalTitle ?? '').trim(), values.agent)
    )
  }
  if (field === 'backend') {
    return textToken('backend', values.backend ?? '')
  }
  if (field === 'preset') {
    return textToken('preset', values.preset ?? '')
  }
  if (field === 'tag') {
    return textToken('tag', formatTagValue(values.tags))
  }
  if (field === 'worktree') {
    return textToken('worktree', values.worktree ?? '')
  }
  if (field === 'diff') {
    const count = values.diffCount
    return typeof count === 'number' && Number.isFinite(count) && count > 0
      ? textToken('diff', `${Math.round(count)}Δ`)
      : null
  }
  if (field === 'changes') {
    const hasAdd = typeof values.additions === 'number' && Number.isFinite(values.additions)
    const hasDel = typeof values.deletions === 'number' && Number.isFinite(values.deletions)
    if (hasAdd || hasDel) {
      const additions = Math.max(0, Math.round(values.additions ?? 0))
      const deletions = Math.max(0, Math.round(values.deletions ?? 0))
      if (additions === 0 && deletions === 0) {
        return null
      }
      return {
        field: 'changes',
        kind: 'changes',
        text: `+${additions} -${deletions}`,
        statusState: '',
        solid: false,
        additions,
        deletions
      }
    }
    const count = values.diffCount
    return typeof count === 'number' && Number.isFinite(count) && count > 0
      ? textToken('changes', `${Math.round(count)}Δ`)
      : null
  }
  if (field === 'pr') {
    return textToken('pr', formatPrLabel(values.pr ?? ''))
  }
  const statusLabel = (values.statusLabel ?? '').trim()
  if (statusLabel.length === 0) {
    return null
  }
  return {
    field: field === 'status_badge' ? 'status_badge' : 'status',
    kind: 'status',
    text: statusLabel,
    statusState: (values.statusState ?? '').trim(),
    solid: values.statusSolid === true
  }
}

function resolveSideTokens(
  fields: CardMetaField[],
  values: CardMetaValues,
  isMultiRow: boolean
): CardMetaSlotToken[] {
  const out: CardMetaSlotToken[] = []
  for (let i = 0; i < fields.length; i++) {
    const field = fields[i]
    const rawToken = tokenForField(field, values)
    if (rawToken !== null) {
      if (isMultiRow && field === 'status') {
        out.push({
          field: rawToken.field,
          kind: 'status_text',
          text: rawToken.text,
          statusState: rawToken.statusState,
          solid: rawToken.solid
        })
      } else {
        out.push(rawToken)
      }
    }
  }
  return out
}

function resolveRowTokens(
  row: CardMetaRowSlots,
  values: CardMetaValues,
  isMultiRow: boolean
): ResolvedCardMetaSlots {
  const left = resolveSideTokens(row.left, values, isMultiRow)
  const right = resolveSideTokens(row.right, values, isMultiRow)
  if (values.avatarShowsAgentIcon === true && left.length + right.length > 1) {
    return {
      left: left.filter((tk: CardMetaSlotToken) => tk.field !== 'agent'),
      right: right.filter((tk: CardMetaSlotToken) => tk.field !== 'agent')
    }
  }
  return { left, right }
}

export function resolveCardMetaSlotTokens(
  config: CardMetaSlotsConfig,
  values: CardMetaValues
): ResolvedCardMetaSlots {
  return resolveRowTokens({ left: config.left, right: config.right }, values, false)
}

export function resolveCardMetaRows(
  config: CardMetaSlotsConfig,
  values: CardMetaValues
): ResolvedCardMetaRows {
  const rows = getCardMetaRows(config)
  return [
    resolveRowTokens(rows[0], values, true),
    resolveRowTokens(rows[1], values, true),
    resolveRowTokens(rows[2], values, true)
  ]
}

export function summarizeCardMetaSlots(
  config: CardMetaSlotsConfig,
  values: CardMetaValues
): CompactCardMetaSummary {
  const resolved = resolveCardMetaSlotTokens(config, values)
  const leftTexts: string[] = []
  const rightTexts: string[] = []
  let statusSide: CardMetaSlotTarget = 'hidden'
  let statusLabel = ''
  let statusState = ''
  let statusSolid = false

  const visit = (tokens: CardMetaSlotToken[], side: 'left' | 'right', texts: string[]): void => {
    for (let i = 0; i < tokens.length; i++) {
      const tk = tokens[i]
      if (tk.kind === 'status' || tk.kind === 'status_text') {
        statusSide = side
        statusLabel = tk.text
        statusState = tk.statusState
        statusSolid = tk.solid
      } else if (tk.text.length > 0) {
        texts.push(tk.text)
      }
    }
  }
  visit(resolved.left, 'left', leftTexts)
  visit(resolved.right, 'right', rightTexts)

  return {
    leftText: leftTexts.join(' · '),
    rightText: rightTexts.join(' · '),
    statusSide,
    statusLabel,
    statusState,
    statusSolid
  }
}
