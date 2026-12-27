import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import {
  buildTranscriptCacheKey,
  CachedSessionTranscript,
  pruneTranscriptSnapshots
} from './session-transcript-snapshot';

export { buildTranscriptCacheKey, CachedSessionTranscript };

const STORE_NAME = 'orca-harmony-session-transcripts';
const SNAPSHOTS_KEY = 'transcript_snapshots_v1';
const SAVE_DEBOUNCE_MS = 1500;
const MAX_SESSIONS = 16;
const MAX_TOTAL_BYTES = 220000;

export class SessionTranscriptCache {
  private prefs: preferences.Preferences | null = null;
  private saveTimer: number = -1;
  private cacheByKey: Map<string, CachedSessionTranscript> = new Map();
  private loaded: boolean = false;
  private dirty: boolean = false;

  constructor(context: common.Context) {
    try {
      this.prefs = preferences.getPreferencesSync(context, { name: STORE_NAME });
    } catch {
      this.prefs = null;
    }
  }

  private ensureLoaded(): void {
    if (this.loaded) {
      return;
    }
    this.loaded = true;
    if (!this.prefs) {
      return;
    }
    try {
      const raw = this.prefs.getSync(SNAPSHOTS_KEY, '') as string;
      if (!raw || raw.length === 0) {
        return;
      }
      const parsed = JSON.parse(raw) as CachedSessionTranscript[];
      if (!Array.isArray(parsed)) {
        return;
      }
      const valid = pruneTranscriptSnapshots(
        parsed.filter((item: CachedSessionTranscript) =>
          item &&
          typeof item === 'object' &&
          typeof item.key === 'string' &&
          item.key.length > 0 &&
          Array.isArray(item.rows)
        ),
        MAX_SESSIONS,
        MAX_TOTAL_BYTES
      );
      for (let i = 0; i < valid.length; i++) {
        this.cacheByKey.set(valid[i].key, valid[i]);
      }
    } catch {
      // Ignore corrupt cache payload
    }
  }

  loadSnapshot(
    hostId: string,
    executionHostId: string,
    sessionId: string
  ): CachedSessionTranscript | null {
    if (!hostId || !sessionId) {
      return null;
    }
    this.ensureLoaded();
    const key = buildTranscriptCacheKey(hostId, executionHostId, sessionId);
    const exact = this.cacheByKey.get(key);
    if (exact) {
      return exact;
    }
    if (!executionHostId) {
      let fallback: CachedSessionTranscript | null = null;
      this.cacheByKey.forEach((entry: CachedSessionTranscript) => {
        if (entry.hostId === hostId && entry.sessionId === sessionId) {
          if (!fallback || entry.savedAt > fallback.savedAt) {
            fallback = entry;
          }
        }
      });
      return fallback;
    }
    return null;
  }

  scheduleSave(entry: CachedSessionTranscript): void {
    if (!entry.hostId || !entry.sessionId || entry.rows.length === 0) {
      return;
    }
    this.ensureLoaded();
    this.cacheByKey.set(entry.key, entry);
    const pruned = pruneTranscriptSnapshots(Array.from(this.cacheByKey.values()), MAX_SESSIONS, MAX_TOTAL_BYTES);
    this.cacheByKey.clear();
    for (let i = 0; i < pruned.length; i++) {
      this.cacheByKey.set(pruned[i].key, pruned[i]);
    }
    this.dirty = true;
    if (!this.prefs) {
      return;
    }
    if (this.saveTimer !== -1) {
      clearTimeout(this.saveTimer);
    }
    this.saveTimer = setTimeout(() => {
      this.saveTimer = -1;
      this.flushNow();
    }, SAVE_DEBOUNCE_MS);
  }

  flushNow(): void {
    if (!this.prefs || !this.dirty) {
      return;
    }
    this.dirty = false;
    try {
      const list = pruneTranscriptSnapshots(Array.from(this.cacheByKey.values()), MAX_SESSIONS, MAX_TOTAL_BYTES);
      this.prefs.putSync(SNAPSHOTS_KEY, JSON.stringify(list));
      void this.prefs.flush().catch(() => {});
    } catch {
      // Ignore best-effort snapshot cache write failures
    }
  }

  removeHost(hostId: string): void {
    if (!hostId) {
      return;
    }
    this.ensureLoaded();
    let removedAny = false;
    const keysToDelete: string[] = [];
    this.cacheByKey.forEach((entry: CachedSessionTranscript, key: string) => {
      if (entry.hostId === hostId) {
        keysToDelete.push(key);
      }
    });
    for (let i = 0; i < keysToDelete.length; i++) {
      this.cacheByKey.delete(keysToDelete[i]);
      removedAny = true;
    }
    if (!removedAny) {
      return;
    }
    if (this.saveTimer !== -1) {
      clearTimeout(this.saveTimer);
      this.saveTimer = -1;
    }
    this.dirty = true;
    this.flushNow();
  }

  clear(): void {
    if (this.saveTimer !== -1) {
      clearTimeout(this.saveTimer);
      this.saveTimer = -1;
    }
    this.dirty = false;
    this.cacheByKey.clear();
    this.loaded = true;
    if (!this.prefs) {
      return;
    }
    try {
      this.prefs.deleteSync(SNAPSHOTS_KEY);
      void this.prefs.flush().catch(() => {});
    } catch {
      // Ignore cleanup errors
    }
  }

  dispose(): void {
    if (this.saveTimer !== -1) {
      clearTimeout(this.saveTimer);
      this.saveTimer = -1;
    }
    this.flushNow();
  }
}
