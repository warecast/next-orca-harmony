export const AGENT_SESSION_SEND_RECORDED_CAPABILITY = 'agent-session.send-recorded.v1'
export type OfflineSendState = 'queued' | 'verifying' | 'sending' | 'paused' | 'failed'
export type SendRecordedCheckResult = 'recorded' | 'not-recorded' | 'unsupported' | 'error'
export type OfflineSendReplayOutcome = 'accepted' | 'rejected' | 'unknown' | 'disconnected'
export type OfflineSendItem = {
  hostId: string
  sessionId: string
  clientMessageId: string
  seq: number
  text: string
  createdAt: number
  updatedAt: number
  state: OfflineSendState
  needsVerification: boolean
  attempts: number
  lastError: string
  pausedReason: string
}
export type OfflineSendStorage = { load(): OfflineSendItem[]; save(items: OfflineSendItem[]): void }
type EnqueueInput = {
  hostId: string
  sessionId: string
  clientMessageId: string
  text: string
  nowMs?: number
  needsVerification?: boolean
  pausedReason?: string
  lastError?: string
}
type Deps = {
  checkSendRecorded: (h: string, s: string, id: string) => Promise<SendRecordedCheckResult>
  sendMessage: (item: OfflineSendItem) => Promise<OfflineSendReplayOutcome>
  isConnected?: (hostId: string) => boolean
  hasMessageInHistory?: (h: string, s: string, id: string, text: string) => boolean
  now?: () => number
}
type Sum = { confirmedRecorded: string[]; sent: string[]; paused: string[]; remaining: number }
export const offlineSendCompositeKey = (h: string, s: string, id: string): string =>
  JSON.stringify([h, s, id])
export function formatClientOperationId(uuid: string, nowMs = Date.now()): string {
  const ts = Math.trunc(nowMs).toString()
  const hex = uuid.replace(/-/g, '').toLowerCase()
  return /^\d{13}$/.test(ts) && /^[0-9a-f]{32}$/.test(hex) ? `${ts}-${hex}` : uuid.trim()
}
const busy = (s: OfflineSendState): boolean => s === 'sending' || s === 'verifying'
const cp = (i: OfflineSendItem): OfflineSendItem => ({
  hostId: i.hostId,
  sessionId: i.sessionId,
  clientMessageId: i.clientMessageId,
  seq: i.seq,
  text: i.text,
  createdAt: i.createdAt,
  updatedAt: i.updatedAt,
  state: i.state,
  needsVerification: i.needsVerification,
  attempts: i.attempts,
  lastError: i.lastError,
  pausedReason: i.pausedReason
})
const key = offlineSendCompositeKey

export class SessionOfflineSendQueue {
  private readonly items = new Map<string, OfflineSendItem>()
  private readonly flushes = new Set<string>()
  private readonly storage: OfflineSendStorage | null
  private onChange: (() => void) | null = null
  private nextSeq = 0

