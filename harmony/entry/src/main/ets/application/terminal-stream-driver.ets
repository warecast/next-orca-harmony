export type TerminalStreamState = 'idle' | 'opening' | 'live' | 'ended' | 'error';

export interface TerminalStreamDriverCallbacks {
  onFrame: (command: Record<string, Object>) => void;
  onOutput: (chunk: string, onParsed?: () => void) => void;
  onError: (message: string) => void;
  onStateChange: (state: TerminalStreamState) => void;
  onRecoverRequested: (reason: string) => void;
}

/** Narrow port enabling non-Orca backends (e.g. Herdr) to reuse TerminalSurfaceView/TerminalPane. */
export interface TerminalStreamDriver {
  isConnected(): boolean;
  isOpen(): boolean;
  addConnectionListener(listener: (connected: boolean) => void): () => void;
  open(
    handle: string,
    cols: number,
    rows: number,
    fontScale: number,
    terminalTheme: Record<string, Object> | undefined,
    fontStyle: Record<string, Object> | undefined,
    preserveScroll: boolean,
    callbacks: TerminalStreamDriverCallbacks
  ): Promise<void>;
  fit(handle: string, cols: number, rows: number): Promise<void>;
  sendInput(handle: string, bytes: string, isQueryReply: boolean): Promise<boolean>;
  close(): Promise<void>;
}
