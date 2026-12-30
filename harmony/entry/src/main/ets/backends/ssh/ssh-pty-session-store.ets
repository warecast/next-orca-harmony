import { common } from '@kit.AbilityKit';
import {
  TerminalStreamDriver,
  TerminalStreamDriverCallbacks
} from '../../application/terminal-stream-driver';
import { UnifiedInboxItem } from '../../application/unified-inbox';
import { applyOsc52ClipboardEvent } from '../core/osc52-clipboard-sink';
import { SingleFlightGenerationGuard } from '../core/single-flight-guard';
import { SshHostDraft, SshHostRecord } from '../core/ssh-host-config';
import { sshNativeOpenBridge } from '../core/ssh-native-bridge';
import { SshAttentionMeta, SshExternalHooks, SshReconnectScheduler } from '../core/ssh-session-store-base';
import {
  AttentionEdgeTracker,
  extractSshHostKeyChallenge,
  SshHostKeyChallenge
} from '../core/ssh-session-store-helpers';
import { Osc52ClipboardEvent, Osc7501StatusEvent } from '../core/terminal-osc-observer';
import { SshPtyClient } from './ssh-pty-client';
import {
  buildSshPtyHostId,
  SshPtyDeviceKeyMeta,
  SshPtyHostStore,
  validateSshPtyHostDraft
} from './ssh-pty-host-store';
import {
  normalizePtyDimensions,
  projectPtyHostToUnified,
  PtyAttentionState
} from './ssh-pty-protocol';

export type SshPtyConnectionStatus =
  | 'idle'
  | 'connecting'
  | 'ready'
  | 'reconnecting'
  | 'auth-failed'
  | 'error';

export interface SshPtyTrustAndSaveResult {
  ok: boolean;
  hostId: string;
  error: string;
  errorCode: string;
  challenge: SshHostKeyChallenge | null;
}

/** Adapts SshPtyClient (raw PTY over loopback WS) to TerminalStreamDriver. */
export class SshPtyTerminalStreamDriver implements TerminalStreamDriver {
  private readonly getClient: () => SshPtyClient | null;
  private readonly guard: SingleFlightGenerationGuard = new SingleFlightGenerationGuard();
  private readonly connectionListeners: Set<(connected: boolean) => void> = new Set();
  private boundClient: SshPtyClient | null = null;
  private unsubBoundClient: (() => void) | null = null;
  private openFlag: boolean = false;
  private lastCols: number = 0;
  private lastRows: number = 0;

  constructor(getClient: () => SshPtyClient | null) {
    this.getClient = getClient;
  }

  syncClientBinding(): void {
    const next = this.getClient();
    if (next === this.boundClient) {
      return;
    }
    if (this.unsubBoundClient) {
      this.unsubBoundClient();
      this.unsubBoundClient = null;
    }
    this.boundClient = next;
    if (next) {
      this.unsubBoundClient = next.addConnectionListener((connected: boolean) => {
        if (!connected) {
          this.openFlag = false;
        }
        const list = Array.from(this.connectionListeners);
        for (let i = 0; i < list.length; i++) {
          list[i](connected);
        }
      });
    }
    const connected = next !== null && next.isConnected();
    const list = Array.from(this.connectionListeners);
    for (let i = 0; i < list.length; i++) {
      list[i](connected);
    }
  }

  isConnected(): boolean {
    const client = this.getClient();
    return client !== null && client.isConnected();
  }

  isOpen(): boolean {
    const client = this.getClient();
    return this.openFlag && client !== null && client.isConnected();
  }

  addConnectionListener(listener: (connected: boolean) => void): () => void {
    this.syncClientBinding();
    this.connectionListeners.add(listener);
    return () => {
      this.connectionListeners.delete(listener);
    };
  }

