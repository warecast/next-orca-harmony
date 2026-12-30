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
  SshTerminalHeaderSnapshot
} from '../core/backend-plugin-runtime';
import {
  BACKEND_SSH,
  BackendDescriptor,
  SSH_BACKEND_DESCRIPTOR
} from '../core/backend-types';
import { SshHostDraft, SshHostRecord } from '../core/ssh-host-config';
import {
  SshPtyConnectionStatus,
  SshPtySessionStore,
  sshPtyStore
} from './ssh-pty-session-store';

function mapSshStatus(status: SshPtyConnectionStatus): UnifiedHostStatus {
  return status;
}

class SshPtyPairActions implements SshPairActionsPort {
  private readonly store: SshPtySessionStore;

  constructor(store: SshPtySessionStore) {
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

class SshPtyTerminalActions implements SshTerminalActionsPort {
  private readonly store: SshPtySessionStore;

  constructor(store: SshPtySessionStore) {
    this.store = store;
  }

  getSnapshot(hostId: string, _targetId: string): SshTerminalHeaderSnapshot {
    const host = this.store.getHost(hostId);
    const status = this.store.getStatus(hostId);
    const att = this.store.getAttention(hostId);
    let badgeText = '';
    let badgeTone: 'question' | 'working' | 'destructive' | 'done' | 'muted' = 'muted';
    let liveState: 'needs_you' | 'working' | 'error' | 'completed' | 'idle' = 'idle';
    if (att === 'needs_you') {
      badgeText = t('ssh.host.badgeNeedsYou');
      badgeTone = 'question';
      liveState = 'needs_you';
    } else if (att === 'working') {
      badgeText = t('ssh.host.badgeWorking');
      badgeTone = 'working';
      liveState = 'working';
    } else if (att === 'error' || status === 'error' || status === 'auth-failed') {
      badgeText = t('ssh.host.statusError');
      badgeTone = 'destructive';
      liveState = 'error';
    } else if (att === 'done') {
      badgeText = t('ssh.host.badgeDone');
      badgeTone = 'done';
      liveState = 'completed';
    } else if (status === 'ready') {
      badgeText = t('ssh.host.statusOnline');
      badgeTone = 'done';
      liveState = 'completed';
    }
    return {
      title: host?.name ?? hostId,
      subtitle: host ? `${host.username}@${host.host}:${host.port}` : '',
      badgeText,
      badgeTone,
      liveState,
      siblingTargets: [],
      canInterrupt: true,
      canKill: false,
      canUploadFile: false
    };
  }

  async interrupt(hostId: string, _targetId: string): Promise<void> {
    await this.store.sendInterrupt(hostId);
  }
}

export class SshPtyBackendPlugin implements BackendPlugin {
  readonly descriptor: BackendDescriptor = SSH_BACKEND_DESCRIPTOR;
  private readonly store: SshPtySessionStore;
  private readonly pairActions: SshPtyPairActions;
  private readonly terminalActions: SshPtyTerminalActions;

  constructor(store: SshPtySessionStore = sshPtyStore) {
    this.store = store;
    this.pairActions = new SshPtyPairActions(store);
    this.terminalActions = new SshPtyTerminalActions(store);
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
          backend: BACKEND_SSH,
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
      const att = this.store.getAttention(h.id);
      out.push({
        backend: BACKEND_SSH,
        hostId: h.id,
        name: h.name,
        subtitle: `${h.username}@${h.host}:${h.port}`,
        endpoint: `${h.username}@${h.host}:${h.port}`,
        status: mapSshStatus(st),
        connected: st === 'ready',
        error: this.store.getError(h.id),
        needsYouCount: att === 'needs_you' ? 1 : 0,
        workingCount: att === 'working' ? 1 : 0,
        dialVia: h.dialVia,
        lastOpenedAt: h.lastOpenedAt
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
      const id = hosts[i].id;
      if (this.store.getStatus(id) === 'ready') {
        onlineHostCount += 1;
      }
      const att = this.store.getAttention(id);
      if (att === 'needs_you') {
        pendingCount += 1;
        activeCount += 1;
      } else if (att === 'working') {
        activeCount += 1;
      }
    }
    return {
      backend: BACKEND_SSH,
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
        backend: BACKEND_SSH,
        agentType: it.agentType || '',
        hostName: it.hostName,
        cwd: it.cwd || it.subtitle || '',
        detail: it.preview || '',
        title: it.title,
        subtitle: it.hostName,
        tone: it.attention === 'needs_you' ? 'attention' : (it.attention === 'working' ? 'running' : 'done'),
        badge: 'SSH',
        hostId: it.hostId,
        worktreeId: '',
        paneKey: 'pty',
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
      backend: BACKEND_SSH,
      i18nPrefix: 'ssh.pair',
      defaultAuthMethod: 'key',
      defaultRemoteCommandPlaceholder: '$SHELL',
      titleKey: 'ssh.pair.title',
      editTitleKey: 'ssh.pair.editTitle',
      submitKey: 'ssh.pair.connectAndSave',
      keyCopiedKey: 'ssh.pair.keyCopied',
      connectFailedKey: 'ssh.host.statusError'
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

export const sshPtyBackendPlugin: SshPtyBackendPlugin = new SshPtyBackendPlugin();
