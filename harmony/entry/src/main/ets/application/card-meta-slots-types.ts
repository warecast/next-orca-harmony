export type CardMetaField =
  | 'host'
  | 'cwd'
  | 'status'
  | 'worktree'
  | 'diff'
  | 'pr'
  | 'workspace'
  | 'repo'
  | 'directory'
  | 'path'
  | 'tab'
  | 'pane'
  | 'agent'
  | 'clean_title'
  | 'terminal_title'
  | 'backend'
  | 'preset'
  | 'status_badge'
  | 'changes'
  | 'tag'

export type CardMetaSlotTarget = 'left' | 'right' | 'hidden'
export type CardMetaRowIndex = 0 | 1 | 2
export type CardMetaFieldCategory = 'core' | 'terminal' | 'tag'

export type CardMetaRowSlots = {
  left: CardMetaField[]
  right: CardMetaField[]
}

export type CardMetaRowsTuple = [CardMetaRowSlots, CardMetaRowSlots, CardMetaRowSlots]

export type CardMetaSlotsConfig = {
  left: CardMetaField[]
  right: CardMetaField[]
  rows?: CardMetaRowsTuple
}

export type CardMetaHostSlotsMap = {
  defaultConfig: CardMetaSlotsConfig
  byHost: Record<string, CardMetaSlotsConfig>
}

export type CardMetaFieldSpec = {
  field: CardMetaField
  category: CardMetaFieldCategory
}

export const ALL_CARD_META_FIELDS: readonly CardMetaField[] = [
  'host',
  'cwd',
  'status',
  'worktree',
  'diff',
  'pr'
]

export const EXTENDED_CARD_META_FIELDS: readonly CardMetaField[] = [
  'clean_title',
  'terminal_title',
  'host',
  'workspace',
  'repo',
  'directory',
  'path',
  'cwd',
  'worktree',
  'tab',
  'pane',
  'agent',
  'backend',
  'preset',
  'changes',
  'diff',
  'pr',
  'status',
  'status_badge',
  'tag'
]

export const CARD_META_FIELD_CATALOG: readonly CardMetaFieldSpec[] = [
  { field: 'clean_title', category: 'core' },
  { field: 'workspace', category: 'core' },
  { field: 'repo', category: 'core' },
  { field: 'host', category: 'core' },
  { field: 'cwd', category: 'core' },
  { field: 'directory', category: 'core' },
  { field: 'path', category: 'core' },
  { field: 'worktree', category: 'core' },
  { field: 'changes', category: 'core' },
  { field: 'diff', category: 'core' },
  { field: 'pr', category: 'core' },
  { field: 'status', category: 'core' },
  { field: 'status_badge', category: 'core' },
  { field: 'tab', category: 'terminal' },
  { field: 'pane', category: 'terminal' },
  { field: 'agent', category: 'terminal' },
  { field: 'terminal_title', category: 'terminal' },
  { field: 'backend', category: 'terminal' },
  { field: 'preset', category: 'terminal' },
  { field: 'tag', category: 'tag' }
]

export const DEFAULT_CARD_META_SLOTS: CardMetaSlotsConfig = {
  left: ['cwd', 'host'],
  right: ['status', 'pr']
}

export const DEFAULT_CARD_META_ROWS: CardMetaRowsTuple = [
  { left: ['clean_title'], right: ['host'] },
  { left: ['cwd', 'worktree'], right: ['changes', 'status'] },
  { left: [], right: [] }
]

export type CardMetaValues = {
  host?: string
  cwd?: string
  statusLabel?: string
  statusState?: string
  statusSolid?: boolean
  worktree?: string
  diffCount?: number
  pr?: string
  workspace?: string
  repo?: string
  directory?: string
  path?: string
  tab?: string
  pane?: string
  agent?: string
  terminalTitle?: string
  backend?: string
  preset?: string
  additions?: number
  deletions?: number
  tags?: string[]
  avatarShowsAgentIcon?: boolean
}

export type CardMetaSlotToken = {
  field: CardMetaField
  kind: 'text' | 'status' | 'status_text' | 'changes'
  text: string
  statusState: string
  solid: boolean
  additions?: number
  deletions?: number
}

export type ResolvedCardMetaSlots = {
  left: CardMetaSlotToken[]
  right: CardMetaSlotToken[]
}

export type ResolvedCardMetaRows = [
  ResolvedCardMetaSlots,
  ResolvedCardMetaSlots,
  ResolvedCardMetaSlots
]

export type CompactCardMetaSummary = {
  leftText: string
  rightText: string
  statusSide: CardMetaSlotTarget
  statusLabel: string
  statusState: string
  statusSolid: boolean
}

const KNOWN_CARD_META_FIELDS: ReadonlySet<string> = new Set<string>(EXTENDED_CARD_META_FIELDS)

export function isCardMetaField(value: string): value is CardMetaField {
  return KNOWN_CARD_META_FIELDS.has(value)
}

export function cloneRowSlots(row: CardMetaRowSlots): CardMetaRowSlots {
  return {
    left: row.left.slice(),
    right: row.right.slice()
  }
}

export function defaultCardMetaRows(): CardMetaRowsTuple {
  return [
    cloneRowSlots(DEFAULT_CARD_META_ROWS[0]),
    cloneRowSlots(DEFAULT_CARD_META_ROWS[1]),
    cloneRowSlots(DEFAULT_CARD_META_ROWS[2])
  ]
}

export function cloneCardMetaSlots(config: CardMetaSlotsConfig): CardMetaSlotsConfig {
  const out: CardMetaSlotsConfig = {
    left: config.left.slice(),
    right: config.right.slice()
  }
  if (config.rows) {
    out.rows = [
      cloneRowSlots(config.rows[0]),
      cloneRowSlots(config.rows[1]),
      cloneRowSlots(config.rows[2])
    ]
  }
  return out
}

export function cardMetaSlotsKey(config: CardMetaSlotsConfig): string {
  const base = `${config.left.join(',')}|${config.right.join(',')}`
  if (!config.rows) {
    return base
  }
  const r0 = `${config.rows[0].left.join(',')}:${config.rows[0].right.join(',')}`
  const r1 = `${config.rows[1].left.join(',')}:${config.rows[1].right.join(',')}`
  const r2 = `${config.rows[2].left.join(',')}:${config.rows[2].right.join(',')}`
  return `${base}#${r0};${r1};${r2}`
}

export function defaultCardMetaSlots(): CardMetaSlotsConfig {
  return {
    left: DEFAULT_CARD_META_SLOTS.left.slice(),
    right: DEFAULT_CARD_META_SLOTS.right.slice()
  }
}

export function defaultCardMetaSlotsV2(): CardMetaSlotsConfig {
  const rows = defaultCardMetaRows()
  return {
    left: rows[1].left.slice(),
    right: rows[1].right.slice(),
    rows
  }
}

export function defaultCardMetaHostSlots(): CardMetaHostSlotsMap {
  return {
    defaultConfig: defaultCardMetaSlotsV2(),
    byHost: {}
  }
}