  constructor(storage?: OfflineSendStorage) {
    this.storage = storage ?? null
    try {
      for (const r of storage?.load() ?? []) {
        const k = key(r.hostId, r.sessionId, r.clientMessageId)
        if (!r.hostId || !r.sessionId || !r.text.trim() || this.items.has(k)) {
          continue
        }
        const it = cp(r)
        const p = busy(it.state) || it.state === 'queued' || it.attempts > 0
        it.state = p ? 'paused' : it.state
        it.pausedReason = p ? it.pausedReason || 'closed' : it.pausedReason
        it.needsVerification = it.needsVerification || it.attempts > 0 || busy(r.state)
        this.items.set(k, it)
        this.nextSeq = Math.max(this.nextSeq, it.seq + 1)
      }
    } catch {}
  }
  setOnChange(fn: (() => void) | null): void {
    this.onChange = fn
  }
  private emit(): void {
    try {
      this.storage?.save(
        Array.from(this.items.values())
          .map(cp)
          .sort((a, b) => a.seq - b.seq)
      )
    } catch {}
    this.onChange?.()
  }
  private set(
    it: OfflineSendItem,
    st: OfflineSendState,
    now: number,
    r = it.pausedReason,
    v = it.needsVerification
  ): void {
    it.state = st
    it.pausedReason = r
    it.needsVerification = v
    it.updatedAt = now
    this.emit()
  }
  private scope(h: string, s: string): OfflineSendItem[] {
    return Array.from(this.items.values())
      .filter((it) => it.hostId === h && it.sessionId === s)
      .sort((a, b) => a.seq - b.seq)
  }
  get(h: string, s: string, id: string): OfflineSendItem | null {
    const it = this.items.get(key(h, s, id))
    return it ? cp(it) : null
  }
  list(h: string, s: string): OfflineSendItem[] {
    return this.scope(h, s).map(cp)
  }
  count(h: string, s: string): number {
    return this.scope(h, s).length
  }
  hasPendingForScope(h: string, s: string): boolean {
    return this.scope(h, s).length > 0
  }
  enqueue(inp: EnqueueInput): OfflineSendItem | null {
    const h = inp.hostId.trim(),
      s = inp.sessionId.trim(),
      id = inp.clientMessageId.trim()
    if (!h || !s || !id || !inp.text.trim()) {
      return null
    }
    const now = inp.nowMs ?? Date.now(),
      k = key(h, s, id),
      r = inp.pausedReason ?? '',
      v = inp.needsVerification === true
    const it = this.items.get(k) ?? {
      hostId: h,
      sessionId: s,
      clientMessageId: id,
      seq: this.nextSeq++,
      text: inp.text,
      createdAt: now,
      updatedAt: now,
      state: r ? 'paused' : 'queued',
      needsVerification: v,
      attempts: v ? 1 : 0,
      lastError: '',
      pausedReason: r
    }
    it.lastError = inp.lastError ?? it.lastError
    this.items.set(k, it)
    this.set(it, r ? 'paused' : it.state, now, r || it.pausedReason, it.needsVerification || v)
    return cp(it)
  }
  edit(
    h: string,
    s: string,
    id: string,
    text: string,
    now = Date.now(),
    nextId?: string
  ): OfflineSendItem | null {
    const k = key(h, s, id)
    const cur = this.items.get(k)
    const tid = nextId?.trim() || id
    const nk = key(h, s, tid)
    if (!text.trim() || !cur || busy(cur.state) || (tid !== id && this.items.has(nk))) {
      return null
    }
    const reset = cur.text !== text || tid !== id
    cur.clientMessageId = tid
    cur.text = text
    cur.lastError = ''
    cur.attempts = reset ? 0 : cur.attempts
    this.items.delete(k)
    this.items.set(nk, cur)
    this.set(cur, 'queued', now, '', reset ? false : cur.needsVerification)
    return cp(cur)
  }
  remove(h: string, s: string, id: string): boolean {
    const cur = this.items.get(key(h, s, id))
    if (!cur || busy(cur.state)) {
      return false
    }
    this.items.delete(key(h, s, id))
    this.emit()
    return true
  }
  clearScope(h: string, s: string): number {
    const hits = this.scope(h, s).filter((it) => !busy(it.state))
    hits.forEach((it) => this.items.delete(key(h, s, it.clientMessageId)))
    if (hits.length > 0) {
      this.emit()
    }
    return hits.length
  }
  resumeScope(h: string, s: string, now = Date.now()): number {
    const hits = this.scope(h, s).filter((it) => it.state === 'paused' || it.state === 'failed')
    hits.forEach((it) => this.set(it, 'queued', now, ''))
    return hits.length
  }
  async flushScope(
    h: string,
    s: string,
    deps: Deps,
    opts?: { manualClientMessageId?: string; includePaused?: boolean }
  ): Promise<Sum> {
    const sk = JSON.stringify([h, s]),
      mid = opts?.manualClientMessageId?.trim() ?? '',
      now = deps.now ?? Date.now
    const sum: Sum = { confirmedRecorded: [], sent: [], paused: [], remaining: this.count(h, s) }
    if (!h || !s || this.flushes.has(sk) || deps.isConnected?.(h) === false) {
      return sum
    }
    this.flushes.add(sk)
    const done = (k: string, arr: string[], id: string): boolean => {
      this.items.delete(k)
      arr.push(id)
      this.emit()
      return !mid
    }
    try {
      while (deps.isConnected?.(h) !== false) {
        const list = this.scope(h, s),
          t = mid ? list.find((it) => it.clientMessageId === mid) : list[0]
        if (
          !t ||
          busy(t.state) ||
          (!mid && !opts?.includePaused && (t.state === 'paused' || t.state === 'failed'))
        ) {
          break
        }
        const id = t.clientMessageId,
          k = key(h, s, id)
        if (t.needsVerification || t.attempts > 0) {
          this.set(t, 'verifying', now())
          const chk = await deps
            .checkSendRecorded(h, s, id)
            .catch((): SendRecordedCheckResult => 'error')
          const cur = this.items.get(k)
          if (!cur) {
            continue
          }
          if (
            chk === 'recorded' ||
            (chk === 'unsupported' && deps.hasMessageInHistory?.(h, s, id, cur.text))
          ) {
            if (done(k, sum.confirmedRecorded, id)) {
              continue
            }
            break
          }
          const leg = chk === 'unsupported' && cur.needsVerification && mid !== id
          if (chk === 'error' || leg) {
            cur.lastError =
              leg && !cur.lastError ? 'Delivery unconfirmed on older host' : cur.lastError
            this.set(cur, 'paused', now(), leg ? 'ambiguous' : 'failed', true)
            sum.paused.push(id)
            break
          }
        }
        const rdy = this.items.get(k)
        if (!rdy) {
          continue
        }
        rdy.attempts += 1
        this.set(rdy, 'sending', now())
        const out = await deps.sendMessage(cp(rdy)).catch((): OfflineSendReplayOutcome => 'unknown')
        const aft = this.items.get(k)
        if (!aft) {
          continue
        }
        if (out === 'accepted') {
          if (done(k, sum.sent, id)) {
            continue
          }
          break
        }
        const rej = out === 'rejected'
        if (out === 'disconnected') {
          this.set(aft, 'queued', now())
        } else {
          this.set(aft, rej ? 'failed' : 'paused', now(), rej ? 'failed' : 'ambiguous', !rej)
          sum.paused.push(id)
        }
        break
      }
    } finally {
      this.flushes.delete(sk)
    }
    sum.remaining = this.count(h, s)
    return sum
  }
}
