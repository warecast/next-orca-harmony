import {
  mergeMultiBackendWidgetSummary,
  type ExternalWidgetContributions,
  type WidgetFocusItemLike,
  type WidgetSummaryLike
} from './multi-backend-widget-summary'

export type WidgetSyncInput = {
  hostCount: number
  onlineHostCount: number
  activeAgents: number
  pendingApprovals: number
  language: string
  items: WidgetFocusItemLike[]
}

export function buildWidgetSyncSignature(input: WidgetSyncInput): string {
  const itemSig = input.items
    .map(
      (item: WidgetFocusItemLike) =>
        `${item.title}|${item.subtitle}|${item.tone}|${item.badge}|${item.hostId}|${item.worktreeId}|${item.paneKey}|${item.canCancel ? '1' : '0'}`
    )
    .join(';')
  return [
    String(input.hostCount),
    String(input.onlineHostCount),
    String(input.activeAgents),
    String(input.pendingApprovals),
    input.language,
    itemSig
  ].join('::')
}

export function assembleMultiBackendWidgetSummary(
  input: WidgetSyncInput,
  external: ExternalWidgetContributions,
  maxItems: number = 4
): WidgetSummaryLike {
  return mergeMultiBackendWidgetSummary(
    {
      hostCount: input.hostCount,
      onlineHostCount: input.onlineHostCount,
      activeAgents: input.activeAgents,
      pendingApprovals: input.pendingApprovals,
      items: input.items
    },
    external.extras,
    external.items,
    maxItems
  )
}
