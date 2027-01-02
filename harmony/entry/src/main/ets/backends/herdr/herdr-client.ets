import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { webSocket } from '@kit.NetworkKit';
import { fromBase64, fromUtf8, utf8 } from '../../security/byte-codec';
import {
  decodeHerdrFrame,
  decodeHerdrResizePayload,
  encodeHerdrCreditPayload,
  encodeHerdrFocusPayload,
  encodeHerdrFrame,
  encodeHerdrResizePayload,
  HERDR_KIND_AUTOMATIC_INPUT,
  HERDR_KIND_CLOSE,
  HERDR_KIND_CREDIT,
  HERDR_KIND_DATA,
  HERDR_KIND_FOCUS,
  HERDR_KIND_RESIZE,
  HerdrMachineInfo,
  HerdrTemplateInfo,
  HerdrTerminalInfo,
  parseHerdrMachine,
  parseHerdrTemplate,
  parseHerdrTerminal,
  SingleFlightGenerationGuard
} from './herdr-protocol';
import { herdrNativeCloseBridge } from './herdr-native-bridge';

const RPC_TIMEOUT_MS = 25000;
const EVENT_CREDIT_FLUSH_BYTES = 4096;

interface PendingRpc {
  resolve: (result: Object) => void;
  reject: (err: Error) => void;
  timer: number;
}

interface PendingAttachFrame {
  kind: number;
  payload: Uint8Array;
}

const MAX_PENDING_ATTACH_FRAMES = 64;

export interface HerdrAttachCallbacks {
  onOutput: (text: string, onConsumed: () => void) => void;
  onResize: (cols: number, rows: number) => void;
  onClose: (reason: string) => void;
}

export interface HerdrListResult {
  terminals: HerdrTerminalInfo[];
  machines: HerdrMachineInfo[];
}

export interface HerdrSubscribeResult {
  seq: number;
  terminals: HerdrTerminalInfo[];
}

export interface HerdrRunTerminalParams {
  argv?: string[];
  cwd?: string;
  name?: string;
}

export interface HerdrExecResult {
  exitCode: number;
  stdout: string;
  stderr: string;
}

function arrayBufferFromUint8(bytes: Uint8Array): ArrayBuffer {
  const copy = new Uint8Array(bytes.byteLength);
  copy.set(bytes);
  return copy.buffer;
}

function readStringField(rec: Record<string, Object>, key: string): string {
  const val = rec[key];
  return typeof val === 'string' ? val : '';
}

export class HerdrClient {
  private readonly bridgeId: string;
  private readonly wsUrl: string;
  private readonly wsToken: string;
  private socket: webSocket.WebSocket | null = null;
  private connected: boolean = false;
  private closed: boolean = false;
  private rpcSeq: number = 10;
  private readonly pendingRpcs: Map<number, PendingRpc> = new Map();
  private readonly connectionListeners: Set<(connected: boolean) => void> = new Set();

  private eventChannelId: number = -1;
  private eventPendingBytes: number = 0;
  private eventLineBuffer: string = '';
  private eventDecoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
  private onEventCallback: ((event: Record<string, Object>) => void) | null = null;
  private onEventCloseCallback: (() => void) | null = null;

  private readonly attachGuard: SingleFlightGenerationGuard = new SingleFlightGenerationGuard();
  private attachChannelId: number = -1;
  private attachHandle: string = '';
  private attachSupportsAutomaticInput: boolean = false;
  private attachDecoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
  private attachCallbacks: HerdrAttachCallbacks | null = null;
  private attachingInFlight: boolean = false;
  private readonly pendingAttachFrames: Map<number, PendingAttachFrame[]> = new Map();

  constructor(bridgeId: string, wsUrl: string, wsToken: string) {
    this.bridgeId = bridgeId;
    this.wsUrl = wsUrl;
    this.wsToken = wsToken;
  }

  isConnected(): boolean {
    return this.connected && !this.closed;
  }

  isAttached(): boolean {
    return this.connected && this.attachChannelId > 0 && this.attachHandle.length > 0;
  }

  addConnectionListener(listener: (connected: boolean) => void): () => void {
    this.connectionListeners.add(listener);
    return () => {
      this.connectionListeners.delete(listener);
    };
  }

