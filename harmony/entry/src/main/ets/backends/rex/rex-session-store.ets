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
import { RexClient } from './rex-client';
import {
  buildRexHostId,
  RexDeviceKeyMeta,
  RexHostStore,
  validateRexHostDraft
} from './rex-host-store';
import {
  classifyRexAttention,
  projectRexBlockToUnified,
  RexBlockSummary,
  RexSessionSummary
} from './rex-protocol';

export type RexConnectionStatus =
  | 'idle'
  | 'connecting'
  | 'ready'
  | 'reconnecting'
  | 'auth-failed'
  | 'error';

export interface RexTrustAndSaveResult {
  ok: boolean;
  hostId: string;
  error: string;
  errorCode: string;
  challenge: SshHostKeyChallenge | null;
}

export interface RexAttentionCounts {
  needsYou: number;
  working: number;
  error: number;
  total: number;
}

function splitTargetId(targetId: string): [string, string] {
  const idx = targetId.indexOf('/');
  if (idx < 0) {
    return ['', targetId];
  }
  return [targetId.slice(0, idx), targetId.slice(idx + 1)];
}

/** Adapts RexClient (SSH Unix-socket bridge -> rex.control.v1 / rex.data.terminal.v1) to TerminalStreamDriver. */
export class RexTerminalStreamDriver implements TerminalStreamDriver {
  private readonly getClient: () => RexClient | null;
  private readonly guard: SingleFlightGenerationGuard = new SingleFlightGenerationGuard();
  private readonly connectionListeners: Set<(connected: boolean) => void> = new Set();
  private boundClient: RexClient | null = null;
  private unsubBoundClient: (() => void) | null = null;
  private openFlag: boolean = false;
  private activeSessionId: string = '';
  private activeBlockId: string = '';
  private lastCols: number = 0;
  private lastRows: number = 0;

  constructor(getClient: () => RexClient | null) {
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
    handle: string,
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
      callbacks.onError('Rex host is not connected.');
      return;
    }
    const pair = splitTargetId(handle);
    const sessionId = pair[0];
    const blockId = pair[1];
    if (!sessionId || !blockId) {
      callbacks.onStateChange('error');
      callbacks.onError('Invalid Rex terminal target.');
      return;
    }
    const gen = this.guard.next();
    this.activeSessionId = sessionId;
    this.activeBlockId = blockId;
    this.lastCols = cols;
    this.lastRows = rows;
    callbacks.onStateChange('opening');
    try {
      await client.resizeTerminal(sessionId, blockId, cols, rows);
      await client.attachBlockData(
        sessionId,
        blockId,
        (chunk: string) => {
          if (this.guard.isCurrent(gen)) {
            callbacks.onOutput(chunk);
          }
        },
        (reason: string) => {
          if (this.guard.isCurrent(gen)) {
            this.openFlag = false;
            callbacks.onStateChange('ended');
            callbacks.onError(reason);
          }
        }
      );
      if (!this.guard.isCurrent(gen)) {
        return;
      }
      this.openFlag = true;
      callbacks.onStateChange('live');
    } catch (err) {
      if (this.guard.isCurrent(gen)) {
        this.openFlag = false;
        callbacks.onStateChange('error');
        callbacks.onError(err instanceof Error ? err.message : String(err));
      }
    }
  }

  async fit(handle: string, cols: number, rows: number): Promise<void> {
    const client = this.getClient();
    if (!client || !client.isConnected()) {
      return;
    }
    if (cols === this.lastCols && rows === this.lastRows) {
      return;
    }
    const pair = splitTargetId(handle);
    const sessionId = pair[0] || this.activeSessionId;
    const blockId = pair[1] || this.activeBlockId;
    if (!sessionId || !blockId) {
      return;
    }
    this.lastCols = cols;
    this.lastRows = rows;
    await client.resizeTerminal(sessionId, blockId, cols, rows);
  }

  async sendInput(handle: string, bytes: string, _isQueryReply: boolean): Promise<boolean> {
    const client = this.getClient();
    if (!client || !client.isConnected()) {
      return false;
    }
    const pair = splitTargetId(handle);
    const sessionId = pair[0] || this.activeSessionId;
    const blockId = pair[1] || this.activeBlockId;
    if (!sessionId || !blockId) {
      return false;
    }
    return client.writeTerminal(sessionId, blockId, bytes);
  }

  async close(): Promise<void> {
    this.guard.next();
    this.openFlag = false;
    this.activeSessionId = '';
    this.activeBlockId = '';
    const client = this.getClient();
    if (client) {
      await client.detachBlockData();
    }
  }
}

@ObservedV2
export class RexSessionStore {
  @Trace rev: number = 0;

