export const AGENT_SESSION_SEND_RECORDED_CAPABILITY = 'agent-session.send-recorded.v1'

export type OfflineSendState = 'queued' | 'verifying' | 'sending' | 'paused' | 'failed'

export type SendRecordedCheckResult = 'recorded' | 'not-recorded' | 'unsupported' | 'error'

export type OfflineSendReplayOutcome = 'accepted' | 'rejected' | 'unknown' | 'disconnected'

export interface OfflineSendItem {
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

export interface OfflineSendStorage {
  load(): OfflineSendItem[]
  save(items: OfflineSendItem[]): void
}

export interface EnqueueOfflineSendInput {
  hostId: string
  sessionId: string
  clientMessageId: string
  text: string
  nowMs?: number
  needsVerification?: boolean
  pausedReason?: string
  lastError?: string
}

export interface FlushOfflineSendDeps {
  checkSendRecorded: (
    hostId: string,
    sessionId: string,
    clientMessageId: string
  ) => Promise<SendRecordedCheckResult>
  sendMessage: (item: OfflineSendItem) => Promise<OfflineSendReplayOutcome>
  isConnected?: (hostId: string) => boolean
  hasMessageInHistory?: (
    hostId: string,
    sessionId: string,
    clientMessageId: string,
    text: string
  ) => boolean
  now?: () => number
}

export interface FlushOfflineSendOptions {
  manualClientMessageId?: string
  includePaused?: boolean
}

export interface FlushOfflineSendSummary {
  confirmedRecorded: string[]
  sent: string[]
  paused: string[]
  remaining: number
}

const OPERATION_ID_TIMESTAMP_RE = /^\d{13}$/
const OPERATION_ID_ENTROPY_RE = /^[0-9a-f]{32}$/

export function offlineSendCompositeKey(
  hostId: string,
  sessionId: string,
  clientMessageId: string
): string {
  return JSON.stringify([hostId, sessionId, clientMessageId])
}

export function offlineSendScopeKey(hostId: string, sessionId: string): string {
  return JSON.stringify([hostId, sessionId])
}

export function isValidClientMessageId(value: string): boolean {
  return value.length > 0 && value === value.trim()
}

export function formatClientOperationId(uuid: string, nowMs: number = Date.now()): string {
  const timestamp = Math.trunc(nowMs).toString()
  const entropy = uuid.replace(/-/g, '').toLowerCase()
  if (OPERATION_ID_TIMESTAMP_RE.test(timestamp) && OPERATION_ID_ENTROPY_RE.test(entropy)) {
    return `${timestamp}-${entropy}`
  }
  return uuid.trim()
}

function cloneItem(item: OfflineSendItem): OfflineSendItem {
  return {
    hostId: item.hostId,
    sessionId: item.sessionId,
    clientMessageId: item.clientMessageId,
    seq: item.seq,
    text: item.text,
    createdAt: item.createdAt,
    updatedAt: item.updatedAt,
    state: item.state,
    needsVerification: item.needsVerification,
    attempts: item.attempts,
    lastError: item.lastError,
    pausedReason: item.pausedReason
  }
}

function compareItems(a: OfflineSendItem, b: OfflineSendItem): number {
  if (a.seq !== b.seq) {
    return a.seq - b.seq
  }
  if (a.createdAt !== b.createdAt) {
    return a.createdAt - b.createdAt
  }
  return a.clientMessageId.localeCompare(b.clientMessageId)
}

function isInFlightState(state: OfflineSendState): boolean {
  return state === 'sending' || state === 'verifying'
}

export class SessionOfflineSendQueue {
  private readonly items: Map<string, OfflineSendItem> = new Map()
  private readonly activeFlushes: Set<string> = new Set()
  private storage: OfflineSendStorage | null = null
  private onChange: (() => void) | null = null
  private nextSeq: number = 0

  constructor(storage?: OfflineSendStorage) {
    if (storage) {
      this.storage = storage
      this.restoreFromStorage(storage)
    }
  }

  setStorage(storage: OfflineSendStorage | null): void {
    this.storage = storage
    if (storage) {
      this.restoreFromStorage(storage)
      this.emitChange()
    }
  }

  setOnChange(listener: (() => void) | null): void {
    this.onChange = listener
  }

