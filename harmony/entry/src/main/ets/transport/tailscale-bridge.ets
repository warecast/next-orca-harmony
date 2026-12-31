import { isTailscaleEndpoint } from '../mobile/orca-mobile';
import { NetworkSnapshot } from './transport-types';

export type TailscaleStatus = 'unavailable' | 'stopped' | 'starting' | 'needs-login' | 'running' | 'error';

export interface TailscaleResolvedEndpoint {
  dialUrl: string;
  viaEmbedded: boolean;
  originalEndpoint?: string;
  release?: () => void;
}

export interface TailscaleBridge {
  getStatus(): TailscaleStatus;
  isReady(): boolean;
  isEnabled(): boolean;
  waitUntilReady(timeoutMs?: number): Promise<boolean>;
  onStatusChange(listener: (status: TailscaleStatus) => void): () => void;
  isTailscaleTarget(targetEndpoint: string): boolean;
  resolveDialEndpoint(targetEndpoint: string): Promise<TailscaleResolvedEndpoint | null>;
  notifyNetworkChanged(snapshot: NetworkSnapshot): void;
  setForeground(foreground: boolean): void;
}

export class NullTailscaleBridge implements TailscaleBridge {
  getStatus(): TailscaleStatus {
    return 'unavailable';
  }

  isReady(): boolean {
    return false;
  }

  isEnabled(): boolean {
    return false;
  }

  async waitUntilReady(_timeoutMs?: number): Promise<boolean> {
    return false;
  }

  onStatusChange(_listener: (status: TailscaleStatus) => void): () => void {
    return () => {};
  }

  isTailscaleTarget(targetEndpoint: string): boolean {
    return isTailscaleEndpoint(targetEndpoint);
  }

  async resolveDialEndpoint(targetEndpoint: string): Promise<TailscaleResolvedEndpoint | null> {
    if (!targetEndpoint) {
      return null;
    }
    return {
      dialUrl: targetEndpoint,
      viaEmbedded: false
    };
  }

  notifyNetworkChanged(_snapshot: NetworkSnapshot): void {
  }

  setForeground(_foreground: boolean): void {
  }
}

type StatusListener = (status: TailscaleStatus) => void;

class TailscaleBridgeRegistry {
  private activeBridge: TailscaleBridge = new NullTailscaleBridge();
  private bridgeUnsubscribe: (() => void) | null = null;
  private readonly listeners: Set<StatusListener> = new Set();

  register(bridge: TailscaleBridge): void {
    if (this.bridgeUnsubscribe) {
      this.bridgeUnsubscribe();
      this.bridgeUnsubscribe = null;
    }
    this.activeBridge = bridge;
    this.bridgeUnsubscribe = bridge.onStatusChange((status: TailscaleStatus) => {
      this.emitStatus(status);
    });
    this.emitStatus(bridge.getStatus());
  }

  get(): TailscaleBridge {
    return this.activeBridge;
  }

  subscribeStatus(listener: StatusListener): () => void {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  private emitStatus(status: TailscaleStatus): void {
    this.listeners.forEach((listener: StatusListener) => {
      try {
        listener(status);
      } catch {
        // Ignore listener failure
      }
    });
  }
}

const registry = new TailscaleBridgeRegistry();

export function registerTailscaleBridge(bridge: TailscaleBridge): void {
  registry.register(bridge);
}

export function getTailscaleBridge(): TailscaleBridge {
  return registry.get();
}

export function onTailscaleStatusChange(listener: (status: TailscaleStatus) => void): () => void {
  return registry.subscribeStatus(listener);
}

export function isTailscaleDirectEndpoint(endpoint: string): boolean {
  return isTailscaleEndpoint(endpoint) || registry.get().isTailscaleTarget(endpoint);
}
