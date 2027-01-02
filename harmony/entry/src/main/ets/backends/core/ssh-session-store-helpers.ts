export type SshConnectionStatus =
  | 'idle'
  | 'connecting'
  | 'ready'
  | 'reconnecting'
  | 'auth-failed'
  | 'missing-binary'
  | 'error'

export type SshHostKeyChallenge = {
  errorCode: 'host_key_unknown' | 'host_key_mismatch'
  fingerprint: string
  keyType: string
}

export type SshAttentionCounts = {
  needsYou: number
  working: number
  error: number
  total: number
}

export const SSH_MAX_RECONNECT_DELAY_MS = 30000
export const SSH_HANDSHAKE_MAX_RECONNECT_DELAY_MS = 120000

export function computeSshReconnectDelayMs(
  attempt: number,
  baseDelayMs: number = 2000,
  maxExponent: number = 4,
  maxDelayMs: number = SSH_MAX_RECONNECT_DELAY_MS
): number {
  const safeAttempt = Math.max(1, Math.floor(attempt))
  const exp = Math.min(safeAttempt - 1, Math.max(0, Math.floor(maxExponent)))
  return Math.min(maxDelayMs, baseDelayMs * 2 ** exp)
}

export function computeSshHandshakeFailureDelayMs(attempt: number): number {
  return computeSshReconnectDelayMs(attempt, 10000, 4, SSH_HANDSHAKE_MAX_RECONNECT_DELAY_MS)
}

export function extractSshHostKeyChallenge(
  errorCode: string,
  fingerprint: string,
  keyType: string
): SshHostKeyChallenge | null {
  if (errorCode === 'host_key_unknown' || errorCode === 'host_key_mismatch') {
    return {
      errorCode,
      fingerprint,
      keyType
    }
  }
  return null
}

/**
 * Tracks last observed attention bucket per host:target key and fires only on
 * rising transitions into `needs_you` so repeated polls do not spam notifications.
 */
export class AttentionEdgeTracker {
  private readonly lastByKey = new Map<string, string>()

  observe(key: string, nextBucket: string): boolean {
    const prev = this.lastByKey.get(key) ?? 'idle'
    this.lastByKey.set(key, nextBucket)
    return nextBucket === 'needs_you' && prev !== 'needs_you'
  }

  deleteHostPrefix(hostId: string): void {
    const prefix = `${hostId}:`
    const keys: string[] = []
    this.lastByKey.forEach((_value: string, key: string) => {
      if (key.startsWith(prefix)) {
        keys.push(key)
      }
    })
    for (let i = 0; i < keys.length; i++) {
      this.lastByKey.delete(keys[i])
    }
  }

  clear(): void {
    this.lastByKey.clear()
  }
}
