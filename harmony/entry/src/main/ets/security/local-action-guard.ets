import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { randomBytes, toBase64Url } from './byte-codec';
import {
  consumeReplyNonce,
  pruneReplyNonces,
  QUICK_REPLY_NONCE_PARAM,
  registerReplyNonce,
  ReplyNonceRecord,
  ReplyTargetTuple,
  verifyWidgetCallToken,
  WIDGET_CALL_TOKEN_PARAM
} from './local-action-nonce';

export { QUICK_REPLY_NONCE_PARAM, ReplyTargetTuple, WIDGET_CALL_TOKEN_PARAM };

const GUARD_PREFS_NAME = 'orca-harmony-action-guard';
const REPLY_NONCES_KEY = 'reply_nonces_v1';
const WIDGET_CALL_TOKEN_KEY = 'widget_call_token_v1';

let memoryReplyNonces: ReplyNonceRecord[] = [];
let memoryWidgetToken: string = '';

function openGuardPrefs(context: common.Context | null | undefined): preferences.Preferences | null {
  if (!context) {
    return null;
  }
  try {
    return preferences.getPreferencesSync(context, { name: GUARD_PREFS_NAME });
  } catch {
    return null;
  }
}

function loadReplyNonces(context: common.Context | null | undefined): ReplyNonceRecord[] {
  const merged: ReplyNonceRecord[] = [];
  const seen: Set<string> = new Set();
  const prefs = openGuardPrefs(context);
  if (prefs) {
    try {
      const raw = prefs.getSync(REPLY_NONCES_KEY, '') as string;
      if (raw && raw.length > 0) {
        const parsed = JSON.parse(raw) as ReplyNonceRecord[];
        if (Array.isArray(parsed)) {
          for (let i = 0; i < parsed.length; i++) {
            const item = parsed[i];
            if (item && typeof item.nonce === 'string' && !seen.has(item.nonce)) {
              seen.add(item.nonce);
              merged.push(item);
            }
          }
        }
      }
    } catch {
      // Ignore corrupt persisted nonce store
    }
  }
  for (let i = 0; i < memoryReplyNonces.length; i++) {
    const item = memoryReplyNonces[i];
    if (item && !seen.has(item.nonce)) {
      seen.add(item.nonce);
      merged.push(item);
    }
  }
  return pruneReplyNonces(merged, Date.now());
}

function saveReplyNonces(context: common.Context | null | undefined, records: ReplyNonceRecord[]): void {
  memoryReplyNonces = records;
  const prefs = openGuardPrefs(context);
  if (!prefs) {
    return;
  }
  try {
    prefs.putSync(REPLY_NONCES_KEY, JSON.stringify(records));
    prefs.flush().catch(() => {});
  } catch {
    // Best-effort persistence inside app sandbox
  }
}

export function issueNotificationReplyNonce(
  context: common.Context | null | undefined,
  target: ReplyTargetTuple
): string {
  const nonce: string = toBase64Url(randomBytes(24));
  const existing = loadReplyNonces(context);
  const next = registerReplyNonce(existing, nonce, target, Date.now());
  saveReplyNonces(context, next);
  return nonce;
}

export function consumeNotificationReplyNonce(
  context: common.Context | null | undefined,
  nonce: string,
  target: ReplyTargetTuple
): boolean {
  const existing = loadReplyNonces(context);
  const result = consumeReplyNonce(existing, nonce, target, Date.now());
  saveReplyNonces(context, result.nextRecords);
  return result.accepted;
}

export function getOrCreateWidgetCallToken(context: common.Context | null | undefined): string {
  const prefs = openGuardPrefs(context);
  if (prefs) {
    try {
      const stored = prefs.getSync(WIDGET_CALL_TOKEN_KEY, '') as string;
      if (typeof stored === 'string' && stored.trim().length >= 16) {
        memoryWidgetToken = stored.trim();
        return memoryWidgetToken;
      }
    } catch {
      // Fall through to generate a new token
    }
  }
  if (memoryWidgetToken.length >= 16) {
    return memoryWidgetToken;
  }
  const generated: string = toBase64Url(randomBytes(24));
  memoryWidgetToken = generated;
  if (prefs) {
    try {
      prefs.putSync(WIDGET_CALL_TOKEN_KEY, generated);
      prefs.flush().catch(() => {});
    } catch {
      // Best-effort persistence inside app sandbox
    }
  }
  return generated;
}

export function verifyWidgetCallTokenForContext(
  context: common.Context | null | undefined,
  providedToken: string
): boolean {
  let expected = memoryWidgetToken;
  const prefs = openGuardPrefs(context);
  if (prefs) {
    try {
      const stored = prefs.getSync(WIDGET_CALL_TOKEN_KEY, '') as string;
      if (typeof stored === 'string' && stored.trim().length >= 16) {
        expected = stored.trim();
        memoryWidgetToken = expected;
      }
    } catch {
      // Use in-memory token if prefs lookup fails
    }
  }
  return verifyWidgetCallToken(expected, providedToken);
}
