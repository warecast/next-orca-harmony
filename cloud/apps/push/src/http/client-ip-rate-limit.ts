import { getConnInfo } from '@hono/node-server/conninfo'
import { PUSH_LIMITS } from '@orca-cloud/push-contract/push-limits'
import type { Context, MiddlewareHandler } from 'hono'

const REFILL_WINDOW_MS = 60_000
const MAX_TRACKED_IPS = 10_000
const UNKNOWN_CLIENT_IP = 'unknown'

export type ClientIpRateLimiterOptions = {
  capacity?: number
  windowMs?: number
  maxTrackedIps?: number
  now?: () => number
}

type Bucket = { tokens: number; updatedAt: number }

function readSocketIp(context: Context): string | undefined {
  try {
    const addr = getConnInfo(context).remote.address?.trim()
    return addr && addr.length > 0 ? addr : undefined
  } catch {
    return undefined
  }
}

// Read from the right: Cloud Run / single Caddy overwrite appends the peer, while callers can forge earlier entries.
// -1 ignores x-forwarded-for and uses the socket peer address directly; 0 reads the rightmost entry (falling back to socket IP if absent); >=1 skips additional trusted proxies.
export function readClientIp(context: Context, trustedProxyHops = 0): string {
  if (trustedProxyHops < 0) {
    return readSocketIp(context) ?? UNKNOWN_CLIENT_IP
  }
  const hops =
    context.req
      .header('x-forwarded-for')
      ?.split(',')
      .map((hop) => hop.trim())
      .filter((hop) => hop.length > 0) ?? []
  if (hops.length === 0) {
    return trustedProxyHops === 0
      ? (readSocketIp(context) ?? UNKNOWN_CLIENT_IP)
      : UNKNOWN_CLIENT_IP
  }
  const client = hops[hops.length - 1 - trustedProxyHops]
  return client ?? UNKNOWN_CLIENT_IP
}

// Per-instance admission avoids a database round trip; capacity scales with instance count.
export class ClientIpRateLimiter {
  private readonly buckets = new Map<string, Bucket>()
  private readonly capacity: number
  private readonly windowMs: number
  private readonly maxTrackedIps: number
  private readonly now: () => number

  constructor(options: ClientIpRateLimiterOptions = {}) {
    this.capacity = options.capacity ?? PUSH_LIMITS.unauthenticatedRequestsPerMinutePerIp
    this.windowMs = options.windowMs ?? REFILL_WINDOW_MS
    this.maxTrackedIps = options.maxTrackedIps ?? MAX_TRACKED_IPS
    this.now = options.now ?? Date.now
  }

  available(clientIp: string): boolean {
    return this.tokensAt(this.buckets.get(clientIp), this.now()) >= 1
  }

  allow(clientIp: string): boolean {
    const now = this.now()
    const tokens = this.tokensAt(this.buckets.get(clientIp), now)
    this.buckets.delete(clientIp)
    this.buckets.set(clientIp, { tokens: tokens < 1 ? tokens : tokens - 1, updatedAt: now })
    if (this.buckets.size > this.maxTrackedIps) {
      const oldest = this.buckets.keys().next().value
      if (oldest !== undefined) this.buckets.delete(oldest)
    }
    return tokens >= 1
  }

  trackedIpCount(): number {
    return this.buckets.size
  }

  private tokensAt(bucket: Bucket | undefined, now: number): number {
    if (!bucket) return this.capacity
    const refilled = ((now - bucket.updatedAt) * this.capacity) / this.windowMs
    return Math.min(this.capacity, bucket.tokens + Math.max(0, refilled))
  }
}

export type ClientIpRateLimitOptions = {
  trustedProxyHops?: number
  onLimited?: () => void
}

export function clientIpRateLimit(
  limiter: ClientIpRateLimiter,
  options: ClientIpRateLimitOptions = {}
): MiddlewareHandler {
  const trustedProxyHops = options.trustedProxyHops ?? 0
  return async (context, next) => {
    if (!limiter.allow(readClientIp(context, trustedProxyHops))) {
      options.onLimited?.()
      return context.json({ error: 'rate_limited' }, 429)
    }
    await next()
    return
  }
}