  async open(
    _handle: string,
    cols: number,
    rows: number,
    _fontScale: number,
    _terminalTheme: Record<string, Object> | undefined,
    _fontStyle: Record<string, Object> | undefined,
    _preserveScroll: boolean,
    callbacks: TerminalStreamDriverCallbacks
  ): Promise<void> {
    this.syncClientBinding();
    const client = this.getClient();
    if (!client || !client.isConnected()) {
      callbacks.onStateChange('error');
      callbacks.onError('SSH host is not connected.');
      return;
    }
    const gen = this.guard.next();
    const dims = normalizePtyDimensions(cols, rows);
    this.lastCols = dims.cols;
    this.lastRows = dims.rows;
    callbacks.onStateChange('opening');
    await client.sendResize(dims.cols, dims.rows);
    if (!this.guard.isCurrent(gen)) {
      return;
    }
    const replay = client.getReplayBuffer();
    if (replay.length > 0) {
      callbacks.onOutput(replay);
    }
    client.attachOutput((chunk: string) => {
      if (this.guard.isCurrent(gen)) {
        callbacks.onOutput(chunk);
      }
    });
    this.openFlag = true;
    callbacks.onStateChange('live');
  }

  async fit(_handle: string, cols: number, rows: number): Promise<void> {
    const client = this.getClient();
    if (!client || !client.isConnected()) {
      return;
    }
    const dims = normalizePtyDimensions(cols, rows);
    if (dims.cols === this.lastCols && dims.rows === this.lastRows) {
      return;
    }
    this.lastCols = dims.cols;
    this.lastRows = dims.rows;
    await client.sendResize(dims.cols, dims.rows);
  }

  async sendInput(_handle: string, bytes: string, _isQueryReply: boolean): Promise<boolean> {
    const client = this.getClient();
    if (!client || !client.isConnected()) {
      return false;
    }
    return client.sendInput(bytes);
  }

  async close(): Promise<void> {
    this.guard.next();
    this.openFlag = false;
    const client = this.getClient();
    client?.attachOutput(null);
  }
}

function mapOscState(raw: string): PtyAttentionState {
  const s = raw.trim().toLowerCase();
  if (s === 'blocked' || s === 'waiting' || s === 'permission' || s === 'needs-input' || s === 'needs_you') {
    return 'needs_you';
  }
  if (s === 'working' || s === 'running' || s === 'busy') {
    return 'working';
  }
  if (s === 'error' || s === 'failed') {
    return 'error';
  }
  if (s === 'done' || s === 'completed') {
    return 'done';
  }
  return 'idle';
}

@ObservedV2
export class SshPtySessionStore {
  @Trace rev: number = 0;

  private hostStore: SshPtyHostStore | null = null;
  private initialized: boolean = false;
  private readonly clients: Map<string, SshPtyClient> = new Map();
  private readonly drivers: Map<string, SshPtyTerminalStreamDriver> = new Map();
  private readonly statuses: Map<string, SshPtyConnectionStatus> = new Map();
  private readonly errors: Map<string, string> = new Map();
  private readonly oscByHost: Map<string, Osc7501StatusEvent> = new Map();
  private readonly activityAtByHost: Map<string, number> = new Map();
  private readonly reconnectScheduler: SshReconnectScheduler = new SshReconnectScheduler(1500, 5, 30000);
  private readonly userDisconnected: Set<string> = new Set();
  private readonly attentionEdges: AttentionEdgeTracker = new AttentionEdgeTracker();
  private clipboardListener: ((text: string) => void) | null = null;
  private externalHooks: SshExternalHooks = {};
  private demoSuppressed: boolean = false;

  private bump(): void {
    this.rev += 1;
    this.externalHooks.onStateChanged?.();
  }

  setDemoSuppressed(suppressed: boolean): void {
    if (this.demoSuppressed === suppressed) {
      return;
    }
    this.demoSuppressed = suppressed;
    this.bump();
  }

  setClipboardListener(listener: ((text: string) => void) | null): void {
    this.clipboardListener = listener;
  }

  setExternalHooks(hooks: SshExternalHooks): void {
    this.externalHooks = hooks;
  }

  init(context: common.Context): void {
    if (this.initialized) {
      return;
    }
    this.hostStore = new SshPtyHostStore(context);
    this.initialized = true;
    this.bump();
  }

  listHosts(): SshHostRecord[] {
    if (this.demoSuppressed) {
      return [];
    }
    return this.hostStore ? this.hostStore.listHosts() : [];
  }

  getHost(hostId: string): SshHostRecord | undefined {
    if (this.demoSuppressed) {
      return undefined;
    }
    return this.hostStore ? this.hostStore.getHost(hostId) : undefined;
  }

