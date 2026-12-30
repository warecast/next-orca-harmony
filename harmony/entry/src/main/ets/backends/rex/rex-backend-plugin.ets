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
  BACKEND_REX,
  BackendDescriptor,
  REX_BACKEND_DESCRIPTOR
} from '../core/backend-types';
import { SshHostDraft, SshHostRecord } from '../core/ssh-host-config';
import { classifyRexAttention, RexBlockSummary } from './rex-protocol';
import { RexConnectionStatus, RexSessionStore, rexStore } from './rex-session-store';

function mapRexStatus(status: RexConnectionStatus): UnifiedHostStatus {
  return status;
}

class RexSshPairActions implements SshPairActionsPort {
  private readonly store: RexSessionStore;

  constructor(store: RexSessionStore) {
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

class RexSshTerminalActions implements SshTerminalActionsPort {
  private readonly store: RexSessionStore;

  constructor(store: RexSessionStore) {
    this.store = store;
  }

  getSnapshot(hostId: string, targetId: string): SshTerminalHeaderSnapshot {
    const blocks = this.store.getBlocks(hostId);
    let current: RexBlockSummary | undefined = undefined;
    for (let i = 0; i < blocks.length; i++) {
      if (`${blocks[i].sessionId}/${blocks[i].blockId}` === targetId) {
        current = blocks[i];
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
        canInterrupt: true,
        canKill: false,
        canUploadFile: false
      };
    }
    const att = classifyRexAttention(current);
    const siblings: SshTerminalPaneChip[] = [];
    for (let i = 0; i < blocks.length; i++) {
      const b = blocks[i];
      if (b.sessionId !== current.sessionId) {
        continue;
      }
      const sibAtt = classifyRexAttention(b);
      siblings.push({
        targetId: `${b.sessionId}/${b.blockId}`,
        label: b.label || b.title || b.blockId,
        active: b.blockId === current.blockId,
        needsYou: sibAtt === 'needs_you',
        working: sibAtt === 'working'
      });
    }
    const badgeText = att === 'needs_you'
      ? t('rex.host.badgeNeedsYou')
      : (att === 'working' ? t('rex.host.badgeWorking') : (att === 'done' ? t('rex.host.badgeDone') : ''));
    const badgeTone: 'question' | 'working' | 'destructive' | 'done' | 'muted' =
      att === 'needs_you' ? 'question' : (att === 'working' ? 'working' : (att === 'error' ? 'destructive' : (att === 'done' ? 'done' : 'muted')));
    const liveState: 'needs_you' | 'working' | 'error' | 'completed' | 'idle' =
      att === 'needs_you' ? 'needs_you' : (att === 'working' ? 'working' : (att === 'error' ? 'error' : (att === 'done' ? 'completed' : 'idle')));
    return {
      title: current.title || current.label || current.blockId,
      subtitle: current.windowLabel || current.sessionId,
      badgeText,
      badgeTone,
      liveState,
      siblingTargets: siblings.length > 1 ? siblings : [],
      canInterrupt: true,
      canKill: true,
      canUploadFile: false
    };
  }

  async interrupt(hostId: string, targetId: string): Promise<void> {
    await this.store.sendInterrupt(hostId, targetId);
  }

  async kill(hostId: string, targetId: string): Promise<void> {
    await this.store.closeBlock(hostId, targetId);
  }
}

export class RexBackendPlugin implements BackendPlugin {
  readonly descriptor: BackendDescriptor = REX_BACKEND_DESCRIPTOR;
  readonly store: RexSessionStore;
  private readonly pairActions: RexSshPairActions;
  private readonly terminalActions: RexSshTerminalActions;

  constructor(store: RexSessionStore = rexStore) {
    this.store = store;
    this.pairActions = new RexSshPairActions(store);
    this.terminalActions = new RexSshTerminalActions(store);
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
        targetId: string,
        title: string,
        detail: string,
        meta?: SshAttentionMeta
      ) => {
        hooks.onAttention?.({
          backend: BACKEND_REX,
          hostId,
          hostName,
          targetId,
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
      const st = this.store.getStatus(h.id);
      const counts = this.store.getAttentionCounts(h.id);
      out.push({
        backend: BACKEND_REX,
        hostId: h.id,
        name: h.name,
        subtitle: `${h.username}@${h.host}:${h.port}`,
        endpoint: `${h.username}@${h.host}:${h.port}`,
        status: mapRexStatus(st),
        connected: st === 'ready',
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
      if (this.store.getStatus(hosts[i].id) === 'ready') {
        onlineHostCount += 1;
      }
      const counts = this.store.getAttentionCounts(hosts[i].id);
      activeCount += counts.working;
      pendingCount += counts.needsYou;
    }
    return {
      backend: BACKEND_REX,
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
    const items = this.store.getUnifiedInboxItems();
    const out: WidgetFocusItemLike[] = [];
    for (let i = 0; i < items.length && out.length < maxItems; i++) {
      const it = items[i];
      out.push({
        backend: BACKEND_REX,
        agentType: it.agentType || '',
        hostName: it.hostName,
        cwd: it.cwd || it.subtitle || '',
        detail: it.preview || '',
        title: it.title,
        subtitle: it.hostName,
        tone: it.attention === 'needs_you' ? 'attention' : (it.attention === 'working' ? 'running' : 'done'),
        badge: 'Rex',
        hostId: it.hostId,
        worktreeId: '',
        paneKey: it.terminalAddress,
        targetTab: 'feed',
        canCancel: false
      });
    }
    return out;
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
      backend: BACKEND_REX,
      i18nPrefix: 'rex.pair',
      defaultAuthMethod: 'key',
      defaultRemoteCommandPlaceholder: '/run/user/1000/rex/server.sock',
      titleKey: 'rex.pair.title',
      editTitleKey: 'rex.pair.editTitle',
      submitKey: 'rex.pair.connectAndSave',
      keyCopiedKey: 'rex.pair.keyCopied',
      connectFailedKey: 'rex.host.statusError'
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

export const rexBackendPlugin: RexBackendPlugin = new RexBackendPlugin();
