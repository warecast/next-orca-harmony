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
  encodePtyInputControl,
  encodePtyResizeControl,
  parsePtyServerControl,
  PTY_REPLAY_MAX_CHARS
} from './ssh-pty-protocol';

export interface SshPtyClientListeners {
  onOscStatus?: (ev: Osc7501StatusEvent) => void;
  onClipboard?: (ev: Osc52ClipboardEvent) => void;
  onExit?: (reason: string) => void;
}

export class SshPtyClient {
  private readonly bridgeId: string;
  private readonly wsUrl: string;
  private readonly wsToken: string;
  private socket: webSocket.WebSocket | null = null;
  private connected: boolean = false;
  private closed: boolean = false;
  private replayBuf: string = '';
  private readonly decoder: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
  private readonly connectionListeners: Set<(connected: boolean) => void> = new Set();
  private readonly oscObserver: TerminalOscObserver;
  private listeners: SshPtyClientListeners = {};
  private attachedOutput: ((chunk: string) => void) | null = null;

  constructor(bridgeId: string, wsUrl: string, wsToken: string) {
    this.bridgeId = bridgeId;
    this.wsUrl = wsUrl;
    this.wsToken = wsToken;
    this.oscObserver = new TerminalOscObserver({
      onStatus: (ev: Osc7501StatusEvent) => {
        this.listeners.onOscStatus?.(ev);
      },
      onClipboard: (ev: Osc52ClipboardEvent) => {
        this.listeners.onClipboard?.(ev);
      }
    });
  }

  isConnected(): boolean {
    return this.connected && !this.closed;
  }

  setListeners(listeners: SshPtyClientListeners): void {
    this.listeners = listeners;
  }

  addConnectionListener(listener: (connected: boolean) => void): () => void {
    this.connectionListeners.add(listener);
    return () => {
      this.connectionListeners.delete(listener);
    };
  }

  getReplayBuffer(): string {
    return this.replayBuf;
  }

  attachOutput(onOutput: ((chunk: string) => void) | null): void {
    this.attachedOutput = onOutput;
  }

  private appendReplay(chunk: string): void {
    if (!chunk) {
      return;
    }
    const next = this.replayBuf + chunk;
    if (next.length > PTY_REPLAY_MAX_CHARS) {
      this.replayBuf = next.slice(next.length - PTY_REPLAY_MAX_CHARS);
    } else {
      this.replayBuf = next;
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

  async connect(timeoutMs: number = 10000): Promise<void> {
    if (this.closed) {
      throw new Error('SSH PTY client is already closed.');
    }
    const socket = webSocket.createWebSocket();
    this.socket = socket;

    await new Promise<void>((resolve, reject) => {
      let settled = false;
      const timer = setTimeout(() => {
        if (!settled) {
          settled = true;
          reject(new Error('SSH PTY loopback WebSocket connect timeout.'));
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
        if (typeof data === 'string') {
          const ctrl = parsePtyServerControl(data);
          if (ctrl.type === 'exit') {
            this.listeners.onExit?.('remote-exit');
            void this.close();
          }
          return;
        }
        const bytes = new Uint8Array(data);
        const text = this.decoder.decodeToString(bytes, { stream: true });
        if (!text) {
          return;
        }
        this.appendReplay(text);
        this.oscObserver.feed(text, Date.now());
        if (this.attachedOutput) {
          this.attachedOutput(text);
        }
      });

      socket.on('close', () => {
        if (this.socket !== socket) {
          return;
        }
        clearTimeout(timer);
        this.emitConnection(false);
        if (!settled) {
          settled = true;
          reject(new Error('SSH PTY loopback WebSocket closed.'));
        } else if (!this.closed) {
          this.listeners.onExit?.('closed');
        }
      });

      socket.on('error', (err: BusinessError) => {
        if (this.socket !== socket) {
          return;
        }
        clearTimeout(timer);
        this.emitConnection(false);
        if (!settled) {
          settled = true;
          reject(new Error(err?.message || 'SSH PTY loopback WebSocket error.'));
        }
      });

      socket.connect(this.wsUrl, {
        header: {
          'Authorization': `Bearer ${this.wsToken}`
        }
      }, (err: BusinessError) => {
        if (err && !settled) {
          clearTimeout(timer);
          settled = true;
          reject(new Error(err.message || 'SSH PTY WebSocket connect failed.'));
        }
      });
    });
  }

  async sendInput(text: string): Promise<boolean> {
    if (!this.isConnected() || !this.socket || !text) {
      return false;
    }
    try {
      await this.socket.send(encodePtyInputControl(text));
      return true;
    } catch {
      return false;
    }
  }

  async sendResize(cols: number, rows: number): Promise<void> {
    if (!this.isConnected() || !this.socket) {
      return;
    }
    try {
      await this.socket.send(encodePtyResizeControl(cols, rows));
    } catch {
      // Ignore transient resize write errors.
    }
  }

  async close(): Promise<void> {
    if (this.closed) {
      return;
    }
    this.closed = true;
    this.attachedOutput = null;
    this.emitConnection(false);
    const socket = this.socket;
    this.socket = null;
    if (socket) {
      try {
        await socket.close();
      } catch {
        // Ignore socket teardown errors.
      }
    }
    await sshNativeCloseBridge(this.bridgeId);
  }
}
