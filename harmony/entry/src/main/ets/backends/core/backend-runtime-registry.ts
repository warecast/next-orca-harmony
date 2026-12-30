import type {
  BackendHostStats,
  BackendPluginCore,
  UnifiedHostSummary,
  UnifiedRouteTarget
} from './backend-plugin'
import { type BackendCapabilityKey, type BackendKind, capabilityFlag } from './backend-types'

function normalizeKind(kind: BackendKind): string {
  return kind.trim().toLowerCase()
}

export type NotificationTargetInput = {
  backend?: BackendKind
  hostId: string
  worktreeId?: string
  paneKey?: string
}

/**
 * Resolves a notification or widget tap into a strongly-typed UnifiedRouteTarget
 * without relying on sentinel worktreeId strings.
 */
export function resolveNotificationTarget(
  input: NotificationTargetInput
): UnifiedRouteTarget | null {
  const hostId = input.hostId.trim()
  if (hostId.length === 0) {
    return null
  }
  const backend = (input.backend ?? '').trim().toLowerCase() || 'orca'
  const paneKey = (input.paneKey ?? '').trim()
  const worktreeId = (input.worktreeId ?? '').trim()
  if (backend === 'orca') {
    return {
      backend: 'orca',
      targetType: paneKey.length > 0 || worktreeId.length > 0 ? 'session' : 'host',
      hostId,
      targetId: paneKey,
      extraId: worktreeId
    }
  }
  if (paneKey.length > 0) {
    return {
      backend,
      targetType: 'terminal',
      hostId,
      targetId: paneKey
    }
  }
  return {
    backend,
    targetType: 'host',
    hostId
  }
}

/**
 * Pure TypeScript runtime registry managing active backend plugins.
 * Allows ShellStore, Devices, Feed, Agents, Settings, Widgets, and Routing to iterate
 * registered backends without importing any protocol-specific module.
 */
export class BackendRuntimeRegistry<
  TInboxItem = object,
  TWidgetItem = object,
  TPlugin extends BackendPluginCore<TInboxItem, TWidgetItem> = BackendPluginCore<
    TInboxItem,
    TWidgetItem
  >
> {
  private readonly plugins = new Map<string, TPlugin>()

  register(plugin: TPlugin): void {
    const key = normalizeKind(plugin.descriptor.kind)
    if (key.length === 0) {
      return
    }
    this.plugins.set(key, plugin)
  }

  unregister(kind: BackendKind): void {
    this.plugins.delete(normalizeKind(kind))
  }

  get(kind: BackendKind): TPlugin | undefined {
    return this.plugins.get(normalizeKind(kind))
  }

  has(kind: BackendKind): boolean {
    return this.plugins.has(normalizeKind(kind))
  }

  listPlugins(): TPlugin[] {
    return Array.from(this.plugins.values())
  }

  listEnabledPlugins(): TPlugin[] {
    const out: TPlugin[] = []
    this.plugins.forEach((plugin: TPlugin) => {
      if (plugin.descriptor.enabled) {
        out.push(plugin)
      }
    })
    return out
  }

  enabledKinds(): BackendKind[] {
    const out: BackendKind[] = []
    this.plugins.forEach((plugin: TPlugin) => {
      if (plugin.descriptor.enabled) {
        out.push(plugin.descriptor.kind)
      }
    })
    return out
  }

  supports(kind: BackendKind, capability: BackendCapabilityKey): boolean {
    const plugin = this.get(kind)
    if (!plugin || !plugin.descriptor.enabled) {
      return false
    }
    return capabilityFlag(plugin.descriptor.capabilities, capability)
  }

  totalRevision(): number {
    let sum = 0
    this.plugins.forEach((plugin: TPlugin) => {
      if (plugin.descriptor.enabled) {
        sum += plugin.getRevision()
      }
    })
    return sum
  }

  collectAllHosts(): UnifiedHostSummary[] {
    const out: UnifiedHostSummary[] = []
    const list = this.listEnabledPlugins()
    for (let i = 0; i < list.length; i++) {
      const hosts = list[i].listHosts()
      for (let j = 0; j < hosts.length; j++) {
        out.push(hosts[j])
      }
    }
    return out
  }

  listHostsForBackend(kind: BackendKind): UnifiedHostSummary[] {
    const plugin = this.get(kind)
    if (!plugin || !plugin.descriptor.enabled) {
      return []
    }
    return plugin.listHosts()
  }

  aggregateHostStats(): {
    hostCount: number
    onlineHostCount: number
    activeCount: number
    pendingCount: number
    byBackend: BackendHostStats[]
  } {
    let hostCount = 0
    let onlineHostCount = 0
    let activeCount = 0
    let pendingCount = 0
    const byBackend: BackendHostStats[] = []
    const list = this.listEnabledPlugins()
    for (let i = 0; i < list.length; i++) {
      const stats = list[i].getHostStats()
      byBackend.push(stats)
      hostCount += Math.max(0, stats.hostCount)
      onlineHostCount += Math.max(0, stats.onlineHostCount)
      activeCount += Math.max(0, stats.activeCount)
      pendingCount += Math.max(0, stats.pendingCount)
    }
    return { hostCount, onlineHostCount, activeCount, pendingCount, byBackend }
  }

  collectAllInboxItems(): TInboxItem[] {
    const out: TInboxItem[] = []
    const list = this.listEnabledPlugins()
    for (let i = 0; i < list.length; i++) {
      const items = list[i].collectInboxItems()
      for (let j = 0; j < items.length; j++) {
        out.push(items[j])
      }
    }
    return out
  }

  collectAllWidgetFocusItems(maxPerBackend: number = 4): TWidgetItem[] {
    const out: TWidgetItem[] = []
    const list = this.listEnabledPlugins()
    for (let i = 0; i < list.length; i++) {
      const items = list[i].collectWidgetFocusItems(maxPerBackend)
      for (let j = 0; j < items.length; j++) {
        out.push(items[j])
      }
    }
    return out
  }
}
