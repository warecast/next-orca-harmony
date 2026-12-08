import { hilog } from '@kit.PerformanceAnalysisKit';
import { t } from '../i18n/harmony-i18n';
import {
  directProbeTimeoutMsForEndpoint,
  DirectReturnProbe,
  ProbeRpcClient,
  vpnCandidates
} from '../mobile/orca-mobile';
import { HostStore, PairedHost } from '../persistence/host-store';
import { readResult, readStatus } from '../protocol/reply-readers';
import { PairingOffer } from '../security/pairing-codec';
import { DirectTransport } from '../transport/direct-transport';
import { LogicalRpcTransport } from '../transport/logical-transport';
import { networkMonitor } from '../transport/network-monitor';
import { PathHealthStore } from '../transport/path-health';
import { getTailscaleBridge, TailscaleResolvedEndpoint } from '../transport/tailscale-bridge';
import { classifyDirectPath, ConnectionPath } from '../transport/transport-types';

export const TAILSCALE_DIRECT_RETURN_PROBE_TIMEOUT_MS = 12000;

interface StatusProbeParams {
  probe: boolean;
}

class DirectProbeClientAdapter implements ProbeRpcClient {
  private state: string = 'connecting';
  private closed: boolean = false;
  private activeClient: DirectTransport | null = null;
  private readonly listeners: Set<(state: string) => void> = new Set();

  constructor(
    host: PairedHost,
    baseOffer: PairingOffer,
    onWinner: (client: DirectTransport, path: ConnectionPath, rttMs: number) => void
  ) {
    void this.run(host, baseOffer, onWinner);
  }

  getState(): string {
    return this.state;
  }

  onStateChange(listener: (state: string) => void): () => void {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  close(): void {
    if (this.closed) {
      return;
    }
    this.closed = true;
    const active = this.activeClient;
    this.activeClient = null;
    if (active) {
      active.onStateChange = () => {};
      active.close();
    }
    this.emit('disconnected');
  }

  private emit(nextState: string): void {
    if (this.state === nextState) {
      return;
    }
    this.state = nextState;
    this.listeners.forEach((listener: (s: string) => void) => {
      try {
        listener(nextState);
      } catch {
        // Ignore listener errors
      }
    });
  }

  private async run(
    host: PairedHost,
    baseOffer: PairingOffer,
    onWinner: (client: DirectTransport, path: ConnectionPath, rttMs: number) => void
  ): Promise<void> {
    const endpoints: string[] = [host.endpoint];
    if (host.vpnEndpoint && host.vpnEndpoint !== host.endpoint) {
      endpoints.push(host.vpnEndpoint);
    }

    for (let i = 0; i < endpoints.length; i++) {
      if (this.closed) {
        return;
      }
      const ep = endpoints[i];
      const path = classifyDirectPath(ep);
      let dialUrl = ep;
      let releaseHook: (() => void) | null = null;
      if (path === 'tailscale') {
        try {
          const resolved: TailscaleResolvedEndpoint | null =
            await getTailscaleBridge().resolveDialEndpoint(ep);
          if (this.closed) {
            resolved?.release?.();
            return;
          }
          if (resolved && resolved.dialUrl) {
            dialUrl = resolved.dialUrl;
            releaseHook = resolved.release ?? null;
          }
        } catch {
          continue;
        }
      }

      const probe = new DirectTransport();
      probe.setReleaseHook(releaseHook);
      this.activeClient = probe;
      const startedAt = Date.now();
      const timeoutMs = directProbeTimeoutMsForEndpoint(ep);
      try {
        await probe.connect({
          endpoint: dialUrl,
          deviceToken: baseOffer.deviceToken,
          publicKeyB64: baseOffer.publicKeyB64,
          hostName: baseOffer.hostName,
          pathHint: path
        }, timeoutMs);
        const probeParams: StatusProbeParams = { probe: true };
        readStatus(await probe.request('status.get', probeParams));
        if (this.closed) {
          probe.close();
          return;
        }
        this.activeClient = null;
        onWinner(probe, path, Math.max(1, Date.now() - startedAt));
        this.emit('connected');
        return;
      } catch {
        if (this.activeClient === probe) {
          this.activeClient = null;
        }
        probe.onStateChange = () => {};
        probe.close();
      }
    }

    if (!this.closed) {
      this.emit('disconnected');
    }
  }
}

class DeferredProbeClientAdapter implements ProbeRpcClient {
  private readonly listeners: Set<(s: string) => void> = new Set();
  private aborted: boolean = false;
  private inner: DirectProbeClientAdapter | null = null;

  constructor(
    hostsStore: HostStore,
    targetHost: PairedHost,
    onLoaded: (o: PairingOffer) => void,
    onWin: (c: DirectTransport, p: ConnectionPath, rtt: number) => void
  ) {
    void hostsStore.offerForHost(targetHost).then((offer: PairingOffer) => {
      onLoaded(offer);
      if (this.aborted) {
        return;
      }
      const adapter = new DirectProbeClientAdapter(targetHost, offer, onWin);
      this.inner = adapter;
      adapter.onStateChange((s: string) => {
        this.listeners.forEach((fn: (st: string) => void) => fn(s));
      });
    }).catch(() => {
      if (!this.aborted) {
        this.listeners.forEach((fn: (st: string) => void) => fn('disconnected'));
      }
    });
  }