  private hostStore: RexHostStore | null = null;
  private initialized: boolean = false;
  private readonly clients: Map<string, RexClient> = new Map();
  private readonly drivers: Map<string, RexTerminalStreamDriver> = new Map();
  private readonly statuses: Map<string, RexConnectionStatus> = new Map();
  private readonly errors: Map<string, string> = new Map();
  private readonly sessionsByHost: Map<string, RexSessionSummary[]> = new Map();
  private readonly blocksByHost: Map<string, RexBlockSummary[]> = new Map();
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
    this.hostStore = new RexHostStore(context);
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

  getStatus(hostId: string): RexConnectionStatus {
    return this.statuses.get(hostId) ?? 'idle';
  }

  getError(hostId: string): string {
    return this.errors.get(hostId) ?? '';
  }

  getSessions(hostId: string): RexSessionSummary[] {
    return (this.sessionsByHost.get(hostId) ?? []).slice();
  }

  getBlocks(hostId: string): RexBlockSummary[] {
    return (this.blocksByHost.get(hostId) ?? []).slice();
  }

  getAttentionCounts(hostId: string): RexAttentionCounts {
    const blocks = this.blocksByHost.get(hostId) ?? [];
    let needsYou = 0;
    let working = 0;
    let error = 0;
    for (let i = 0; i < blocks.length; i++) {
      const att = classifyRexAttention(blocks[i]);
      if (att === 'needs_you') {
        needsYou += 1;
      } else if (att === 'working') {
        working += 1;
      } else if (att === 'error') {
        error += 1;
      }
    }
    return { needsYou, working, error, total: blocks.length };
  }

  readDeviceKeyMeta(): RexDeviceKeyMeta | null {
    return this.hostStore ? this.hostStore.readDeviceKeyMeta() : null;
  }

  async ensureDeviceKeypair(): Promise<RexDeviceKeyMeta> {
    if (!this.hostStore) {
      throw new Error('Rex host store is not initialized.');
    }
    const meta = await this.hostStore.ensureDeviceKeypair();
    this.bump();
    return meta;
  }

  getStreamDriver(hostId: string): TerminalStreamDriver {
    let driver = this.drivers.get(hostId);
    if (!driver) {
      driver = new RexTerminalStreamDriver(() => this.clients.get(hostId) ?? null);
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
      const blocks = this.blocksByHost.get(h.id) ?? [];
      const activityAt = this.activityAtByHost.get(h.id) ?? h.lastOpenedAt;
      for (let j = 0; j < blocks.length; j++) {
        const blk = blocks[j];
        if (classifyRexAttention(blk) === 'idle') {
          continue;
        }
        out.push(projectRexBlockToUnified(h.id, h.name, blk, activityAt));
      }
    }
    return out;
  }

  private applyOscStatus(hostId: string, sessionId: string, blockId: string, ev: Osc7501StatusEvent): void {
    const blocks = this.blocksByHost.get(hostId) ?? [];
    for (let i = 0; i < blocks.length; i++) {
      if (blocks[i].sessionId === sessionId && blocks[i].blockId === blockId) {
        blocks[i].statusState = ev.state;
        blocks[i].statusKind = ev.kind;
        blocks[i].statusMsg = ev.msg;
        if (ev.title) {
          blocks[i].title = ev.title;
        }
        const att = classifyRexAttention(blocks[i]);
        if (this.attentionEdges.observe(`${hostId}:${sessionId}/${blockId}`, att)) {
          const hostName = this.getHost(hostId)?.name ?? 'Rex';
          const meta: SshAttentionMeta = {
            agentType: ev.app || '',
            cwd: blocks[i].cwd || '',
            blockedKind: ev.kind || ''
          };
          this.externalHooks.onAttention?.(
            hostId,
            hostName,
            `${sessionId}/${blockId}`,
            blocks[i].title || blockId,
            ev.msg || '',
            meta
          );
        }
        break;
      }
    }
    this.activityAtByHost.set(hostId, Date.now());
    this.bump();
  }