  getStatus(hostId: string): SshPtyConnectionStatus {
    return this.statuses.get(hostId) ?? 'idle';
  }

  getError(hostId: string): string {
    return this.errors.get(hostId) ?? '';
  }

  getAttention(hostId: string): PtyAttentionState {
    const status = this.getStatus(hostId);
    if (status !== 'ready') {
      return 'idle';
    }
    const ev = this.oscByHost.get(hostId);
    return ev ? mapOscState(ev.state) : 'idle';
  }

  getOscEvent(hostId: string): Osc7501StatusEvent | undefined {
    return this.oscByHost.get(hostId);
  }

  readDeviceKeyMeta(): SshPtyDeviceKeyMeta | null {
    return this.hostStore ? this.hostStore.readDeviceKeyMeta() : null;
  }

  async ensureDeviceKeypair(): Promise<SshPtyDeviceKeyMeta> {
    if (!this.hostStore) {
      throw new Error('SSH host store is not initialized.');
    }
    const meta = await this.hostStore.ensureDeviceKeypair();
    this.bump();
    return meta;
  }

  getStreamDriver(hostId: string): TerminalStreamDriver {
    let driver = this.drivers.get(hostId);
    if (!driver) {
      driver = new SshPtyTerminalStreamDriver(() => this.clients.get(hostId) ?? null);
      this.drivers.set(hostId, driver);
    }
    return driver;
  }

  getUnifiedInboxItems(): UnifiedInboxItem[] {
    if (this.demoSuppressed) {
      return [];
    }
    const hosts = this.listHosts();
    const out: UnifiedInboxItem[] = [];
    for (let i = 0; i < hosts.length; i++) {
      const h = hosts[i];
      const att = this.getAttention(h.id);
      if (att === 'idle') {
        continue;
      }
      const ev = this.oscByHost.get(h.id);
      out.push(
        projectPtyHostToUnified(
          h.id,
          h.name,
          `${h.username}@${h.host}:${h.port}`,
          att,
          ev?.title || h.name,
          ev?.msg || '',
          this.activityAtByHost.get(h.id) ?? h.lastOpenedAt,
          this.getStatus(h.id) === 'ready'
        )
      );
    }
    return out;
  }

  async sendInterrupt(hostId: string): Promise<void> {
    const client = this.clients.get(hostId);
    if (client && client.isConnected()) {
      await client.sendInput('\x03');
    }
  }

  private attachClient(hostId: string, client: SshPtyClient): void {
    client.setListeners({
      onOscStatus: (ev: Osc7501StatusEvent) => {
        this.oscByHost.set(hostId, ev);
        const now = Date.now();
        this.activityAtByHost.set(hostId, now);
        const att = mapOscState(ev.state);
        if (this.attentionEdges.observe(`${hostId}:pty`, att)) {
          const hostName = this.getHost(hostId)?.name ?? hostId;
          const meta: SshAttentionMeta = {
            agentType: ev.app || '',
            blockedKind: ev.kind || ''
          };
          this.externalHooks.onAttention?.(
            hostId,
            hostName,
            'pty',
            ev.title || hostName,
            ev.msg || '',
            meta
          );
        }
        this.bump();
      },
      onClipboard: (ev: Osc52ClipboardEvent) => {
        const text = applyOsc52ClipboardEvent(ev);
        if (text) {
          this.clipboardListener?.(text);
        }
      },
      onExit: () => {
        this.handleDisconnect(hostId);
      }
    });
  }

  private handleDisconnect(hostId: string): void {
    if (this.clients.has(hostId)) {
      this.clients.delete(hostId);
    }
    this.drivers.get(hostId)?.syncClientBinding();
    if (this.userDisconnected.has(hostId)) {
      this.statuses.set(hostId, 'idle');
      this.bump();
      return;
    }
    this.statuses.set(hostId, 'reconnecting');
    this.bump();
    this.reconnectScheduler.schedule(hostId, () => {
      if (!this.userDisconnected.has(hostId) && this.getStatus(hostId) === 'reconnecting') {
        void this.connectHost(hostId);
      }
    });
  }

