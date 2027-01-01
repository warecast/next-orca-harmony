import { common } from '@kit.AbilityKit';
import { WidgetFocusItemLike } from '../../application/multi-backend-widget-summary';
import { TerminalStreamDriver } from '../../application/terminal-stream-driver';
import { UnifiedInboxItem } from '../../application/unified-inbox';
import { t } from '../../i18n/harmony-i18n';
import {
  BackendHostStats,
  BackendPluginHooks,
  BackendSshKeyMeta,
  BackendSshPairConfig,
  UnifiedHostStatus,
  UnifiedHostSummary
} from '../core/backend-plugin';
import { SshAttentionMeta } from '../core/ssh-session-store-base';
import {
  BackendPlugin,
  SshPairActionsPort,
  SshPairSubmitResult,
  SshTerminalActionsPort,
  SshTerminalHeaderSnapshot,
  SshTerminalPaneChip
} from '../core/backend-plugin-runtime';
import {
  BACKEND_TMUX,
  BackendDescriptor,
  TMUX_BACKEND_DESCRIPTOR
} from '../core/backend-types';
import { SshHostDraft, SshHostRecord } from '../core/ssh-host-config';
import { classifyTmuxPaneAttention, TmuxPaneInfo, TmuxWindowInfo } from './tmux-protocol';
import { TmuxConnectionStatus, TmuxSessionStore, tmuxStore } from './tmux-session-store';

function mapTmuxStatus(status: TmuxConnectionStatus): UnifiedHostStatus {
  if (status === 'tmux-missing') {
    return 'missing-binary';
  }
  return status;
}

class TmuxSshPairActions implements SshPairActionsPort {
  private readonly store: TmuxSessionStore;

  constructor(store: TmuxSessionStore) {
    this.store = store;
  }

  getHost(hostId: string): SshHostRecord | undefined {
    return this.store.getHost(hostId);
  }

  readDeviceKeyMeta(): BackendSshKeyMeta | null {
    return this.store.readDeviceKeyMeta();
  }

  async ensureDeviceKeypair(): Promise<BackendSshKeyMeta> {
    return this.store.ensureDeviceKeypair();
  }

  async testAndTrustHost(
    draft: SshHostDraft,
    expectedHostKeyFingerprint: string,
    acceptUnknownHostKey: boolean
  ): Promise<SshPairSubmitResult> {
    const res = await this.store.testAndTrustHost(
      draft,
      expectedHostKeyFingerprint,
      acceptUnknownHostKey
    );
    return {
      ok: res.ok,
      hostId: res.hostId,
      error: res.error,
      errorCode: res.errorCode,
      challenge: res.challenge,
      keyBootstrapped: false
    };
  }
}

class TmuxSshTerminalActions implements SshTerminalActionsPort {
  private readonly store: TmuxSessionStore;

  constructor(store: TmuxSessionStore) {
    this.store = store;
  }

  getSnapshot(hostId: string, targetId: string): SshTerminalHeaderSnapshot {
    const panes = this.store.getPanes(hostId);
    let current: TmuxPaneInfo | undefined = undefined;
    for (let i = 0; i < panes.length; i++) {
      if (panes[i].paneId === targetId) {
        current = panes[i];
        break;
      }
    }
    if (!current) {
      return {
        title: targetId,
        subtitle: '',
        badgeText: '',
        badgeTone: 'muted',
        liveState: 'idle',
        siblingTargets: [],
        canInterrupt: false,
        canKill: false,
        canUploadFile: false
      };
    }
    const windows = this.store.getWindows(hostId);
    let paneWin: TmuxWindowInfo | undefined = undefined;
    for (let i = 0; i < windows.length; i++) {
      if (windows[i].windowId === current.windowId) {
        paneWin = windows[i];
        break;
      }
    }
    const att = classifyTmuxPaneAttention(current, paneWin);
    const siblings: SshTerminalPaneChip[] = [];
    for (let i = 0; i < panes.length; i++) {
      const p = panes[i];
      if (p.windowId !== current.windowId) {
        continue;
      }
      const sibAtt = classifyTmuxPaneAttention(p, paneWin);
      siblings.push({
        targetId: p.paneId,
        label: p.currentCommand ? `${p.paneId} ${p.currentCommand}` : p.paneId,
        active: p.paneId === current.paneId,
        needsYou: sibAtt === 'needs_you',
        working: sibAtt === 'working'
      });
    }
    const badgeText = att === 'needs_you'
      ? (current.status?.kind || 'bell')
      : (att === 'working' ? (current.status?.msg || 'active') : '');
    const badgeTone: 'question' | 'working' | 'destructive' | 'done' | 'muted' =
      att === 'needs_you' ? 'question' : (att === 'working' ? 'working' : 'muted');
    const liveState: 'needs_you' | 'working' | 'error' | 'completed' | 'idle' =
      att === 'needs_you' ? 'needs_you' : (att === 'working' ? 'working' : 'idle');
    return {
      title: current.currentCommand || current.title || targetId,
      subtitle: current.currentPath,
      hostName: this.store.getHost(hostId)?.name ?? '',
      cwdPath: current.currentPath,
      badgeText,
      badgeTone,
      liveState,
      siblingTargets: siblings.length > 1 ? siblings : [],
      canInterrupt: false,
      canKill: true,
      canUploadFile: false
    };
  }

