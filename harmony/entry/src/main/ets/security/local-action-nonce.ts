export const QUICK_REPLY_NONCE_PARAM: string = 'orca_quick_reply_nonce'
export const WIDGET_CALL_TOKEN_PARAM: string = 'widgetCallToken'
export const REPLY_NONCE_TTL_MS: number = 24 * 60 * 60 * 1000
export const MAX_PENDING_REPLY_NONCES: number = 32
const MIN_TOKEN_LENGTH: number = 16

export type ReplyTargetTuple = {
  hostId: string
  worktreeId: string
  paneKey: string
  botId: string
}

export type ReplyNonceRecord = {
  nonce: string
  hostId: string
  worktreeId: string
  paneKey: string
  botId: string
  expiresAt: number
}

export type ConsumeReplyNonceResult = {
  accepted: boolean
  nextRecords: ReplyNonceRecord[]
}

function timingSafeEqualStrings(left: string, right: string): boolean {
  if (left.length !== right.length || left.length === 0) {
    return false
  }
  let diff = 0
  for (let i = 0; i < left.length; i++) {
    diff |= left.charCodeAt(i) ^ right.charCodeAt(i)
  }
  return diff === 0
}

function normalizeTargetPart(value: string): string {
  return value.trim()
}

export function pruneReplyNonces(
  records: ReplyNonceRecord[],
  nowMs: number,
  maxEntries: number = MAX_PENDING_REPLY_NONCES
): ReplyNonceRecord[] {
  const active: ReplyNonceRecord[] = []
  for (let i = 0; i < records.length; i++) {
    const item = records[i]
    if (
      item &&
      typeof item.nonce === 'string' &&
      item.nonce.length >= MIN_TOKEN_LENGTH &&
      typeof item.expiresAt === 'number' &&
      item.expiresAt > nowMs
    ) {
      active.push(item)
    }
  }
  if (active.length <= maxEntries) {
    return active
  }
  return active.slice(active.length - maxEntries)
}

export function registerReplyNonce(
  records: ReplyNonceRecord[],
  nonce: string,
  target: ReplyTargetTuple,
  nowMs: number,
  ttlMs: number = REPLY_NONCE_TTL_MS
): ReplyNonceRecord[] {
  const cleanNonce = nonce.trim()
  if (cleanNonce.length < MIN_TOKEN_LENGTH) {
    return pruneReplyNonces(records, nowMs)
  }
  const active = pruneReplyNonces(records, nowMs, MAX_PENDING_REPLY_NONCES - 1)
  const next: ReplyNonceRecord[] = []
  for (let i = 0; i < active.length; i++) {
    if (active[i].nonce !== cleanNonce) {
      next.push(active[i])
    }
  }
  next.push({
    nonce: cleanNonce,
    hostId: normalizeTargetPart(target.hostId),
    worktreeId: normalizeTargetPart(target.worktreeId),
    paneKey: normalizeTargetPart(target.paneKey),
    botId: normalizeTargetPart(target.botId),
    expiresAt: nowMs + Math.max(1000, ttlMs)
  })
  return next
}

export function consumeReplyNonce(
  records: ReplyNonceRecord[],
  nonce: string,
  target: ReplyTargetTuple,
  nowMs: number
): ConsumeReplyNonceResult {
  const cleanNonce = nonce.trim()
  const active = pruneReplyNonces(records, nowMs)
  if (cleanNonce.length < MIN_TOKEN_LENGTH) {
    return { accepted: false, nextRecords: active }
  }
  const hostId = normalizeTargetPart(target.hostId)
  const worktreeId = normalizeTargetPart(target.worktreeId)
  const paneKey = normalizeTargetPart(target.paneKey)
  const botId = normalizeTargetPart(target.botId)

  let matchedIndex = -1
  for (let i = 0; i < active.length; i++) {
    const rec = active[i]
    if (
      timingSafeEqualStrings(rec.nonce, cleanNonce) &&
      rec.hostId === hostId &&
      rec.worktreeId === worktreeId &&
      rec.paneKey === paneKey &&
      rec.botId === botId
    ) {
      matchedIndex = i
      break
    }
  }
  if (matchedIndex < 0) {
    return { accepted: false, nextRecords: active }
  }
  const remaining: ReplyNonceRecord[] = []
  for (let i = 0; i < active.length; i++) {
    if (i !== matchedIndex) {
      remaining.push(active[i])
    }
  }
  return { accepted: true, nextRecords: remaining }
}

export function verifyWidgetCallToken(expectedToken: string, providedToken: string): boolean {
  const expected = expectedToken.trim()
  const provided = providedToken.trim()
  if (expected.length < MIN_TOKEN_LENGTH || provided.length < MIN_TOKEN_LENGTH) {
    return false
  }
  return timingSafeEqualStrings(expected, provided)
}
