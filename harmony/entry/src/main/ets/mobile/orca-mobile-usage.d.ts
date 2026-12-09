export type UsageDisplayMode = 'used' | 'remaining'
export type UsageMeterTone = 'green' | 'amber' | 'red' | 'muted'

export type UsageWindowView = {
  key: string
  label: string
  wide: boolean
  usedPercent: number
  shownPercent: number
  valueLabel: string
  tone: UsageMeterTone
  loading: boolean
  unavailable: boolean
  resetLabel: string
}

export type UsageBalanceRowView = {
  currencyCode: string
  label: string
  totalText: string
  breakdownText: string
}

export type UsageCardView = {
  key: string
  provider: string
  accountId: string
  title: string
  subtitle: string
  managedProvider: boolean
  active: boolean
  fetching: boolean
  metered: boolean
  windows: UsageWindowView[]
  balances: UsageBalanceRowView[]
  balanceNotice: string
  balanceWarning: boolean
  statusLabel: string
  statusMessage: string
}

export type UsageSectionView = {
  id: string
  title: string
  updatedLabel: string
  cards: UsageCardView[]
}

export type UsageSnapshotParseResult = {
  ok: boolean
  snapshot: object | null
  rosterRevision: number
}

export type UsageStreamEventResult = {
  kind: 'ignore' | 'snapshot' | 'invalid' | 'error'
  snapshot: object | null
  rosterRevision: number
}

export type HomeStatsRowView = {
  totalAgentsSpawned: number
  totalPRsCreated: number
  totalAgentTimeMs: number
  hasData: boolean
}

export type HomeStatsSummaryView = {
  totalAgentsSpawned: number
  totalPRsCreated: number
  totalAgentTimeMs: number
  agentsSpawnedText: string
  agentTimeText: string
  prsCreatedText: string
}

export function parseAccountsSnapshotFromReply(raw: object): UsageSnapshotParseResult
export function applyAccountsUsageStreamEvent(
  currentSnapshot: object | null,
  currentRosterRevision: number,
  event: object
): UsageStreamEventResult
export function displayedUsageProvidersForRefresh(snapshot: object | null): string[]
export function projectHomeUsageSections(
  snapshot: object,
  now: number,
  displayMode: UsageDisplayMode
): UsageSectionView[]
export function parseHomeStatsRow(raw: object): HomeStatsRowView
export function aggregateHomeStats(rows: HomeStatsRowView[]): HomeStatsSummaryView | null
