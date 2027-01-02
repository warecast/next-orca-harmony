import { common } from '@kit.AbilityKit';
import { SshAttentionMeta, SshReconnectScheduler } from '../core/ssh-session-store-base';
import {
  AttentionEdgeTracker,
  extractSshHostKeyChallenge
} from '../core/ssh-session-store-helpers';
import { HerdrClient, HerdrRunTerminalParams } from './herdr-client';
import {
  buildHerdrHostId,
  HerdrAuthMethod,
  HerdrHostDraft,
  HerdrHostRecord,
  validateHerdrHostDraft
} from './herdr-host-config';
import { HerdrDeviceKeyMeta, HerdrHostStore } from './herdr-host-store';
import { herdrNativeOpenBridge } from './herdr-native-bridge';
import {
  applyHerdrEvent,
  classifyHerdrAttention,
  herdrDisplayCwd,
  herdrDisplayTitle,
  HerdrMachineInfo,
  HerdrTemplateInfo,
  HerdrTerminalInfo,
  sortHerdrTerminalsForInbox
} from './herdr-protocol';
import { isDemoShowcaseHostId } from '../../state/demo-mode-mask';
import { DemoHerdrShowcaseDataset } from './herdr-demo-showcase';
import { HerdrTerminalStreamDriver } from './herdr-terminal-stream-driver';

export type HerdrConnectionStatus =
  | 'idle'
  | 'connecting'
  | 'ready'
  | 'reconnecting'
  | 'auth-failed'
  | 'hc-missing'
  | 'error';

export interface HerdrHostKeyChallenge {
  errorCode: 'host_key_unknown' | 'host_key_mismatch';
  fingerprint: string;
  keyType: string;
}

export interface HerdrTrustAndSaveResult {
  ok: boolean;
  hostId: string;
  error: string;
  errorCode: string;
  challenge: HerdrHostKeyChallenge | null;
  keyBootstrapped: boolean;
}

export interface HerdrAttentionCounts {
  needsYou: number;
  working: number;
  error: number;
  total: number;
}

export interface HerdrExternalHooks {
  onStateChanged?: () => void;
  onAttention?: (
    hostId: string,
    hostName: string,
    terminalAddress: string,
    title: string,
    detail: string,
    meta?: SshAttentionMeta
  ) => void;
}

const MAX_RECONNECT_DELAY_MS = 30000;

@ObservedV2
export class HerdrSessionStore {
  @Trace rev: number = 0;
  dataRev: number = 0;
  private liveBumpTimer: number = -1;

  private hostStore: HerdrHostStore | null = null;
  private initialized: boolean = false;
  private readonly clients: Map<string, HerdrClient> = new Map();
  private readonly drivers: Map<string, HerdrTerminalStreamDriver> = new Map();
  private readonly statuses: Map<string, HerdrConnectionStatus> = new Map();
  private readonly errors: Map<string, string> = new Map();
  private readonly terminalsByHost: Map<string, Map<string, HerdrTerminalInfo>> = new Map();
  private readonly sortedInboxCache: Map<string, HerdrTerminalInfo[]> = new Map();
  private readonly templatesByHost: Map<string, HerdrTemplateInfo[]> = new Map();
  private readonly machinesByHost: Map<string, HerdrMachineInfo[]> = new Map();
  private readonly lastSeqByHost: Map<string, number> = new Map();
  private readonly reconnectScheduler: SshReconnectScheduler = new SshReconnectScheduler(2000, 4, MAX_RECONNECT_DELAY_MS);
  private readonly userDisconnected: Set<string> = new Set();
  private readonly attentionEdges: AttentionEdgeTracker = new AttentionEdgeTracker();
  private clipboardListener: ((text: string) => void) | null = null;
  private externalHooks: HerdrExternalHooks = {};
  private demoShowcaseEnabled: boolean = false;
  private demoHosts: HerdrHostRecord[] = [];
  private demoTerminalsByHost: Map<string, Map<string, HerdrTerminalInfo>> = new Map();
  private demoTemplatesByHost: Map<string, HerdrTemplateInfo[]> = new Map();
  private demoMachinesByHost: Map<string, HerdrMachineInfo[]> = new Map();

