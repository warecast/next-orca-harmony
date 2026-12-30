import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';

export class SerializedPreferencesStore {
  private readonly store: preferences.Preferences | null;
  readonly initError: string;
  private readonly unavailableMessage: string;
  private writeQueue: Promise<void> = Promise.resolve();

  constructor(context: common.Context, storeName: string, unavailableMessage: string = 'Preferences store is unavailable.') {
    this.unavailableMessage = unavailableMessage;
    let resolvedStore: preferences.Preferences | null = null;
    let resolvedError = '';
    try {
      resolvedStore = preferences.getPreferencesSync(context, { name: storeName });
    } catch (err) {
      resolvedError = err instanceof Error ? err.message : String(err);
    }
    this.store = resolvedStore;
    this.initError = resolvedError;
  }

  isAvailable(): boolean {
    return this.store !== null;
  }

  requireStore(): preferences.Preferences {
    if (!this.store) {
      throw new Error(this.initError || this.unavailableMessage);
    }
    return this.store;
  }

  enqueueWrite<T>(action: () => Promise<T>): Promise<T> {
    const prev = this.writeQueue;
    const next = prev.catch(() => {}).then(action);
    this.writeQueue = next.then(() => {}, () => {});
    return next;
  }

  getStringSync(key: string, fallback: string = ''): string {
    if (!this.store) {
      return fallback;
    }
    try {
      return this.store.getSync(key, fallback) as string;
    } catch {
      return fallback;
    }
  }

  putStringSync(key: string, value: string): void {
    this.requireStore().putSync(key, value);
  }

  deleteSyncSafe(key: string): void {
    if (!this.store) {
      return;
    }
    try {
      this.store.deleteSync(key);
    } catch {
      // Ignore missing key
    }
  }

  async flush(): Promise<void> {
    await this.requireStore().flush();
  }
}
