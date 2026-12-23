import assert from 'node:assert/strict'
import {
  AGENT_SESSION_SEND_RECORDED_CAPABILITY,
  formatClientOperationId,
  offlineSendCompositeKey,
  SessionOfflineSendQueue
} from '../entry/src/main/ets/application/session-offline-send-queue.ts'

assert.equal(AGENT_SESSION_SEND_RECORDED_CAPABILITY, 'agent-session.send-recorded.v1')

// 1. Operation ID format matches desktop createStructuredAgentSessionOperationId
const opId = formatClientOperationId('12345678-1234-4234-8234-1234567890ab', 1766500000123)
assert.match(opId, /^\d{13}-[0-9a-f]{32}$/)
assert.equal(opId, '1766500000123-123456781234423482341234567890ab')

// 2. Composite keys avoid delimiter collisions
assert.notEqual(
  offlineSendCompositeKey('h1:s', '1', 'm1'),
  offlineSendCompositeKey('h1', 's:1', 'm1')
)

// 3. Enqueue is idempotent by (hostId, sessionId, clientMessageId) and preserves FIFO order
const savedSnapshots = []
const storage = {
  load: () => (savedSnapshots.length > 0 ? savedSnapshots[savedSnapshots.length - 1] : []),
  save: (items) => {
    savedSnapshots.push(items.map((item) => ({ ...item })))
  }
}
const queue = new SessionOfflineSendQueue(storage)
const a = queue.enqueue({
  hostId: 'h1',
  sessionId: 's1',
  clientMessageId: 'msg-1',
  text: 'first offline',
  nowMs: 1000
})
const aDup = queue.enqueue({
  hostId: 'h1',
  sessionId: 's1',
  clientMessageId: 'msg-1',
  text: 'first offline',
  nowMs: 1100,
  needsVerification: true
})
const b = queue.enqueue({
  hostId: 'h1',
  sessionId: 's1',
  clientMessageId: 'msg-2',
  text: 'second offline',
  nowMs: 1200
})
assert.ok(a && aDup && b)
assert.equal(queue.count('h1', 's1'), 2)
assert.equal(queue.get('h1', 's1', 'msg-1')?.needsVerification, true)
assert.deepEqual(
  queue.list('h1', 's1').map((item) => item.clientMessageId),
  ['msg-1', 'msg-2']
)

// 4. Edit updates text cleanly and can re-key ambiguous items while preserving queue order
const edited = queue.edit('h1', 's1', 'msg-1', 'first edited', 1500, 'msg-1-edited')
assert.ok(edited)
assert.equal(edited.clientMessageId, 'msg-1-edited')
assert.equal(edited.text, 'first edited')
assert.equal(edited.needsVerification, false)
assert.deepEqual(
  queue.list('h1', 's1').map((item) => item.clientMessageId),
  ['msg-1-edited', 'msg-2']
)

// 5. Remove deletes only the targeted item
assert.equal(queue.remove('h1', 's1', 'msg-2'), true)
assert.equal(queue.count('h1', 's1'), 1)
assert.equal(queue.remove('h1', 's1', 'missing'), false)

// 6. Idempotent replay: sendRecorded === 'recorded' drops item without resending
const replayQueue = new SessionOfflineSendQueue()
replayQueue.enqueue({
  hostId: 'h1',
  sessionId: 's1',
  clientMessageId: 'ambig-1',
  text: 'already landed',
  needsVerification: true,
  nowMs: 2000
})
replayQueue.enqueue({
  hostId: 'h1',
  sessionId: 's1',
  clientMessageId: 'new-2',
  text: 'needs resend',
  nowMs: 2001
})
const checked = []
const resent = []
const summary = await replayQueue.flushScope('h1', 's1', {
  checkSendRecorded: async (_h, _s, id) => {
    checked.push(id)
    return id === 'ambig-1' ? 'recorded' : 'not-recorded'
  },
  sendMessage: async (item) => {
    resent.push(item.clientMessageId)
    return 'accepted'
  }
})
assert.deepEqual(checked, ['ambig-1'])
assert.deepEqual(resent, ['new-2'])
assert.deepEqual(summary.confirmedRecorded, ['ambig-1'])
assert.deepEqual(summary.sent, ['new-2'])
assert.equal(summary.remaining, 0)