  setEventListener(listener: ((event: Record<string, Object>) => void) | null): void {
    this.onEventCallback = listener;
  }

  setEventCloseListener(listener: (() => void) | null): void {
    this.onEventCloseCallback = listener;
  }

  private emitConnection(next: boolean): void {
    if (this.connected === next) {
      return;
    }
    this.connected = next;
    const listeners = Array.from(this.connectionListeners);
    for (let i = 0; i < listeners.length; i++) {
      listeners[i](next);
    }
  }

  async connect(timeoutMs: number = 10000): Promise<void> {
    if (this.closed) {
      throw new Error('Herdr client is already closed.');
    }
    const socket = webSocket.createWebSocket();
    this.socket = socket;

    const opened = new Promise<void>((resolve, reject) => {
      let settled = false;
      const timer = setTimeout(() => {
        if (!settled) {
          settled = true;
          reject(new Error('Herdr loopback WebSocket connect timeout.'));
          void this.close();
        }
      }, timeoutMs);

      socket.on('open', () => {
        if (this.socket !== socket) {
          return;
        }
        clearTimeout(timer);
        if (!settled) {
          settled = true;
          this.emitConnection(true);
          resolve();
        }
      });

      socket.on('message', (error: BusinessError, data: string | ArrayBuffer) => {
        if (this.socket !== socket || error || this.closed) {
          return;
        }
        if (data instanceof ArrayBuffer) {
          this.handleBinaryFrame(new Uint8Array(data));
        }
      });

      socket.on('close', () => {
        if (this.socket !== socket) {
          return;
        }
        clearTimeout(timer);
        const wasSettled = settled;
        settled = true;
        this.handleDisconnected('WebSocket closed');
        if (!wasSettled) {
          reject(new Error('Herdr loopback WebSocket closed during connect.'));
        }
      });

      socket.on('error', (error: BusinessError) => {
        if (this.socket !== socket) {
          return;
        }
        clearTimeout(timer);
        const msg = error?.message || `WebSocket error (${error?.code ?? -1})`;
        if (!settled) {
          settled = true;
          reject(new Error(msg));
        }
        this.handleDisconnected(msg);
      });
    });

    const header: Record<string, string> = {};
    header['Authorization'] = `Bearer ${this.wsToken}`;
    const opts: webSocket.WebSocketRequestOptions = {
      proxy: 'no-proxy',
      header
    };
    const accepted = await socket.connect(this.wsUrl, opts);
    if (!accepted) {
      await this.close();
      throw new Error('Failed to open loopback WebSocket.');
    }
    await opened;
  }

  private handleDisconnected(reason: string): void {
    const activeAttach = this.attachCallbacks;
    this.attachChannelId = -1;
    this.attachHandle = '';
    this.attachCallbacks = null;
    this.attachingInFlight = false;
    this.pendingAttachFrames.clear();
    this.eventChannelId = -1;
    this.eventPendingBytes = 0;
    this.eventLineBuffer = '';
    this.emitConnection(false);
    this.rejectAllPending(new Error(reason));
    if (activeAttach) {
      activeAttach.onClose(reason);
    }
  }

  private rejectAllPending(err: Error): void {
    const entries = Array.from(this.pendingRpcs.values());
    this.pendingRpcs.clear();
    for (let i = 0; i < entries.length; i++) {
      clearTimeout(entries[i].timer);
      entries[i].reject(err);
    }
  }

  private handleBinaryFrame(raw: Uint8Array): void {
    const frame = decodeHerdrFrame(raw);
    if (!frame) {
      return;
    }
    if (frame.channel === 0 && frame.kind === HERDR_KIND_DATA) {
      this.handleRpcMessage(frame.payload);
      return;
    }
    if (this.eventChannelId > 0 && frame.channel === this.eventChannelId) {
      if (frame.kind === HERDR_KIND_DATA) {
        this.handleEventData(frame.payload);
      } else if (frame.kind === HERDR_KIND_CLOSE) {
        this.eventChannelId = -1;
        if (this.onEventCloseCallback) {
          this.onEventCloseCallback();
        }
      }
      return;
    }
    if (this.attachChannelId > 0 && frame.channel === this.attachChannelId) {
      this.handleAttachFrame(frame.channel, frame.kind, frame.payload);
      return;
    }
    if (this.attachingInFlight && frame.channel > 0) {
      const queue = this.pendingAttachFrames.get(frame.channel) ?? [];
      if (queue.length < MAX_PENDING_ATTACH_FRAMES) {
        queue.push({ kind: frame.kind, payload: frame.payload });
        this.pendingAttachFrames.set(frame.channel, queue);
      }
    }
  }

