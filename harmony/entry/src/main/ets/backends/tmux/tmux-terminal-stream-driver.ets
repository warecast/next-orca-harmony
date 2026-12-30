import {
  TerminalStreamDriver,
  TerminalStreamDriverCallbacks
} from '../../application/terminal-stream-driver';
import { SingleFlightGenerationGuard } from '../core/single-flight-guard';
import { TmuxClient } from './tmux-client';

/** Adapts TmuxClient (-C control mode) to TerminalSurfaceView's narrow stream port. */
export class TmuxTerminalStreamDriver implements TerminalStreamDriver {
  private readonly getClient: () => TmuxClient | null;
  private readonly guard: SingleFlightGenerationGuard = new SingleFlightGenerationGuard();
  private readonly connectionListeners: Set<(connected: boolean) => void> = new Set();
  private boundClient: TmuxClient | null = null;
  private unsubBoundClient: (() => void) | null = null;
  private activePaneId: string = '';
  private openFlag: boolean = false;
  private lastCols: number = 0;
  private lastRows: number = 0;

  constructor(getClient: () => TmuxClient | null) {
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
      callbacks.onError('tmux host is not connected.');
      return;
    }
    const gen = this.guard.next();
    this.activePaneId = handle;
    this.openFlag = false;
    this.lastCols = cols;
    this.lastRows = rows;
    callbacks.onStateChange('opening');

    await client.resizeClient(cols, rows);
    const initialData = await client.capturePaneHistory(handle, 200);
    if (!this.guard.isCurrent(gen)) {
      return;
    }

    const initFrame: Record<string, Object> = {};
    initFrame['type'] = 'init';
    initFrame['cols'] = cols;
    initFrame['rows'] = rows;
    initFrame['initialData'] = initialData;
    initFrame['fontScale'] = fontScale;
    initFrame['preserveScroll'] = preserveScroll;
    if (terminalTheme) {
      initFrame['terminalTheme'] = terminalTheme;
    }
    if (fontStyle) {
      initFrame['fontStyle'] = fontStyle;
    }
    callbacks.onFrame(initFrame);

    client.attachPaneOutput(handle, (chunk: string) => {
      if (!this.guard.isCurrent(gen)) {
        return;
      }
      callbacks.onStateChange('live');
      callbacks.onOutput(chunk);
    });
    this.openFlag = true;
    callbacks.onStateChange('live');
  }

  async fit(handle: string, cols: number, rows: number): Promise<void> {
    if (!this.openFlag || handle !== this.activePaneId) {
      return;
    }
    if (cols === this.lastCols && rows === this.lastRows) {
      return;
    }
    const client = this.getClient();
    if (!client || !client.isConnected()) {
      return;
    }
    await client.resizeClient(cols, rows);
    this.lastCols = cols;
    this.lastRows = rows;
  }

  async sendInput(handle: string, bytes: string, _isQueryReply: boolean): Promise<boolean> {
    if (bytes.length === 0 || handle !== this.activePaneId) {
      return false;
    }
    const client = this.getClient();
    if (!client || !client.isConnected()) {
      return false;
    }
    return client.sendPaneInput(handle, bytes);
  }

  async close(): Promise<void> {
    this.guard.invalidate();
    const prevPane = this.activePaneId;
    this.openFlag = false;
    this.activePaneId = '';
    const client = this.getClient();
    if (client && prevPane) {
      client.detachPaneOutput(prevPane);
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
