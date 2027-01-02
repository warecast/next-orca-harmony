import {
  computeSshHandshakeFailureDelayMs,
  computeSshReconnectDelayMs,
  SSH_MAX_RECONNECT_DELAY_MS
} from './ssh-session-store-helpers';

export interface SshAttentionMeta {
  agentType?: string;
  cwd?: string;
  blockedKind?: string;
  options?: string[];
}

export interface SshExternalHooks {
  onStateChanged?: () => void;
  onAttention?: (
    hostId: string,
    hostName: string,
    targetId: string,
    title: string,
    detail: string,
    meta?: SshAttentionMeta
  ) => void;
}

/**
 * Shared exponential-backoff reconnect timer coordinator for SSH-backed session stores.
 */
export class SshReconnectScheduler {
  private readonly timers: Map<string, number> = new Map();
  private readonly attempts: Map<string, number> = new Map();
  private readonly baseDelayMs: number;
  private readonly maxExponent: number;
  private readonly maxDelayMs: number;

  constructor(
    baseDelayMs: number = 2000,
    maxExponent: number = 4,
    maxDelayMs: number = SSH_MAX_RECONNECT_DELAY_MS
  ) {
    this.baseDelayMs = baseDelayMs;
    this.maxExponent = maxExponent;
    this.maxDelayMs = maxDelayMs;
  }

  clearTimer(hostId: string): void {
    const timer = this.timers.get(hostId);
    if (timer !== undefined) {
      clearTimeout(timer);
      this.timers.delete(hostId);
    }
  }

  reset(hostId: string): void {
    this.clearTimer(hostId);
    this.attempts.delete(hostId);
  }

  schedule(hostId: string, callback: () => void, slowBackoff: boolean = false): number {
    this.clearTimer(hostId);
    const attempt = (this.attempts.get(hostId) ?? 0) + 1;
    this.attempts.set(hostId, attempt);
    const delay = slowBackoff
      ? computeSshHandshakeFailureDelayMs(attempt)
      : computeSshReconnectDelayMs(attempt, this.baseDelayMs, this.maxExponent, this.maxDelayMs);
    const timer = setTimeout(() => {
      this.timers.delete(hostId);
      callback();
    }, delay);
    this.timers.set(hostId, timer);
    return delay;
  }
}