  async kill(hostId: string, targetId: string): Promise<void> {
    await this.store.killPane(hostId, targetId);
  }
}

export class TmuxBackendPlugin implements BackendPlugin {
  readonly descriptor: BackendDescriptor = TMUX_BACKEND_DESCRIPTOR;
  readonly store: TmuxSessionStore;
  private readonly pairActions: TmuxSshPairActions;
  private readonly terminalActions: TmuxSshTerminalActions;

  constructor(store: TmuxSessionStore = tmuxStore) {
    this.store = store;
    this.pairActions = new TmuxSshPairActions(store);
    this.terminalActions = new TmuxSshTerminalActions(store);
  }

  init(context: common.Context, hooks: BackendPluginHooks): void {
    this.store.init(context);
    this.store.setExternalHooks({
      onStateChanged: () => {
        hooks.onStateChanged?.();
      },
      onAttention: (
        hostId: string,
        hostName: string,
        paneId: string,
        title: string,
        detail: string,
        meta?: SshAttentionMeta
      ) => {
        hooks.onAttention?.({
          backend: BACKEND_TMUX,
          hostId,
          hostName,
          targetId: paneId,
          title,
          detail,
          agentType: meta?.agentType,
          cwd: meta?.cwd,
          blockedKind: meta?.blockedKind,
          options: meta?.options
        });
      }
    });
  }

  getRevision(): number {
    return this.store.rev;
  }

  listHosts(): UnifiedHostSummary[] {
    const hosts = this.store.listHosts();
    const out: UnifiedHostSummary[] = [];
    for (let i = 0; i < hosts.length; i++) {
      const h = hosts[i];
      const status = this.store.getStatus(h.id);
      const counts = this.store.getAttentionCounts(h.id);
      out.push({
        backend: BACKEND_TMUX,
        hostId: h.id,
        name: h.name,
        subtitle: `${h.username}@${h.host}:${h.port}`,
        endpoint: `${h.host}:${h.port}`,
        status: mapTmuxStatus(status),
        connected: status === 'ready',
        error: this.store.getError(h.id),
        needsYouCount: counts.needsYou,
        workingCount: counts.working,
        dialVia: h.dialVia,
        lastOpenedAt: h.lastOpenedAt,
        extraBadge: h.lastCoreVersion
      });
    }
    return out;
  }

  getHostStats(): BackendHostStats {
    const hosts = this.store.listHosts();
    let onlineHostCount = 0;
    let activeCount = 0;
    let pendingCount = 0;
    for (let i = 0; i < hosts.length; i++) {
      const h = hosts[i];
      if (this.store.getStatus(h.id) === 'ready') {
        onlineHostCount += 1;
      }
      const counts = this.store.getAttentionCounts(h.id);
      activeCount += counts.working;
      pendingCount += counts.needsYou;
    }
    return {
      backend: BACKEND_TMUX,
      hostCount: hosts.length,
      onlineHostCount,
      activeCount,
      pendingCount
    };
  }

