import { common } from '@kit.AbilityKit';
import { WidgetFocusItemLike } from '../../application/multi-backend-widget-summary';
import { normalizeOrcaAttentionBucket, UnifiedInboxItem } from '../../application/unified-inbox';
import {
  BackendHostStats,
  BackendPluginHooks,
  UnifiedHostStatus,
  UnifiedHostSummary
} from '../core/backend-plugin';
import { BackendPlugin } from '../core/backend-plugin-runtime';
import {
  BACKEND_ORCA,
  BackendDescriptor,
  ORCA_BACKEND_DESCRIPTOR
} from '../core/backend-types';
import { OrcaBackendStore } from './orca-backend-store';

function mapOrcaHostState(rawState: string, connected: boolean): UnifiedHostStatus {
  if (connected) {
    return 'ready';
  }
  const s = rawState.trim().toLowerCase();
  if (s === 'connecting') {
    return 'connecting';
  }
  if (s === 'reconnecting' || s === 'waiting') {
    return 'reconnecting';
  }
  if (s === 'auth-failed' || s === 'auth_failed') {
    return 'auth-failed';
  }
  if (s === 'error' || s === 'failed') {
    return 'error';
  }
  return 'idle';
}

export class OrcaBackendPlugin implements BackendPlugin {
  readonly descriptor: BackendDescriptor = ORCA_BACKEND_DESCRIPTOR;
  readonly store: OrcaBackendStore;
  private hooks: BackendPluginHooks = {};

  constructor(store: OrcaBackendStore) {
    this.store = store;
  }

  init(_context: common.Context, hooks: BackendPluginHooks): void {
    this.hooks = hooks;
  }

  notifyStateChanged(): void {
    this.hooks.onStateChanged?.();
  }

  getRevision(): number {
    return this.store.catalogStore.hosts.length + this.store.feedStore.feedItems.length;
  }

  listHosts(): UnifiedHostSummary[] {
    const hosts = this.store.hosts;
    const out: UnifiedHostSummary[] = [];
    for (let i = 0; i < hosts.length; i++) {
      const h = hosts[i];
      const summary = this.store.hostSummary(h);
      const needsYouCount = this.store.hostNeedsYouCount(h.id);
      out.push({
        backend: BACKEND_ORCA,
        hostId: h.id,
        name: this.store.displayHostName(h.id, h.name),
        subtitle: summary.worktreeSummary,
        endpoint: this.store.displayEndpoint(h.endpoint, h.id),
        status: mapOrcaHostState(summary.state, summary.connected),
        connected: summary.connected,
        error: '',
        needsYouCount,
        workingCount: 0,
        lastOpenedAt: h.lastOpenedAt ?? 0
      });
    }
    return out;
  }

  getHostStats(): BackendHostStats {
    const hosts = this.store.hosts;
    let onlineHostCount = 0;
    for (let i = 0; i < hosts.length; i++) {
      if (this.store.connectedIds.includes(hosts[i].id)) {
        onlineHostCount += 1;
      }
    }
    return {
      backend: BACKEND_ORCA,
      hostCount: hosts.length,
      onlineHostCount,
      activeCount: this.store.feedStore.activeAgentCount + this.store.feedStore.activeBotCount,
      pendingCount: this.store.feedStore.agentsNeedsYou + this.store.feedStore.botsNeedsYou
    };
  }

  collectInboxItems(): UnifiedInboxItem[] {
    const items = this.store.feedItems;
    const out: UnifiedInboxItem[] = [];
    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      out.push({
        key: `orca:${item.id}`,
        backend: BACKEND_ORCA,
        hostId: item.hostId,
        hostName: item.hostName,
        title: item.title,
        subtitle: item.workspace || item.subtitle,
        preview: item.detail,
        attention: normalizeOrcaAttentionBucket(item.state, item.needsYou, item.offline),
        blockedKind: '',
        activityAt: item.activityAt,
        isFinished: !item.unread && item.category !== 'needs-you' && item.category !== 'running',
        workspace: item.workspace,
        pane: item.pane,
        terminalAddress: '',
        orcaFeedId: item.id
      });
    }
    return out;
  }

  collectWidgetFocusItems(_maxItems: number): WidgetFocusItemLike[] {
    return [];
  }

  async connectHost(hostId: string): Promise<void> {
    const host = this.store.hosts.find((h) => h.id === hostId);
    if (!host) {
      return;
    }
    await this.store.openHost(host);
  }

  disconnectHost(hostId: string): void {
    this.store.disconnectHost(hostId);
  }

  async removeHost(hostId: string): Promise<void> {
    const host = this.store.hosts.find((h) => h.id === hostId);
    if (!host) {
      return;
    }
    await this.store.removeHost(host);
  }

  reconnectAll(): void {
    void this.store.refreshAllHosts();
  }

  onNetworkAvailable(): void {
    void this.store.refreshAllHosts();
  }
}