  setDemoShowcase(dataset: DemoHerdrShowcaseDataset | null): void {
    if (!dataset) {
      if (!this.demoShowcaseEnabled) {
        return;
      }
      this.demoShowcaseEnabled = false;
      this.demoHosts = [];
      this.demoTerminalsByHost = new Map();
      this.demoTemplatesByHost = new Map();
      this.demoMachinesByHost = new Map();
      this.sortedInboxCache.clear();
      this.bump();
      return;
    }
    this.demoShowcaseEnabled = true;
    this.demoHosts = dataset.hosts.slice();
    this.demoTerminalsByHost = dataset.terminalsByHost;
    this.demoTemplatesByHost = dataset.templatesByHost;
    this.demoMachinesByHost = dataset.machinesByHost;
    this.sortedInboxCache.clear();
    this.bump();
  }

  setClipboardListener(listener: ((text: string) => void) | null): void {
    this.clipboardListener = listener;
  }

  setExternalHooks(hooks: HerdrExternalHooks): void {
    this.externalHooks = hooks;
  }

  init(context: common.Context): void {
    if (this.initialized) {
      return;
    }
    this.hostStore = new HerdrHostStore(context);
    this.initialized = true;
    this.bump();
  }

  private bump(): void {
    if (this.liveBumpTimer !== -1) {
      clearTimeout(this.liveBumpTimer);
      this.liveBumpTimer = -1;
    }
    this.dataRev += 1;
    this.rev += 1;
    if (this.externalHooks.onStateChanged) {
      this.externalHooks.onStateChanged();
    }
  }

  private scheduleLiveBump(): void {
    this.dataRev += 1;
    if (this.externalHooks.onStateChanged) {
      this.externalHooks.onStateChanged();
    }
    if (this.liveBumpTimer !== -1) {
      return;
    }
    this.liveBumpTimer = setTimeout(() => {
      this.liveBumpTimer = -1;
      this.rev += 1;
    }, 400);
  }

  private maybeEmitTerminalAttention(hostId: string, term: HerdrTerminalInfo): void {
    const key = `${hostId}:${term.address}`;
    const next = classifyHerdrAttention(term);
    if (this.attentionEdges.observe(key, next) && this.externalHooks.onAttention) {
      const host = this.getHost(hostId);
      const hostName = host ? host.name : 'Herdr';
      const title = herdrDisplayTitle(term);
      const detail = term.status?.msg || '';
      const meta: SshAttentionMeta = {
        agentType: term.status?.app || term.template || '',
        cwd: herdrDisplayCwd(term),
        blockedKind: term.status?.kind || ''
      };
      this.externalHooks.onAttention(hostId, hostName, term.address, title, detail, meta);
    }
  }

  listHosts(): HerdrHostRecord[] {
    if (this.demoShowcaseEnabled) {
      return this.demoHosts.slice();
    }
    return this.hostStore ? this.hostStore.listHosts() : [];
  }

  getHost(hostId: string): HerdrHostRecord | undefined {
    if (this.demoShowcaseEnabled) {
      return this.demoHosts.find((h: HerdrHostRecord) => h.id === hostId);
    }
    return this.hostStore ? this.hostStore.getHost(hostId) : undefined;
  }

  getStatus(hostId: string): HerdrConnectionStatus {
    if (this.demoShowcaseEnabled) {
      return this.demoHosts.some((h: HerdrHostRecord) => h.id === hostId) ? 'ready' : 'idle';
    }
    return this.statuses.get(hostId) ?? 'idle';
  }

  getError(hostId: string): string {
    if (this.demoShowcaseEnabled) {
      return '';
    }
    return this.errors.get(hostId) ?? '';
  }

  getClient(hostId: string): HerdrClient | null {
    return this.clients.get(hostId) ?? null;
  }

  getStreamDriver(hostId: string): HerdrTerminalStreamDriver {
    let driver = this.drivers.get(hostId);
    if (!driver) {
      driver = new HerdrTerminalStreamDriver(
        () => this.clients.get(hostId) ?? null,
        (text: string) => {
          if (this.clipboardListener) {
            this.clipboardListener(text);
          }
        }
      );
      this.drivers.set(hostId, driver);
    }
    driver.syncClientBinding();
    return driver;
  }