  async testAndTrustHost(
    draft: SshHostDraft,
    expectedHostKeyFingerprint: string,
    acceptUnknownHostKey: boolean
  ): Promise<SshPtyTrustAndSaveResult> {
    if (!this.hostStore) {
      return {
        ok: false,
        hostId: '',
        error: 'SSH host store is not initialized.',
        errorCode: 'invalid_config',
        challenge: null
      };
    }
    const validated = validateSshPtyHostDraft(draft);
    if (!validated.ok) {
      return {
        ok: false,
        hostId: '',
        error: validated.error,
        errorCode: 'invalid_config',
        challenge: null
      };
    }

    const usePassword = validated.authMethod === 'password';
    let effectivePassword = draft.password ?? '';
    let privateKey = '';
    let installAuthorizedKey = '';
    if (usePassword) {
      if (!effectivePassword && draft.id) {
        effectivePassword = await this.hostStore.readHostPassword(draft.id);
      }
      if (!effectivePassword) {
        return {
          ok: false,
          hostId: '',
          error: 'ssh.pair.errorPasswordRequired',
          errorCode: 'invalid_config',
          challenge: null
        };
      }
      if (draft.bootstrapDeviceKey !== false) {
        try {
          const meta = await this.hostStore.ensureDeviceKeypair();
          installAuthorizedKey = meta.authorizedKey;
        } catch {
          // Non-fatal: still allow password-only PTY session.
        }
      }
    } else {
      await this.hostStore.ensureDeviceKeypair();
      privateKey = await this.hostStore.readPrivateKey();
    }

    const openRes = await sshNativeOpenBridge({
      mode: 'pty',
      host: validated.host,
      port: validated.port,
      username: validated.username,
      privateKey: usePassword ? undefined : privateKey,
      password: usePassword ? effectivePassword : undefined,
      installAuthorizedKey: installAuthorizedKey || undefined,
      dialVia: validated.dialVia,
      expectedHostKeyFingerprint,
      acceptUnknownHostKey,
      remoteCommand: validated.remoteCommand || undefined,
      cols: 80,
      rows: 24
    });

    if (!openRes.ok) {
      const challenge = extractSshHostKeyChallenge(
        openRes.errorCode,
        openRes.hostKeyFingerprint,
        openRes.hostKeyType
      );
      return {
        ok: false,
        hostId: '',
        error: openRes.error,
        errorCode: openRes.errorCode,
        challenge
      };
    }

    const hostId = draft.id || buildSshPtyHostId(validated.host, validated.port, validated.username);
    const savedAuthMethod = openRes.authorizedKeyInstalled ? 'key' : validated.authMethod;
    const record: SshHostRecord = {
      id: hostId,
      name: validated.name,
      host: validated.host,
      port: validated.port,
      username: validated.username,
      dialVia: validated.dialVia,
      authMethod: savedAuthMethod,
      hostKeyFingerprint: openRes.hostKeyFingerprint || expectedHostKeyFingerprint,
      hostKeyType: openRes.hostKeyType,
      remoteCommand: validated.remoteCommand,
      lastOpenedAt: Date.now(),
      lastCoreVersion: ''
    };
    await this.hostStore.saveHost(record);
    if (savedAuthMethod === 'password' && effectivePassword.length > 0) {
      await this.hostStore.saveHostPassword(hostId, effectivePassword);
    } else {
      await this.hostStore.deleteHostPassword(hostId);
    }

    const prevClient = this.clients.get(hostId);
    if (prevClient) {
      await prevClient.close();
    }
    const client = new SshPtyClient(openRes.bridgeId, openRes.wsUrl, openRes.wsToken);
    try {
      await client.connect();
    } catch (err) {
      await client.close();
      return {
        ok: false,
        hostId,
        error: err instanceof Error ? err.message : String(err),
        errorCode: 'dial_failed',
        challenge: null
      };
    }
    this.userDisconnected.delete(hostId);
    this.reconnectScheduler.reset(hostId);
    this.clients.set(hostId, client);
    this.attachClient(hostId, client);
    this.drivers.get(hostId)?.syncClientBinding();
    this.statuses.set(hostId, 'ready');
    this.errors.delete(hostId);
    this.bump();
    return { ok: true, hostId, error: '', errorCode: '', challenge: null };
  }