  private restoreFromStorage(storage: OfflineSendStorage): void {
    let loaded: OfflineSendItem[] = []
    try {
      loaded = storage.load()
    } catch {
      return
    }
    let maxSeq = this.nextSeq - 1
    for (let i = 0; i < loaded.length; i++) {
      const raw = loaded[i]
      if (!raw.hostId || !raw.sessionId || !isValidClientMessageId(raw.clientMessageId)) {
        continue
      }
      if (raw.text.trim().length === 0) {
        continue
      }
      const key = offlineSendCompositeKey(raw.hostId, raw.sessionId, raw.clientMessageId)
      if (this.items.has(key)) {
        continue
      }
      const restored = cloneItem(raw)
      if (restored.seq > maxSeq) {
        maxSeq = restored.seq
      }
      // Items saved before a restart come back paused and require verification before resend.
      if (isInFlightState(restored.state) || restored.state === 'queued' || restored.attempts > 0) {
        restored.state = 'paused'
        if (!restored.pausedReason) {
          restored.pausedReason = 'closed'
        }
        if (restored.attempts > 0 || isInFlightState(raw.state)) {
          restored.needsVerification = true
        }
      }
      this.items.set(key, restored)
    }
    this.nextSeq = maxSeq + 1
  }

  private persist(): void {
    if (!this.storage) {
      return
    }
    try {
      this.storage.save(this.listAll())
    } catch {
      // Keep in-memory queue usable when persistence fails.
    }
  }

  private emitChange(): void {
    this.persist()
    if (this.onChange) {
      this.onChange()
    }
  }

  enqueue(input: EnqueueOfflineSendInput): OfflineSendItem | null {
    const hostId = input.hostId.trim()
    const sessionId = input.sessionId.trim()
    const clientMessageId = input.clientMessageId.trim()
    if (!hostId || !sessionId || !isValidClientMessageId(clientMessageId)) {
      return null
    }
    if (input.text.trim().length === 0) {
      return null
    }
    const nowMs = input.nowMs !== undefined ? input.nowMs : Date.now()
    const key = offlineSendCompositeKey(hostId, sessionId, clientMessageId)
    const existing = this.items.get(key)
    if (existing) {
      if (input.needsVerification === true) {
        existing.needsVerification = true
      }
      if (input.pausedReason && input.pausedReason.length > 0) {
        existing.pausedReason = input.pausedReason
        existing.state = 'paused'
      }
      if (input.lastError !== undefined) {
        existing.lastError = input.lastError
      }
      existing.updatedAt = nowMs
      this.emitChange()
      return cloneItem(existing)
    }

    const pausedReason = input.pausedReason ? input.pausedReason : ''
    const item: OfflineSendItem = {
      hostId: hostId,
      sessionId: sessionId,
      clientMessageId: clientMessageId,
      seq: this.nextSeq++,
      text: input.text,
      createdAt: nowMs,
      updatedAt: nowMs,
      state: pausedReason.length > 0 ? 'paused' : 'queued',
      needsVerification: input.needsVerification === true,
      attempts: input.needsVerification === true ? 1 : 0,
      lastError: input.lastError ? input.lastError : '',
      pausedReason: pausedReason
    }
    this.items.set(key, item)
    this.emitChange()
    return cloneItem(item)
  }

  get(hostId: string, sessionId: string, clientMessageId: string): OfflineSendItem | null {
    const hit = this.items.get(offlineSendCompositeKey(hostId, sessionId, clientMessageId))
    return hit ? cloneItem(hit) : null
  }

  list(hostId: string, sessionId: string): OfflineSendItem[] {
    const out: OfflineSendItem[] = []
    this.items.forEach((item: OfflineSendItem) => {
      if (item.hostId === hostId && item.sessionId === sessionId) {
        out.push(cloneItem(item))
      }
    })
    out.sort(compareItems)
    return out
  }

  listAll(): OfflineSendItem[] {
    const out: OfflineSendItem[] = []
    this.items.forEach((item: OfflineSendItem) => {
      out.push(cloneItem(item))
    })
    out.sort(compareItems)
    return out
  }

  count(hostId: string, sessionId: string): number {
    let total = 0
    this.items.forEach((item: OfflineSendItem) => {
      if (item.hostId === hostId && item.sessionId === sessionId) {
        total++
      }
    })
    return total
  }

  hasPendingForScope(hostId: string, sessionId: string): boolean {
    return this.count(hostId, sessionId) > 0
  }