  getInboxTerminals(hostId: string): HerdrTerminalInfo[] {
    const cached = this.sortedInboxCache.get(hostId);
    if (cached) {
      return cached;
    }
    const map = this.demoShowcaseEnabled
      ? this.demoTerminalsByHost.get(hostId)
      : this.terminalsByHost.get(hostId);
    if (!map) {
      return [];
    }
    const sorted = sortHerdrTerminalsForInbox(Array.from(map.values()));
    this.sortedInboxCache.set(hostId, sorted);
    return sorted;
  }

  getTerminal(hostId: string, address: string): HerdrTerminalInfo | undefined {
    const map = this.demoShowcaseEnabled
      ? this.demoTerminalsByHost.get(hostId)
      : this.terminalsByHost.get(hostId);
    return map?.get(address);
  }

  getTemplates(hostId: string): HerdrTemplateInfo[] {
    const src = this.demoShowcaseEnabled
      ? this.demoTemplatesByHost.get(hostId)
      : this.templatesByHost.get(hostId);
    return (src ?? []).slice();
  }

  getMachines(hostId: string): HerdrMachineInfo[] {
    const src = this.demoShowcaseEnabled
      ? this.demoMachinesByHost.get(hostId)
      : this.machinesByHost.get(hostId);
    return (src ?? []).slice();
  }

  getAttentionCounts(hostId: string): HerdrAttentionCounts {
    const map = this.demoShowcaseEnabled
      ? this.demoTerminalsByHost.get(hostId)
      : this.terminalsByHost.get(hostId);
    if (!map) {
      return { needsYou: 0, working: 0, error: 0, total: 0 };
    }
    let needsYou = 0;
    let working = 0;
    let error = 0;
    let total = 0;
    const list = Array.from(map.values());
    for (let i = 0; i < list.length; i++) {
      const term = list[i];
      if (!term.isFinished) {
        total += 1;
      }
      const bucket = classifyHerdrAttention(term);
      if (bucket === 'needs_you') {
        needsYou += 1;
      } else if (bucket === 'working') {
        working += 1;
      } else if (bucket === 'error') {
        error += 1;
      }
    }
    return { needsYou, working, error, total };
  }

  getTotalAttentionCounts(): HerdrAttentionCounts {
    let needsYou = 0;
    let working = 0;
    let error = 0;
    let total = 0;
    const hosts = this.listHosts();
    for (let i = 0; i < hosts.length; i++) {
      const c = this.getAttentionCounts(hosts[i].id);
      needsYou += c.needsYou;
      working += c.working;
      error += c.error;
      total += c.total;
    }
    return { needsYou, working, error, total };
  }

  getOnlineHostCount(): number {
    let online = 0;
    const hosts = this.listHosts();
    for (let i = 0; i < hosts.length; i++) {
      if (this.getStatus(hosts[i].id) === 'ready') {
        online += 1;
      }
    }
    return online;
  }

  connectAllIdleHosts(): void {
    if (this.demoShowcaseEnabled) {
      return;
    }
    const hosts = this.listHosts();
    for (let i = 0; i < hosts.length; i++) {
      const h = hosts[i];
      if (!this.userDisconnected.has(h.id) && this.getStatus(h.id) === 'idle') {
        void this.connectHost(h.id);
      }
    }
  }

  onNetworkAvailable(): void {
    if (this.demoShowcaseEnabled) {
      return;
    }
    const hosts = this.listHosts();
    for (let i = 0; i < hosts.length; i++) {
      const h = hosts[i];
      if (this.userDisconnected.has(h.id)) {
        continue;
      }
      const st = this.getStatus(h.id);
      if (st === 'idle' || st === 'reconnecting' || st === 'error') {
        this.reconnectScheduler.reset(h.id);
        void this.connectHost(h.id);
      }
    }
  }

  async refreshAllHosts(): Promise<void> {
    if (this.demoShowcaseEnabled) {
      return;
    }
    const hosts = this.listHosts();
    const tasks: Promise<void>[] = [];
    for (let i = 0; i < hosts.length; i++) {
      const h = hosts[i];
      if (this.getStatus(h.id) === 'ready') {
        tasks.push(this.refreshMetadata(h.id));
      } else if (!this.userDisconnected.has(h.id)) {
        tasks.push(this.connectHost(h.id).then(() => {}));
      }
    }
    await Promise.all(tasks);
  }

