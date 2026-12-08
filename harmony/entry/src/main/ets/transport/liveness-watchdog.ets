const CHECK_INTERVAL_MS = 4000;
const IDLE_PROBE_MS = 20000;
const TOLERANT_TIMEOUT_MS = 8000;
const TOLERANT_MISSED_LIMIT = 3;
const DECISIVE_TIMEOUT_MS = 4000;
const DECISIVE_MISSED_LIMIT = 1;
const DEFAULT_REQUEST_TIMEOUT_MS = 30000;
const UNFAIR_WINDOW_MULTIPLIER = 1.5;
const EWMA_ALPHA = 0.25;

export interface LivenessWatchdogOptions {
  sendProbe: (timeoutMs: number) => Promise<void>;
  getLastInboundAt: () => number;
  isAuthenticated: () => boolean;
  onDead: (reason: string) => void;
  onRttSample?: (rttMs: number) => void;
  isLinkBusy?: (framesArrivedDuringProbe: boolean, silentMs: number) => boolean;
  idleProbeMs?: number;
  probeTimeoutMs?: number;
  missedProbeLimit?: number;
  minDecisiveMissedLimit?: number;
  requestTimeoutMs?: number;
}

export interface LivenessWatchdogTuning {
  idleProbeMs?: number;
  probeTimeoutMs?: number;
  missedProbeLimit?: number;
  minDecisiveMissedLimit?: number;
  requestTimeoutMs?: number;
}

export class LivenessWatchdog {
  private readonly options: LivenessWatchdogOptions;
  private timer: number = -1;
  private extendTimer: number = -1;
  private running: boolean = false;
  private startedAt: number = 0;
  private probeInFlight: boolean = false;
  private probingDecisively: boolean = false;
  private activeProbeToken: number = 0;
  private consecutiveMisses: number = 0;
  private _ewmaRttMs: number | null = null;
  private idleProbeMs: number;
  private probeTimeoutMs: number;
  private missedProbeLimit: number;
  private minDecisiveMissedLimit: number;
  private requestTimeoutMs: number;
  private readonly pendingRpcSentAt: Map<string, number> = new Map();

  constructor(options: LivenessWatchdogOptions) {
    this.options = options;
    this.idleProbeMs = options.idleProbeMs ?? IDLE_PROBE_MS;
    this.probeTimeoutMs = options.probeTimeoutMs ?? TOLERANT_TIMEOUT_MS;
    this.missedProbeLimit = options.missedProbeLimit ?? TOLERANT_MISSED_LIMIT;
    this.minDecisiveMissedLimit = options.minDecisiveMissedLimit ?? DECISIVE_MISSED_LIMIT;
    this.requestTimeoutMs = options.requestTimeoutMs ?? DEFAULT_REQUEST_TIMEOUT_MS;
  }

  get ewmaRttMs(): number | null {
    return this._ewmaRttMs;
  }

  configure(tuning: LivenessWatchdogTuning): void {
    if (tuning.idleProbeMs !== undefined) {
      this.idleProbeMs = tuning.idleProbeMs;
    }
    if (tuning.probeTimeoutMs !== undefined) {
      this.probeTimeoutMs = tuning.probeTimeoutMs;
    }
    if (tuning.missedProbeLimit !== undefined) {
      this.missedProbeLimit = tuning.missedProbeLimit;
    }
    if (tuning.minDecisiveMissedLimit !== undefined) {
      this.minDecisiveMissedLimit = tuning.minDecisiveMissedLimit;
    }
    if (tuning.requestTimeoutMs !== undefined) {
      this.requestTimeoutMs = tuning.requestTimeoutMs;
    }
  }

  start(): void {
    this.stop();
    this.running = true;
    this.startedAt = Date.now();
    this.consecutiveMisses = 0;
    this.probeInFlight = false;
    this.probingDecisively = false;
    this.timer = setInterval(() => {
      this.tick();
    }, CHECK_INTERVAL_MS);
  }

  stop(): void {
    this.running = false;
    this.activeProbeToken++;
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
    this.clearExtendTimer();
    this.probeInFlight = false;
    this.probingDecisively = false;
    this.consecutiveMisses = 0;
    this.pendingRpcSentAt.clear();
  }

  noteInbound(): void {
    this.consecutiveMisses = 0;
  }

  noteRpcStarted(requestId: string, sentAt: number): void {
    this.pendingRpcSentAt.set(requestId, sentAt);
  }

  noteRpcFinished(requestId: string): void {
    this.pendingRpcSentAt.delete(requestId);
  }

