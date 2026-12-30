import { BusinessError } from '@kit.BasicServicesKit';
import { webSocket } from '@kit.NetworkKit';
import {
  Osc52ClipboardEvent,
  Osc7501StatusEvent,
  TerminalOscObserver
} from '../core/terminal-osc-observer';
import {
  encodeTmuxSendKeysHex,
  TmuxControlEvent,
  TmuxControlParser
} from './tmux-protocol';
import { tmuxNativeCloseBridge } from './tmux-native-bridge';

const CMD_TIMEOUT_MS = 15000;

interface PendingCommand {
  resolve: (lines: string[]) => void;
  reject: (err: Error) => void;
  timer: number;
}

export interface TmuxClientListeners {
  onTopologyDirty?: () => void;
  onPaneOscStatus?: (paneId: string, ev: Osc7501StatusEvent) => void;
  onClipboard?: (paneId: string, ev: Osc52ClipboardEvent) => void;
  onExit?: (reason: string) => void;
}

export class TmuxClient {
  private readonly bridgeId: string;
  private readonly wsUrl: string;
  private readonly wsToken: string;
  private socket: webSocket.WebSocket | null = null;
  private connected: boolean = false;
  private closed: boolean = false;
  private readonly parser: TmuxControlParser = new TmuxControlParser();
  private readonly commandQueue: PendingCommand[] = [];
  private readonly connectionListeners: Set<(connected: boolean) => void> = new Set();
  private readonly oscObservers: Map<string, TerminalOscObserver> = new Map();
  private listeners: TmuxClientListeners = {};
  private attachedPaneId: string = '';
  private attachedOutputCallback: ((chunk: string) => void) | null = null;

  constructor(bridgeId: string, wsUrl: string, wsToken: string) {
    this.bridgeId = bridgeId;
    this.wsUrl = wsUrl;
    this.wsToken = wsToken;
  }

  isConnected(): boolean {
    return this.connected && !this.closed;
  }

  setListeners(listeners: TmuxClientListeners): void {
    this.listeners = listeners;
  }

  addConnectionListener(listener: (connected: boolean) => void): () => void {
    this.connectionListeners.add(listener);
    return () => {
      this.connectionListeners.delete(listener);
    };
  }

  attachPaneOutput(paneId: string, onOutput: ((chunk: string) => void) | null): void {
    this.attachedPaneId = paneId;
    this.attachedOutputCallback = onOutput;
  }

  detachPaneOutput(paneId?: string): void {
    if (!paneId || this.attachedPaneId === paneId) {
      this.attachedPaneId = '';
      this.attachedOutputCallback = null;
    }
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
    while (this.commandQueue.length > 0) {
      const item = this.commandQueue.shift();
      if (item) {
        clearTimeout(item.timer);
        item.reject(new Error(reason));
      }
    }
  }

  private getOscObserver(paneId: string): TerminalOscObserver {
    let obs = this.oscObservers.get(paneId);
    if (!obs) {
      obs = new TerminalOscObserver({
        onStatus: (ev: Osc7501StatusEvent) => {
          if (this.listeners.onPaneOscStatus) {
            this.listeners.onPaneOscStatus(paneId, ev);
          }
        },
        onClipboard: (ev: Osc52ClipboardEvent) => {
          if (this.listeners.onClipboard) {
            this.listeners.onClipboard(paneId, ev);
          }
        }
      });
      this.oscObservers.set(paneId, obs);
    }
    return obs;
  }

  private handleEvent(ev: TmuxControlEvent): void {
    if (ev.type === 'block') {
      // Ignore startup control block emitted automatically with flags === 0.
      if (ev.block.flags === 0) {
        return;
      }
      const pending = this.commandQueue.shift();
      if (!pending) {
        return;
      }
      clearTimeout(pending.timer);
      if (ev.block.ok) {
        pending.resolve(ev.block.lines);
      } else {
        const msg = ev.block.lines.join(' ').trim() || 'tmux command error';
        pending.reject(new Error(msg));
      }
      return;
    }
    if (ev.type === 'output') {
      this.getOscObserver(ev.paneId).feed(ev.text, Date.now());
      if (ev.paneId === this.attachedPaneId && this.attachedOutputCallback) {
        this.attachedOutputCallback(ev.text);
      }
      return;
    }
    if (ev.type === 'pause') {
      if (ev.paneId.length > 0 && this.isConnected()) {
        void this.sendRawCommand(`refresh-client -A '${ev.paneId}:continue'`);
      }
      return;
    }
    if (ev.type === 'exit') {
      if (this.listeners.onExit) {
        this.listeners.onExit(ev.reason);
      }
      void this.close();
      return;
    }
    if (this.listeners.onTopologyDirty) {
      this.listeners.onTopologyDirty();
    }
  }