  readDeviceKeyMeta(): HerdrDeviceKeyMeta | null {
    return this.hostStore ? this.hostStore.readDeviceKeyMeta() : null;
  }

  async ensureDeviceKeypair(): Promise<HerdrDeviceKeyMeta> {
    if (!this.hostStore) {
      throw new Error('Herdr store is not initialized.');
    }
    const meta = await this.hostStore.getOrCreateDeviceKeypair();
    this.bump();
    return meta;
  }

  private clearReconnectTimer(hostId: string): void {
    this.reconnectScheduler.clearTimer(hostId);
  }

  private scheduleReconnect(hostId: string, slowBackoff: boolean = false): void {
    if (this.userDisconnected.has(hostId) || !this.getHost(hostId)) {
      return;
    }
    this.statuses.set(hostId, 'reconnecting');
    this.bump();
    this.reconnectScheduler.schedule(
      hostId,
      () => {
        if (!this.userDisconnected.has(hostId)) {
          void this.connectHost(hostId);
        }
      },
      slowBackoff
    );
  }

  async testAndTrustHost(
    draft: HerdrHostDraft,
    expectedHostKeyFingerprint: string,
    acceptUnknownHostKey: boolean
  ): Promise<HerdrTrustAndSaveResult> {
    if (!this.hostStore) {
      return { ok: false, hostId: '', error: 'Herdr store not initialized.', errorCode: 'dial_failed', challenge: null, keyBootstrapped: false };
    }
    const validation = validateHerdrHostDraft(draft);
    if (!validation.ok) {
      return { ok: false, hostId: '', error: validation.error, errorCode: 'invalid_config', challenge: null, keyBootstrapped: false };
    }
    const keyMeta = await this.hostStore.getOrCreateDeviceKeypair();
    const privateKey = await this.hostStore.readDevicePrivateKey();
    const requestedMethod: HerdrAuthMethod = draft.authMethod === 'password' ? 'password' : 'key';
    let password = '';
    let installAuthorizedKey = '';
    const wantBootstrap = requestedMethod === 'password' && draft.bootstrapDeviceKey !== false;

    if (requestedMethod === 'password') {
      password = draft.password ?? '';
      if (!password && draft.id && draft.id.length > 0) {
        password = await this.hostStore.readHostPassword(draft.id);
      }
      if (!password) {
        return {
          ok: false,
          hostId: '',
          error: 'herdr.pair.errorPasswordRequired',
          errorCode: 'invalid_config',
          challenge: null,
          keyBootstrapped: false
        };
      }
      if (wantBootstrap && keyMeta.authorizedKey.length > 0) {
        installAuthorizedKey = keyMeta.authorizedKey;
      }
    } else if (!privateKey) {
      return { ok: false, hostId: '', error: 'Device SSH private key unavailable.', errorCode: 'invalid_config', challenge: null, keyBootstrapped: false };
    }

    const openRes = await herdrNativeOpenBridge({
      host: validation.host,
      port: validation.port,
      username: validation.username,
      privateKey: privateKey || undefined,
      password: password || undefined,
      installAuthorizedKey: installAuthorizedKey || undefined,
      dialVia: validation.dialVia,
      expectedHostKeyFingerprint: expectedHostKeyFingerprint.trim(),
      acceptUnknownHostKey,
      remoteCommand: validation.remoteCommand
    });

    if (!openRes.ok) {
      const challenge = extractSshHostKeyChallenge(
        openRes.errorCode,
        openRes.hostKeyFingerprint,
        openRes.hostKeyType
      );
      if (challenge) {
        return {
          ok: false,
          hostId: '',
          error: openRes.error,
          errorCode: openRes.errorCode,
          challenge,
          keyBootstrapped: false
        };
      }
      return {
        ok: false,
        hostId: '',
        error: openRes.error,
        errorCode: openRes.errorCode,
        challenge: null,
        keyBootstrapped: false
      };
    }

    const keyBootstrapped = wantBootstrap && openRes.authorizedKeyInstalled;
    const savedAuthMethod: HerdrAuthMethod =
      requestedMethod === 'password' && !keyBootstrapped ? 'password' : 'key';

    const hostId = draft.id && draft.id.length > 0
      ? draft.id
      : buildHerdrHostId(validation.host, validation.port, validation.username);
    const record: HerdrHostRecord = {
      id: hostId,
      name: validation.name,
      host: validation.host,
      port: validation.port,
      username: validation.username,
      dialVia: validation.dialVia,
      authMethod: savedAuthMethod,
      hostKeyFingerprint: openRes.hostKeyFingerprint,
      hostKeyType: openRes.hostKeyType,
      remoteCommand: validation.remoteCommand,
      lastOpenedAt: Date.now(),
      lastCoreVersion: openRes.coreVersion
    };

    await this.disconnectHost(hostId);
    this.userDisconnected.delete(hostId);
    await this.hostStore.saveHost(record);
    if (savedAuthMethod === 'password') {
      await this.hostStore.saveHostPassword(hostId, password);
    } else {
      await this.hostStore.deleteHostPassword(hostId);
    }

    const client = new HerdrClient(openRes.bridgeId, openRes.wsUrl, openRes.wsToken);
    try {
      await this.attachAndBootstrapClient(hostId, client, openRes.coreVersion);
      return { ok: true, hostId, error: '', errorCode: '', challenge: null, keyBootstrapped };
    } catch (err) {
      await client.close();
      const message = err instanceof Error ? err.message : String(err);
      this.statuses.set(hostId, 'error');
      this.errors.set(hostId, message);
      this.bump();
      return { ok: false, hostId, error: message, errorCode: 'handshake_failed', challenge: null, keyBootstrapped };
    }
  }

