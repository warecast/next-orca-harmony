import { image } from '@kit.ImageKit';
import { BoundedLruCache, normalizePreviewTailLines } from './terminal-overview-model';

const MAX_OVERVIEW_SNAPSHOTS = 16;
const MAX_OVERVIEW_TAIL_ENTRIES = 32;
const MAX_TAIL_LINES_PER_SESSION = 10;

function releasePixelMapSafely(pixelMap: image.PixelMap): void {
  try {
    void pixelMap.release();
  } catch {
    // Ignore already-released native PixelMap instances
  }
}

/**
 * Memory-only bounded LRU cache for terminal overview snapshots and tail text.
 * Never persists terminal screenshots or output lines to disk.
 */
class TerminalOverviewCache {
  private readonly snapshots: BoundedLruCache<image.PixelMap> =
    new BoundedLruCache<image.PixelMap>(MAX_OVERVIEW_SNAPSHOTS, releasePixelMapSafely);
  private readonly tailLines: BoundedLruCache<string[]> =
    new BoundedLruCache<string[]>(MAX_OVERVIEW_TAIL_ENTRIES);

  putSnapshot(key: string, pixelMap: image.PixelMap): void {
    if (!key) {
      releasePixelMapSafely(pixelMap);
      return;
    }
    this.snapshots.set(key, pixelMap);
  }

  getSnapshot(key: string): image.PixelMap | undefined {
    if (!key) {
      return undefined;
    }
    return this.snapshots.get(key);
  }

  putTailLines(key: string, lines: readonly string[]): void {
    if (!key) {
      return;
    }
    const normalized = normalizePreviewTailLines(lines, MAX_TAIL_LINES_PER_SESSION);
    if (normalized.length > 0) {
      this.tailLines.set(key, normalized);
    }
  }

  getTailLines(key: string): string[] {
    if (!key) {
      return [];
    }
    return this.tailLines.get(key) ?? [];
  }

  clear(): void {
    this.snapshots.clear();
    this.tailLines.clear();
  }
}

export const terminalOverviewCache: TerminalOverviewCache = new TerminalOverviewCache();