// 7. sendRecorded === 'not-recorded' resends with the exact same clientMessageId
const notRecQueue = new SessionOfflineSendQueue()
notRecQueue.enqueue({
  hostId: 'h1',
  sessionId: 's1',
  clientMessageId: 'retry-same-id',
  text: 'retry me',
  needsVerification: true
})
const sentIds = []
const notRecSummary = await notRecQueue.flushScope('h1', 's1', {
  checkSendRecorded: async () => 'not-recorded',
  sendMessage: async (item) => {
    sentIds.push(item.clientMessageId)
    return 'accepted'
  }
})
assert.deepEqual(sentIds, ['retry-same-id'])
assert.deepEqual(notRecSummary.sent, ['retry-same-id'])
assert.equal(notRecSummary.remaining, 0)

// 8. Older desktop fallback: sendRecorded === 'unsupported'
const legacyQueue = new SessionOfflineSendQueue()
legacyQueue.enqueue({
  hostId: 'h1',
  sessionId: 's1',
  clientMessageId: 'legacy-seen',
  text: 'already in history',
  needsVerification: true
})
legacyQueue.enqueue({
  hostId: 'h1',
  sessionId: 's1',
  clientMessageId: 'legacy-ambig',
  text: 'not in history',
  needsVerification: true
})
const legacyResent = []
const legacySummary = await legacyQueue.flushScope('h1', 's1', {
  checkSendRecorded: async () => 'unsupported',
  hasMessageInHistory: (_h, _s, _id, text) => text === 'already in history',
  sendMessage: async (item) => {
    legacyResent.push(item.clientMessageId)
    return 'accepted'
  }
})
// First is dropped because history contains it; second pauses rather than silently duplicating
assert.deepEqual(legacySummary.confirmedRecorded, ['legacy-seen'])
assert.deepEqual(legacySummary.paused, ['legacy-ambig'])
assert.deepEqual(legacyResent, [])
assert.equal(legacyQueue.get('h1', 's1', 'legacy-ambig')?.state, 'paused')

// Explicit manual retry on older desktop proceeds when user taps Retry
const manualSummary = await legacyQueue.flushScope(
  'h1',
  's1',
  {
    checkSendRecorded: async () => 'unsupported',
    hasMessageInHistory: () => false,
    sendMessage: async (item) => {
      legacyResent.push(item.clientMessageId)
      return 'accepted'
    }
  },
  { manualClientMessageId: 'legacy-ambig' }
)
assert.deepEqual(manualSummary.sent, ['legacy-ambig'])
assert.deepEqual(legacyResent, ['legacy-ambig'])
assert.equal(manualSummary.remaining, 0)

// 9. Verification RPC error pauses item and refuses blind resend
const errQueue = new SessionOfflineSendQueue()
errQueue.enqueue({
  hostId: 'h1',
  sessionId: 's1',
  clientMessageId: 'check-err',
  text: 'hold on rpc error',
  needsVerification: true
})
let errResent = 0
const errSummary = await errQueue.flushScope('h1', 's1', {
  checkSendRecorded: async () => 'error',
  sendMessage: async () => {
    errResent++
    return 'accepted'
  }
})
assert.equal(errResent, 0)
assert.deepEqual(errSummary.paused, ['check-err'])
assert.equal(errQueue.get('h1', 's1', 'check-err')?.state, 'paused')

