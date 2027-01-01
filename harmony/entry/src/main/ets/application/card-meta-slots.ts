import { getCardMetaRows } from './card-meta-host-slots'
import { cloneCardMetaSlots, defaultCardMetaRows } from './card-meta-slots-types'
import type {
  CardMetaField,
  CardMetaRowIndex,
  CardMetaRowsTuple,
  CardMetaSlotTarget,
  CardMetaSlotsConfig
} from './card-meta-slots-types'

export {
  ALL_CARD_META_FIELDS,
  CARD_META_FIELD_CATALOG,
  DEFAULT_CARD_META_ROWS,
  DEFAULT_CARD_META_SLOTS,
  EXTENDED_CARD_META_FIELDS,
  cardMetaSlotsKey,
  cloneCardMetaSlots,
  defaultCardMetaHostSlots,
  defaultCardMetaRows,
  defaultCardMetaSlots,
  defaultCardMetaSlotsV2,
  isCardMetaField
} from './card-meta-slots-types'
export type {
  CardMetaField,
  CardMetaFieldCategory,
  CardMetaFieldSpec,
  CardMetaHostSlotsMap,
  CardMetaRowIndex,
  CardMetaRowSlots,
  CardMetaRowsTuple,
  CardMetaSlotTarget,
  CardMetaSlotToken,
  CardMetaSlotsConfig,
  CardMetaValues,
  CompactCardMetaSummary,
  ResolvedCardMetaRows,
  ResolvedCardMetaSlots
} from './card-meta-slots-types'
export {
  applyCardMetaSlotsToAllHosts,
  clearCardMetaSlotsHostOverride,
  getCardMetaRows,
  migrateCardMetaSlotsToRows,
  normalizeCardMetaHostSlots,
  normalizeCardMetaSlots,
  resolveCardMetaSlotsForHost,
  setCardMetaSlotsForHost
} from './card-meta-host-slots'
export {
  resolveCardMetaRows,
  resolveCardMetaSlotTokens,
  stripAgentPrefixFromTitle,
  summarizeCardMetaSlots
} from './card-meta-resolver'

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
  if (config.rows) {
    for (let r = 0; r < 3; r++) {
      if (config.rows[r].left.includes(field)) {
        return 'left'
      }
      if (config.rows[r].right.includes(field)) {
        return 'right'
      }
    }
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
  if (!config.rows) {
    return { left, right }
  }
  const rows: CardMetaRowsTuple = [
    {
      left: config.rows[0].left.filter((item: CardMetaField) => item !== field),
      right: config.rows[0].right.filter((item: CardMetaField) => item !== field)
    },
    {
      left: left.slice(),
      right: right.slice()
    },
    {
      left: config.rows[2].left.filter((item: CardMetaField) => item !== field),
      right: config.rows[2].right.filter((item: CardMetaField) => item !== field)
    }
  ]
  return { left, right, rows }
}

export function removeCardMetaRowField(
  config: CardMetaSlotsConfig,
  field: CardMetaField
): CardMetaSlotsConfig {
  const baseRows = getCardMetaRows(config)
  const rows: CardMetaRowsTuple = [
    {
      left: baseRows[0].left.filter((item: CardMetaField) => item !== field),
      right: baseRows[0].right.filter((item: CardMetaField) => item !== field)
    },
    {
      left: baseRows[1].left.filter((item: CardMetaField) => item !== field),
      right: baseRows[1].right.filter((item: CardMetaField) => item !== field)
    },
    {
      left: baseRows[2].left.filter((item: CardMetaField) => item !== field),
      right: baseRows[2].right.filter((item: CardMetaField) => item !== field)
    }
  ]
  return {
    left: rows[1].left.slice(),
    right: rows[1].right.slice(),
    rows
  }
}

export function assignCardMetaRowField(
  config: CardMetaSlotsConfig,
  rowIndex: CardMetaRowIndex,
  side: 'left' | 'right',
  field: CardMetaField
): CardMetaSlotsConfig {
  const cleaned = removeCardMetaRowField(config, field)
  const rows: CardMetaRowsTuple = cleaned.rows ?? defaultCardMetaRows()
  if (side === 'left') {
    rows[rowIndex].left.push(field)
  } else {
    rows[rowIndex].right.push(field)
  }
  return {
    left: rows[1].left.slice(),
    right: rows[1].right.slice(),
    rows
  }
}

export function moveCardMetaRowField(
  config: CardMetaSlotsConfig,
  rowIndex: CardMetaRowIndex,
  side: 'left' | 'right',
  field: CardMetaField,
  delta: -1 | 1
): CardMetaSlotsConfig {
  const baseRows = getCardMetaRows(config)
  const list = side === 'left' ? baseRows[rowIndex].left : baseRows[rowIndex].right
  const idx = list.indexOf(field)
  if (idx === -1) {
    return cloneCardMetaSlots(config)
  }
  const nextIdx = idx + delta
  if (nextIdx < 0 || nextIdx >= list.length) {
    return cloneCardMetaSlots(config)
  }
  const tmp = list[idx]
  list[idx] = list[nextIdx]
  list[nextIdx] = tmp
  return {
    left: baseRows[1].left.slice(),
    right: baseRows[1].right.slice(),
    rows: baseRows
  }
}

export function findCardMetaFieldLocation(
  config: CardMetaSlotsConfig,
  field: CardMetaField
): { rowIndex: CardMetaRowIndex; side: 'left' | 'right'; index: number } | null {
  const rows = getCardMetaRows(config)
  for (let r = 0; r < 3; r++) {
    // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: loop bounds restrict r to 0 | 1 | 2.
    const rowIndex = r as CardMetaRowIndex
    const leftIdx = rows[r].left.indexOf(field)
    if (leftIdx !== -1) {
      return { rowIndex, side: 'left', index: leftIdx }
    }
    const rightIdx = rows[r].right.indexOf(field)
    if (rightIdx !== -1) {
      return { rowIndex, side: 'right', index: rightIdx }
    }
  }
  return null
}
