import { AGENT_SESSION_QUEUE_BATCH_RUNTIME_CAPABILITY } from '../../src/shared/agent-session/capabilities/agent-session-runtime-capabilities'
import {
  createStructuredAgentSessionOperationId,
  structuredAgentSessionPayloadFingerprint
} from '../../src/shared/agent-session/lifecycle/operations/structured-agent-session-mutation'
import {
  QUEUE_BATCH_METHOD,
  queueBatchClientBlock
} from '../../src/shared/agent-session/view/structured-agent-session-queue-batch'
import { queueBatchBlockText } from '../../src/shared/agent-session/requests/agent-session-queued-message-wire'
import { translate } from '../../mobile/src/i18n/mobile-i18n'

export const AGENT_SESSION_QUEUE_BATCH_LIVE_V1_CAPABILITY = 'agent-session.queue-batch-live.v1'
export const AGENT_SESSION_QUEUE_BATCH_METHOD = QUEUE_BATCH_METHOD
export const AGENT_SESSION_QUEUED_MESSAGE_SEND_METHOD = 'agentSession.queuedMessageSend'
export const AGENT_SESSION_QUEUED_MESSAGE_DELETE_METHOD = 'agentSession.queuedMessageDelete'
export const AGENT_SESSION_QUEUED_MESSAGES_RESUME_METHOD = 'agentSession.queuedMessagesResume'

export type QueueBatchEligibility = {
  eligible: boolean
  live: boolean
  block: string
}

export function canSendQueueBatchLive(
  capabilities: string[],
  runningTurnId: string | null | undefined,
  queueSendsNext: boolean = true
): boolean {
  return (
    capabilities.includes(AGENT_SESSION_QUEUE_BATCH_LIVE_V1_CAPABILITY) &&
    typeof runningTurnId === 'string' &&
    runningTurnId.trim().length > 0 &&
    queueSendsNext
  )
}

export function evaluateQueueBatchEligibility(
  capabilities: string[],
  batchRevision: string | undefined,
  messageIds: string[],
  working: boolean,
  runningTurnId: string | null | undefined,
  queueSendsNext: boolean = true,
  stopping: boolean = false,
  promptOpen: boolean = false,
  editing: boolean = false,
  unavailable: boolean = false
): QueueBatchEligibility {
  if (!capabilities.includes(AGENT_SESSION_QUEUE_BATCH_RUNTIME_CAPABILITY)) {
    return { eligible: false, live: false, block: 'unavailable' }
  }
  const live = canSendQueueBatchLive(capabilities, runningTurnId, queueSendsNext)
  const block = queueBatchClientBlock({
    stopping,
    prompt: promptOpen,
    editing,
    working: working && !live,
    unavailable
  })
  if (block) {
    return { eligible: false, live, block }
  }
  if (!batchRevision || !batchRevision.trim() || messageIds.length < 2) {
    return { eligible: false, live, block: 'changed' }
  }
  return { eligible: true, live, block: '' }
}

export function buildQueueBatchSendRequest(
  sessionId: string,
  fence: number,
  revision: string,
  messageIds: string[],
  uuid: string
) {
  const cleanSessionId = sessionId.trim()
  const cleanRevision = revision.trim()
  const cleanIds = messageIds.map((id) => id.trim()).filter((id) => id.length > 0)
  if (!cleanSessionId || fence < 0 || !cleanRevision || cleanIds.length < 2) {
    return null
  }
  const batch = { revision: cleanRevision, messageIds: cleanIds }
  return {
    envelope: {
      sessionId: cleanSessionId,
      clientOperationId: createStructuredAgentSessionOperationId(() => uuid),
      expectedRuntimeFence: fence,
      payloadFingerprint: structuredAgentSessionPayloadFingerprint({
        method: AGENT_SESSION_QUEUE_BATCH_METHOD,
        sessionId: cleanSessionId,
        fields: { batch }
      })
    },
    batch
  }
}

export function buildQueuedMessageSendRequest(
  sessionId: string,
  fence: number,
  messageId: string,
  uuid: string
) {
  const cleanSessionId = sessionId.trim()
  const cleanMessageId = messageId.trim()
  if (!cleanSessionId || fence < 0 || !cleanMessageId) {
    return null
  }
  const fields = { messageId: cleanMessageId }
  return {
    envelope: {
      sessionId: cleanSessionId,
      clientOperationId: createStructuredAgentSessionOperationId(() => uuid),
      expectedRuntimeFence: fence,
      payloadFingerprint: structuredAgentSessionPayloadFingerprint({
        method: AGENT_SESSION_QUEUED_MESSAGE_SEND_METHOD,
        sessionId: cleanSessionId,
        fields
      })
    },
    ...fields
  }
}

export function buildQueuedMessageDeleteRequest(
  sessionId: string,
  fence: number,
  messageId: string,
  uuid: string
) {
  const cleanSessionId = sessionId.trim()
  const cleanMessageId = messageId.trim()
  if (!cleanSessionId || fence < 0 || !cleanMessageId) {
    return null
  }
  const fields = { messageId: cleanMessageId }
  return {
    envelope: {
      sessionId: cleanSessionId,
      clientOperationId: createStructuredAgentSessionOperationId(() => uuid),
      expectedRuntimeFence: fence,
      payloadFingerprint: structuredAgentSessionPayloadFingerprint({
        method: AGENT_SESSION_QUEUED_MESSAGE_DELETE_METHOD,
        sessionId: cleanSessionId,
        fields
      })
    },
    ...fields
  }
}

export function buildQueuedMessagesResumeRequest(sessionId: string, fence: number, uuid: string) {
  const cleanSessionId = sessionId.trim()
  if (!cleanSessionId || fence < 0) {
    return null
  }
  return {
    envelope: {
      sessionId: cleanSessionId,
      clientOperationId: createStructuredAgentSessionOperationId(() => uuid),
      expectedRuntimeFence: fence,
      payloadFingerprint: structuredAgentSessionPayloadFingerprint({
        method: AGENT_SESSION_QUEUED_MESSAGES_RESUME_METHOD,
        sessionId: cleanSessionId,
        fields: {}
      })
    }
  }
}

export function formatQueueBatchBlockReason(reason: string): string {
  const trimmed = reason.trim()
  if (!trimmed) {
    return ''
  }
  return (
    queueBatchBlockText(trimmed, (key, fallback) => translate(key, { defaultValue: fallback })) ??
    trimmed
  )
}