// 10. Ambiguous send outcome transitions to paused + needsVerification, keeping exact clientMessageId
const ambigQueue = new SessionOfflineSendQueue()
ambigQueue.enqueue({
  hostId: 'h1',
  sessionId: 's1',
  clientMessageId: 'send-unknown',
  text: 'might have landed'
})
const ambigSummary = await ambigQueue.flushScope('h1', 's1', {
  checkSendRecorded: async () => 'not-recorded',
  sendMessage: async () => 'unknown'
})
assert.deepEqual(ambigSummary.paused, ['send-unknown'])
const pausedItem = ambigQueue.get('h1', 's1', 'send-unknown')
assert.equal(pausedItem?.state, 'paused')
assert.equal(pausedItem?.pausedReason, 'ambiguous')
assert.equal(pausedItem?.needsVerification, true)

// 11. Restart restoration pauses previously queued/in-flight items and marks in-flight for verification
const restoredQueue = new SessionOfflineSendQueue({
  load: () => [
    {
      hostId: 'h1',
      sessionId: 's1',
      clientMessageId: 'inflight-1',
      seq: 5,
      text: 'in flight before kill',
      createdAt: 100,
      updatedAt: 100,
      state: 'sending',
      needsVerification: false,
      attempts: 1,
      lastError: '',
      pausedReason: ''
    },
    {
      hostId: 'h1',
      sessionId: 's1',
      clientMessageId: 'queued-2',
      seq: 6,
      text: 'queued before kill',
      createdAt: 101,
      updatedAt: 101,
      state: 'queued',
      needsVerification: false,
      attempts: 0,
      lastError: '',
      pausedReason: ''
    }
  ],
  save: () => {}
})
const r1 = restoredQueue.get('h1', 's1', 'inflight-1')
const r2 = restoredQueue.get('h1', 's1', 'queued-2')
assert.equal(r1?.state, 'paused')
assert.equal(r1?.pausedReason, 'closed')
assert.equal(r1?.needsVerification, true)
assert.equal(r2?.state, 'paused')
assert.equal(r2?.pausedReason, 'closed')
assert.equal(r2?.needsVerification, false)

// 12. Scopes stay isolated and concurrent flush is serialized
const multiQueue = new SessionOfflineSendQueue()
multiQueue.enqueue({ hostId: 'h1', sessionId: 's1', clientMessageId: 'm1', text: 's1 msg' })
multiQueue.enqueue({ hostId: 'h2', sessionId: 's1', clientMessageId: 'm1', text: 'h2 msg' })
assert.equal(multiQueue.count('h1', 's1'), 1)
assert.equal(multiQueue.count('h2', 's1'), 1)
let concurrentSends = 0
let releaseFirst
const gate = new Promise((resolve) => {
  releaseFirst = resolve
})
const flush1 = multiQueue.flushScope('h1', 's1', {
  checkSendRecorded: async () => 'not-recorded',
  sendMessage: async () => {
    concurrentSends++
    await gate
    return 'accepted'
  }
})
const flush2 = multiQueue.flushScope('h1', 's1', {
  checkSendRecorded: async () => 'not-recorded',
  sendMessage: async () => {
    concurrentSends++
    return 'accepted'
  }
})
releaseFirst()
await Promise.all([flush1, flush2])
assert.equal(concurrentSends, 1)
assert.equal(multiQueue.count('h1', 's1'), 0)
assert.equal(multiQueue.count('h2', 's1'), 1)

// 13. Disconnected mid-flush leaves item queued (not lost, not failed)
const discQueue = new SessionOfflineSendQueue()
discQueue.enqueue({ hostId: 'h1', sessionId: 's1', clientMessageId: 'd1', text: 'drop wifi' })
const discSummary = await discQueue.flushScope('h1', 's1', {
  checkSendRecorded: async () => 'not-recorded',
  sendMessage: async () => 'disconnected'
})
assert.equal(discSummary.remaining, 1)
assert.equal(discQueue.get('h1', 's1', 'd1')?.state, 'queued')

console.log('Session offline send queue regressions passed')