  probeNow(decisiveTimeoutMs: number = DECISIVE_TIMEOUT_MS, missedLimit: number = DECISIVE_MISSED_LIMIT): void {
    if (!this.running || !this.options.isAuthenticated()) {
      return;
    }
    if (this.probeInFlight && this.probingDecisively) {
      return;
    }
    const effectiveMissedLimit = Math.max(missedLimit, this.minDecisiveMissedLimit);
    this.clearExtendTimer();
    this.consecutiveMisses = 0;
    void this.runProbe(decisiveTimeoutMs, effectiveMissedLimit, true);
  }

  private clearExtendTimer(): void {
    if (this.extendTimer >= 0) {
      clearTimeout(this.extendTimer);
      this.extendTimer = -1;
    }
  }

  private tick(): void {
    if (!this.running || !this.options.isAuthenticated() || this.probeInFlight) {
      return;
    }
    const now = Date.now();
    const lastInbound = this.options.getLastInboundAt();
    const activityAt = lastInbound > 0 ? lastInbound : this.startedAt;

    // Idle keepalive trigger only; active RPCs are tolerated within their request budget via isLinkBusy.
    if (activityAt > 0 && now - activityAt >= this.idleProbeMs) {
      void this.runProbe(this.probeTimeoutMs, this.missedProbeLimit, false);
    }
  }

  private async runProbe(timeoutMs: number, missedLimit: number, decisive: boolean): Promise<void> {
    if (!this.running || !this.options.isAuthenticated()) {
      return;
    }
    if (this.probeInFlight && (!decisive || this.probingDecisively)) {
      return;
    }
    const token = ++this.activeProbeToken;
    this.probeInFlight = true;
    this.probingDecisively = decisive;
    const sentAt = Date.now();
    try {
      await this.options.sendProbe(timeoutMs);
      if (!this.running || this.activeProbeToken !== token) {
        return;
      }
      const rttMs = Math.max(1, Date.now() - sentAt);
      this.consecutiveMisses = 0;
      this.recordRtt(rttMs);
    } catch {
      if (!this.running || this.activeProbeToken !== token || !this.options.isAuthenticated()) {
        return;
      }
      const now = Date.now();
      const elapsed = now - sentAt;
      const lastInboundAt = this.options.getLastInboundAt();
      const framesArrived = lastInboundAt > sentAt;
      const silentMs = lastInboundAt > 0 ? Math.max(0, now - lastInboundAt) : elapsed;

      // Skip OS-freeze unfair window (timer fired much later than timeoutMs).
      if (elapsed < 0 || elapsed > timeoutMs * UNFAIR_WINDOW_MULTIPLIER) {
        this.probeInFlight = false;
        this.probingDecisively = false;
        if (this.running && this.options.isAuthenticated()) {
          void this.runProbe(timeoutMs, missedLimit, decisive);
        }
        return;
      }

      // Frames heard within a decisive window prove the link alive; extend deadline past the latest inbound frame.
      if (decisive && framesArrived) {
        this.consecutiveMisses = 0;
        const heardAt = lastInboundAt;
        const delayMs = Math.max(1, heardAt + timeoutMs - now);
        this.clearExtendTimer();
        this.extendTimer = setTimeout(() => {
          this.extendTimer = -1;
          if (!this.running || !this.options.isAuthenticated() || this.probeInFlight) {
            return;
          }
          if (this.options.getLastInboundAt() <= heardAt) {
            void this.runProbe(timeoutMs, missedLimit, true);
          }
        }, delayMs);
        return;
      }

      // Tolerate idle probe timeouts while the link is busy carrying inbound frames or awaiting an in-budget RPC.
      if (!decisive) {
        const linkBusy = this.options.isLinkBusy
          ? this.options.isLinkBusy(framesArrived, silentMs)
          : (framesArrived || (silentMs < this.requestTimeoutMs && this.pendingRpcSentAt.size > 0));
        if (linkBusy) {
          this.consecutiveMisses = 0;
          return;
        }
      }

      this.consecutiveMisses++;
      if (this.consecutiveMisses >= missedLimit) {
        this.running = false;
        this.clearExtendTimer();
        this.options.onDead(decisive ? 'decisive-liveness-timeout' : 'tolerant-liveness-timeout');
        return;
      }

      // Multi-strike decisive probe (e.g. Relay/Tailscale roam): chain next probe immediately.
      if (decisive && this.running && this.options.isAuthenticated()) {
        this.probeInFlight = false;
        this.probingDecisively = false;
        void this.runProbe(timeoutMs, missedLimit, true);
      }
    } finally {
      if (this.activeProbeToken === token) {
        this.probeInFlight = false;
        this.probingDecisively = false;
      }
    }
  }

  private recordRtt(rttMs: number): void {
    if (this._ewmaRttMs === null) {
      this._ewmaRttMs = rttMs;
    } else {
      this._ewmaRttMs = Math.round(EWMA_ALPHA * rttMs + (1 - EWMA_ALPHA) * this._ewmaRttMs);
    }
    this.options.onRttSample?.(this._ewmaRttMs);
  }
}
