export const LOCKED_HOME_TAB_ID: string = 'feed'

export const DEFAULT_REORDERABLE_TAB_IDS: readonly string[] = [
  'agents',
  'workspaces',
  'bots',
  'usage',
  'me'
]

export const CANONICAL_HOME_TAB_IDS: readonly string[] = [
  'feed',
  'bots',
  'agents',
  'usage',
  'me',
  'workspaces'
]

export const HIDEABLE_HOME_TAB_IDS: readonly string[] = ['workspaces', 'bots', 'usage']

export function isHideableHomeTab(tabId: string): boolean {
  return HIDEABLE_HOME_TAB_IDS.includes(tabId)
}

export function normalizeHiddenHomeTabs(raw: readonly string[] | undefined): string[] {
  const validSet = new Set<string>(HIDEABLE_HOME_TAB_IDS)
  const out: string[] = []
  const seen = new Set<string>()
  if (Array.isArray(raw)) {
    for (let i = 0; i < raw.length; i++) {
      const id = raw[i]
      if (typeof id === 'string' && validSet.has(id) && !seen.has(id)) {
        seen.add(id)
        out.push(id)
      }
    }
  }
  return out
}

export function resolveEffectiveHiddenHomeTabs(
  rawHidden: readonly string[] | null | undefined,
  orcaHostCount: number,
  herdrHostCount: number
): string[] {
  if (rawHidden !== null && rawHidden !== undefined) {
    return normalizeHiddenHomeTabs(rawHidden)
  }
  if (orcaHostCount === 0 && herdrHostCount > 0) {
    return ['bots', 'usage']
  }
  return ['usage']
}

export function normalizeHomeTabOrder(raw: string[] | undefined): string[] {
  const validSet = new Set<string>(DEFAULT_REORDERABLE_TAB_IDS)
  const out: string[] = []
  const seen = new Set<string>()
  if (Array.isArray(raw)) {
    for (let i = 0; i < raw.length; i++) {
      const id = raw[i]
      if (typeof id === 'string' && validSet.has(id) && !seen.has(id)) {
        seen.add(id)
        out.push(id)
      }
    }
  }
  for (let i = 0; i < DEFAULT_REORDERABLE_TAB_IDS.length; i++) {
    const fallbackId = DEFAULT_REORDERABLE_TAB_IDS[i]
    if (!seen.has(fallbackId)) {
      seen.add(fallbackId)
      out.push(fallbackId)
    }
  }
  return out
}

export function orderedHomeTabIds(raw: string[] | undefined): string[] {
  return [LOCKED_HOME_TAB_ID, ...normalizeHomeTabOrder(raw)]
}

export function resolveVisibleHomeTabIds(
  rawOrder: string[] | undefined,
  rawHidden: readonly string[] | null | undefined,
  orcaHostCount: number,
  herdrHostCount: number
): string[] {
  const ordered = orderedHomeTabIds(rawOrder)
  const hidden = new Set<string>(
    resolveEffectiveHiddenHomeTabs(rawHidden, orcaHostCount, herdrHostCount)
  )
  return ordered.filter((id: string): boolean => !hidden.has(id))
}

export function canonicalIndexForTabId(tabId: string): number {
  const idx = CANONICAL_HOME_TAB_IDS.indexOf(tabId)
  return Math.max(idx, 0)
}

export function slotIndexForCanonicalTab(
  rawOrder: string[] | undefined,
  canonicalIndex: number,
  visibleIds?: readonly string[]
): number {
  const safeCanonical = Math.max(0, Math.min(CANONICAL_HOME_TAB_IDS.length - 1, canonicalIndex))
  const targetId = CANONICAL_HOME_TAB_IDS[safeCanonical]
  const ordered = visibleIds && visibleIds.length > 0 ? visibleIds : orderedHomeTabIds(rawOrder)
  const slot = ordered.indexOf(targetId)
  return Math.max(slot, 0)
}

export function canonicalTabForSlotIndex(
  rawOrder: string[] | undefined,
  slotIndex: number,
  visibleIds?: readonly string[]
): number {
  const ordered = visibleIds && visibleIds.length > 0 ? visibleIds : orderedHomeTabIds(rawOrder)
  const safeSlot = Math.max(0, Math.min(ordered.length - 1, slotIndex))
  return canonicalIndexForTabId(ordered[safeSlot])
}

export function moveHomeTab(
  rawOrder: string[] | undefined,
  tabId: string,
  delta: -1 | 1
): string[] {
  const order = normalizeHomeTabOrder(rawOrder)
  const idx = order.indexOf(tabId)
  if (idx === -1) {
    return order
  }
  const target = idx + delta
  if (target < 0 || target >= order.length) {
    return order
  }
  const next = order.slice()
  const tmp = next[idx]
  next[idx] = next[target]
  next[target] = tmp
  return next
}

export function isDefaultHomeTabOrder(rawOrder: string[] | undefined): boolean {
  const normalized = normalizeHomeTabOrder(rawOrder)
  for (let i = 0; i < DEFAULT_REORDERABLE_TAB_IDS.length; i++) {
    if (normalized[i] !== DEFAULT_REORDERABLE_TAB_IDS[i]) {
      return false
    }
  }
  return true
}
