import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

const MAX_DRAFT_ENTRIES = 200;
const FLUSH_DEBOUNCE_MS = 300;

export class DraftStore {
  private readonly store: preferences.Preferences | null = null;
  private readonly cache: Map<string, string> = new Map();
  private readonly dirtySets: Map<string, string> = new Map();
  private readonly dirtyDeletes: Set<string> = new Set();
  private flushTimer: number = -1;

  constructor(context: common.Context) {
    try {
      this.store = preferences.getPreferencesSync(context, { name: 'orca-harmony-drafts' });
      this.loadInitial();
    } catch {
      this.store = null;
    }
  }

  private loadInitial(): void {
    if (!this.store) {
      return;
    }
    try {
      const all = this.store.getAllSync() as Record<string, Object>;
      const entries = Object.keys(all);
      for (let i = 0; i < entries.length && this.cache.size < MAX_DRAFT_ENTRIES; i++) {
        const key = entries[i];
        const val = all[key];
        if (typeof val === 'string' && val.length > 0) {
          this.cache.set(key, val);
        }
      }
    } catch {
      // Ignore corrupt initial draft map
    }
  }

  get(hostId: string, terminal: string): string {
    const key = this.key(hostId, terminal);
    const hit = this.cache.get(key);
    if (hit !== undefined) {
      this.cache.delete(key);
      this.cache.set(key, hit);
      return hit;
    }
    if (!this.store) {
      return '';
    }
    try {
      const stored = this.store.getSync(key, '') as string;
      if (stored) {
        this.putLru(key, stored);
      }
      return stored;
    } catch {
      return '';
    }
  }

  set(hostId: string, terminal: string, value: string): void {
    const key = this.key(hostId, terminal);
    if (value) {
      this.putLru(key, value);
      this.dirtyDeletes.delete(key);
      this.dirtySets.set(key, value);
    } else {
      this.cache.delete(key);
      this.dirtySets.delete(key);
      this.dirtyDeletes.add(key);
    }
    this.scheduleFlush();
  }

  has(hostId: string, terminal: string): boolean {
    return this.get(hostId, terminal).trim().length > 0;
  }

  clear(hostId: string, terminal: string): void {
    const key = this.key(hostId, terminal);
    this.cache.delete(key);
    this.dirtySets.delete(key);
    this.dirtyDeletes.add(key);
    this.scheduleFlush();
  }

  removeHost(hostId: string): void {
    if (!hostId) {
      return;
    }
    const prefix = `${hostId}:`;
    const toRemove: string[] = [];
    this.cache.forEach((_val: string, key: string) => {
      if (key.startsWith(prefix)) {
        toRemove.push(key);
      }
    });
    if (this.store) {
      try {
        const all = this.store.getAllSync() as Record<string, Object>;
        for (const key of Object.keys(all)) {
          if (key.startsWith(prefix) && !toRemove.includes(key)) {
            toRemove.push(key);
          }
        }
      } catch {
        // Fall back to cached keys
      }
    }
    for (const key of toRemove) {
      this.cache.delete(key);
      this.dirtySets.delete(key);
      this.dirtyDeletes.add(key);
    }
    if (toRemove.length > 0) {
      this.flushNow();
    }
  }

  private putLru(key: string, value: string): void {
    this.cache.delete(key);
    this.cache.set(key, value);
    while (this.cache.size > MAX_DRAFT_ENTRIES) {
      const oldest = this.cache.keys().next();
      if (oldest.done) {
        break;
      }
      const evictKey: string = oldest.value;
      this.cache.delete(evictKey);
      this.dirtySets.delete(evictKey);
      this.dirtyDeletes.add(evictKey);
    }
  }

  private scheduleFlush(): void {
    if (this.flushTimer >= 0) {
      clearTimeout(this.flushTimer);
    }
    this.flushTimer = setTimeout(() => {
      this.flushTimer = -1;
      this.flushNow();
    }, FLUSH_DEBOUNCE_MS);
  }

  private flushNow(): void {
    if (this.flushTimer >= 0) {
      clearTimeout(this.flushTimer);
      this.flushTimer = -1;
    }
    if (this.dirtySets.size === 0 && this.dirtyDeletes.size === 0) {
      return;
    }
    if (!this.store) {
      this.dirtyDeletes.clear();
      this.dirtySets.clear();
      return;
    }
    const store = this.store;
    try {
      this.dirtyDeletes.forEach((key: string) => {
        store.deleteSync(key);
      });
      this.dirtySets.forEach((val: string, key: string) => {
        store.putSync(key, val);
      });
      this.dirtyDeletes.clear();
      this.dirtySets.clear();
      store.flush().catch(() => {});
    } catch {
      // Best-effort draft persistence
    }
  }

  private key(hostId: string, terminal: string): string {
    return `${hostId}:${terminal}`;
  }
}
