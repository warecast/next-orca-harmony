import { SessionCommandService } from './services/session-command-service';
import { TerminalSessionService, TerminalStreamState } from './services/terminal-session-service';
import {
  TerminalGestureInputOutcome,
  TerminalStreamDriver,
  TerminalStreamDriverCallbacks
} from '../../application/terminal-stream-driver';
import { DirectTransport } from '../../transport/direct-transport';

/**
 * Adapts Orca's TerminalSessionService + DirectTransport + SessionCommandService
 * to the protocol-agnostic TerminalStreamDriver port.
 */
export class OrcaTerminalStreamDriver implements TerminalStreamDriver {
  private readonly getClient: () => DirectTransport | null;
  private readonly getCommands: () => SessionCommandService | null;
  private readonly getHostId: () => string;
  private readonly stream: TerminalSessionService = new TerminalSessionService();
  private boundClient: DirectTransport | null = null;
  private unsubBoundClient: (() => void) | null = null;
  private readonly connectionListeners: Set<(connected: boolean) => void> = new Set();

  constructor(
    getClient: () => DirectTransport | null,
    getCommands: () => SessionCommandService | null,
    getHostId: () => string
  ) {
    this.getClient = getClient;
    this.getCommands = getCommands;
    this.getHostId = getHostId;
  }

  private resolvedClientId(): string {
    const commands = this.getCommands();
    return commands ? commands.getClientId(this.getHostId()) : '';
  }

  private resolveClientSafe(): DirectTransport | null {
    try {
      return this.getClient();
    } catch {
      return null;
    }
  }

  private emitConnection(connected: boolean): void {
    const list = Array.from(this.connectionListeners);
    for (let i = 0; i < list.length; i++) {
      list[i](connected);
    }
  }

  syncClientBinding(): void {
    const next = this.resolveClientSafe();
    if (next === this.boundClient) {
      return;
    }
    const prevConnected = this.boundClient !== null && this.boundClient.isAuthenticated();
    if (this.unsubBoundClient) {
      this.unsubBoundClient();
      this.unsubBoundClient = null;
    }
    this.boundClient = next;
    if (next) {
      this.unsubBoundClient = next.addConnectionListener((connected: boolean) => {
        this.emitConnection(connected);
      });
      if (!prevConnected && next.isAuthenticated()) {
        this.emitConnection(true);
      }
    }
  }

  isConnected(): boolean {
    this.syncClientBinding();
    const client = this.boundClient;
    return client !== null && client.isAuthenticated();
  }

  isOpen(): boolean {
    return this.stream.isOpen();
  }

  canAcceptText(): boolean {
    this.syncClientBinding();
    const client = this.boundClient;
    const commands = this.getCommands();
    return client && commands ? commands.canAdmit(client) : false;
  }

  cancelPending(handle: string): void {
    this.getCommands()?.cancelTerminal(handle);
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
    const client = this.boundClient;
    if (!client || !client.isAuthenticated()) {
      callbacks.onStateChange('error');
      callbacks.onError('Orca host is not connected.');
      return;
    }
    this.stream.onMode = (mode: string) => {
      callbacks.onMode?.(mode);
    };
    this.stream.onSubscriber = (id: string, subCols: number, subRows: number) => {
      callbacks.onSubscriber?.(id, subCols, subRows);
    };
    this.stream.onFrame = callbacks.onFrame;
    this.stream.onOutput = callbacks.onOutput;
    this.stream.onError = callbacks.onError;
    this.stream.onStateChange = (state: TerminalStreamState) => {
      callbacks.onStateChange(state);
    };
    this.stream.onRecoverRequested = callbacks.onRecoverRequested;
    await this.stream.open(
      client,
      handle,
      cols,
      rows,
      fontScale,
      terminalTheme,
      fontStyle,
      preserveScroll,
      this.resolvedClientId()
    );
  }

  async fit(handle: string, cols: number, rows: number): Promise<void> {
    await this.stream.fit(handle, cols, rows);
  }

  async sendInput(handle: string, bytes: string, isQueryReply: boolean): Promise<boolean> {
    this.syncClientBinding();
    const client = this.boundClient;
    const commands = this.getCommands();
    if (!this.stream.isOpen() || !client || !client.isAuthenticated() || !commands) {
      return false;
    }
    if (isQueryReply) {
      await commands.sendQueryReply(
        client,
        this.getHostId(),
        handle,
        bytes,
        this.resolvedClientId(),
        this.stream.isOpen()
      );
      return true;
    }
    const outcome = await commands.sendTerminalInput(
      client,
      handle,
      bytes,
      this.resolvedClientId()
    );
    return outcome === 'accepted';
  }

  async sendGestureInput(
    handle: string,
    bytes: string,
    deadlineMs?: number
  ): Promise<TerminalGestureInputOutcome> {
    this.syncClientBinding();
    const client = this.boundClient;
    const commands = this.getCommands();
    if (!this.stream.isOpen() || !client || !client.isAuthenticated() || !commands) {
      return 'dropped';
    }
    const outcome = await commands.sendTerminalInput(
      client,
      handle,
      bytes,
      this.resolvedClientId(),
      deadlineMs
    );
    if (outcome === 'unknown') {
      return 'unknown';
    }
    return outcome === 'accepted' ? 'accepted' : 'dropped';
  }

  async close(): Promise<void> {
    await this.stream.close();
  }

  dispose(): void {
    if (this.unsubBoundClient) {
      this.unsubBoundClient();
      this.unsubBoundClient = null;
    }
    this.boundClient = null;
    this.connectionListeners.clear();
  }
}
