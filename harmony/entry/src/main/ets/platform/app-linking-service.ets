import { deferredLink } from '@kit.AppLinkingKit';
import { extractPairingCodeFromUrl } from '../mobile/orca-mobile';
import { AppLinkingService, DeepLinkRouteKind, DeepLinkTarget } from './contracts';

export class HarmonyAppLinkingService implements AppLinkingService {
  private pending: DeepLinkTarget | null = null;
  private readonly listeners: Set<(target: DeepLinkTarget) => void> = new Set();

  async checkDeferredLink(): Promise<DeepLinkTarget | null> {
    try {
      const link = await deferredLink.popDeferredLink();
      if (!link) {
        return null;
      }
      const parsed = this.parseDeepLink(link);
      if (parsed) {
        this.publishDeepLink(parsed);
      }
      return parsed;
    } catch {
      // Deferred AppLinking may be unavailable under personal debug signing
      return null;
    }
  }

  parseDeepLink(uri: string): DeepLinkTarget | null {
    const trimmed = uri.trim();
    if (!trimmed) {
      return null;
    }
    if (!trimmed.startsWith('orca://') && !trimmed.startsWith('https://orca.dev/')) {
      return null;
    }

    const withoutScheme = trimmed.startsWith('orca://')
      ? trimmed.slice('orca://'.length)
      : trimmed.slice('https://orca.dev/'.length);

    const queryIdx = withoutScheme.indexOf('?');
    const pathPart = queryIdx >= 0 ? withoutScheme.slice(0, queryIdx) : withoutScheme;
    const queryPart = queryIdx >= 0 ? withoutScheme.slice(queryIdx + 1) : '';
    const segments = pathPart.split('/').filter((s: string) => s.length > 0);
    const params = parseQueryParams(queryPart);

    const head = (segments[0] || '').toLowerCase();
    let kind: DeepLinkRouteKind = 'host';
    let hostId = params.get('hostId') || '';
    let worktreeId = params.get('worktreeId') || '';
    let paneKey = params.get('paneKey') || '';
    let pairCode = params.get('code') || params.get('offer') || '';

    if (head === 'pair') {
      kind = 'pair';
      const extracted = extractPairingCodeFromUrl(trimmed);
      if (extracted) {
        pairCode = extracted;
      } else if (!pairCode && segments.length > 1) {
        pairCode = safeDecode(segments.slice(1).join('/'));
      }
    } else if (head === 'session') {
      kind = 'session';
      if (!hostId && segments.length > 1) { hostId = safeDecode(segments[1]); }
      if (!worktreeId && segments.length > 2) { worktreeId = safeDecode(segments[2]); }
      if (!paneKey && segments.length > 3) { paneKey = safeDecode(segments[3]); }
    } else if (head === 'tasks') {
      kind = 'tasks';
    } else if (head === 'settings') {
      kind = 'settings';
    } else if (head === 'host' || head === 'hosts') {
      kind = paneKey ? 'session' : 'host';
      if (!hostId && segments.length > 1) { hostId = safeDecode(segments[1]); }
      if (!worktreeId && segments.length > 2) { worktreeId = safeDecode(segments[2]); }
    } else if (paneKey) {
      kind = 'session';
    } else if (pairCode) {
      kind = 'pair';
    } else if (!hostId) {
      return null;
    }

    return {
      kind,
      rawUri: trimmed,
      hostId,
      worktreeId,
      paneKey,
      pairCode
    };
  }

  buildHostDeepLink(hostId: string, worktreeId: string = '', paneKey: string = ''): string {
    const query: string[] = [`hostId=${encodeURIComponent(hostId)}`];
    if (worktreeId) {
      query.push(`worktreeId=${encodeURIComponent(worktreeId)}`);
    }
    if (paneKey) {
      query.push(`paneKey=${encodeURIComponent(paneKey)}`);
    }
    const route = paneKey ? 'session' : 'host';
    return `orca://${route}?${query.join('&')}`;
  }

  publishDeepLink(target: DeepLinkTarget): void {
    if (this.listeners.size === 0) {
      this.pending = target;
      return;
    }
    this.pending = null;
    this.listeners.forEach((listener: (item: DeepLinkTarget) => void) => {
      listener(target);
    });
  }

  consumePendingDeepLink(): DeepLinkTarget | null {
    const current = this.pending;
    this.pending = null;
    return current;
  }

  subscribe(listener: (target: DeepLinkTarget) => void): () => void {
    this.listeners.add(listener);
    if (this.pending) {
      const next = this.pending;
      this.pending = null;
      listener(next);
    }
    return () => {
      this.listeners.delete(listener);
    };
  }
}

function parseQueryParams(query: string): Map<string, string> {
  const map: Map<string, string> = new Map();
  if (!query) {
    return map;
  }
  const pairs = query.split('&');
  for (let i = 0; i < pairs.length; i++) {
    const eq = pairs[i].indexOf('=');
    if (eq <= 0) {
      continue;
    }
    const key = safeDecode(pairs[i].slice(0, eq));
    const value = safeDecode(pairs[i].slice(eq + 1));
    map.set(key, value);
  }
  return map;
}

function safeDecode(value: string): string {
  try {
    return decodeURIComponent(value);
  } catch {
    return value;
  }
}
