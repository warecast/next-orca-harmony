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
  BackendExecResult,
  BackendPlugin,
  SshPairActionsPort,
  SshPairSubmitResult,
  SshTerminalActionsPort,
  SshTerminalHeaderSnapshot
} from '../core/backend-plugin-runtime';
import {
  BACKEND_HERDR,
  BackendDescriptor,
  HERDR_BACKEND_DESCRIPTOR
} from '../core/backend-types';
import { abbreviatePath, SshHostDraft, SshHostRecord } from '../core/ssh-host-config';
import {
  classifyHerdrAttention,
  herdrDisplayCwd,
  herdrDisplayTitle,
  herdrLiveStateForTerminal,
  hostHasHerdrSpaces,
  projectHerdrTerminalToUnified
} from './herdr-protocol';
import { buildDemoHerdrShowcaseDataset } from './herdr-demo-showcase';
import { HerdrConnectionStatus, HerdrSessionStore, herdrStore } from './herdr-session-store';
import { HerdrSourceControlAdapter } from './herdr-source-control-adapter';
import { SourceControlPort } from '../core/source-control-port-runtime';

function mapHerdrStatus(status: HerdrConnectionStatus): UnifiedHostStatus {
  if (status === 'hc-missing') {
    return 'missing-binary';
  }
  return status;
}

class HerdrSshPairActions implements SshPairActionsPort {
  private readonly store: HerdrSessionStore;

  constructor(store: HerdrSessionStore) {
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
      keyBootstrapped: res.keyBootstrapped
    };
  }
}

class HerdrSshTerminalActions implements SshTerminalActionsPort {
  private readonly store: HerdrSessionStore;

  constructor(store: HerdrSessionStore) {
    this.store = store;
  }

  getSnapshot(hostId: string, targetId: string): SshTerminalHeaderSnapshot {
    const term = this.store.getTerminal(hostId, targetId);
    if (!term) {
      return {
        title: targetId,
        subtitle: '',
        badgeText: t('herdr.host.badgeIdle'),
        badgeTone: 'muted',
        liveState: 'idle',
        siblingTargets: [],
        canInterrupt: true,
        canKill: true,
        canUploadFile: true
      };
    }
    const bucket = classifyHerdrAttention(term);
    let badgeText = t('herdr.host.badgeIdle');
    let badgeTone: 'question' | 'working' | 'destructive' | 'done' | 'muted' = 'muted';
    if (bucket === 'needs_you') {
      badgeText = term.status?.kind
        ? `${t('herdr.host.badgeNeedsYou')} · ${term.status.kind}`
        : t('herdr.host.badgeNeedsYou');
      badgeTone = 'question';
    } else if (bucket === 'working') {
      badgeText = t('herdr.host.badgeWorking');
      badgeTone = 'working';
    } else if (bucket === 'error') {
      badgeText = t('herdr.host.badgeError');
      badgeTone = 'destructive';
    } else if (bucket === 'done') {
      badgeText = t('herdr.host.badgeDone');
      badgeTone = 'done';
    }
    const rawLive = herdrLiveStateForTerminal(term);
    const liveState: 'needs_you' | 'working' | 'error' | 'completed' | 'idle' =
      rawLive === 'needs_you' || rawLive === 'working' || rawLive === 'error' || rawLive === 'completed'
        ? rawLive
        : 'idle';
    const hostName = this.store.getHost(hostId)?.name ?? '';
    const cwdPath = herdrDisplayCwd(term);
    const shortCwd = abbreviatePath(cwdPath);
    const subtitleParts: string[] = [];
    if (hostName.length > 0) {
      subtitleParts.push(hostName);
    }
    if (shortCwd.length > 0) {
      subtitleParts.push(shortCwd);
    }
    return {
      title: herdrDisplayTitle(term),
      subtitle: subtitleParts.join(' · '),
      hostName,
      cwdPath,
      badgeText,
      badgeTone,
      liveState,
      siblingTargets: [],
      canInterrupt: true,
      canKill: true,
      canUploadFile: true
    };
  }

  async interrupt(hostId: string, targetId: string): Promise<void> {
    await this.store.interruptTerminal(hostId, targetId);
  }

  async kill(hostId: string, targetId: string): Promise<void> {
    await this.store.killTerminal(hostId, targetId);
  }

  async uploadFile(
    hostId: string,
    targetId: string,
    fileName: string,
    base64Data: string
  ): Promise<string> {
    return this.store.putTerminalFile(hostId, targetId, fileName, base64Data);
  }
}

export class HerdrBackendPlugin implements BackendPlugin {
  readonly descriptor: BackendDescriptor = HERDR_BACKEND_DESCRIPTOR;
  readonly store: HerdrSessionStore;
  private readonly pairActions: HerdrSshPairActions;
  private readonly terminalActions: HerdrSshTerminalActions;
  private cachedInboxRev: number = -1;
  private cachedInboxItems: UnifiedInboxItem[] = [];

