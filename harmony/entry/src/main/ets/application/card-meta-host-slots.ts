import {
  cloneCardMetaSlots,
  cloneRowSlots,
  defaultCardMetaHostSlots,
  defaultCardMetaRows,
  defaultCardMetaSlots,
  isCardMetaField
} from './card-meta-slots-types'
import type {
  CardMetaField,
  CardMetaHostSlotsMap,
  CardMetaRowSlots,
  CardMetaRowsTuple,
  CardMetaSlotsConfig
} from './card-meta-slots-types'

function readFieldArray(
  raw: object | string | number | boolean | null | undefined,
  seen: Set<string>
): CardMetaField[] {
  const out: CardMetaField[] = []
  if (!Array.isArray(raw)) {
    return out
  }
  for (let i = 0; i < raw.length; i++) {
    const item: string | number | boolean | object | null | undefined = raw[i]
    if (typeof item === 'string' && isCardMetaField(item) && !seen.has(item)) {
      seen.add(item)
      out.push(item)
    }
  }
  return out
}

function normalizeRowsRaw(
  rawRows: object | string | number | boolean | null | undefined
): CardMetaRowsTuple | undefined {
  if (!Array.isArray(rawRows)) {
    return undefined
  }
  const seen = new Set<string>()
  const result: CardMetaRowSlots[] = []
  for (let r = 0; r < 3; r++) {
    const entry = rawRows[r]
    if (entry && typeof entry === 'object' && !Array.isArray(entry)) {
      // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: verified non-null non-array plain object above.
      const rec = entry as Record<string, object | string | number | boolean | null | undefined>
      const left = readFieldArray(rec['left'], seen)
      const right = readFieldArray(rec['right'], seen)
      result.push({ left, right })
    } else {
      result.push({ left: [], right: [] })
    }
  }
  return [result[0], result[1], result[2]]
}

export function normalizeCardMetaSlots(raw: object | undefined | null): CardMetaSlotsConfig {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    return defaultCardMetaSlots()
  }
  // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: verified non-null non-array plain object above.
  const rec = raw as Record<string, object>
  const normalizedRows = normalizeRowsRaw(rec['rows'])
  if (normalizedRows) {
    return {
      left: normalizedRows[1].left.slice(),
      right: normalizedRows[1].right.slice(),
      rows: normalizedRows
    }
  }
  const leftRaw = rec['left']
  const rightRaw = rec['right']
  if (!Array.isArray(leftRaw) && !Array.isArray(rightRaw)) {
    return defaultCardMetaSlots()
  }
  const seen = new Set<string>()
  const left = readFieldArray(leftRaw, seen)
  const right = readFieldArray(rightRaw, seen)
  return { left, right }
}

export function migrateCardMetaSlotsToRows(config: CardMetaSlotsConfig): CardMetaSlotsConfig {
  if (config.rows) {
    return cloneCardMetaSlots(config)
  }
  const seen = new Set<string>()
  const row1Left = readFieldArray(config.left, seen)
  const row1Right = readFieldArray(config.right, seen)
  const row0Left: CardMetaField[] = seen.has('clean_title') ? [] : ['clean_title']
  const rows: CardMetaRowsTuple = [
    { left: row0Left, right: [] },
    { left: row1Left, right: row1Right },
    { left: [], right: [] }
  ]
  return {
    left: row1Left.slice(),
    right: row1Right.slice(),
    rows
  }
}

export function getCardMetaRows(config: CardMetaSlotsConfig): CardMetaRowsTuple {
  if (config.rows) {
    return [
      cloneRowSlots(config.rows[0]),
      cloneRowSlots(config.rows[1]),
      cloneRowSlots(config.rows[2])
    ]
  }
  return migrateCardMetaSlotsToRows(config).rows ?? defaultCardMetaRows()
}

export function normalizeCardMetaHostSlots(raw: object | undefined | null): CardMetaHostSlotsMap {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    return defaultCardMetaHostSlots()
  }
  // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: verified non-null non-array plain object above.
  const rec = raw as Record<string, object>
  const defaultRaw = rec['defaultConfig']
  const defaultConfig =
    defaultRaw && typeof defaultRaw === 'object' && !Array.isArray(defaultRaw)
      ? migrateCardMetaSlotsToRows(normalizeCardMetaSlots(defaultRaw))
      : migrateCardMetaSlotsToRows(normalizeCardMetaSlots(raw))
  const byHost: Record<string, CardMetaSlotsConfig> = {}
  const byHostRaw = rec['byHost']
  if (byHostRaw && typeof byHostRaw === 'object' && !Array.isArray(byHostRaw)) {
    // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: verified non-null non-array plain object above.
    const hostRec = byHostRaw as Record<string, object>
    const keys = Object.keys(hostRec)
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i].trim()
      if (!k) {
        continue
      }
      const entry = hostRec[keys[i]]
      if (entry && typeof entry === 'object' && !Array.isArray(entry)) {
        byHost[k] = migrateCardMetaSlotsToRows(normalizeCardMetaSlots(entry))
      }
    }
  }
  return { defaultConfig, byHost }
}

export function resolveCardMetaSlotsForHost(
  map: CardMetaHostSlotsMap,
  hostKey?: string
): CardMetaSlotsConfig {
  const cleanKey = (hostKey ?? '').trim()
  if (cleanKey.length > 0 && Object.keys(map.byHost).includes(cleanKey)) {
    return map.byHost[cleanKey]
  }
  return map.defaultConfig
}

export function setCardMetaSlotsForHost(
  map: CardMetaHostSlotsMap,
  config: CardMetaSlotsConfig,
  hostKey?: string
): CardMetaHostSlotsMap {
  const normalized = migrateCardMetaSlotsToRows(normalizeCardMetaSlots(config))
  const nextByHost: Record<string, CardMetaSlotsConfig> = {}
  const existingKeys = Object.keys(map.byHost)
  for (let i = 0; i < existingKeys.length; i++) {
    const k = existingKeys[i]
    nextByHost[k] = cloneCardMetaSlots(map.byHost[k])
  }
  const cleanKey = (hostKey ?? '').trim()
  if (cleanKey.length === 0) {
    return {
      defaultConfig: normalized,
      byHost: nextByHost
    }
  }
  nextByHost[cleanKey] = normalized
  return {
    defaultConfig: cloneCardMetaSlots(map.defaultConfig),
    byHost: nextByHost
  }
}

export function applyCardMetaSlotsToAllHosts(
  _map: CardMetaHostSlotsMap,
  config: CardMetaSlotsConfig
): CardMetaHostSlotsMap {
  return {
    defaultConfig: migrateCardMetaSlotsToRows(normalizeCardMetaSlots(config)),
    byHost: {}
  }
}

export function clearCardMetaSlotsHostOverride(
  map: CardMetaHostSlotsMap,
  hostKey: string
): CardMetaHostSlotsMap {
  const cleanKey = hostKey.trim()
  const nextByHost: Record<string, CardMetaSlotsConfig> = {}
  const keys = Object.keys(map.byHost)
  for (let i = 0; i < keys.length; i++) {
    const k = keys[i]
    if (k !== cleanKey) {
      nextByHost[k] = cloneCardMetaSlots(map.byHost[k])
    }
  }
  return {
    defaultConfig: cloneCardMetaSlots(map.defaultConfig),
    byHost: nextByHost
  }
}
