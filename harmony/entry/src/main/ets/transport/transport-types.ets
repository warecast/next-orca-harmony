import { isTailscaleEndpoint, mobileConnectionPathLabel, translate } from '../mobile/orca-mobile';
import { RpcResponse } from '../protocol/reply-readers';
import { t } from '../i18n/harmony-i18n';
import {
  CircuitState,
  ConnectionPath,
  ConnectionPreference,
  ConnectionState,
  MobileRelayEndpoint,
  NetworkBearer,
  NetworkSnapshot,
  PathHealthSnapshot
} from '../protocol/connection-types';

export {
  CircuitState,
  ConnectionPath,
  ConnectionPreference,
  ConnectionState,
  MobileRelayEndpoint,
  NetworkBearer,
  NetworkSnapshot,
  PathHealthSnapshot
};

export type StreamListener = (result: Record<string, Object>) => void;

export interface RpcTransport {
  onStateChange: (state: ConnectionState) => void;
  subscribe(method: string, params: Object, listener: StreamListener): string;
  request(method: string, params?: Object, listener?: StreamListener, timeoutMs?: number): Promise<RpcResponse>;
  unsubscribe(requestId: string): Promise<void>;
  close(): void;
}

export interface PhysicalTransport extends RpcTransport {
  readonly lastInboundAt: number;
  readonly ewmaRttMs: number | null;
  probeLivenessNow(decisiveTimeoutMs?: number, missedLimit?: number): void;
  probeAfterBackground(decisiveTimeoutMs?: number, missedLimit?: number): void;
  isAuthenticated(): boolean;
}

export function classifyDirectPath(endpoint: string): ConnectionPath {
  return isTailscaleEndpoint(endpoint) ? 'tailscale' : 'lan';
}

export function connectionPathLabel(path: ConnectionPath | null, _language?: string): string {
  if (path === 'lan' || path === 'tailscale' || path === 'relay') {
    return mobileConnectionPathLabel(path, (key: string, fallback: string): string => translate(key, fallback));
  }
  return t('transport.mode.offline');
}

export function connectionPreferenceLabel(pref: ConnectionPreference, _language?: string): string {
  if (pref === 'direct') {
    return t('transport.mode.lanOnly');
  }
  if (pref === 'tailscale') {
    return t('transport.mode.tailscaleOnly');
  }
  if (pref === 'relay') {
    return t('transport.mode.relayOnly');
  }
  return t('transport.mode.auto');
}