  private handleRpcMessage(payload: Uint8Array): void {
    let text = '';
    try {
      text = util.TextDecoder.create('utf-8', { ignoreBOM: true }).decodeToString(payload);
    } catch {
      return;
    }
    let rec: Record<string, Object> | null = null;
    try {
      rec = JSON.parse(text) as Record<string, Object>;
    } catch {
      return;
    }
    const idVal = rec['id'];
    if (typeof idVal !== 'number') {
      return;
    }
    const pending = this.pendingRpcs.get(idVal);
    if (!pending) {
      return;
    }
    this.pendingRpcs.delete(idVal);
    clearTimeout(pending.timer);

    const errVal = rec['error'];
    if (errVal && typeof errVal === 'object' && !Array.isArray(errVal)) {
      const errRec = errVal as Record<string, Object>;
      const msg = readStringField(errRec, 'message') || 'Herdr RPC error';
      pending.reject(new Error(msg));
      return;
    }
    pending.resolve(rec['result'] ?? new Object());
  }

  private handleEventData(payload: Uint8Array): void {
    const channelId = this.eventChannelId;
    const chunk = this.eventDecoder.decodeToString(payload, { stream: true });
    this.eventLineBuffer += chunk;

    let newlineIdx = this.eventLineBuffer.indexOf('\n');
    while (newlineIdx >= 0) {
      const line = this.eventLineBuffer.slice(0, newlineIdx).trim();
      this.eventLineBuffer = this.eventLineBuffer.slice(newlineIdx + 1);
      if (line.length > 0 && this.onEventCallback) {
        try {
          const parsed = JSON.parse(line) as Record<string, Object>;
          this.onEventCallback(parsed);
        } catch {
          // Ignore malformed event line
        }
      }
      newlineIdx = this.eventLineBuffer.indexOf('\n');
    }

    this.eventPendingBytes += payload.byteLength;
    if (this.eventPendingBytes >= EVENT_CREDIT_FLUSH_BYTES && channelId > 0) {
      const creditBytes = this.eventPendingBytes;
      this.eventPendingBytes = 0;
      void this.sendFrame(channelId, HERDR_KIND_CREDIT, encodeHerdrCreditPayload(creditBytes));
    }
  }

  private handleAttachFrame(channelId: number, kind: number, payload: Uint8Array): void {
    const callbacks = this.attachCallbacks;
    if (!callbacks) {
      return;
    }
    if (kind === HERDR_KIND_DATA) {
      const byteCount = payload.byteLength;
      const chunk = this.attachDecoder.decodeToString(payload, { stream: true });
      let credited = false;
      const creditOnce = (): void => {
        if (credited || byteCount <= 0 || this.attachChannelId !== channelId) {
          return;
        }
        credited = true;
        void this.sendFrame(channelId, HERDR_KIND_CREDIT, encodeHerdrCreditPayload(byteCount));
      };
      if (chunk.length > 0) {
        callbacks.onOutput(chunk, creditOnce);
      } else {
        creditOnce();
      }
    } else if (kind === HERDR_KIND_RESIZE) {
      const grid = decodeHerdrResizePayload(payload);
      if (grid) {
        callbacks.onResize(grid.cols, grid.rows);
      }
    } else if (kind === HERDR_KIND_CLOSE) {
      let reason = 'stream_closed';
      try {
        const text = util.TextDecoder.create('utf-8', { ignoreBOM: true }).decodeToString(payload);
        if (text.length > 0) {
          reason = text;
        }
      } catch {
        // Keep default reason
      }
      this.attachChannelId = -1;
      this.attachHandle = '';
      this.attachCallbacks = null;
      callbacks.onClose(reason);
    }
  }