  getState(): string {
    return this.inner ? this.inner.getState() : 'connecting';
  }

  onStateChange(listener: (state: string) => void): () => void {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  close(): void {
    this.aborted = true;
    this.inner?.close();
  }
}

export interface DirectReturnProbeDeps {
  hosts: HostStore;
  pathHealth: PathHealthStore;
  activePaths: Map<string, ConnectionPath>;
  listHosts: () => PairedHost[];
  isAlive: (hostId: string) => boolean;
  isOpening: (hostId: string) => boolean;
  onAdoptDirect: (host: PairedHost, client: DirectTransport, path: ConnectionPath) => void;
  onHostsChanged: () => void;
}

/**
 * Probes LAN and Tailscale direct paths to promote active Relay sessions back to direct links.
 */
export class HostDirectProbeService {
  private readonly deps: DirectReturnProbeDeps;
  private readonly directReturnProbes: Map<string, DirectReturnProbe> = new Map();
  private readonly directProbing: Set<string> = new Set();

  constructor(deps: DirectReturnProbeDeps) {
    this.deps = deps;
  }

  async suggestedVpn(client: LogicalRpcTransport | undefined): Promise<string[]> {
    if (!client || !client.isAuthenticated()) {
      return [];
    }
    try {
      const result = readResult(await client.request('pairing.getDirectEndpoints'));
      return vpnCandidates(result);
    } catch {
      return [];
    }
  }

  async verifyVpn(host: PairedHost, endpoint: string): Promise<boolean> {
    const normalized = endpoint.trim();
    if (!normalized.startsWith('ws://') && !normalized.startsWith('wss://')) {
      throw new Error(t('application.hostConnection.invalidWsUrl'));
    }
    const baseOffer = await this.deps.hosts.offerForHost(host);
    let dialUrl = normalized;
    let releaseHook: (() => void) | null = null;
    if (classifyDirectPath(normalized) === 'tailscale') {
      const resolved: TailscaleResolvedEndpoint | null =
        await getTailscaleBridge().resolveDialEndpoint(normalized);
      if (resolved && resolved.dialUrl) {
        dialUrl = resolved.dialUrl;
        releaseHook = resolved.release ?? null;
      }
    }
    const probeOffer: PairingOffer = {
      endpoint: dialUrl,
      deviceToken: baseOffer.deviceToken,
      publicKeyB64: baseOffer.publicKeyB64,
      hostName: baseOffer.hostName,
      pathHint: classifyDirectPath(normalized)
    };
    const probe = new DirectTransport();
    probe.setReleaseHook(releaseHook);
    const probeTimeoutMs = classifyDirectPath(normalized) === 'tailscale'
      ? TAILSCALE_DIRECT_RETURN_PROBE_TIMEOUT_MS
      : 8000;
    try {
      await probe.connect(probeOffer, probeTimeoutMs);
      readStatus(await probe.request('status.get'));
      await this.deps.hosts.setVpnEndpoint(host.id, normalized);
      this.deps.onHostsChanged();
      return true;
    } finally {
      probe.close();
    }
  }

  arriveOrStartDirectReturnProbe(hostId: string): void {
    const existing = this.directReturnProbes.get(hostId);
    if (existing) {
      existing.arrive();
      return;
    }
    this.deps.pathHealth.noteNetworkArrival(hostId);
    this.startDirectReturnProbe(hostId);
    this.directReturnProbes.get(hostId)?.arrive();
  }

