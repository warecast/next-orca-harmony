export type TerminalStreamState = 'idle' | 'opening' | 'live' | 'ended' | 'error';

export type TerminalGestureInputOutcome = 'accepted' | 'unknown' | 'dropped';

export interface TerminalStreamDriverCallbacks {
  onMode?: (mode: string) => void;
  onSubscriber?: (id: string, cols: number, rows: number) => void;
  onFrame: (command: Record<string, Object>) => void;
  onOutput: (chunk: string, onParsed?: () => void) => void;
  onError: (message: string) => void;
  onStateChange: (state: TerminalStreamState) => void;
  onRecoverRequested: (reason: string) => void;
}

/** Narrow port enabling Orca, Herdr, tmux, and future backends to share TerminalSurfaceView/TerminalPane. */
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
  sendGestureInput?(
    handle: string,
    bytes: string,
    deadlineMs?: number
  ): Promise<TerminalGestureInputOutcome>;
  canAcceptText?(): boolean;
  cancelPending?(handle: string): void;
  close(): Promise<void>;
}
