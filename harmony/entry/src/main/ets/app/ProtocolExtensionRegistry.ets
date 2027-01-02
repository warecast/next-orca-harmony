import {
  filterVisibleExtensions,
  ProtocolExtensionContribution
} from '../backends/core/protocol-extension';

/**
 * Runtime registry for protocol-specific optional features (e.g. Orca Bots,
 * Orca Usage). Strictly Opt-in & Invisible: hidden when owning protocol has 0 hosts.
 */
export class ProtocolExtensionRegistry {
  private readonly providers: Map<string, () => ProtocolExtensionContribution[]> = new Map();

  registerProvider(backend: string, provider: () => ProtocolExtensionContribution[]): void {
    this.providers.set(backend.trim().toLowerCase(), provider);
  }

  unregisterProvider(backend: string): void {
    this.providers.delete(backend.trim().toLowerCase());
  }

  collectVisible(activeHostCountByBackend: ReadonlyMap<string, number>): ProtocolExtensionContribution[] {
    const all: ProtocolExtensionContribution[] = [];
    this.providers.forEach((provider: () => ProtocolExtensionContribution[]) => {
      const items = provider();
      for (let i = 0; i < items.length; i++) {
        all.push(items[i]);
      }
    });
    return filterVisibleExtensions(all, activeHostCountByBackend);
  }
}