  edit(
    hostId: string,
    sessionId: string,
    clientMessageId: string,
    nextText: string,
    nowMs: number = Date.now(),
    nextClientMessageId?: string
  ): OfflineSendItem | null {
    if (nextText.trim().length === 0) {
      return null
    }
    const key = offlineSendCompositeKey(hostId, sessionId, clientMessageId)
    const existing = this.items.get(key)
    if (!existing || isInFlightState(existing.state)) {
      return null
    }
    const textChanged = existing.text !== nextText
    const trimmedNextId = nextClientMessageId ? nextClientMessageId.trim() : ''
    const shouldRekey =
      trimmedNextId.length > 0 &&
      trimmedNextId !== clientMessageId &&
      isValidClientMessageId(trimmedNextId)

    const updated: OfflineSendItem = cloneItem(existing)
    updated.text = nextText
    updated.updatedAt = nowMs
    updated.lastError = ''
    updated.pausedReason = ''
    updated.state = 'queued'
    if (textChanged || shouldRekey) {
      updated.needsVerification = false
      updated.attempts = 0
    }
    if (shouldRekey) {
      const nextKey = offlineSendCompositeKey(hostId, sessionId, trimmedNextId)
      if (this.items.has(nextKey)) {
        return null
      }
      updated.clientMessageId = trimmedNextId
      this.items.delete(key)
      this.items.set(nextKey, updated)
    } else {
      this.items.set(key, updated)
    }
    this.emitChange()
    return cloneItem(updated)
  }

  remove(
    hostId: string,
    sessionId: string,
    clientMessageId: string,
    force: boolean = false
  ): boolean {
    const key = offlineSendCompositeKey(hostId, sessionId, clientMessageId)
    const existing = this.items.get(key)
    if (!existing) {
      return false
    }
    if (!force && isInFlightState(existing.state)) {
      return false
    }
    this.items.delete(key)
    this.emitChange()
    return true
  }

  clearScope(hostId: string, sessionId: string, includeInFlight: boolean = false): number {
    const keysToDelete: string[] = []
    this.items.forEach((item: OfflineSendItem, key: string) => {
      if (item.hostId === hostId && item.sessionId === sessionId) {
        if (includeInFlight || !isInFlightState(item.state)) {
          keysToDelete.push(key)
        }
      }
    })
    for (let i = 0; i < keysToDelete.length; i++) {
      this.items.delete(keysToDelete[i])
    }
    if (keysToDelete.length > 0) {
      this.emitChange()
    }
    return keysToDelete.length
  }

  resumeScope(hostId: string, sessionId: string, nowMs: number = Date.now()): number {
    let changed = 0
    this.items.forEach((item: OfflineSendItem) => {
      if (item.hostId === hostId && item.sessionId === sessionId) {
        if (item.state === 'paused' || item.state === 'failed') {
          item.state = 'queued'
          item.pausedReason = ''
          item.updatedAt = nowMs
          changed++
        }
      }
    })
    if (changed > 0) {
      this.emitChange()
    }
    return changed
  }

  markPaused(
    hostId: string,
    sessionId: string,
    clientMessageId: string,
    reason: string,
    errorText: string = '',
    needsVerification: boolean = false,
    nowMs: number = Date.now()
  ): OfflineSendItem | null {
    const existing = this.items.get(offlineSendCompositeKey(hostId, sessionId, clientMessageId))
    if (!existing) {
      return null
    }
    existing.state = 'paused'
    existing.pausedReason = reason
    existing.lastError = errorText
    if (needsVerification) {
      existing.needsVerification = true
    }
    existing.updatedAt = nowMs
    this.emitChange()
    return cloneItem(existing)
  }

  isFlushing(hostId: string, sessionId: string): boolean {
    return this.activeFlushes.has(offlineSendScopeKey(hostId, sessionId))
  }

