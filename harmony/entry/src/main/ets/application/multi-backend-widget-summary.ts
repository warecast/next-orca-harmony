export type ExtraBackendHostStats = {
  hostCount: number
  onlineHostCount: number
  activeCount: number
  pendingCount: number
}

export type ExternalWidgetContributions = {
  extras: ExtraBackendHostStats[]
  items: WidgetFocusItemLike[]
}

export type WidgetFocusItemLike = {
  backend?: string
  title: string
  subtitle: string
  tone: 'attention' | 'running' | 'done' | 'idle'
  badge: string
  hostId: string
  worktreeId: string
  paneKey: string
  targetTab: string
  canCancel?: boolean
}

export type WidgetSummaryLike = {
  hostCount: number
  onlineHostCount: number
  activeAgents: number
  pendingApprovals: number
  items: WidgetFocusItemLike[]
}

function widgetTonePriority(tone: string): number {
  switch (tone) {
    case 'attention':
      return 0
    case 'running':
      return 1
    case 'done':
      return 2
    default:
      return 3
  }
}

/**
 * Merges primary backend widget summary with external backend host counts and focus items.
 * External focus items carry an explicit `backend` field for click routing.
 */
export function mergeMultiBackendWidgetSummary(
  orcaSummary: WidgetSummaryLike,
  extras: ExtraBackendHostStats[],
  extraItems: WidgetFocusItemLike[],
  maxItems: number = 4
): WidgetSummaryLike {
  let hostCount = orcaSummary.hostCount
  let onlineHostCount = orcaSummary.onlineHostCount
  let activeAgents = orcaSummary.activeAgents
  let pendingApprovals = orcaSummary.pendingApprovals

  for (let i = 0; i < extras.length; i++) {
    const entry = extras[i]
    hostCount += Math.max(0, entry.hostCount)
    onlineHostCount += Math.max(0, entry.onlineHostCount)
    activeAgents += Math.max(0, entry.activeCount)
    pendingApprovals += Math.max(0, entry.pendingCount)
  }

  const combined: WidgetFocusItemLike[] = []
  for (let i = 0; i < orcaSummary.items.length; i++) {
    combined.push(orcaSummary.items[i])
  }
  for (let i = 0; i < extraItems.length; i++) {
    combined.push(extraItems[i])
  }

  combined.sort(
    (a: WidgetFocusItemLike, b: WidgetFocusItemLike) =>
      widgetTonePriority(a.tone) - widgetTonePriority(b.tone)
  )

  return {
    hostCount,
    onlineHostCount,
    activeAgents,
    pendingApprovals,
    items: combined.slice(0, Math.max(0, maxItems))
  }
}