  private attachClient(hostId: string, client: RexClient): void {
    client.setListeners({
      onEvent: () => {
        void this.refreshTopology(hostId);
      },
      onOscStatus: (sessionId: string, blockId: string, ev: Osc7501StatusEvent) => {
        this.applyOscStatus(hostId, sessionId, blockId, ev);
      },
      onClipboard: (ev: Osc52ClipboardEvent) => {
        const text = applyOsc52ClipboardEvent(ev);
        if (text) {
          this.clipboardListener?.(text);
        }
      },
      onDataClose: () => {
        void this.refreshTopology(hostId);
      }
    });
    client.addConnectionListener((connected: boolean) => {
      if (!connected && this.clients.get(hostId) === client) {
        this.clients.delete(hostId);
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
    });
  }

  async refreshTopology(hostId: string): Promise<void> {
    const client = this.clients.get(hostId);
    if (!client || !client.isConnected()) {
      return;
    }
    try {
      const data = await client.bootstrap();
      this.sessionsByHost.set(hostId, data.sessions);
      this.blocksByHost.set(hostId, data.blocks);
      this.activityAtByHost.set(hostId, Date.now());
      this.bump();
    } catch {
      // Keep last snapshot on transient failure.
    }
  }

  async testAndTrustHost(
    draft: SshHostDraft,
    expectedHostKeyFingerprint: string,
    acceptUnknownHostKey: boolean
  ): Promise<RexTrustAndSaveResult> {
    if (!this.hostStore) {
      return {
        ok: false,
        hostId: '',
        error: 'Rex host store is not initialized.',
        errorCode: 'invalid_config',
        challenge: null
      };
    }
    const validated = validateRexHostDraft(draft);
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
          error: 'rex.pair.errorPasswordRequired',
          errorCode: 'invalid_config',
          challenge: null
        };
      }
      if (draft.bootstrapDeviceKey !== false) {
        try {
          const meta = await this.hostStore.ensureDeviceKeypair();
          installAuthorizedKey = meta.authorizedKey;
        } catch {
          // Non-fatal: still allow password auth.
        }
      }
    } else {
      await this.hostStore.ensureDeviceKeypair();
      privateKey = await this.hostStore.readPrivateKey();
    }

    const openRes = await sshNativeOpenBridge({
      mode: 'rex',
      host: validated.host,
      port: validated.port,
      username: validated.username,
      privateKey: usePassword ? undefined : privateKey,
      password: usePassword ? effectivePassword : undefined,
      installAuthorizedKey: installAuthorizedKey || undefined,
      dialVia: validated.dialVia,
      expectedHostKeyFingerprint,
      acceptUnknownHostKey,
      remoteCommand: validated.remoteCommand || undefined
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

    const hostId = draft.id || buildRexHostId(validated.host, validated.port, validated.username);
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
      lastCoreVersion: 'rex'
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
    const client = new RexClient(openRes.bridgeId, openRes.wsUrl, openRes.wsToken);
    try {
      await client.connect();
    } catch (err) {
      await client.close();
      return {
        ok: false,
        hostId,
        error: err instanceof Error ? err.message : String(err),
        errorCode: 'handshake_failed',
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
    void this.refreshTopology(hostId);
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
      this.errors.set(hostId, usePassword ? 'rex.pair.errorPasswordRequired' : 'rex.pair.errorKeyMissing');
      this.bump();
      return null;
    }

    const openRes = await sshNativeOpenBridge({
      mode: 'rex',
      host: host.host,
      port: host.port,
      username: host.username,
      privateKey: usePassword ? undefined : secret,
      password: usePassword ? secret : undefined,
      dialVia: host.dialVia,
      expectedHostKeyFingerprint: host.hostKeyFingerprint,
      acceptUnknownHostKey: host.hostKeyFingerprint.length === 0,
      remoteCommand: host.remoteCommand || undefined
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

    const client = new RexClient(openRes.bridgeId, openRes.wsUrl, openRes.wsToken);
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
    void this.refreshTopology(hostId);
    return null;
  }

  async acceptHostKeyAndReconnect(hostId: string, fingerprint: string, keyType: string): Promise<void> {
    if (!this.hostStore) {
      return;
    }
    await this.hostStore.updateHostKeyPin(hostId, fingerprint, keyType);
    await this.connectHost(hostId);
  }

  async sendInterrupt(hostId: string, targetId: string): Promise<void> {
    const client = this.clients.get(hostId);
    if (!client || !client.isConnected()) {
      return;
    }
    const pair = splitTargetId(targetId);
    if (pair[0] && pair[1]) {
      await client.writeTerminal(pair[0], pair[1], '\x03');
    }
  }

  async closeBlock(hostId: string, targetId: string): Promise<void> {
    const client = this.clients.get(hostId);
    if (!client || !client.isConnected()) {
      return;
    }
    const pair = splitTargetId(targetId);
    if (pair[0] && pair[1]) {
      await client.closeBlock(pair[0], pair[1]);
      void this.refreshTopology(hostId);
    }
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
    this.sessionsByHost.delete(hostId);
    this.blocksByHost.delete(hostId);
    this.activityAtByHost.delete(hostId);
    this.errors.delete(hostId);
    this.attentionEdges.deleteHostPrefix(hostId);
    await this.hostStore?.removeHost(hostId);
    this.bump();
  }
}

export const rexStore: RexSessionStore = new RexSessionStore();
