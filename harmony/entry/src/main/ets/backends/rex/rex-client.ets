import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { webSocket } from '@kit.NetworkKit';
import { sshNativeCloseBridge } from '../core/ssh-native-bridge';
import {
  Osc52ClipboardEvent,
  Osc7501StatusEvent,
  TerminalOscObserver
} from '../core/terminal-osc-observer';
import {
  encodeRexBlockMethodRequest,
  encodeRexBootstrapRequest,
  encodeRexDataConnectRequest,
  encodeRexDataHello,
  encodeRexHello,
  parseRexDataReject,
  parseRexDataWelcome,
  REX_CONTROL_SUBPROTOCOL,
  REX_DATA_TERMINAL_SUBPROTOCOL,
  REX_TERMINAL_CREATOR,
  REX_TERMINAL_DATA_REF,
  RexBlockSummary,
  RexFilterResult,
  RexSessionSummary,
  RexTerminalStreamFilter
} from './rex-protocol';

interface PendingRexRpc {
  resolve: (value: Object) => void;
  reject: (reason: Error) => void;
  timer: number;
}

export interface RexClientListeners {
  onEvent?: (ev: Record<string, Object>) => void;
  onOscStatus?: (sessionId: string, blockId: string, ev: Osc7501StatusEvent) => void;
  onClipboard?: (ev: Osc52ClipboardEvent) => void;
  onDataClose?: (reason: string) => void;
}

export interface RexBootstrapData {
  sessions: RexSessionSummary[];
  blocks: RexBlockSummary[];
}

function arrayBufferFromUint8(bytes: Uint8Array): ArrayBuffer {
  const copy = new Uint8Array(bytes.byteLength);
  copy.set(bytes);
  return copy.buffer;
}

function readStr(rec: Record<string, Object>, key: string): string {
  const val = rec[key];
  return typeof val === 'string' ? val : '';
}

function readBool(rec: Record<string, Object>, key: string): boolean {
  return rec[key] === true;
}

function asRec(val: Object | undefined): Record<string, Object> | null {
  if (val && typeof val === 'object' && !Array.isArray(val)) {
    return val as Record<string, Object>;
  }
  return null;
}

function deriveDataWsUrl(controlWsUrl: string): string {
  const qIdx = controlWsUrl.indexOf('?');
  const base = qIdx >= 0 ? controlWsUrl.slice(0, qIdx) : controlWsUrl;
  return base.replace(/\/api\/control$/, '/api/data');
}

function extractBlocksFromView(
  sessionId: string,
  view: Record<string, Object>,
  out: RexBlockSummary[]
): number {
  let windowCount = 0;
  const windowsVal = view['windows'];
  if (!Array.isArray(windowsVal)) {
    return 0;
  }
  const windows = windowsVal as Object[];
  windowCount = windows.length;
  for (let w = 0; w < windows.length; w++) {
    const win = asRec(windows[w]);
    if (!win) {
      continue;
    }
    const windowId = readStr(win, 'window_id');
    const windowLabel = readStr(win, 'label');
    const focusedBlockId = readStr(win, 'focused_block_id');
    const layersVal = win['layers'];
    if (!Array.isArray(layersVal)) {
      continue;
    }
    const layers = layersVal as Object[];
    for (let l = 0; l < layers.length; l++) {
      const layer = asRec(layers[l]);
      if (!layer) {
        continue;
      }
      const blocksVal = layer['blocks'];
      if (!Array.isArray(blocksVal)) {
        continue;
      }
      const blocks = blocksVal as Object[];
      for (let b = 0; b < blocks.length; b++) {
        const blk = asRec(blocks[b]);
        if (!blk) {
          continue;
        }
        const blockId = readStr(blk, 'block_id');
        if (!blockId) {
          continue;
        }
        out.push({
          sessionId,
          windowId,
          windowLabel,
          blockId,
          label: readStr(blk, 'label'),
          creatorName: readStr(blk, 'creator_name') || REX_TERMINAL_CREATOR,
          flavor: readStr(blk, 'flavor'),
          title: readStr(blk, 'label') || readStr(blk, 'flavor') || blockId,
          cwd: '',
          focused: focusedBlockId === blockId,
          statusState: '',
          statusKind: '',
          statusMsg: ''
        });
      }
    }
  }
  return windowCount;
}

const RPC_TIMEOUT_MS = 12000;

