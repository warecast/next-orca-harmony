import { BACKEND_HERDR, type BackendKind } from '../backends/core/backend-types'
import { abbreviateHerdrCwd } from '../backends/herdr/herdr-host-config'
import {
  classifyHerdrAttention,
  herdrDisplayCwd,
  herdrDisplayTitle,
  type HerdrTerminalInfo
} from '../backends/herdr/herdr-state'

export type UnifiedBackendKind = BackendKind
export type UnifiedAttentionBucket = 'needs_you' | 'working' | 'error' | 'done' | 'idle'
export type UnifiedAttentionFilter = 'active' | 'needs_you' | 'working' | 'all'
export type UnifiedBackendFilter = BackendKind

export type UnifiedInboxItem = {
  key: string
  backend: UnifiedBackendKind
  hostId: string
  hostName: string
  title: string
  subtitle: string
  preview: string
  attention: UnifiedAttentionBucket
  blockedKind: string
  activityAt: number
  isFinished: boolean
  workspace: string
  pane: string
  terminalAddress: string
  orcaFeedId: string
}

export type UnifiedAttentionSummary = {
  needsYou: number
  working: number
  error: number
  totalActive: number
}

export function normalizeOrcaAttentionBucket(
  state: string,
  needsYou: number,
  offline: boolean
): UnifiedAttentionBucket {
  if (needsYou > 0) {
    return 'needs_you'
  }
  const s = state.trim().toLowerCase()
  if (
    s === 'needs_you' ||
    s === 'needs-you' ||
    s === 'blocked' ||
    s === 'permission' ||
    s === 'waiting' ||
    s === 'waiting_approval' ||
    s === 'approval' ||
    s === 'question'
  ) {
    return 'needs_you'
  }
  if (s === 'error' || s === 'failed') {
    return 'error'
  }
  if (
    s === 'working' ||
    s === 'running' ||
    s === 'streaming' ||
    s === 'thinking' ||
    s === 'in_progress'
  ) {
    return 'working'
  }
  if (offline) {
    return 'idle'
  }
  if (s === 'done' || s === 'completed' || s === 'ready') {
    return 'done'
  }
  return 'idle'
}

export function projectHerdrTerminalToUnified(
  hostId: string,
  hostName: string,
  term: HerdrTerminalInfo
): UnifiedInboxItem {
  const cwd = abbreviateHerdrCwd(herdrDisplayCwd(term))
  const subtitle = cwd.length > 0 ? `${term.address} · ${cwd}` : term.address
  const activityAt =
    term.statusMs > 0 ? term.statusMs : term.finishedMs > 0 ? term.finishedMs : term.createdMs
  return {
    key: `herdr:${hostId}:${term.address}`,
    backend: BACKEND_HERDR,
    hostId,
    hostName,
    title: herdrDisplayTitle(term),
    subtitle,
    preview: term.status?.msg ?? '',
    attention: classifyHerdrAttention(term),
    blockedKind: term.status?.kind ?? '',
    activityAt,
    isFinished: term.isFinished,
    workspace: '',
    pane: '',
    terminalAddress: term.address,
    orcaFeedId: ''
  }
}

export function unifiedBucketRank(bucket: UnifiedAttentionBucket): number {
  if (bucket === 'needs_you') {
    return 0
  }
  if (bucket === 'working') {
    return 1
  }
  if (bucket === 'error') {
    return 2
  }
  if (bucket === 'done') {
    return 3
  }
  return 4
}

export function sortUnifiedInbox(items: readonly UnifiedInboxItem[]): UnifiedInboxItem[] {
  const copy = items.slice()
  copy.sort((a: UnifiedInboxItem, b: UnifiedInboxItem): number => {
    const rankDiff = unifiedBucketRank(a.attention) - unifiedBucketRank(b.attention)
    if (rankDiff !== 0) {
      return rankDiff
    }
    if (b.activityAt !== a.activityAt) {
      return b.activityAt - a.activityAt
    }
    if (a.key < b.key) {
      return -1
    }
    if (a.key > b.key) {
      return 1
    }
    return 0
  })
  return copy
}

export function filterUnifiedInbox(
  items: readonly UnifiedInboxItem[],
  attentionFilter: UnifiedAttentionFilter,
  backendFilter: UnifiedBackendFilter
): UnifiedInboxItem[] {
  return items.filter((item: UnifiedInboxItem): boolean => {
    if (backendFilter !== 'all' && item.backend !== backendFilter) {
      return false
    }
    if (attentionFilter === 'all') {
      return true
    }
    if (attentionFilter === 'needs_you') {
      return item.attention === 'needs_you'
    }
    if (attentionFilter === 'working') {
      return item.attention === 'working'
    }
    return !item.isFinished
  })
}

export function countUnifiedAttention(items: readonly UnifiedInboxItem[]): UnifiedAttentionSummary {
  let needsYou = 0
  let working = 0
  let error = 0
  let totalActive = 0
  for (let i = 0; i < items.length; i++) {
    const item = items[i]
    if (!item.isFinished) {
      totalActive += 1
    }
    if (item.attention === 'needs_you') {
      needsYou += 1
    } else if (item.attention === 'working') {
      working += 1
    } else if (item.attention === 'error') {
      error += 1
    }
  }
  return { needsYou, working, error, totalActive }
}

export type HerdrFeedBuckets = {
  needsYou: UnifiedInboxItem[]
  running: UnifiedInboxItem[]
}

export function filterUnifiedByQuery(
  items: readonly UnifiedInboxItem[],
  query: string
): UnifiedInboxItem[] {
  const q = query.trim().toLowerCase()
  if (q.length === 0) {
    return items.slice()
  }
  return items.filter((item: UnifiedInboxItem): boolean => {
    return (
      item.title.toLowerCase().includes(q) ||
      item.subtitle.toLowerCase().includes(q) ||
      item.preview.toLowerCase().includes(q) ||
      item.hostName.toLowerCase().includes(q)
    )
  })
}

export function splitHerdrFeedBuckets(items: readonly UnifiedInboxItem[]): HerdrFeedBuckets {
  const sorted = sortUnifiedInbox(items)
  const needsYou: UnifiedInboxItem[] = []
  const running: UnifiedInboxItem[] = []
  for (let i = 0; i < sorted.length; i++) {
    const item = sorted[i]
    if (item.attention === 'needs_you' || item.attention === 'error') {
      needsYou.push(item)
    } else if (item.attention === 'working') {
      running.push(item)
    }
  }
  return { needsYou, running }
}