  async connectHost(hostId: string): Promise<HerdrHostKeyChallenge | null> {
    if (this.demoShowcaseEnabled || isDemoShowcaseHostId(hostId)) {
      return null;
    }
    if (!this.hostStore) {
      return null;
    }
    const host = this.hostStore.getHost(hostId);
    if (!host) {
      return null;
    }
    const existing = this.clients.get(hostId);
    if (existing && existing.isConnected()) {
      return null;
    }

    this.userDisconnected.delete(hostId);
    this.clearReconnectTimer(hostId);
    this.statuses.set(hostId, 'connecting');
    this.errors.set(hostId, '');
    this.bump();

    const privateKey = await this.hostStore.readDevicePrivateKey();
    const password = host.authMethod === 'password'
      ? await this.hostStore.readHostPassword(hostId)
      : '';
    if (!privateKey && !password) {
      this.statuses.set(hostId, 'auth-failed');
      this.errors.set(hostId, 'SSH credentials missing.');
      this.bump();
      return null;
    }

    const openRes = await herdrNativeOpenBridge({
      host: host.host,
      port: host.port,
      username: host.username,
      privateKey: privateKey || undefined,
      password: password || undefined,
      dialVia: host.dialVia,
      expectedHostKeyFingerprint: host.hostKeyFingerprint,
      acceptUnknownHostKey: false,
      remoteCommand: host.remoteCommand
    });

    if (!openRes.ok) {
      const challenge = extractSshHostKeyChallenge(
        openRes.errorCode,
        openRes.hostKeyFingerprint,
        openRes.hostKeyType
      );
      if (challenge) {
        this.statuses.set(hostId, 'auth-failed');
        this.errors.set(hostId, openRes.error);
        this.bump();
        return challenge;
      }
      if (openRes.errorCode === 'auth_failed') {
        this.statuses.set(hostId, 'auth-failed');
        this.errors.set(hostId, openRes.error);
        this.bump();
        return null;
      }
      if (openRes.errorCode === 'hc_missing') {
        this.statuses.set(hostId, 'hc-missing');
        this.errors.set(hostId, openRes.error);
        this.bump();
        return null;
      }
      this.statuses.set(hostId, 'error');
      this.errors.set(hostId, openRes.error);
      this.bump();
      this.scheduleReconnect(hostId, openRes.errorCode === 'handshake_failed');
      return null;
    }

    const client = new HerdrClient(openRes.bridgeId, openRes.wsUrl, openRes.wsToken);
    try {
      await this.attachAndBootstrapClient(hostId, client, openRes.coreVersion);
      return null;
    } catch (err) {
      await client.close();
      this.statuses.set(hostId, 'error');
      this.errors.set(hostId, err instanceof Error ? err.message : String(err));
      this.bump();
      this.scheduleReconnect(hostId);
      return null;
    }
  }