  private async sendFrame(channel: number, kind: number, payload: Uint8Array): Promise<boolean> {
    if (!this.socket || this.closed || !this.connected) {
      return false;
    }
    try {
      const frame = encodeHerdrFrame(channel, kind, payload);
      await this.socket.send(arrayBufferFromUint8(frame));
      return true;
    } catch {
      return false;
    }
  }

  async sendRpc(method: string, params: Record<string, Object> = {}): Promise<Object> {
    if (!this.socket || this.closed || !this.connected) {
      throw new Error('Herdr host is disconnected.');
    }
    const id = ++this.rpcSeq;
    const envelope: Record<string, Object> = {};
    envelope['jsonrpc'] = '2.0';
    envelope['id'] = id;
    envelope['method'] = method;
    envelope['params'] = params;

    const payload = utf8(JSON.stringify(envelope));
    const replyPromise = new Promise<Object>((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pendingRpcs.delete(id);
        reject(new Error(`Herdr RPC timeout: ${method}`));
      }, RPC_TIMEOUT_MS);
      this.pendingRpcs.set(id, { resolve, reject, timer });
    });

    const sent = await this.sendFrame(0, HERDR_KIND_DATA, payload);
    if (!sent) {
      const pending = this.pendingRpcs.get(id);
      if (pending) {
        clearTimeout(pending.timer);
        this.pendingRpcs.delete(id);
      }
      throw new Error(`Failed to send Herdr RPC: ${method}`);
    }
    return replyPromise;
  }

  async machineExec(
    argv: string[],
    cwd: string,
    timeoutMs: number = 15000
  ): Promise<HerdrExecResult> {
    const params: Record<string, Object> = {
      'argv': argv,
      'cwd': cwd,
      'timeout': Math.max(1, Math.ceil(timeoutMs / 1000))
    };
    const raw = await this.sendRpc('machine.exec', params);
    const rec = raw as Record<string, Object>;
    const exitRaw = rec['exit_code'] ?? rec['exitCode'] ?? rec['status'];
    const exitCode = typeof exitRaw === 'number' && Number.isFinite(exitRaw) ? exitRaw : 0;
    const decodeField = (value: Object | undefined): string => {
      if (typeof value !== 'string' || value.length === 0) {
        return '';
      }
      try {
        return fromUtf8(fromBase64(value));
      } catch {
        return value;
      }
    };
    const out: HerdrExecResult = {
      exitCode: exitCode,
      stdout: decodeField(rec['stdout']),
      stderr: decodeField(rec['stderr'])
    };
    return out;
  }

  async subscribeEvents(): Promise<HerdrSubscribeResult> {
    this.eventDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
    this.eventLineBuffer = '';
    this.eventPendingBytes = 0;
    const raw = await this.sendRpc('events.subscribe', {});
    const rec = raw as Record<string, Object>;
    const ch = rec['channel'];
    if (typeof ch === 'number' && ch > 0) {
      this.eventChannelId = ch;
    }
    const seq = typeof rec['seq'] === 'number' && Number.isFinite(rec['seq'] as number)
      ? Math.floor(rec['seq'] as number)
      : 0;
    const terminals: HerdrTerminalInfo[] = [];
    const listVal = rec['terminals'];
    if (Array.isArray(listVal)) {
      const items = listVal as Object[];
      for (let i = 0; i < items.length; i++) {
        const item = items[i];
        if (item && typeof item === 'object' && !Array.isArray(item)) {
          const parsed = parseHerdrTerminal(item as Record<string, Object>);
          if (parsed) {
            terminals.push(parsed);
          }
        }
      }
    }
    return { seq, terminals };
  }

  async listTerminals(includeFinished: boolean): Promise<HerdrListResult> {
    const params: Record<string, Object> = {};
    params['all'] = includeFinished;
    const raw = await this.sendRpc('terminal.list', params);
    const rec = raw as Record<string, Object>;
    const terminals: HerdrTerminalInfo[] = [];
    const machines: HerdrMachineInfo[] = [];
    const termList = rec['terminals'];
    if (Array.isArray(termList)) {
      const items = termList as Object[];
      for (let i = 0; i < items.length; i++) {
        const item = items[i];
        if (item && typeof item === 'object' && !Array.isArray(item)) {
          const parsed = parseHerdrTerminal(item as Record<string, Object>);
          if (parsed) {
            terminals.push(parsed);
          }
        }
      }
    }
    const machList = rec['machines'];
    if (Array.isArray(machList)) {
      const items = machList as Object[];
      for (let i = 0; i < items.length; i++) {
        const item = items[i];
        if (item && typeof item === 'object' && !Array.isArray(item)) {
          const parsed = parseHerdrMachine(item as Record<string, Object>);
          if (parsed) {
            machines.push(parsed);
          }
        }
      }
    }
    return { terminals, machines };
  }

  async listTemplates(): Promise<HerdrTemplateInfo[]> {
    const raw = await this.sendRpc('templates.list', {});
    const rec = raw as Record<string, Object>;
    const out: HerdrTemplateInfo[] = [];
    const rawList = rec['templates'];
    if (Array.isArray(rawList)) {
      const items = rawList as Object[];
      for (let i = 0; i < items.length; i++) {
        const item = items[i];
        if (item && typeof item === 'object' && !Array.isArray(item)) {
          const parsed = parseHerdrTemplate(item as Record<string, Object>);
          if (parsed) {
            out.push(parsed);
          }
        }
      }
    }
    return out;
  }

  async runTerminal(runParams: HerdrRunTerminalParams): Promise<HerdrTerminalInfo | null> {
    const params: Record<string, Object> = {};
    if (runParams.argv && runParams.argv.length > 0) {
      params['argv'] = runParams.argv;
    }
    if (runParams.cwd && runParams.cwd.trim().length > 0) {
      params['cwd'] = runParams.cwd.trim();
    }
    if (runParams.name && runParams.name.trim().length > 0) {
      params['name'] = runParams.name.trim();
    }
    const raw = await this.sendRpc('terminal.run', params);
    const rec = raw as Record<string, Object>;
    const termVal = rec['terminal'];
    if (termVal && typeof termVal === 'object' && !Array.isArray(termVal)) {
      return parseHerdrTerminal(termVal as Record<string, Object>);
    }
    return parseHerdrTerminal(rec);
  }

  async attachTerminal(
    address: string,
    cols: number,
    rows: number,
    callbacks: HerdrAttachCallbacks
  ): Promise<boolean> {
    const gen = this.attachGuard.next();
    await this.closeCurrentAttachChannel();
    if (!this.attachGuard.isCurrent(gen)) {
      return false;
    }
    const params: Record<string, Object> = {};
    params['terminal'] = address;
    params['cols'] = Math.max(10, Math.min(1024, Math.floor(cols)));
    params['rows'] = Math.max(4, Math.min(500, Math.floor(rows)));
    params['history'] = 500;
    params['observe'] = false;
    params['resize_notifications'] = true;

    this.attachingInFlight = true;
    this.pendingAttachFrames.clear();
    let raw: Object;
    try {
      raw = await this.sendRpc('terminal.attach', params);
    } catch (err) {
      if (this.attachGuard.isCurrent(gen)) {
        this.attachingInFlight = false;
        this.pendingAttachFrames.clear();
      }
      throw err instanceof Error ? err : new Error(String(err));
    }
    const rec = raw as Record<string, Object>;
    const chVal = rec['channel'];
    const ch = typeof chVal === 'number' && chVal > 0 ? Math.floor(chVal) : -1;
    if (!this.attachGuard.isCurrent(gen)) {
      if (ch > 0) {
        this.pendingAttachFrames.delete(ch);
        void this.sendFrame(ch, HERDR_KIND_CLOSE, new Uint8Array(0));
      }
      return false;
    }
    this.attachingInFlight = false;
    if (ch <= 0) {
      this.pendingAttachFrames.clear();
      throw new Error('Herdr attach returned invalid stream channel.');
    }
    const earlyFrames = this.pendingAttachFrames.get(ch) ?? [];
    this.pendingAttachFrames.clear();
    this.attachDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
    this.attachChannelId = ch;
    this.attachHandle = address;
    this.attachSupportsAutomaticInput = rec['automatic_input'] === true;
    this.attachCallbacks = callbacks;
    for (let i = 0; i < earlyFrames.length; i++) {
      this.handleAttachFrame(ch, earlyFrames[i].kind, earlyFrames[i].payload);
    }
    return true;
  }

  private async closeCurrentAttachChannel(): Promise<void> {
    const ch = this.attachChannelId;
    this.attachChannelId = -1;
    this.attachHandle = '';
    this.attachCallbacks = null;
    this.attachingInFlight = false;
    this.pendingAttachFrames.clear();
    if (ch > 0 && this.connected && !this.closed) {
      await this.sendFrame(ch, HERDR_KIND_CLOSE, new Uint8Array(0));
    }
  }

  async detachTerminal(): Promise<void> {
    this.attachGuard.invalidate();
    await this.closeCurrentAttachChannel();
  }

  async sendAttachData(text: string, isAutomaticInput: boolean): Promise<boolean> {
    if (this.attachChannelId <= 0 || !this.connected || this.closed) {
      return false;
    }
    const kind = isAutomaticInput && this.attachSupportsAutomaticInput
      ? HERDR_KIND_AUTOMATIC_INPUT
      : HERDR_KIND_DATA;
    return this.sendFrame(this.attachChannelId, kind, utf8(text));
  }

  async sendAttachResize(cols: number, rows: number): Promise<boolean> {
    if (this.attachChannelId <= 0 || !this.connected || this.closed) {
      return false;
    }
    return this.sendFrame(this.attachChannelId, HERDR_KIND_RESIZE, encodeHerdrResizePayload(cols, rows));
  }

  async sendAttachFocus(focused: boolean): Promise<boolean> {
    if (this.attachChannelId <= 0 || !this.connected || this.closed) {
      return false;
    }
    return this.sendFrame(this.attachChannelId, HERDR_KIND_FOCUS, encodeHerdrFocusPayload(focused));
  }

  async sendTerminalText(address: string, text: string, force: boolean): Promise<void> {
    const params: Record<string, Object> = {};
    params['terminal'] = address;
    params['text'] = text;
    params['force'] = force;
    await this.sendRpc('terminal.send', params);
  }

  async interruptTerminal(address: string): Promise<void> {
    const params: Record<string, Object> = {};
    params['terminal'] = address;
    await this.sendRpc('terminal.interrupt', params);
  }

  async getTerminal(address: string): Promise<Object> {
    const params: Record<string, Object> = {};
    params['terminal'] = address;
    return await this.sendRpc('terminal.get', params);
  }

  async readTerminal(address: string, lines?: number): Promise<Object> {
    const params: Record<string, Object> = {};
    params['terminal'] = address;
    if (lines !== undefined && lines >= 0) {
      params['lines'] = Math.floor(lines);
    }
    return await this.sendRpc('terminal.read', params);
  }

  async sendKeys(address: string, keys: string[]): Promise<void> {
    const params: Record<string, Object> = {};
    params['terminal'] = address;
    params['keys'] = keys;
    await this.sendRpc('terminal.keys', params);
  }

  async killTerminal(address: string): Promise<void> {
    const params: Record<string, Object> = {};
    params['terminal'] = address;
    await this.sendRpc('terminal.kill', params);
  }

  async putTerminalFile(address: string, fileName: string, base64Data: string): Promise<string> {
    const params: Record<string, Object> = {};
    params['terminal'] = address;
    params['name'] = fileName;
    params['data'] = base64Data;
    const raw = await this.sendRpc('terminal.put', params);
    const rec = raw as Record<string, Object>;
    return readStringField(rec, 'path');
  }

  async close(): Promise<void> {
    if (this.closed) {
      return;
    }
    this.closed = true;
    this.attachGuard.invalidate();
    this.onEventCallback = null;
    this.onEventCloseCallback = null;
    this.handleDisconnected('Client closed');
    const socket = this.socket;
    this.socket = null;
    if (socket) {
      try {
        await socket.close();
      } catch {
        // Ignore close error
      }
    }
    await herdrNativeCloseBridge(this.bridgeId);
  }
}