  collectInboxItems(): UnifiedInboxItem[] {
    return this.store.getUnifiedInboxItems();
  }

  collectWidgetFocusItems(maxItems: number): WidgetFocusItemLike[] {
    const hosts = this.store.listHosts();
    const items: WidgetFocusItemLike[] = [];
    for (let i = 0; i < hosts.length && items.length < maxItems; i++) {
      const th = hosts[i];
      const panes = this.store.getInboxPanes(th.id);
      const wins = this.store.getWindows(th.id);
      for (let j = 0; j < panes.length && items.length < maxItems; j++) {
        const p = panes[j];
        const win = wins.find((w: TmuxWindowInfo) => w.windowId === p.windowId);
        const bucket = classifyTmuxPaneAttention(p, win);
        if (bucket === 'idle') {
          continue;
        }
        items.push({
          backend: BACKEND_TMUX,
          agentType: p.currentCommand || '',
          hostName: th.name,
          cwd: p.currentPath || '',
          detail: p.status?.msg || '',
          title: `${p.paneId} · ${p.currentCommand || p.title || 'shell'}`,
          subtitle: th.name,
          tone: bucket === 'needs_you' ? 'attention' : 'running',
          badge: bucket === 'needs_you'
            ? t('herdr.host.badgeNeedsYou')
            : t('herdr.host.badgeWorking'),
          hostId: th.id,
          worktreeId: '',
          paneKey: p.paneId,
          targetTab: 'feed',
          canCancel: false
        });
      }
    }
    return items;
  }

  async connectHost(hostId: string): Promise<void> {
    await this.store.connectHost(hostId);
  }

  disconnectHost(hostId: string): void {
    void this.store.disconnectHost(hostId);
  }

  async removeHost(hostId: string): Promise<void> {
    await this.store.removeHost(hostId);
  }

  reconnectAll(): void {
    this.store.connectAllIdleHosts();
  }

  async refreshAllHosts(): Promise<void> {
    const hosts = this.store.listHosts();
    const tasks: Promise<void>[] = [];
    for (let i = 0; i < hosts.length; i++) {
      if (this.store.getStatus(hosts[i].id) === 'ready') {
        tasks.push(this.store.refreshTopology(hosts[i].id));
      }
    }
    await Promise.all(tasks);
  }

  onNetworkAvailable(): void {
    this.store.onNetworkAvailable();
  }

  setDemoMode(enabled: boolean, _language: string): void {
    this.store.setDemoSuppressed(enabled);
  }

  getTerminalDriver(hostId: string): TerminalStreamDriver {
    return this.store.getStreamDriver(hostId);
  }

  readDeviceKeyMeta(): BackendSshKeyMeta | null {
    return this.store.readDeviceKeyMeta();
  }

  async ensureDeviceKeypair(): Promise<BackendSshKeyMeta> {
    return this.store.ensureDeviceKeypair();
  }

  getSshPairConfig(): BackendSshPairConfig {
    return {
      backend: BACKEND_TMUX,
      i18nPrefix: 'tmux.pair',
      defaultAuthMethod: 'key',
      defaultRemoteCommandPlaceholder: 'tmux -CC new -A -s main',
      titleKey: 'tmux.pair.title',
      editTitleKey: 'tmux.pair.editTitle',
      submitKey: 'tmux.pair.testAndSave',
      keyCopiedKey: 'tmux.pair.keyCopied',
      connectFailedKey: 'tmux.host.statusError'
    };
  }

  getSshPairActions(): SshPairActionsPort {
    return this.pairActions;
  }

  getSshTerminalActions(): SshTerminalActionsPort {
    return this.terminalActions;
  }

  setClipboardListener(listener: ((text: string) => void) | null): void {
    this.store.setClipboardListener(listener);
  }

  async acceptHostKeyAndReconnect(hostId: string, fingerprint: string, keyType: string): Promise<void> {
    await this.store.acceptHostKeyAndReconnect(hostId, fingerprint, keyType);
  }
}

export const tmuxBackendPlugin: TmuxBackendPlugin = new TmuxBackendPlugin();
