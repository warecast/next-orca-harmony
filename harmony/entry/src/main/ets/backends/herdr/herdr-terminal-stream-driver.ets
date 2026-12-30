import {
  TerminalStreamDriver,
  TerminalStreamDriverCallbacks
} from '../../application/terminal-stream-driver';
import { applyOsc52ClipboardEvent } from '../core/osc52-clipboard-sink';
import { Osc52ClipboardEvent, TerminalOscObserver } from '../core/terminal-osc-observer';
import { HerdrClient } from './herdr-client';
import { SingleFlightGenerationGuard } from './herdr-protocol';

/** Adapts HerdrClient framed PTY streams to TerminalSurfaceView's narrow stream port. */
export class HerdrTerminalStreamDriver implements TerminalStreamDriver {
  private readonly getClient: () => HerdrClient | null;
  private readonly onClipboard?: (text: string) => void;
  private readonly oscObserver: TerminalOscObserver;
  private readonly guard: SingleFlightGenerationGuard = new SingleFlightGenerationGuard();
  private readonly connectionListeners: Set<(connected: boolean) => void> = new Set();
  private boundClient: HerdrClient | null = null;
  private unsubBoundClient: (() => void) | null = null;
  private activeHandle: string = '';
  private openFlag: boolean = false;
  private lastCols: number = 0;
  private lastRows: number = 0;

  constructor(getClient: () => HerdrClient | null, onClipboard?: (text: string) => void) {
    this.getClient = getClient;
    this.onClipboard = onClipboard;
    this.oscObserver = new TerminalOscObserver({
      onClipboard: (ev: Osc52ClipboardEvent) => {
        const text = applyOsc52ClipboardEvent(ev);
        if (text.length > 0 && this.onClipboard) {
          this.onClipboard(text);
        }
      }
    });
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
    fontScale: number,
    terminalTheme: Record<string, Object> | undefined,
    fontStyle: Record<string, Object> | undefined,
    preserveScroll: boolean,
    callbacks: TerminalStreamDriverCallbacks
  ): Promise<void> {
    this.syncClientBinding();
    const client = this.getClient();
    if (!client || !client.isConnected()) {
      callbacks.onStateChange('error');
      callbacks.onError('Herdr host is not connected.');
      return;
    }
    const gen = this.guard.next();
    this.oscObserver.reset();
    this.activeHandle = handle;
    this.openFlag = false;
    this.lastCols = cols;
    this.lastRows = rows;
    callbacks.onStateChange('opening');

    const initFrame: Record<string, Object> = {};
    initFrame['type'] = 'init';
    initFrame['cols'] = cols;
    initFrame['rows'] = rows;
    initFrame['initialData'] = '';
    initFrame['fontScale'] = fontScale;
    initFrame['preserveScroll'] = preserveScroll;
    if (terminalTheme) {
      initFrame['terminalTheme'] = terminalTheme;
    }
    if (fontStyle) {
      initFrame['fontStyle'] = fontStyle;
    }
    callbacks.onFrame(initFrame);

    try {
      const attached = await client.attachTerminal(handle, cols, rows, {
        onOutput: (text: string, onConsumed: () => void) => {
          if (!this.guard.isCurrent(gen)) {
            return;
          }
          this.oscObserver.feed(text, Date.now());
          callbacks.onStateChange('live');
          callbacks.onOutput(text, onConsumed);
        },
        onResize: (nextCols: number, nextRows: number) => {
          if (!this.guard.isCurrent(gen)) {
            return;
          }
          this.lastCols = nextCols;
          this.lastRows = nextRows;
          const resizeCmd: Record<string, Object> = {};
          resizeCmd['type'] = 'resize';
          resizeCmd['cols'] = nextCols;
          resizeCmd['rows'] = nextRows;
          callbacks.onFrame(resizeCmd);
        },
        onClose: (reason: string) => {
          if (!this.guard.isCurrent(gen)) {
            return;
          }
          this.openFlag = false;
          callbacks.onStateChange('ended');
          if (client.isConnected()) {
            callbacks.onRecoverRequested(reason);
          }
        }
      });
      if (!this.guard.isCurrent(gen)) {
        return;
      }
      if (attached) {
        this.openFlag = true;
        callbacks.onStateChange('live');
      }
    } catch (err) {
      if (!this.guard.isCurrent(gen)) {
        return;
      }
      this.openFlag = false;
      callbacks.onStateChange('error');
      callbacks.onError(err instanceof Error ? err.message : String(err));
    }
  }

  async fit(handle: string, cols: number, rows: number): Promise<void> {
    if (!this.openFlag || handle !== this.activeHandle) {
      return;
    }
    if (cols === this.lastCols && rows === this.lastRows) {
      return;
    }
    const client = this.getClient();
    if (!client || !client.isConnected()) {
      return;
    }
    const ok = await client.sendAttachResize(cols, rows);
    if (ok) {
      this.lastCols = cols;
      this.lastRows = rows;
    }
  }

  async sendInput(handle: string, bytes: string, isQueryReply: boolean): Promise<boolean> {
    if (bytes.length === 0 || handle !== this.activeHandle) {
      return false;
    }
    const client = this.getClient();
    if (!client || !client.isConnected()) {
      return false;
    }
    return client.sendAttachData(bytes, isQueryReply);
  }

  async close(): Promise<void> {
    this.guard.invalidate();
    this.openFlag = false;
    this.activeHandle = '';
    const client = this.getClient();
    if (client) {
      await client.detachTerminal();
    }
  }

  dispose(): void {
    void this.close();
    if (this.unsubBoundClient) {
      this.unsubBoundClient();
      this.unsubBoundClient = null;
    }
    this.boundClient = null;
    this.connectionListeners.clear();
  }
}