  async connect(timeoutMs: number = 10000): Promise<void> {
    if (this.closed) {
      throw new Error('tmux client is already closed.');
    }
    const socket = webSocket.createWebSocket();
    this.socket = socket;

    await new Promise<void>((resolve, reject) => {
      let settled = false;
      const timer = setTimeout(() => {
        if (!settled) {
          settled = true;
          reject(new Error('tmux loopback WebSocket connect timeout.'));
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
          // Enable pause-after flow control so fast output emits %extended-output safely.
          void this.sendRawCommand('refresh-client -f pause-after=5');
          resolve();
        }
      });

      socket.on('message', (error: BusinessError, data: string | ArrayBuffer) => {
        if (this.socket !== socket || error || this.closed) {
          return;
        }
        if (typeof data !== 'string') {
          return;
        }
        const events = this.parser.feedLine(data);
        for (let i = 0; i < events.length; i++) {
          this.handleEvent(events[i]);
        }
      });

      socket.on('close', () => {
        if (this.socket !== socket) {
          return;
        }
        clearTimeout(timer);
        this.emitConnection(false);
        this.rejectAllPending('tmux connection closed.');
        if (!settled) {
          settled = true;
          reject(new Error('tmux WebSocket closed before open.'));
        }
      });

      socket.on('error', (err: BusinessError) => {
        if (this.socket !== socket) {
          return;
        }
        clearTimeout(timer);
        this.emitConnection(false);
        const msg = err?.message || 'tmux WebSocket error';
        this.rejectAllPending(msg);
        if (!settled) {
          settled = true;
          reject(new Error(msg));
        }
      });

      try {
        socket.connect(this.wsUrl, {
          header: {
            'Authorization': `Bearer ${this.wsToken}`
          }
        });
      } catch (err) {
        clearTimeout(timer);
        if (!settled) {
          settled = true;
          reject(err instanceof Error ? err : new Error(String(err)));
        }
      }
    });
  }

  private async sendRawCommand(command: string): Promise<boolean> {
    if (!this.socket || !this.connected || this.closed) {
      return false;
    }
    try {
      await this.socket.send(command);
      return true;
    } catch {
      return false;
    }
  }

  async runCommand(command: string): Promise<string[]> {
    if (!this.socket || !this.connected || this.closed) {
      throw new Error('tmux host is not connected.');
    }
    return new Promise<string[]>((resolve, reject) => {
      const timer = setTimeout(() => {
        const idx = this.commandQueue.findIndex((item: PendingCommand) => item.timer === timer);
        if (idx >= 0) {
          this.commandQueue.splice(idx, 1);
        }
        reject(new Error(`tmux command timed out: ${command}`));
      }, CMD_TIMEOUT_MS);

      const entry: PendingCommand = { resolve, reject, timer };
      this.commandQueue.push(entry);
      this.socket!.send(command).catch((err: Error) => {
        const idx = this.commandQueue.indexOf(entry);
        if (idx >= 0) {
          this.commandQueue.splice(idx, 1);
        }
        clearTimeout(timer);
        reject(err instanceof Error ? err : new Error(String(err)));
      });
    });
  }

  async sendPaneInput(paneId: string, bytes: string): Promise<boolean> {
    if (!this.isConnected()) {
      return false;
    }
    const cmds = encodeTmuxSendKeysHex(paneId, bytes);
    for (let i = 0; i < cmds.length; i++) {
      try {
        await this.runCommand(cmds[i]);
      } catch {
        return false;
      }
    }
    return true;
  }

  async resizeClient(cols: number, rows: number): Promise<void> {
    if (!this.isConnected()) {
      return;
    }
    const safeCols = Math.max(10, Math.floor(cols));
    const safeRows = Math.max(4, Math.floor(rows));
    try {
      await this.runCommand(`refresh-client -C ${safeCols}x${safeRows}`);
    } catch {
      // Ignore transient resize errors
    }
  }

  async capturePaneHistory(paneId: string, scrollbackLines: number = 200): Promise<string> {
    if (!this.isConnected() || paneId.trim().length === 0) {
      return '';
    }
    try {
      const lines = await this.runCommand(`capture-pane -p -e -t ${paneId} -S -${scrollbackLines}`);
      return lines.join('\r\n');
    } catch {
      return '';
    }
  }

  async close(): Promise<void> {
    if (this.closed) {
      return;
    }
    this.closed = true;
    this.attachedPaneId = '';
    this.attachedOutputCallback = null;
    this.emitConnection(false);
    this.rejectAllPending('tmux client closed.');
    const sock = this.socket;
    this.socket = null;
    if (sock) {
      try {
        await sock.send('detach-client');
      } catch {
        // Ignore send failure during teardown
      }
      try {
        await sock.close();
      } catch {
        // Ignore close failure
      }
    }
    await tmuxNativeCloseBridge(this.bridgeId);
    this.oscObservers.clear();
  }
}