export class RexClient {
  private readonly bridgeId: string;
  private readonly controlWsUrl: string;
  private readonly dataWsUrl: string;
  private readonly wsToken: string;
  private controlSocket: webSocket.WebSocket | null = null;
  private dataSocket: webSocket.WebSocket | null = null;
  private connected: boolean = false;
  private closed: boolean = false;
  private rpcSeq: number = 0;
  private readonly pendingRpcs: Map<string, PendingRexRpc> = new Map();
  private readonly connectionListeners: Set<(connected: boolean) => void> = new Set();
  private listeners: RexClientListeners = {};
  private welcomeResolver: ((ok: boolean, reason: string) => void) | null = null;

  private activeSessionId: string = '';
  private activeBlockId: string = '';
  private streamFilter: RexTerminalStreamFilter | null = null;
  private dataDecoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
  private dataOutput: ((chunk: string) => void) | null = null;
  private oscObserver: TerminalOscObserver | null = null;

  constructor(bridgeId: string, wsUrl: string, wsToken: string) {
    this.bridgeId = bridgeId;
    this.controlWsUrl = wsUrl;
    this.dataWsUrl = deriveDataWsUrl(wsUrl);
    this.wsToken = wsToken;
  }

  isConnected(): boolean {
    return this.connected && !this.closed;
  }

  setListeners(listeners: RexClientListeners): void {
    this.listeners = listeners;
  }

  addConnectionListener(listener: (connected: boolean) => void): () => void {
    this.connectionListeners.add(listener);
    return () => {
      this.connectionListeners.delete(listener);
    };
  }

  private emitConnection(next: boolean): void {
    if (this.connected === next) {
      return;
    }
    this.connected = next;
    const list = Array.from(this.connectionListeners);
    for (let i = 0; i < list.length; i++) {
      list[i](next);
    }
  }

  private rejectAllPending(reason: string): void {
    const entries = Array.from(this.pendingRpcs.values());
    this.pendingRpcs.clear();
    for (let i = 0; i < entries.length; i++) {
      clearTimeout(entries[i].timer);
      entries[i].reject(new Error(reason));
    }
  }

  async connect(timeoutMs: number = 10000): Promise<void> {
    if (this.closed) {
      throw new Error('Rex client is already closed.');
    }
    const socket = webSocket.createWebSocket();
    this.controlSocket = socket;

    await new Promise<void>((resolve, reject) => {
      let settled = false;
      const timer = setTimeout(() => {
        if (!settled) {
          settled = true;
          reject(new Error('Rex control WebSocket handshake timeout.'));
          void this.close();
        }
      }, timeoutMs);

      this.welcomeResolver = (ok: boolean, reason: string) => {
        if (settled) {
          return;
        }
        clearTimeout(timer);
        settled = true;
        this.welcomeResolver = null;
        if (ok) {
          this.emitConnection(true);
          resolve();
        } else {
          reject(new Error(reason || 'Rex control handshake rejected.'));
        }
      };

      socket.on('open', () => {
        if (this.controlSocket !== socket || this.closed) {
          return;
        }
        void socket.send(encodeRexHello('PodPilot')).catch((err: BusinessError) => {
          this.welcomeResolver?.(false, err?.message || 'Failed to send Rex hello.');
        });
      });

      socket.on('message', (error: BusinessError, data: string | ArrayBuffer) => {
        if (this.controlSocket !== socket || error || this.closed) {
          return;
        }
        if (typeof data !== 'string') {
          return;
        }
        this.handleControlText(data);
      });

      socket.on('close', () => {
        if (this.controlSocket !== socket) {
          return;
        }
        clearTimeout(timer);
        this.emitConnection(false);
        this.rejectAllPending('Rex control socket closed.');
        if (!settled) {
          settled = true;
          this.welcomeResolver = null;
          reject(new Error('Rex control WebSocket closed.'));
        }
      });

      socket.on('error', (err: BusinessError) => {
        if (this.controlSocket !== socket) {
          return;
        }
        clearTimeout(timer);
        this.emitConnection(false);
        this.rejectAllPending(err?.message || 'Rex control socket error.');
        if (!settled) {
          settled = true;
          this.welcomeResolver = null;
          reject(new Error(err?.message || 'Rex control WebSocket error.'));
        }
      });

      socket.connect(this.controlWsUrl, {
        header: {
          'Authorization': `Bearer ${this.wsToken}`,
          'Sec-WebSocket-Protocol': REX_CONTROL_SUBPROTOCOL
        }
      }, (err: BusinessError) => {
        if (err && !settled) {
          clearTimeout(timer);
          settled = true;
          this.welcomeResolver = null;
          reject(new Error(err.message || 'Rex control WebSocket connect failed.'));
        }
      });
    });
  }

