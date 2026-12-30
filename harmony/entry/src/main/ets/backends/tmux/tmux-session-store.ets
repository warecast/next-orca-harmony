import { common } from '@kit.AbilityKit';
import { countUnifiedAttention, UnifiedInboxItem } from '../../application/unified-inbox';
import { applyOsc52ClipboardEvent } from '../core/osc52-clipboard-sink';
import { Osc52ClipboardEvent, Osc7501StatusEvent } from '../core/terminal-osc-observer';
import { TmuxClient } from './tmux-client';
import {
  buildTmuxHostId,
  TmuxHostDraft,
  TmuxHostRecord,
  validateTmuxHostDraft
} from './tmux-host-config';
import { TmuxDeviceKeyMeta, TmuxHostStore } from './tmux-host-store';
import { tmuxNativeOpenBridge } from './tmux-native-bridge';
import {
  classifyTmuxPaneAttention,
  parseTmuxPanesOutput,
  parseTmuxSessionsOutput,
  parseTmuxWindowsOutput,
  projectTmuxPaneToUnified,
  quoteTmuxArg,
  sortTmuxPanesForInbox,
  TMUX_LIST_PANES_CMD,
  TMUX_LIST_SESSIONS_CMD,
  TMUX_LIST_WINDOWS_CMD,
  TmuxPaneInfo,
  TmuxSessionInfo,
  TmuxWindowInfo
} from './tmux-protocol';
import { TmuxTerminalStreamDriver } from './tmux-terminal-stream-driver';

export type TmuxConnectionStatus =
  | 'idle'
  | 'connecting'
  | 'ready'
  | 'reconnecting'
  | 'auth-failed'
  | 'tmux-missing'
  | 'error';

export interface TmuxHostKeyChallenge {
  errorCode: 'host_key_unknown' | 'host_key_mismatch';
  fingerprint: string;
  keyType: string;
}

export interface TmuxTrustAndSaveResult {
  ok: boolean;
  hostId: string;
  error: string;
  errorCode: string;
  challenge: TmuxHostKeyChallenge | null;
}

export interface TmuxAttentionCounts {
  needsYou: number;
  working: number;
  error: number;
  total: number;
}

export interface TmuxExternalHooks {
  onStateChanged?: () => void;
  onAttention?: (hostId: string, hostName: string, paneId: string, title: string, detail: string) => void;
}

const MAX_RECONNECT_DELAY_MS = 30000;

@ObservedV2
export class TmuxSessionStore {
  @Trace rev: number = 0;

  private hostStore: TmuxHostStore | null = null;
  private initialized: boolean = false;
  private readonly clients: Map<string, TmuxClient> = new Map();
  private readonly drivers: Map<string, TmuxTerminalStreamDriver> = new Map();
  private readonly statuses: Map<string, TmuxConnectionStatus> = new Map();
  private readonly errors: Map<string, string> = new Map();
  private readonly sessionsByHost: Map<string, TmuxSessionInfo[]> = new Map();
  private readonly windowsByHost: Map<string, TmuxWindowInfo[]> = new Map();
  private readonly panesByHost: Map<string, TmuxPaneInfo[]> = new Map();
  private readonly oscStatusByHost: Map<string, Map<string, Osc7501StatusEvent>> = new Map();
  private readonly reconnectTimers: Map<string, number> = new Map();
  private readonly refreshTimers: Map<string, number> = new Map();
  private readonly reconnectAttempts: Map<string, number> = new Map();
  private readonly userDisconnected: Set<string> = new Set();
  private readonly lastPaneAttention: Map<string, string> = new Map();
  private clipboardListener: ((text: string) => void) | null = null;
  private externalHooks: TmuxExternalHooks = {};
  private demoSuppressed: boolean = false;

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

  setExternalHooks(hooks: TmuxExternalHooks): void {
    this.externalHooks = hooks;
  }

  init(context: common.Context): void {
    if (this.initialized) {
      return;
    }
    this.hostStore = new TmuxHostStore(context);
    this.initialized = true;
    this.bump();
  }