  async connectHost(hostId: string): Promise<SshHostKeyChallenge | null> {
    if (this.demoSuppressed || !this.hostStore) {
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
    this.statuses.set(hostId, 'connecting');
    this.errors.delete(hostId);
    this.bump();

    const usePassword = host.authMethod === 'password';
    const secret = usePassword
      ? await this.hostStore.readHostPassword(hostId)
      : await this.hostStore.readPrivateKey();
    if (!secret) {
      this.statuses.set(hostId, 'auth-failed');
      this.errors.set(hostId, usePassword ? 'ssh.pair.errorPasswordRequired' : 'ssh.pair.errorKeyMissing');
      this.bump();
      return null;
    }

    const openRes = await sshNativeOpenBridge({
      mode: 'pty',
      host: host.host,
      port: host.port,
      username: host.username,
      privateKey: usePassword ? undefined : secret,
      password: usePassword ? secret : undefined,
      dialVia: host.dialVia,
      expectedHostKeyFingerprint: host.hostKeyFingerprint,
      acceptUnknownHostKey: host.hostKeyFingerprint.length === 0,
      remoteCommand: host.remoteCommand || undefined,
      cols: 80,
      rows: 24
    });

    if (!openRes.ok) {
      const challenge = extractSshHostKeyChallenge(
        openRes.errorCode,
        openRes.hostKeyFingerprint,
        openRes.hostKeyType
      );
      if (challenge) {
        this.statuses.set(hostId, 'error');
        this.errors.set(hostId, openRes.error);
        this.bump();
        return challenge;
      }
      this.statuses.set(hostId, openRes.errorCode === 'auth_failed' ? 'auth-failed' : 'error');
      this.errors.set(hostId, openRes.error);
      this.bump();
      return null;
    }

    const client = new SshPtyClient(openRes.bridgeId, openRes.wsUrl, openRes.wsToken);
    try {
      await client.connect();
    } catch (err) {
      await client.close();
      this.statuses.set(hostId, 'error');
      this.errors.set(hostId, err instanceof Error ? err.message : String(err));
      this.bump();
      return null;
    }
    this.reconnectScheduler.reset(hostId);
    this.clients.set(hostId, client);
    this.attachClient(hostId, client);
    this.drivers.get(hostId)?.syncClientBinding();
    this.statuses.set(hostId, 'ready');
    this.errors.delete(hostId);
    this.bump();
    return null;
  }

  async acceptHostKeyAndReconnect(hostId: string, fingerprint: string, keyType: string): Promise<void> {
    if (!this.hostStore) {
      return;
    }
    const host = this.hostStore.getHost(hostId);
    if (!host) {
      return;
    }
    await this.hostStore.saveHost({
      id: host.id,
      name: host.name,
      host: host.host,
      port: host.port,
      username: host.username,
      dialVia: host.dialVia,
      authMethod: host.authMethod,
      hostKeyFingerprint: fingerprint,
      hostKeyType: keyType,
      remoteCommand: host.remoteCommand,
      lastOpenedAt: host.lastOpenedAt,
      lastCoreVersion: host.lastCoreVersion
    });
    await this.connectHost(hostId);
  }

  connectAllIdleHosts(): void {
    if (this.demoSuppressed) {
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
    if (this.demoSuppressed) {
      return;
    }
    const hosts = this.listHosts();
    for (let i = 0; i < hosts.length; i++) {
      const h = hosts[i];
      const st = this.getStatus(h.id);
      if (!this.userDisconnected.has(h.id) && (st === 'idle' || st === 'reconnecting' || st === 'error')) {
        void this.connectHost(h.id);
      }
    }
  }

  async disconnectHost(hostId: string): Promise<void> {
    this.userDisconnected.add(hostId);
    this.reconnectScheduler.reset(hostId);
    const client = this.clients.get(hostId);
    if (client) {
      this.clients.delete(hostId);
      await client.close();
    }
    this.drivers.get(hostId)?.syncClientBinding();
    this.statuses.set(hostId, 'idle');
    this.bump();
  }

  async removeHost(hostId: string): Promise<void> {
    await this.disconnectHost(hostId);
    this.oscByHost.delete(hostId);
    this.activityAtByHost.delete(hostId);
    this.errors.delete(hostId);
    this.attentionEdges.deleteHostPrefix(hostId);
    await this.hostStore?.removeHost(hostId);
    this.bump();
  }
}

export const sshPtyStore: SshPtySessionStore = new SshPtySessionStore();