  private handleControlText(raw: string): void {
    let rec: Record<string, Object> | null = null;
    try {
      const parsed = JSON.parse(raw) as Object;
      rec = asRec(parsed);
    } catch {
      return;
    }
    if (!rec) {
      return;
    }
    const kind = readStr(rec, 'type');
    if (kind === 'welcome') {
      this.welcomeResolver?.(true, '');
      return;
    }
    if (kind === 'error' && this.welcomeResolver) {
      const errRec = asRec(rec['error']);
      this.welcomeResolver(false, errRec ? readStr(errRec, 'message') : 'Rex handshake error.');
      return;
    }
    if (kind === 'response') {
      const id = readStr(rec, 'id');
      const pending = this.pendingRpcs.get(id);
      if (!pending) {
        return;
      }
      this.pendingRpcs.delete(id);
      clearTimeout(pending.timer);
      const errRec = asRec(rec['error']);
      if (errRec) {
        pending.reject(new Error(readStr(errRec, 'message') || readStr(errRec, 'code') || 'Rex RPC error.'));
      } else {
        pending.resolve(rec['payload'] ?? new Object());
      }
      return;
    }
    if (kind === 'event' && this.listeners.onEvent) {
      this.listeners.onEvent(rec);
    }
  }

  private sendRawRequest(id: string, encodedJson: string, label: string): Promise<Object> {
    const socket = this.controlSocket;
    if (!socket || !this.connected || this.closed) {
      return Promise.reject(new Error('Rex host is disconnected.'));
    }
    return new Promise<Object>((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pendingRpcs.delete(id);
        reject(new Error(`Rex RPC timeout: ${label}`));
      }, RPC_TIMEOUT_MS);
      this.pendingRpcs.set(id, { resolve, reject, timer });
      socket.send(encodedJson).catch((err: BusinessError) => {
        const pending = this.pendingRpcs.get(id);
        if (pending) {
          clearTimeout(pending.timer);
          this.pendingRpcs.delete(id);
          pending.reject(new Error(err?.message || `Failed to send Rex RPC: ${label}`));
        }
      });
    });
  }

  async sendRpc(method: string, payload: Record<string, Object> = {}): Promise<Object> {
    const id = String(++this.rpcSeq);
    const envelope: Record<string, Object> = {};
    envelope['type'] = 'request';
    envelope['id'] = id;
    envelope['method'] = method;
    envelope['payload'] = payload;
    return this.sendRawRequest(id, JSON.stringify(envelope), method);
  }

  async bootstrap(): Promise<RexBootstrapData> {
    const id = String(++this.rpcSeq);
    const raw = await this.sendRawRequest(id, encodeRexBootstrapRequest(id), 'session.bootstrap');
    const rec = asRec(raw);
    const sessions: RexSessionSummary[] = [];
    const blocks: RexBlockSummary[] = [];
    if (!rec) {
      return { sessions, blocks };
    }

    const attachedIds = new Set<string>();
    const attachedVal = rec['attached_sessions'];
    if (Array.isArray(attachedVal)) {
      const attached = attachedVal as Object[];
      for (let i = 0; i < attached.length; i++) {
        const entry = asRec(attached[i]);
        if (!entry) {
          continue;
        }
        const sess = asRec(entry['session']);
        const view = asRec(entry['view']);
        const sessionId = sess ? readStr(sess, 'session_id') : '';
        if (!sessionId) {
          continue;
        }
        attachedIds.add(sessionId);
        const beforeCount = blocks.length;
        const winCount = view ? extractBlocksFromView(sessionId, view, blocks) : 0;
        sessions.push({
          sessionId,
          label: (sess ? readStr(sess, 'label') : '') || sessionId,
          windowCount: winCount,
          blockCount: blocks.length - beforeCount,
          activeWindowId: view ? readStr(view, 'active_window_id') : ''
        });
      }
    }

    const attachAll = asRec(rec['attach_all']);
    const allListVal = attachAll ? attachAll['sessions'] : undefined;
    if (Array.isArray(allListVal)) {
      const allList = allListVal as Object[];
      for (let i = 0; i < allList.length; i++) {
        const s = asRec(allList[i]);
        const sessionId = s ? readStr(s, 'session_id') : '';
        if (!sessionId || attachedIds.has(sessionId)) {
          continue;
        }
        let blockCount = 0;
        try {
          const listed = await this.listBlocks(sessionId);
          blockCount = listed.length;
          for (let j = 0; j < listed.length; j++) {
            blocks.push(listed[j]);
          }
        } catch {
          // Keep session entry even if secondary block listing fails.
        }
        sessions.push({
          sessionId,
          label: (s ? readStr(s, 'label') : '') || sessionId,
          windowCount: 0,
          blockCount,
          activeWindowId: ''
        });
      }
    }

    return { sessions, blocks };
  }

  async listBlocks(sessionId: string): Promise<RexBlockSummary[]> {
    const params: Record<string, Object> = {};
    params['session_id'] = sessionId;
    const raw = await this.sendRpc('session.list_blocks', params);
    const rec = asRec(raw);
    const out: RexBlockSummary[] = [];
    const listVal = rec ? rec['blocks'] : undefined;
    if (!Array.isArray(listVal)) {
      return out;
    }
    const items = listVal as Object[];
    for (let i = 0; i < items.length; i++) {
      const blk = asRec(items[i]);
      const blockId = blk ? readStr(blk, 'block_id') : '';
      if (!blk || !blockId) {
        continue;
      }
      out.push({
        sessionId,
        windowId: readStr(blk, 'window_id'),
        windowLabel: '',
        blockId,
        label: readStr(blk, 'label'),
        creatorName: readStr(blk, 'creator_name') || REX_TERMINAL_CREATOR,
        flavor: readStr(blk, 'flavor'),
        title: readStr(blk, 'label') || readStr(blk, 'flavor') || blockId,
        cwd: '',
        focused: readBool(blk, 'focused'),
        statusState: '',
        statusKind: '',
        statusMsg: ''
      });
    }
    return out;
  }

  async formatTerminalVt(sessionId: string, blockId: string): Promise<string> {
    const id = String(++this.rpcSeq);
    const req = encodeRexBlockMethodRequest(id, sessionId, blockId, 'format', {
      format: 'vt',
      extra_cursor: true,
      max_bytes: 262144
    });
    const raw = await this.sendRawRequest(id, req, 'terminal.format');
    const rec = asRec(raw);
    return rec ? readStr(rec, 'content') : '';
  }

  async writeTerminal(sessionId: string, blockId: string, data: string): Promise<boolean> {
    try {
      const id = String(++this.rpcSeq);
      const req = encodeRexBlockMethodRequest(id, sessionId, blockId, 'write', { data });
      await this.sendRawRequest(id, req, 'terminal.write');
      return true;
    } catch {
      return false;
    }
  }

  async resizeTerminal(sessionId: string, blockId: string, columns: number, rows: number): Promise<void> {
    try {
      const id = String(++this.rpcSeq);
      const req = encodeRexBlockMethodRequest(id, sessionId, blockId, 'resize', {
        columns: Math.max(10, Math.min(1024, Math.floor(columns))),
        rows: Math.max(4, Math.min(500, Math.floor(rows)))
      });
      await this.sendRawRequest(id, req, 'terminal.resize');
    } catch {
      // Ignore transient resize errors.
    }
  }

  async closeBlock(sessionId: string, blockId: string): Promise<void> {
    const params: Record<string, Object> = {};
    params['session_id'] = sessionId;
    params['block_id'] = blockId;
    await this.sendRpc('block.close', params);
  }

  async attachBlockData(
    sessionId: string,
    blockId: string,
    onOutput: (chunk: string) => void,
    onClose?: (reason: string) => void
  ): Promise<void> {
    await this.detachBlockData();
    this.activeSessionId = sessionId;
    this.activeBlockId = blockId;
    this.dataOutput = onOutput;
    this.dataDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
    this.oscObserver = new TerminalOscObserver({
      onStatus: (ev: Osc7501StatusEvent) => {
        this.listeners.onOscStatus?.(sessionId, blockId, ev);
      },
      onClipboard: (ev: Osc52ClipboardEvent) => {
        this.listeners.onClipboard?.(ev);
      }
    });

    // Seed visible screen via terminal.format (vt) before attaching live stream (no Ghostty WASM required).
    try {
      const initialVt = await this.formatTerminalVt(sessionId, blockId);
      if (initialVt.length > 0 && this.activeBlockId === blockId) {
        onOutput(initialVt);
      }
    } catch {
      // Fall through to live data socket.
    }

    const reqId = String(++this.rpcSeq);
    const ticketRaw = await this.sendRawRequest(
      reqId,
      encodeRexDataConnectRequest(reqId, sessionId, blockId, REX_TERMINAL_DATA_REF, REX_DATA_TERMINAL_SUBPROTOCOL),
      'data.connect'
    );
    const ticketRec = asRec(ticketRaw);
    const ticket = ticketRec ? readStr(ticketRec, 'ticket') : '';
    const helloFrame = encodeRexDataHello(ticket);
    if (!helloFrame) {
      throw new Error('Rex data.connect returned invalid ticket.');
    }

    const dataSocket = webSocket.createWebSocket();
    this.dataSocket = dataSocket;

    await new Promise<void>((resolve, reject) => {
      let settled = false;
      let welcomed = false;
      const timer = setTimeout(() => {
        if (!settled) {
          settled = true;
          reject(new Error('Rex data WebSocket handshake timeout.'));
          void this.detachBlockData();
        }
      }, 10000);

      dataSocket.on('open', () => {
        if (this.dataSocket !== dataSocket) {
          return;
        }
        void dataSocket.send(arrayBufferFromUint8(helloFrame)).catch((err: BusinessError) => {
          if (!settled) {
            clearTimeout(timer);
            settled = true;
            reject(new Error(err?.message || 'Failed to send Rex data HELLO.'));
          }
        });
      });

      dataSocket.on('message', (error: BusinessError, data: string | ArrayBuffer) => {
        if (this.dataSocket !== dataSocket || error || this.activeBlockId !== blockId) {
          return;
        }
        if (typeof data === 'string') {
          return;
        }
        const bytes = new Uint8Array(data);
        if (!welcomed) {
          const welcome = parseRexDataWelcome(bytes);
          if (welcome) {
            welcomed = true;
            this.streamFilter = new RexTerminalStreamFilter(welcome.channelNonce, true);
            clearTimeout(timer);
            if (!settled) {
              settled = true;
              resolve();
            }
            return;
          }
          const rej = parseRexDataReject(bytes);
          clearTimeout(timer);
          if (!settled) {
            settled = true;
            reject(new Error(rej ? `Rex data rejected: ${rej.label}` : 'Rex data handshake rejected.'));
          }
          void this.detachBlockData();
          return;
        }
        const rawText = this.dataDecoder.decodeToString(bytes, { stream: true });
        if (!rawText) {
          return;
        }
        const filter = this.streamFilter;
        const filtered: RexFilterResult = filter ? filter.feed(rawText) : { text: rawText, apcEvents: [] };
        if (filtered.text.length > 0) {
          this.oscObserver?.feed(filtered.text, Date.now());
          this.dataOutput?.(filtered.text);
        }
        for (let i = 0; i < filtered.apcEvents.length; i++) {
          if (filtered.apcEvents[i].kind === 'child_exited') {
            onClose?.('child_exited');
            this.listeners.onDataClose?.('child_exited');
          }
        }
      });

      dataSocket.on('close', () => {
        if (this.dataSocket !== dataSocket) {
          return;
        }
        clearTimeout(timer);
        if (!settled) {
          settled = true;
          reject(new Error('Rex data WebSocket closed.'));
        } else {
          onClose?.('closed');
        }
      });

      dataSocket.on('error', (err: BusinessError) => {
        if (this.dataSocket !== dataSocket) {
          return;
        }
        clearTimeout(timer);
        if (!settled) {
          settled = true;
          reject(new Error(err?.message || 'Rex data WebSocket error.'));
        }
      });

      dataSocket.connect(this.dataWsUrl, {
        header: {
          'Authorization': `Bearer ${this.wsToken}`,
          'Sec-WebSocket-Protocol': REX_DATA_TERMINAL_SUBPROTOCOL
        }
      }, (err: BusinessError) => {
        if (err && !settled) {
          clearTimeout(timer);
          settled = true;
          reject(new Error(err.message || 'Rex data WebSocket connect failed.'));
        }
      });
    });
  }

  async detachBlockData(): Promise<void> {
    this.activeSessionId = '';
    this.activeBlockId = '';
    this.dataOutput = null;
    this.streamFilter = null;
    this.oscObserver = null;
    const sock = this.dataSocket;
    this.dataSocket = null;
    if (sock) {
      try {
        await sock.close();
      } catch {
        // Ignore teardown error.
      }
    }
  }

  async close(): Promise<void> {
    if (this.closed) {
      return;
    }
    this.closed = true;
    this.emitConnection(false);
    this.rejectAllPending('Rex client closed.');
    await this.detachBlockData();
    const ctrl = this.controlSocket;
    this.controlSocket = null;
    if (ctrl) {
      try {
        await ctrl.close();
      } catch {
        // Ignore teardown error.
      }
    }
    await sshNativeCloseBridge(this.bridgeId);
  }
}