  private bump(): void {
    this.rev += 1;
    if (this.externalHooks.onStateChanged) {
      this.externalHooks.onStateChanged();
    }
  }

  private maybeEmitAttention(hostId: string, pane: TmuxPaneInfo, win?: TmuxWindowInfo): void {
    const key = `${hostId}:${pane.paneId}`;
    const next = classifyTmuxPaneAttention(pane, win);
    const prev = this.lastPaneAttention.get(key) ?? 'idle';
    this.lastPaneAttention.set(key, next);
    if (next === 'needs_you' && prev !== 'needs_you' && this.externalHooks.onAttention) {
      const host = this.getHost(hostId);
      const hostName = host ? host.name : 'tmux';
      const title = pane.currentCommand || pane.title || pane.paneId;
      const detail = pane.status?.msg || pane.currentPath || pane.paneId;
      this.externalHooks.onAttention(hostId, hostName, pane.paneId, title, detail);
    }
  }

  listHosts(): TmuxHostRecord[] {
    if (this.demoSuppressed) {
      return [];
    }
    return this.hostStore ? this.hostStore.listHosts() : [];
  }

  getHost(hostId: string): TmuxHostRecord | undefined {
    if (this.demoSuppressed) {
      return undefined;
    }
    return this.hostStore ? this.hostStore.getHost(hostId) : undefined;
  }

  readDeviceKeyMeta(): TmuxDeviceKeyMeta | null {
    return this.hostStore ? this.hostStore.readDeviceKeyMeta() : null;
  }

  async ensureDeviceKeypair(): Promise<TmuxDeviceKeyMeta> {
    if (!this.hostStore) {
      throw new Error('tmux host store not initialized.');
    }
    return this.hostStore.ensureDeviceKeypair();
  }

  getStatus(hostId: string): TmuxConnectionStatus {
    return this.statuses.get(hostId) ?? 'idle';
  }

  getError(hostId: string): string {
    return this.errors.get(hostId) ?? '';
  }

  getStreamDriver(hostId: string): TmuxTerminalStreamDriver {
    let driver = this.drivers.get(hostId);
    if (!driver) {
      driver = new TmuxTerminalStreamDriver(() => this.clients.get(hostId) ?? null);
      this.drivers.set(hostId, driver);
    }
    driver.syncClientBinding();
    return driver;
  }

  getSessions(hostId: string): TmuxSessionInfo[] {
    return this.sessionsByHost.get(hostId) ?? [];
  }

  getWindows(hostId: string): TmuxWindowInfo[] {
    return this.windowsByHost.get(hostId) ?? [];
  }

  getPanes(hostId: string): TmuxPaneInfo[] {
    const raw = this.panesByHost.get(hostId) ?? [];
    const statusMap = this.oscStatusByHost.get(hostId);
    if (!statusMap) {
      return raw;
    }
    const merged: TmuxPaneInfo[] = [];
    for (let i = 0; i < raw.length; i++) {
      const p = raw[i];
      const st = statusMap.get(p.paneId) ?? p.status;
      merged.push({
        sessionId: p.sessionId,
        windowId: p.windowId,
        paneId: p.paneId,
        index: p.index,
        title: p.title,
        currentCommand: p.currentCommand,
        currentPath: p.currentPath,
        width: p.width,
        height: p.height,
        left: p.left,
        top: p.top,
        active: p.active,
        status: st
      });
    }
    return merged;
  }

  getInboxPanes(hostId: string): TmuxPaneInfo[] {
    const windows = this.getWindows(hostId);
    const winMap = new Map<string, TmuxWindowInfo>();
    for (let i = 0; i < windows.length; i++) {
      winMap.set(windows[i].windowId, windows[i]);
    }
    return sortTmuxPanesForInbox(this.getPanes(hostId), winMap);
  }

