import { common } from '@kit.AbilityKit';
import { SerializedPreferencesStore } from '../persistence/serialized-preferences';
import {
  DEFAULT_TERMINAL_RENDERER_ENGINE,
  normalizeTerminalRendererEngine,
  TerminalRendererEngine
} from './terminal-renderer-engine';

export type TerminalRendererEngineListener = (engine: TerminalRendererEngine) => void;

const TERMINAL_PREFS_STORE_NAME = 'orca-harmony-terminal-prefs';
const KEY_RENDERER_ENGINE = 'terminal_renderer_engine_v1';

class TerminalRendererEngineStore {
  private prefs: SerializedPreferencesStore | null = null;
  private loaded: boolean = false;
  private engine: TerminalRendererEngine = DEFAULT_TERMINAL_RENDERER_ENGINE;
  private readonly listeners: Set<TerminalRendererEngineListener> = new Set();

  ensureLoaded(context: common.Context | undefined): TerminalRendererEngine {
    if (!this.loaded && context) {
      const store = new SerializedPreferencesStore(context, TERMINAL_PREFS_STORE_NAME);
      if (store.isAvailable()) {
        this.prefs = store;
        const raw = store.getStringSync(KEY_RENDERER_ENGINE, DEFAULT_TERMINAL_RENDERER_ENGINE);
        this.engine = normalizeTerminalRendererEngine(raw);
      }
      this.loaded = true;
    }
    return this.engine;
  }

  getEngine(): TerminalRendererEngine {
    return this.engine;
  }

  setEngine(engine: TerminalRendererEngine, context?: common.Context): void {
    const normalized = normalizeTerminalRendererEngine(engine);
    if (this.engine === normalized && this.loaded) {
      return;
    }
    this.engine = normalized;
    this.persist(context);
    this.emit();
  }

  subscribe(listener: TerminalRendererEngineListener): () => void {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  private persist(context?: common.Context): void {
    if (!this.prefs && context) {
      const store = new SerializedPreferencesStore(context, TERMINAL_PREFS_STORE_NAME);
      if (store.isAvailable()) {
        this.prefs = store;
      }
    }
    const target = this.prefs;
    if (!target || !target.isAvailable()) {
      this.loaded = true;
      return;
    }
    try {
      target.putStringSync(KEY_RENDERER_ENGINE, this.engine);
      void target.enqueueWrite(async () => {
        await target.flush();
      }).catch(() => {});
      this.loaded = true;
    } catch {
      // Keep in-memory choice even if Preferences flush fails.
    }
  }

  private emit(): void {
    const snapshot = this.engine;
    this.listeners.forEach((listener: TerminalRendererEngineListener) => {
      try {
        listener(snapshot);
      } catch {
        // Isolate listener failures.
      }
    });
  }
}

export const terminalRendererEngineStore: TerminalRendererEngineStore = new TerminalRendererEngineStore();