  async flushScope(
    hostId: string,
    sessionId: string,
    deps: FlushOfflineSendDeps,
    options?: FlushOfflineSendOptions
  ): Promise<FlushOfflineSendSummary> {
    const scopeKey = offlineSendScopeKey(hostId, sessionId)
    const summary: FlushOfflineSendSummary = {
      confirmedRecorded: [],
      sent: [],
      paused: [],
      remaining: this.count(hostId, sessionId)
    }
    if (!hostId || !sessionId || this.activeFlushes.has(scopeKey)) {
      return summary
    }
    if (deps.isConnected && !deps.isConnected(hostId)) {
      return summary
    }

    const manualId = options?.manualClientMessageId ? options.manualClientMessageId.trim() : ''
    const includePaused = options?.includePaused === true
    const nowFn = deps.now ? deps.now : (): number => Date.now()

    this.activeFlushes.add(scopeKey)
    try {
      while (true) {
        if (deps.isConnected && !deps.isConnected(hostId)) {
          break
        }
        const ordered = this.list(hostId, sessionId)
        if (ordered.length === 0) {
          break
        }

        let target: OfflineSendItem | null = null
        if (manualId.length > 0) {
          for (let i = 0; i < ordered.length; i++) {
            if (ordered[i].clientMessageId === manualId) {
              target = ordered[i]
              break
            }
          }
          if (!target || isInFlightState(target.state)) {
            break
          }
        } else {
          const head = ordered[0]
          if (isInFlightState(head.state)) {
            break
          }
          if ((head.state === 'paused' || head.state === 'failed') && !includePaused) {
            break
          }
          target = head
        }

        const key = offlineSendCompositeKey(hostId, sessionId, target.clientMessageId)
        const live = this.items.get(key)
        if (!live) {
          if (manualId.length > 0) {
            break
          }
          continue
        }

        const shouldVerify = live.needsVerification || live.attempts > 0
        if (shouldVerify) {
          live.state = 'verifying'
          live.updatedAt = nowFn()
          this.emitChange()

          let checkResult: SendRecordedCheckResult = 'error'
          try {
            checkResult = await deps.checkSendRecorded(hostId, sessionId, live.clientMessageId)
          } catch {
            checkResult = 'error'
          }

          const afterVerify = this.items.get(key)
          if (!afterVerify) {
            if (manualId.length > 0) {
              break
            }
            continue
          }

          if (checkResult === 'recorded') {
            this.items.delete(key)
            summary.confirmedRecorded.push(afterVerify.clientMessageId)
            this.emitChange()
            if (manualId.length > 0) {
              break
            }
            continue
          }

          if (checkResult === 'unsupported') {
            const seenInHistory = deps.hasMessageInHistory
              ? deps.hasMessageInHistory(hostId, sessionId, afterVerify.clientMessageId, afterVerify.text)
              : false
            if (seenInHistory) {
              this.items.delete(key)
              summary.confirmedRecorded.push(afterVerify.clientMessageId)
              this.emitChange()
              if (manualId.length > 0) {
                break
              }
              continue
            }
            // Do not silently resend an ambiguous message on older hosts without sendRecorded.
            if (afterVerify.needsVerification && manualId !== afterVerify.clientMessageId) {
              afterVerify.state = 'paused'
              afterVerify.pausedReason = 'ambiguous'
              afterVerify.lastError = afterVerify.lastError || 'Delivery unconfirmed on older host'
              afterVerify.updatedAt = nowFn()
              summary.paused.push(afterVerify.clientMessageId)
              this.emitChange()
              break
            }
          } else if (checkResult === 'error') {
            afterVerify.state = 'paused'
            afterVerify.pausedReason = 'failed'
            afterVerify.needsVerification = true
            afterVerify.updatedAt = nowFn()
            summary.paused.push(afterVerify.clientMessageId)
            this.emitChange()
            break
          }
        }

        const readyToSend = this.items.get(key)
        if (!readyToSend) {
          if (manualId.length > 0) {
            break
          }
          continue
        }

        readyToSend.state = 'sending'
        readyToSend.attempts = readyToSend.attempts + 1
        readyToSend.updatedAt = nowFn()
        const sendSnapshot = cloneItem(readyToSend)
        this.emitChange()

        let outcome: OfflineSendReplayOutcome = 'unknown'
        try {
          outcome = await deps.sendMessage(sendSnapshot)
        } catch {
          outcome = 'unknown'
        }

        const afterSend = this.items.get(key)
        if (!afterSend) {
          if (manualId.length > 0) {
            break
          }
          continue
        }

        if (outcome === 'accepted') {
          this.items.delete(key)
          summary.sent.push(afterSend.clientMessageId)
          this.emitChange()
          if (manualId.length > 0) {
            break
          }
          continue
        }

        if (outcome === 'disconnected') {
          afterSend.state = 'queued'
          afterSend.updatedAt = nowFn()
          this.emitChange()
          break
        }

        if (outcome === 'rejected') {
          afterSend.state = 'failed'
          afterSend.pausedReason = 'failed'
          afterSend.needsVerification = false
          afterSend.updatedAt = nowFn()
          summary.paused.push(afterSend.clientMessageId)
          this.emitChange()
          break
        }

        afterSend.state = 'paused'
        afterSend.pausedReason = 'ambiguous'
        afterSend.needsVerification = true
        afterSend.updatedAt = nowFn()
        summary.paused.push(afterSend.clientMessageId)
        this.emitChange()
        break
      }
    } finally {
      this.activeFlushes.delete(scopeKey)
    }

    summary.remaining = this.count(hostId, sessionId)
    return summary
  }
}