  startDirectReturnProbe(hostId: string): void {
    this.stopDirectReturnProbe(hostId);
    if (!this.deps.isAlive(hostId)) {
      return;
    }
    const hostSnapshot = this.deps.listHosts().find((item: PairedHost) => item.id === hostId);
    if (!hostSnapshot || (hostSnapshot.connectionPreference ?? 'auto') !== 'auto') {
      return;
    }
    let wonClient: DirectTransport | null = null;
    let wonPath: ConnectionPath = classifyDirectPath(hostSnapshot.endpoint);
    let wonRttMs: number | null = null;
    let cachedOffer: PairingOffer | null = null;

    const directTimeoutMs = hostSnapshot.vpnEndpoint || classifyDirectPath(hostSnapshot.endpoint) === 'tailscale'
      ? TAILSCALE_DIRECT_RETURN_PROBE_TIMEOUT_MS
      : directProbeTimeoutMsForEndpoint(hostSnapshot.endpoint);

    const probe = new DirectReturnProbe(
      {
        now: (): number => Date.now(),
        setTimer: (callback: () => void, ms: number): number => setTimeout(callback, ms),
        clearTimer: (id: number): void => {
          clearTimeout(id);
        },
        openDirect: (): ProbeRpcClient => {
          const latestHost = this.deps.listHosts().find((item: PairedHost) => item.id === hostId) ?? hostSnapshot;
          if (!cachedOffer) {
            return new DeferredProbeClientAdapter(
              this.deps.hosts,
              latestHost,
              (o: PairingOffer) => {
                cachedOffer = o;
              },
              (c: DirectTransport, p: ConnectionPath, rtt: number) => {
                wonClient = c;
                wonPath = p;
                wonRttMs = rtt;
              }
            );
          }
          return new DirectProbeClientAdapter(latestHost, cachedOffer, (c: DirectTransport, p: ConnectionPath, rtt: number) => {
            wonClient = c;
            wonPath = p;
            wonRttMs = rtt;
          });
        },
        directPath: wonPath === 'tailscale' ? 'tailscale' : 'lan',
        directProbeTimeoutMs: directTimeoutMs
      },
      {
        hysteresis: this.deps.pathHealth.getOrCreateHysteresis(hostId),
        canSchedule: (): boolean => this.deps.isAlive(hostId) &&
          this.deps.activePaths.get(hostId) === 'relay' &&
          (this.deps.listHosts().find((item: PairedHost) => item.id === hostId)?.connectionPreference ?? 'auto') === 'auto',
        canAttempt: (): boolean => !this.deps.isOpening(hostId) && !this.directProbing.has(hostId),
        adoptsAtOnce: (): boolean => false,
        onProbeResult: (reachable: boolean): void => {
          if (reachable) {
            this.deps.pathHealth.recordSuccess(hostId, wonPath, wonRttMs, networkMonitor.getSnapshot().fingerprint);
          }
        },
        beginOperation: (): void => {
          this.directProbing.add(hostId);
        },
        migrate: async (_client: ProbeRpcClient, _path: ConnectionPath, shouldAbort: () => boolean): Promise<void> => {
          const migrated = wonClient;
          const migratedPath = wonPath;
          wonClient = null;
          wonRttMs = null;
          if (!migrated) {
            return;
          }
          if (shouldAbort() || !this.deps.isAlive(hostId) || this.deps.activePaths.get(hostId) !== 'relay') {
            migrated.close();
            return;
          }
          const latestHost = this.deps.listHosts().find((item: PairedHost) => item.id === hostId) ?? hostSnapshot;
          this.deps.onAdoptDirect(latestHost, migrated, migratedPath);
        },
        onDirectMigrated: async (): Promise<void> => {
          this.deps.pathHealth.notePromotedPathSuccess(hostId);
        },
        afterProbe: (): void => {
          this.directProbing.delete(hostId);
          if (wonClient) {
            wonClient.close();
            wonClient = null;
          }
        }
      }
    );
    this.directReturnProbes.set(hostId, probe);
    probe.schedule();
  }

  stopDirectReturnProbe(hostId: string): void {
    const probe = this.directReturnProbes.get(hostId);
    if (probe) {
      this.directReturnProbes.delete(hostId);
      probe.stop();
    }
  }

  stopAllProbes(clearProbingFlags: boolean = false): void {
    this.directReturnProbes.forEach((probe: DirectReturnProbe) => probe.stop());
    this.directReturnProbes.clear();
    if (clearProbingFlags) {
      this.directProbing.clear();
    }
  }

  async followDirectEndpoints(host: PairedHost, client: DirectTransport): Promise<void> {
    if (!this.deps.isAlive(host.id) || !client.isAuthenticated()) {
      return;
    }
    try {
      const result = readResult(await client.request('pairing.getDirectEndpoints'));
      const rawEndpoints = result['endpoints'];
      if (!Array.isArray(rawEndpoints)) {
        return;
      }
      const rawList = rawEndpoints as Object[];
      const candidates: string[] = [];
      for (let i = 0; i < rawList.length; i++) {
        const ep = rawList[i];
        if (typeof ep === 'string' && ep !== host.endpoint && classifyDirectPath(ep) === 'lan') {
          candidates.push(ep);
        }
      }
      if (candidates.length === 0) {
        return;
      }
      const baseOffer = await this.deps.hosts.offerForHost(host);
      const maxChecks = Math.min(3, candidates.length);
      for (let i = 0; i < maxChecks; i++) {
        const candidate = candidates[i];
        const probe = new DirectTransport();
        try {
          await probe.connect({
            endpoint: candidate,
            deviceToken: baseOffer.deviceToken,
            publicKeyB64: baseOffer.publicKeyB64,
            hostName: baseOffer.hostName,
            pathHint: 'lan'
          }, 4000);
          const probeParams: StatusProbeParams = { probe: true };
          readStatus(await probe.request('status.get', probeParams));
          probe.close();
          await this.deps.hosts.setDirectEndpoint(host.id, candidate);
          this.deps.onHostsChanged();
          hilog.info(0x0001, 'OrcaConn', 'adopted new direct endpoint host=%{public}s', host.id);
          return;
        } catch {
          probe.close();
        }
      }
    } catch {
      // Best-effort direct endpoint refresh
    }
  }
}
