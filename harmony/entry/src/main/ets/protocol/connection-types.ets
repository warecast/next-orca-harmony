export type ConnectionState = 'disconnected' | 'connecting' | 'handshaking' | 'connected' | 'auth-failed';
export type ConnectionPath = 'lan' | 'tailscale' | 'relay';
export type ConnectionPreference = 'auto' | 'direct' | 'tailscale' | 'relay';
export type NetworkBearer = 'wifi' | 'cellular' | 'ethernet' | 'vpn' | 'none' | 'unknown';
export type CircuitState = 'closed' | 'open' | 'half-open';

export interface NetworkSnapshot {
  online: boolean;
  hasInternet?: boolean;
  bearer: NetworkBearer;
  fingerprint: string | null;
  updatedAt: number;
}

export interface PathHealthSnapshot {
  path: ConnectionPath;
  circuit: CircuitState;
  ewmaRttMs: number | null;
  consecutiveFailures: number;
  openUntil: number;
  lastSuccessAt: number;
}

export interface MobileRelayEndpoint {
  v: number;
  directorUrl: string;
  cellUrl: string;
  assignmentEpoch: number;
  relayHostId: string;
  e2eeFraming: number;
}
