import type { BackendDescriptor, BackendKind } from './backend-types'

export type UnifiedHostStatus =
  | 'ready'
  | 'connecting'
  | 'reconnecting'
  | 'auth-failed'
  | 'missing-binary'
  | 'error'
  | 'idle'

export type UnifiedHostSummary = {
  backend: BackendKind
  hostId: string
  name: string
  subtitle: string
  endpoint: string
  status: UnifiedHostStatus
  connected: boolean
  error: string
  needsYouCount: number
  workingCount: number
  dialVia?: string
  lastOpenedAt: number
  extraBadge?: string
}

export type UnifiedRouteTargetType = 'pair' | 'host' | 'terminal' | 'session'

export type UnifiedRouteTarget = {
  backend: BackendKind
  targetType: UnifiedRouteTargetType
  hostId?: string
  targetId?: string
  extraId?: string
}

export type BackendHostStats = {
  backend: BackendKind
  hostCount: number
  onlineHostCount: number
  activeCount: number
  pendingCount: number
}

export type BackendAttentionEvent = {
  backend: BackendKind
  hostId: string
  hostName: string
  targetId: string
  title: string
  detail: string
  agentType?: string
  cwd?: string
  blockedKind?: string
  options?: string[]
}

export type BackendSshKeyMeta = {
  authorizedKey: string
  fingerprint: string
}

export type BackendSshPairConfig = {
  backend: BackendKind
  i18nPrefix: string
  defaultAuthMethod: 'key' | 'password'
  defaultRemoteCommandPlaceholder: string
  titleKey: string
  editTitleKey: string
  submitKey: string
  keyCopiedKey: string
  connectFailedKey: string
}

export type BackendPluginHooks = {
  onStateChanged?: () => void
  onAttention?: (event: BackendAttentionEvent) => void
}

/**
 * Pure TypeScript core contract for any registered backend plugin.
 * Kept free of `@kit.*` imports so Node regression suites can test registry aggregation directly.
 */
export type BackendPluginCore<TInboxItem = object, TWidgetItem = object> = {
  readonly descriptor: BackendDescriptor
  getRevision(): number
  listHosts(): UnifiedHostSummary[]
  getHostStats(): BackendHostStats
  collectInboxItems(): TInboxItem[]
  collectWidgetFocusItems(maxItems: number): TWidgetItem[]
  connectHost(hostId: string): Promise<void>
  disconnectHost(hostId: string): void
  removeHost(hostId: string): Promise<void>
  reconnectAll?(): void
  onNetworkAvailable?(): void
  setDemoMode?(enabled: boolean, language: string): void
}