  getUnifiedInboxItems(): UnifiedInboxItem[] {
    if (this.demoSuppressed) {
      return [];
    }
    const hosts = this.listHosts();
    const out: UnifiedInboxItem[] = [];
    for (let h = 0; h < hosts.length; h++) {
      const host = hosts[h];
      const sessions = this.getSessions(host.id);
      const sessMap = new Map<string, TmuxSessionInfo>();
      for (let i = 0; i < sessions.length; i++) {
        sessMap.set(sessions[i].sessionId, sessions[i]);
      }
      const windows = this.getWindows(host.id);
      const winMap = new Map<string, TmuxWindowInfo>();
      for (let i = 0; i < windows.length; i++) {
        winMap.set(windows[i].windowId, windows[i]);
      }
      const panes = this.getPanes(host.id);
      for (let i = 0; i < panes.length; i++) {
        const pane = panes[i];
        const win = winMap.get(pane.windowId);
        const sess = sessMap.get(pane.sessionId);
        out.push(projectTmuxPaneToUnified(host.id, host.name, pane, win, sess));
      }
    }
    return out;
  }

  getAttentionCounts(hostId: string): TmuxAttentionCounts {
    const panes = this.getPanes(hostId);
    const windows = this.getWindows(hostId);
    const winMap = new Map<string, TmuxWindowInfo>();
    for (let i = 0; i < windows.length; i++) {
      winMap.set(windows[i].windowId, windows[i]);
    }
    const items: UnifiedInboxItem[] = [];
    for (let i = 0; i < panes.length; i++) {
      const pane = panes[i];
      items.push(projectTmuxPaneToUnified(hostId, '', pane, winMap.get(pane.windowId)));
    }
    const summary = countUnifiedAttention(items);
    return {
      needsYou: summary.needsYou,
      working: summary.working,
      error: summary.error,
      total: panes.length
    };
  }

  private clearReconnectTimer(hostId: string): void {
    const timer = this.reconnectTimers.get(hostId);
    if (timer !== undefined) {
      clearTimeout(timer);
      this.reconnectTimers.delete(hostId);
    }
  }

  private scheduleTopologyRefresh(hostId: string): void {
    if (this.refreshTimers.has(hostId)) {
      return;
    }
    const timer = setTimeout(() => {
      this.refreshTimers.delete(hostId);
      void this.refreshTopology(hostId);
    }, 150);
    this.refreshTimers.set(hostId, timer);
  }

  private scheduleReconnect(hostId: string): void {
    if (this.userDisconnected.has(hostId)) {
      return;
    }
    const host = this.getHost(hostId);
    if (!host) {
      return;
    }
    this.clearReconnectTimer(hostId);
    const attempt = (this.reconnectAttempts.get(hostId) ?? 0) + 1;
    this.reconnectAttempts.set(hostId, attempt);
    const delay = Math.min(MAX_RECONNECT_DELAY_MS, 1500 * Math.pow(2, Math.min(attempt - 1, 5)));
    this.statuses.set(hostId, 'reconnecting');
    this.bump();
    const timer = setTimeout(() => {
      this.reconnectTimers.delete(hostId);
      void this.connectHost(hostId);
    }, delay);
    this.reconnectTimers.set(hostId, timer);
  }

  private attachClient(hostId: string, client: TmuxClient): void {
    client.setListeners({
      onTopologyDirty: () => {
        this.scheduleTopologyRefresh(hostId);
      },
      onPaneOscStatus: (paneId: string, ev: Osc7501StatusEvent) => {
        let map = this.oscStatusByHost.get(hostId);
        if (!map) {
          map = new Map<string, Osc7501StatusEvent>();
          this.oscStatusByHost.set(hostId, map);
        }
        map.set(paneId, ev);
        const panes = this.getPanes(hostId);
        const windows = this.getWindows(hostId);
        for (let i = 0; i < panes.length; i++) {
          if (panes[i].paneId === paneId) {
            const win = windows.find((w: TmuxWindowInfo) => w.windowId === panes[i].windowId);
            this.maybeEmitAttention(hostId, panes[i], win);
            break;
          }
        }
        this.bump();
      },
      onClipboard: (_paneId: string, ev: Osc52ClipboardEvent) => {
        const text = applyOsc52ClipboardEvent(ev);
        if (text.length > 0 && this.clipboardListener) {
          this.clipboardListener(text);
        }
      },
      onExit: () => {
        this.scheduleReconnect(hostId);
      }
    });
    client.addConnectionListener((connected: boolean) => {
      if (!connected && this.clients.get(hostId) === client) {
        this.clients.delete(hostId);
        this.drivers.get(hostId)?.syncClientBinding();
        this.scheduleReconnect(hostId);
      }
    });
  }