  private async attachAndBootstrapClient(hostId: string, client: HerdrClient, coreVersion: string): Promise<void> {
    await client.connect();
    this.clients.set(hostId, client);
    this.reconnectScheduler.reset(hostId);
    this.statuses.set(hostId, 'ready');
    this.errors.set(hostId, '');
    this.drivers.get(hostId)?.syncClientBinding();

    client.setEventListener((ev: Record<string, Object>) => {
      let map = this.terminalsByHost.get(hostId);
      if (!map) {
        map = new Map<string, HerdrTerminalInfo>();
        this.terminalsByHost.set(hostId, map);
      }
      const prevSeq = this.lastSeqByHost.get(hostId) ?? 0;
      const applied = applyHerdrEvent(map, ev, prevSeq);
      this.lastSeqByHost.set(hostId, applied.lastSeq);
      if (applied.missed) {
        void this.refreshMetadata(hostId);
      }
      if (applied.changed) {
        this.sortedInboxCache.delete(hostId);
        if (applied.changedAddress) {
          const updatedTerm = map.get(applied.changedAddress);
          if (updatedTerm) {
            this.maybeEmitTerminalAttention(hostId, updatedTerm);
          }
        } else {
          map.forEach((term: HerdrTerminalInfo) => {
            this.maybeEmitTerminalAttention(hostId, term);
          });
        }
        this.scheduleLiveBump();
      }
    });

    client.setEventCloseListener(() => {
      if (this.clients.get(hostId) !== client || !client.isConnected()) {
        return;
      }
      void client.subscribeEvents().then((res) => {
        if (this.clients.get(hostId) !== client) {
          return;
        }
        const refreshed = new Map<string, HerdrTerminalInfo>();
        for (let i = 0; i < res.terminals.length; i++) {
          refreshed.set(res.terminals[i].address, res.terminals[i]);
          this.maybeEmitTerminalAttention(hostId, res.terminals[i]);
        }
        this.terminalsByHost.set(hostId, refreshed);
        this.sortedInboxCache.delete(hostId);
        this.lastSeqByHost.set(hostId, res.seq);
        this.bump();
        void this.refreshMetadata(hostId);
      }).catch(() => {
        void this.refreshMetadata(hostId);
      });
    });

    client.addConnectionListener((connected: boolean) => {
      if (!connected && this.clients.get(hostId) === client) {
        this.clients.delete(hostId);
        this.drivers.get(hostId)?.syncClientBinding();
        if (!this.userDisconnected.has(hostId)) {
          this.scheduleReconnect(hostId);
        } else {
          this.statuses.set(hostId, 'idle');
          this.bump();
        }
      }
    });

    const sub = await client.subscribeEvents();
    const map = new Map<string, HerdrTerminalInfo>();
    for (let i = 0; i < sub.terminals.length; i++) {
      map.set(sub.terminals[i].address, sub.terminals[i]);
      this.maybeEmitTerminalAttention(hostId, sub.terminals[i]);
    }
    this.terminalsByHost.set(hostId, map);
    this.sortedInboxCache.delete(hostId);
    this.lastSeqByHost.set(hostId, sub.seq);
    this.bump();

    if (this.hostStore) {
      void this.hostStore.touchHostOpened(hostId, coreVersion);
    }
    void this.refreshMetadata(hostId);
  }