  constructor(store: HerdrSessionStore = herdrStore) {
    this.store = store;
    this.pairActions = new HerdrSshPairActions(store);
    this.terminalActions = new HerdrSshTerminalActions(store);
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
        terminalAddress: string,
        title: string,
        detail: string,
        meta?: SshAttentionMeta
      ) => {
        hooks.onAttention?.({
          backend: BACKEND_HERDR,
          hostId,
          hostName,
          targetId: terminalAddress,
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
    return this.store.dataRev;
  }

  listHosts(): UnifiedHostSummary[] {
    const hosts = this.store.listHosts();
    const out: UnifiedHostSummary[] = [];
    for (let i = 0; i < hosts.length; i++) {
      const h = hosts[i];
      const status = this.store.getStatus(h.id);
      const counts = this.store.getAttentionCounts(h.id);
      out.push({
        backend: BACKEND_HERDR,
        hostId: h.id,
        name: h.name,
        subtitle: `${h.username}@${h.host}:${h.port}`,
        endpoint: `${h.host}:${h.port}`,
        status: mapHerdrStatus(status),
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
      backend: BACKEND_HERDR,
      hostCount: hosts.length,
      onlineHostCount,
      activeCount,
      pendingCount
    };
  }

  collectInboxItems(): UnifiedInboxItem[] {
    const rev = this.store.dataRev;
    if (rev === this.cachedInboxRev) {
      return this.cachedInboxItems;
    }
    const hosts = this.store.listHosts();
    const out: UnifiedInboxItem[] = [];
    for (let i = 0; i < hosts.length; i++) {
      const host = hosts[i];
      const terms = this.store.getInboxTerminals(host.id);
      const hasSpaces = hostHasHerdrSpaces(terms);
      for (let j = 0; j < terms.length; j++) {
        out.push(projectHerdrTerminalToUnified(host.id, host.name, terms[j], hasSpaces));
      }
    }
    this.cachedInboxRev = rev;
    this.cachedInboxItems = out;
    return out;
  }

  collectWidgetFocusItems(maxItems: number): WidgetFocusItemLike[] {
    const hosts = this.store.listHosts();
    const items: WidgetFocusItemLike[] = [];
    for (let i = 0; i < hosts.length && items.length < maxItems; i++) {
      const hh = hosts[i];
      const terms = this.store.getInboxTerminals(hh.id);
      for (let j = 0; j < terms.length && items.length < maxItems; j++) {
        const term = terms[j];
        const bucket = classifyHerdrAttention(term);
        if (bucket === 'idle') {
          continue;
        }
        const tone = (bucket === 'needs_you' || bucket === 'error')
          ? 'attention'
          : (bucket === 'working' ? 'running' : 'done');
        items.push({
          backend: BACKEND_HERDR,
          agentType: term.status?.app || term.template || '',
          hostName: hh.name,
          cwd: term.foregroundCwd || term.cwd || '',
          detail: term.status?.msg || '',
          title: herdrDisplayTitle(term),
          subtitle: hh.name,
          tone,
          badge: bucket === 'needs_you'
            ? t('herdr.host.badgeNeedsYou')
            : (bucket === 'working' ? t('herdr.host.badgeWorking') : ''),
          hostId: hh.id,
          worktreeId: '',
          paneKey: term.address,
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
    await this.store.refreshAllHosts();
  }

  onNetworkAvailable(): void {
    this.store.onNetworkAvailable();
  }

  setDemoMode(enabled: boolean, language: string): void {
    this.store.setDemoShowcase(enabled ? buildDemoHerdrShowcaseDataset(language) : null);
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
      backend: BACKEND_HERDR,
      i18nPrefix: 'herdr.pair',
      defaultAuthMethod: 'password',
      defaultRemoteCommandPlaceholder: 'hc',
      titleKey: 'herdr.pair.title',
      editTitleKey: 'herdr.pair.editTitle',
      submitKey: 'herdr.pair.connectAndSave',
      keyCopiedKey: 'herdr.pair.installCommandCopied',
      connectFailedKey: 'herdr.host.statusError'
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

  canOpenSourceControl(hostId: string, targetId: string): boolean {
    const client = this.store.getClient(hostId);
    const term = this.store.getTerminal(hostId, targetId);
    return Boolean(client && client.isConnected() && term && term.cwd.trim().length > 0);
  }

  createSourceControlPort(hostId: string, targetId: string): SourceControlPort | null {
    const term = this.store.getTerminal(hostId, targetId);
    if (!term || !term.cwd.trim()) {
      return null;
    }
    return new HerdrSourceControlAdapter(this.store, hostId, term.cwd);
  }

  canExecCommand(hostId: string): boolean {
    const client = this.store.getClient(hostId);
    return Boolean(client && client.isConnected());
  }

  async execCommand(
    hostId: string,
    argv: string[],
    cwd: string,
    timeoutMs: number = 15000
  ): Promise<BackendExecResult> {
    const client = this.store.getClient(hostId);
    if (!client || !client.isConnected()) {
      throw new Error('Herdr host is disconnected');
    }
    const res = await client.machineExec(argv, cwd, timeoutMs);
    const out: BackendExecResult = {
      exitCode: res.exitCode,
      stdout: res.stdout,
      stderr: res.stderr
    };
    return out;
  }
}

export const herdrBackendPlugin: HerdrBackendPlugin = new HerdrBackendPlugin();