  connectAllIdleHosts(): void {
    if (this.demoSuppressed) {
      return;
    }
    const hosts = this.listHosts();
    for (let i = 0; i < hosts.length; i++) {
      const host = hosts[i];
      if (!this.userDisconnected.has(host.id) && this.getStatus(host.id) === 'idle') {
        void this.connectHost(host.id);
      }
    }
  }

  onNetworkAvailable(): void {
    if (this.demoSuppressed) {
      return;
    }
    const hosts = this.listHosts();
    for (let i = 0; i < hosts.length; i++) {
      const host = hosts[i];
      if (this.userDisconnected.has(host.id)) {
        continue;
      }
      const st = this.getStatus(host.id);
      if (st === 'idle' || st === 'reconnecting' || st === 'error') {
        this.clearReconnectTimer(host.id);
        this.reconnectAttempts.delete(host.id);
        void this.connectHost(host.id);
      }
    }
  }

  async testAndTrustHost(
    draft: TmuxHostDraft,
    expectedHostKeyFingerprint: string,
    acceptUnknownHostKey: boolean
  ): Promise<TmuxTrustAndSaveResult> {
    if (!this.hostStore) {
      return {
        ok: false,
        hostId: '',
        error: 'tmux host store unavailable.',
        errorCode: 'invalid_config',
        challenge: null
      };
    }
    const validated = validateTmuxHostDraft(draft);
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
    let privateKey = '';
    let installAuthorizedKey = '';
    let effectivePassword = '';
    if (usePassword) {
      effectivePassword = draft.password ?? '';
      if (!effectivePassword && draft.id && draft.id.length > 0) {
        effectivePassword = await this.hostStore.readHostPassword(draft.id);
      }
      if (!effectivePassword) {
        return {
          ok: false,
          hostId: '',
          error: 'tmux.pair.errorPasswordRequired',
          errorCode: 'invalid_config',
          challenge: null
        };
      }
      if (draft.bootstrapDeviceKey !== false) {
        try {
          const meta = await this.hostStore.ensureDeviceKeypair();
          installAuthorizedKey = meta.authorizedKey;
        } catch {
          // Non-fatal: still allow password-only session test.
        }
      }
    } else {
      await this.hostStore.ensureDeviceKeypair();
      privateKey = await this.hostStore.readPrivateKey();
    }

    const openRes = await tmuxNativeOpenBridge({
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
      if (openRes.errorCode === 'host_key_unknown' || openRes.errorCode === 'host_key_mismatch') {
        return {
          ok: false,
          hostId: '',
          error: openRes.error,
          errorCode: openRes.errorCode,
          challenge: {
            errorCode: openRes.errorCode,
            fingerprint: openRes.hostKeyFingerprint,
            keyType: openRes.hostKeyType
          }
        };
      }
      return {
        ok: false,
        hostId: '',
        error: openRes.error,
        errorCode: openRes.errorCode,
        challenge: null
      };
    }

    const hostId = draft.id || buildTmuxHostId(validated.host, validated.port, validated.username);
    const savedAuthMethod = openRes.authorizedKeyInstalled ? 'key' : validated.authMethod;
    const record: TmuxHostRecord = {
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
      lastCoreVersion: openRes.initialSession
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
    const client = new TmuxClient(openRes.bridgeId, openRes.wsUrl, openRes.wsToken);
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
    this.reconnectAttempts.delete(hostId);
    this.clients.set(hostId, client);
    this.attachClient(hostId, client);
    this.drivers.get(hostId)?.syncClientBinding();
    this.statuses.set(hostId, 'ready');
    this.errors.delete(hostId);
    this.bump();
    await this.refreshTopology(hostId);
    return {
      ok: true,
      hostId,
      error: '',
      errorCode: '',
      challenge: null
    };
  }

  async connectHost(hostId: string): Promise<TmuxHostKeyChallenge | null> {
    const host = this.getHost(hostId);
    if (!host || !this.hostStore) {
      return null;
    }
    this.userDisconnected.delete(hostId);
    this.clearReconnectTimer(hostId);
    const existing = this.clients.get(hostId);
    if (existing && existing.isConnected()) {
      return null;
    }
    let privateKey = '';
    let password = '';
    if (host.authMethod === 'password') {
      password = await this.hostStore.readHostPassword(hostId);
      if (!password) {
        this.statuses.set(hostId, 'auth-failed');
        this.errors.set(hostId, 'tmux.host.passwordReconnectHint');
        this.bump();
        return null;
      }
    } else {
      privateKey = await this.hostStore.readPrivateKey();
      if (!privateKey) {
        this.statuses.set(hostId, 'auth-failed');
        this.errors.set(hostId, 'tmux.pair.errorKeyMissing');
        this.bump();
        return null;
      }
    }
    this.statuses.set(hostId, 'connecting');
    this.errors.delete(hostId);
    this.bump();

    const openRes = await tmuxNativeOpenBridge({
      host: host.host,
      port: host.port,
      username: host.username,
      privateKey: host.authMethod === 'password' ? undefined : privateKey,
      password: host.authMethod === 'password' ? password : undefined,
      dialVia: host.dialVia,
      expectedHostKeyFingerprint: host.hostKeyFingerprint,
      acceptUnknownHostKey: false,
      remoteCommand: host.remoteCommand || undefined
    });
    if (!openRes.ok) {
      if (openRes.errorCode === 'host_key_unknown' || openRes.errorCode === 'host_key_mismatch') {
        this.statuses.set(hostId, 'error');
        this.errors.set(hostId, openRes.error);
        this.bump();
        return {
          errorCode: openRes.errorCode,
          fingerprint: openRes.hostKeyFingerprint,
          keyType: openRes.hostKeyType
        };
      }
      if (openRes.errorCode === 'auth_failed') {
        this.statuses.set(hostId, 'auth-failed');
      } else if (openRes.errorCode === 'tmux_missing') {
        this.statuses.set(hostId, 'tmux-missing');
      } else {
        this.statuses.set(hostId, 'error');
      }
      this.errors.set(hostId, openRes.error);
      this.bump();
      return null;
    }

    const client = new TmuxClient(openRes.bridgeId, openRes.wsUrl, openRes.wsToken);
    try {
      await client.connect();
    } catch (err) {
      await client.close();
      this.statuses.set(hostId, 'error');
      this.errors.set(hostId, err instanceof Error ? err.message : String(err));
      this.bump();
      return null;
    }

    this.reconnectAttempts.delete(hostId);
    this.clients.set(hostId, client);
    this.attachClient(hostId, client);
    this.drivers.get(hostId)?.syncClientBinding();
    this.statuses.set(hostId, 'ready');
    this.errors.delete(hostId);
    this.bump();
    await this.refreshTopology(hostId);
    return null;
  }

  async acceptHostKeyAndReconnect(
    hostId: string,
    fingerprint: string,
    keyType: string
  ): Promise<void> {
    const host = this.getHost(hostId);
    if (!host || !this.hostStore) {
      return;
    }
    const updated: TmuxHostRecord = {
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
    };
    await this.hostStore.saveHost(updated);
    this.bump();
    await this.connectHost(hostId);
  }

  async disconnectHost(hostId: string): Promise<void> {
    this.userDisconnected.add(hostId);
    this.clearReconnectTimer(hostId);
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
    await this.disconnectHost(hostId);
    this.sessionsByHost.delete(hostId);
    this.windowsByHost.delete(hostId);
    this.panesByHost.delete(hostId);
    this.oscStatusByHost.delete(hostId);
    if (this.hostStore) {
      await this.hostStore.removeHost(hostId);
    }
    this.bump();
  }

  async refreshTopology(hostId: string): Promise<void> {
    const client = this.clients.get(hostId);
    if (!client || !client.isConnected()) {
      return;
    }
    try {
      const results = await Promise.all([
        client.runCommand(TMUX_LIST_SESSIONS_CMD),
        client.runCommand(TMUX_LIST_WINDOWS_CMD),
        client.runCommand(TMUX_LIST_PANES_CMD)
      ]);
      const windows = parseTmuxWindowsOutput(results[1]);
      const panes = parseTmuxPanesOutput(results[2]);
      this.sessionsByHost.set(hostId, parseTmuxSessionsOutput(results[0]));
      this.windowsByHost.set(hostId, windows);
      this.panesByHost.set(hostId, panes);
      const winMap = new Map<string, TmuxWindowInfo>();
      for (let i = 0; i < windows.length; i++) {
        winMap.set(windows[i].windowId, windows[i]);
      }
      const statusMap = this.oscStatusByHost.get(hostId);
      for (let i = 0; i < panes.length; i++) {
        const p = panes[i];
        const mergedPane: TmuxPaneInfo = statusMap && statusMap.has(p.paneId)
          ? {
              sessionId: p.sessionId,
              windowId: p.windowId,
              paneId: p.paneId,
              index: p.index,
              title: p.title,
              currentCommand: p.currentCommand,
              currentPath: p.currentPath,
              width: p.width,
              height: p.height,
              left: p.left,
              top: p.top,
              active: p.active,
              status: statusMap.get(p.paneId) ?? null
            }
          : p;
        this.maybeEmitAttention(hostId, mergedPane, winMap.get(p.windowId));
      }
      this.bump();
    } catch {
      // Keep last known topology on transient failure
    }
  }

  async createSession(hostId: string, name: string): Promise<void> {
    const client = this.clients.get(hostId);
    if (!client || !client.isConnected()) {
      return;
    }
    const trimmed = name.trim();
    const cmd = trimmed.length > 0 ? `new-session -d -s ${quoteTmuxArg(trimmed)}` : 'new-session -d';
    await client.runCommand(cmd);
    await this.refreshTopology(hostId);
  }

  async renameWindow(hostId: string, windowId: string, newName: string): Promise<void> {
    const client = this.clients.get(hostId);
    const trimmed = newName.trim();
    if (!client || !client.isConnected() || !windowId || trimmed.length === 0) {
      return;
    }
    await client.runCommand(`rename-window -t ${windowId} ${quoteTmuxArg(trimmed)}`);
    await this.refreshTopology(hostId);
  }

  async createWindow(hostId: string, sessionId: string): Promise<void> {
    const client = this.clients.get(hostId);
    if (!client || !client.isConnected()) {
      return;
    }
    const target = sessionId ? ` -t ${sessionId}` : '';
    await client.runCommand(`new-window${target}`);
    await this.refreshTopology(hostId);
  }

  async splitPane(hostId: string, paneId: string, horizontal: boolean): Promise<void> {
    const client = this.clients.get(hostId);
    if (!client || !client.isConnected()) {
      return;
    }
    const flag = horizontal ? '-h' : '-v';
    await client.runCommand(`split-window ${flag} -t ${paneId}`);
    await this.refreshTopology(hostId);
  }

  async killPane(hostId: string, paneId: string): Promise<void> {
    const client = this.clients.get(hostId);
    if (!client || !client.isConnected()) {
      return;
    }
    await client.runCommand(`kill-pane -t ${paneId}`);
    await this.refreshTopology(hostId);
  }

  async selectPane(hostId: string, paneId: string): Promise<void> {
    const client = this.clients.get(hostId);
    if (!client || !client.isConnected()) {
      return;
    }
    await client.runCommand(`select-pane -t ${paneId}`);
    await this.refreshTopology(hostId);
  }
}

export const tmuxStore: TmuxSessionStore = new TmuxSessionStore();