  async refreshMetadata(hostId: string): Promise<void> {
    if (this.demoShowcaseEnabled || isDemoShowcaseHostId(hostId)) {
      return;
    }
    const client = this.clients.get(hostId);
    if (!client || !client.isConnected()) {
      return;
    }
    try {
      const listRes = await client.listTerminals(true);
      const map = new Map<string, HerdrTerminalInfo>();
      for (let i = 0; i < listRes.terminals.length; i++) {
        map.set(listRes.terminals[i].address, listRes.terminals[i]);
        this.maybeEmitTerminalAttention(hostId, listRes.terminals[i]);
      }
      this.terminalsByHost.set(hostId, map);
      this.sortedInboxCache.delete(hostId);
      this.machinesByHost.set(hostId, listRes.machines);
      this.bump();
    } catch {
      // Keep event-backed list on transient failure
    }
    try {
      const templates = await client.listTemplates();
      this.templatesByHost.set(hostId, templates);
      this.bump();
    } catch {
      // Templates are optional
    }
  }

  async acceptHostKeyAndReconnect(hostId: string, fingerprint: string, keyType: string): Promise<void> {
    if (!this.hostStore) {
      return;
    }
    await this.hostStore.updateHostKeyPin(hostId, fingerprint, keyType);
    this.bump();
    await this.connectHost(hostId);
  }

  async disconnectHost(hostId: string): Promise<void> {
    if (this.demoShowcaseEnabled || isDemoShowcaseHostId(hostId)) {
      return;
    }
    this.userDisconnected.add(hostId);
    this.reconnectScheduler.reset(hostId);
    const client = this.clients.get(hostId);
    this.clients.delete(hostId);
    if (client) {
      await client.close();
    }
    this.drivers.get(hostId)?.syncClientBinding();
    this.statuses.set(hostId, 'idle');
    this.bump();
  }

  async removeHost(hostId: string): Promise<void> {
    if (this.demoShowcaseEnabled || isDemoShowcaseHostId(hostId)) {
      return;
    }
    await this.disconnectHost(hostId);
    this.terminalsByHost.delete(hostId);
    this.sortedInboxCache.delete(hostId);
    this.templatesByHost.delete(hostId);
    this.machinesByHost.delete(hostId);
    this.lastSeqByHost.delete(hostId);
    this.attentionEdges.deleteHostPrefix(hostId);
    const driver = this.drivers.get(hostId);
    this.drivers.delete(hostId);
    driver?.dispose();
    if (this.hostStore) {
      await this.hostStore.removeHost(hostId);
    }
    this.bump();
  }

  async runTerminal(hostId: string, params: HerdrRunTerminalParams): Promise<HerdrTerminalInfo | null> {
    const client = this.clients.get(hostId);
    if (!client || !client.isConnected()) {
      throw new Error('Herdr host is not connected.');
    }
    const created = await client.runTerminal(params);
    if (created) {
      let map = this.terminalsByHost.get(hostId);
      if (!map) {
        map = new Map<string, HerdrTerminalInfo>();
        this.terminalsByHost.set(hostId, map);
      }
      map.set(created.address, created);
      this.sortedInboxCache.delete(hostId);
      this.bump();
    }
    return created;
  }

  async interruptTerminal(hostId: string, address: string): Promise<void> {
    const client = this.clients.get(hostId);
    if (!client || !client.isConnected()) {
      throw new Error('Herdr host is not connected.');
    }
    await client.interruptTerminal(address);
  }

  async killTerminal(hostId: string, address: string): Promise<void> {
    const client = this.clients.get(hostId);
    if (!client || !client.isConnected()) {
      throw new Error('Herdr host is not connected.');
    }
    await client.killTerminal(address);
    void this.refreshMetadata(hostId);
  }

  async readTerminal(hostId: string, address: string, lines?: number): Promise<Object> {
    const client = this.clients.get(hostId);
    if (!client || !client.isConnected()) {
      throw new Error('Herdr host is not connected.');
    }
    return client.readTerminal(address, lines);
  }

  async sendKeys(hostId: string, address: string, keys: string[]): Promise<void> {
    const client = this.clients.get(hostId);
    if (!client || !client.isConnected()) {
      throw new Error('Herdr host is not connected.');
    }
    await client.sendKeys(address, keys);
  }

  async putTerminalFile(hostId: string, address: string, fileName: string, base64Data: string): Promise<string> {
    const client = this.clients.get(hostId);
    if (!client || !client.isConnected()) {
      throw new Error('Herdr host is not connected.');
    }
    return client.putTerminalFile(address, fileName, base64Data);
  }
}

export const herdrStore: HerdrSessionStore = new HerdrSessionStore();
