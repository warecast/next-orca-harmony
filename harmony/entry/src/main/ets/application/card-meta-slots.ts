export type CardMetaField = 'host' | 'cwd' | 'status' | 'worktree' | 'diff' | 'pr'
export type CardMetaSlotTarget = 'left' | 'right' | 'hidden'

export type CardMetaSlotsConfig = {
  left: CardMetaField[]
  right: CardMetaField[]
}

export const ALL_CARD_META_FIELDS: readonly CardMetaField[] = [
  'host',
  'cwd',
  'status',
  'worktree',
  'diff',
  'pr'
]

export const DEFAULT_CARD_META_SLOTS: CardMetaSlotsConfig = {
  left: ['cwd', 'host'],
  right: ['status', 'pr']
}

export type CardMetaValues = {
  host?: string
  cwd?: string
  statusLabel?: string
  statusState?: string
  statusSolid?: boolean
  worktree?: string
  diffCount?: number
  pr?: string
}

export type CardMetaSlotToken = {
  field: CardMetaField
  kind: 'text' | 'status'
  text: string
  statusState: string
  solid: boolean
}

export type ResolvedCardMetaSlots = {
  left: CardMetaSlotToken[]
  right: CardMetaSlotToken[]
}

export type CompactCardMetaSummary = {
  leftText: string
  rightText: string
  statusSide: CardMetaSlotTarget
  statusLabel: string
  statusState: string
  statusSolid: boolean
}

export function isCardMetaField(value: string): value is CardMetaField {
  return (
    value === 'host' ||
    value === 'cwd' ||
    value === 'status' ||
    value === 'worktree' ||
    value === 'diff' ||
    value === 'pr'
  )
}

export function cloneCardMetaSlots(config: CardMetaSlotsConfig): CardMetaSlotsConfig {
  return {
    left: config.left.slice(),
    right: config.right.slice()
  }
}

export function cardMetaSlotsKey(config: CardMetaSlotsConfig): string {
  return `${config.left.join(',')}|${config.right.join(',')}`
}

export function defaultCardMetaSlots(): CardMetaSlotsConfig {
  return {
    left: DEFAULT_CARD_META_SLOTS.left.slice(),
    right: DEFAULT_CARD_META_SLOTS.right.slice()
  }
}

export function normalizeCardMetaSlots(raw: object | undefined | null): CardMetaSlotsConfig {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    return defaultCardMetaSlots()
  }
  // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: verified non-null non-array plain object above.
  const rec = raw as Record<string, object>
  const leftRaw = rec['left']
  const rightRaw = rec['right']
  if (!Array.isArray(leftRaw) && !Array.isArray(rightRaw)) {
    return defaultCardMetaSlots()
  }
  const seen = new Set<string>()
  const left: CardMetaField[] = []
  const right: CardMetaField[] = []
  if (Array.isArray(leftRaw)) {
    for (let i = 0; i < leftRaw.length; i++) {
      const item: string | number | boolean | object | null | undefined = leftRaw[i]
      if (typeof item === 'string' && isCardMetaField(item) && !seen.has(item)) {
        seen.add(item)
        left.push(item)
      }
    }
  }
  if (Array.isArray(rightRaw)) {
    for (let i = 0; i < rightRaw.length; i++) {
      const item: string | number | boolean | object | null | undefined = rightRaw[i]
      if (typeof item === 'string' && isCardMetaField(item) && !seen.has(item)) {
        seen.add(item)
        right.push(item)
      }
    }
  }
  return { left, right }
}

export function getCardMetaFieldSlot(
  config: CardMetaSlotsConfig,
  field: CardMetaField
): CardMetaSlotTarget {
  if (config.left.includes(field)) {
    return 'left'
  }
  if (config.right.includes(field)) {
    return 'right'
  }
  return 'hidden'
}

export function assignCardMetaFieldSlot(
  config: CardMetaSlotsConfig,
  field: CardMetaField,
  target: CardMetaSlotTarget
): CardMetaSlotsConfig {
  const left = config.left.filter((item: CardMetaField) => item !== field)
  const right = config.right.filter((item: CardMetaField) => item !== field)
  if (target === 'left') {
    left.push(field)
  } else if (target === 'right') {
    right.push(field)
  }
  return { left, right }
}

function formatPrLabel(raw: string): string {
  const trimmed = raw.trim()
  if (!trimmed) {
    return ''
  }
  if (trimmed.startsWith('PR') || trimmed.startsWith('#')) {
    return trimmed
  }
  return `#${trimmed}`
}

function tokenForField(field: CardMetaField, values: CardMetaValues): CardMetaSlotToken | null {
  if (field === 'host') {
    const text = (values.host ?? '').trim()
    return text.length > 0
      ? { field: 'host', kind: 'text', text, statusState: '', solid: false }
      : null
  }
  if (field === 'cwd') {
    const text = (values.cwd ?? '').trim()
    return text.length > 0
      ? { field: 'cwd', kind: 'text', text, statusState: '', solid: false }
      : null
  }
  if (field === 'worktree') {
    const text = (values.worktree ?? '').trim()
    return text.length > 0
      ? { field: 'worktree', kind: 'text', text, statusState: '', solid: false }
      : null
  }
  if (field === 'diff') {
    const count = values.diffCount
    if (typeof count !== 'number' || !Number.isFinite(count) || count <= 0) {
      return null
    }
    return {
      field: 'diff',
      kind: 'text',
      text: `${Math.round(count)}Δ`,
      statusState: '',
      solid: false
    }
  }
  if (field === 'pr') {
    const prText = formatPrLabel(values.pr ?? '')
    return prText.length > 0
      ? { field: 'pr', kind: 'text', text: prText, statusState: '', solid: false }
      : null
  }
  const statusLabel = (values.statusLabel ?? '').trim()
  const statusState = (values.statusState ?? '').trim()
  if (statusLabel.length === 0) {
    return null
  }
  return {
    field: 'status',
    kind: 'status',
    text: statusLabel,
    statusState,
    solid: values.statusSolid === true
  }
}

export function resolveCardMetaSlotTokens(
  config: CardMetaSlotsConfig,
  values: CardMetaValues
): ResolvedCardMetaSlots {
  const left: CardMetaSlotToken[] = []
  for (let i = 0; i < config.left.length; i++) {
    const token = tokenForField(config.left[i], values)
    if (token !== null) {
      left.push(token)
    }
  }
  const right: CardMetaSlotToken[] = []
  for (let i = 0; i < config.right.length; i++) {
    const token = tokenForField(config.right[i], values)
    if (token !== null) {
      right.push(token)
    }
  }
  return { left, right }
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

  for (let i = 0; i < resolved.left.length; i++) {
    const tk = resolved.left[i]
    if (tk.kind === 'status') {
      statusSide = 'left'
      statusLabel = tk.text
      statusState = tk.statusState
      statusSolid = tk.solid
    } else if (tk.text.length > 0) {
      leftTexts.push(tk.text)
    }
  }
  for (let i = 0; i < resolved.right.length; i++) {
    const tk = resolved.right[i]
    if (tk.kind === 'status') {
      statusSide = 'right'
      statusLabel = tk.text
      statusState = tk.statusState
      statusSolid = tk.solid
    } else if (tk.text.length > 0) {
      rightTexts.push(tk.text)
    }
  }

  return {
    leftText: leftTexts.join(' · '),
    rightText: rightTexts.join(' · '),
    statusSide,
    statusLabel,
    statusState,
    statusSolid
  }
}
