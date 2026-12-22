import {
  AGENT_SESSION_PHONE_USAGE_LIMIT_CONTINUE_CANCEL_RUNTIME_CAPABILITY,
  AGENT_SESSION_QUEUE_BATCH_RUNTIME_CAPABILITY
} from '../../src/shared/agent-session/capabilities/agent-session-runtime-capabilities'
import {
  createStructuredAgentSessionOperationId,
  structuredAgentSessionPayloadFingerprint
} from '../../src/shared/agent-session/lifecycle/operations/structured-agent-session-mutation'
import {
  structuredAgentSessionMessageSendMutation,
  structuredAgentSessionSendBody
} from '../../src/shared/agent-session/requests/structured-agent-session-send-mutation'
import {
  QUEUE_BATCH_METHOD,
  queueBatchClientBlock
} from '../../src/shared/agent-session/view/structured-agent-session-queue-batch'

export const AGENT_SESSION_SWITCH_PROVIDER_V2_CAPABILITY = 'agent-session.switch-provider.v2'
export const AGENT_SESSION_STAGED_TARGET_SELECTION_V1_CAPABILITY =
  'agent-session.staged-target-selection.v1'
export const AGENT_SESSION_QUEUE_BATCH_LIVE_V1_CAPABILITY = 'agent-session.queue-batch-live.v1'
export const AGENT_SESSION_USAGE_LIMIT_PHONE_RESUME_V1_CAPABILITY =
  'agent-session.usage-limit-auto-continue.phone-resume.v1'

export const AGENT_SESSION_SET_TARGET_SELECTION_METHOD = 'agentSession.setTargetSelection'
export const AGENT_SESSION_QUEUE_BATCH_METHOD = QUEUE_BATCH_METHOD
export const AGENT_SESSION_CANCEL_USAGE_LIMIT_CONTINUE_METHOD =
  'agentSession.cancelUsageLimitContinue'
export const AGENT_SESSION_RESUME_USAGE_LIMIT_CONTINUE_METHOD =
  'agentSession.resumeUsageLimitContinue'

export type TargetSelectionPermissionMode = 'own' | 'ask' | 'accept-edits' | 'auto' | 'full-access'

export type TargetSelectionPayload = {
  agent: string
  options?: Record<string, string>
  permissionMode?: TargetSelectionPermissionMode
}

export type QueueBatchEligibility = {
  eligible: boolean
  live: boolean
  block: string
}

export type UsageLimitContinueState = 'scheduled' | 'cancelled' | 'failed' | 'off'

export type ParsedUsageLimitContinue = {
  turnItemId: string
  resetsAt: number
  continueAt?: number
  limitedAccount?: string
  state: UsageLimitContinueState
  canCancel: boolean
  canResume: boolean
}

export type UsageLimitContinueRpcParams = {
  sessionId: string
  turnItemId: string
  resetsAt: number
}

function asTargetPermissionMode(
  value: string | undefined
): TargetSelectionPermissionMode | undefined {
  switch (value) {
    case 'own':
    case 'ask':
    case 'accept-edits':
    case 'auto':
    case 'full-access':
      return value
    case undefined:
    default:
      return undefined
  }
}

function asUsageLimitContinueState(value: unknown): UsageLimitContinueState | undefined {
  switch (value) {
    case 'scheduled':
    case 'cancelled':
    case 'failed':
    case 'off':
      return value
    default:
      return undefined
  }
}

export function buildTargetSelection(
  agent: string,
  options?: Record<string, string>,
  permissionMode?: string
): TargetSelectionPayload | null {
  const trimmedAgent = agent.trim()
  if (!trimmedAgent) {
    return null
  }
  const cleanOptions: Record<string, string> = {}
  let hasOptions = false
  if (options && typeof options === 'object') {
    for (const [key, value] of Object.entries(options)) {
      const k = key.trim()
      if (k && typeof value === 'string' && value.trim()) {
        cleanOptions[k] = value.trim()
        hasOptions = true
      }
    }
  }
  const mode = asTargetPermissionMode(permissionMode)
  const payload: TargetSelectionPayload = { agent: trimmedAgent }
  if (hasOptions) {
    payload.options = cleanOptions
  }
  if (mode) {
    payload.permissionMode = mode
  }
  return payload
}

export function setTargetSelectionRequest(
  sessionId: string,
  fence: number,
  targetSelection: TargetSelectionPayload | null,
  uuid: string
) {
  const fields: Record<string, object | null> = {
    targetSelection
  }
  return {
    envelope: {
      sessionId,
      clientOperationId: createStructuredAgentSessionOperationId(() => uuid),
      expectedRuntimeFence: fence,
      payloadFingerprint: structuredAgentSessionPayloadFingerprint({
        method: AGENT_SESSION_SET_TARGET_SELECTION_METHOD,
        sessionId,
        fields
      })
    },
    targetSelection
  }
}

export function buildTargetSelectionSendRequest(
  sessionId: string,
  fence: number,
  text: string,
  uuid: string,
  targetSelection: TargetSelectionPayload | null,
  attachments?: { path: string; previewUri: string }[],
  delivery?: 'queue-if-active'
) {
  const refs = (attachments ?? []).map((item) => ({
    path: item.path,
    previewUri: item.previewUri
  }))
  const typedTarget = targetSelection
    ? {
        agent: targetSelection.agent,
        ...(targetSelection.options ? { options: targetSelection.options } : {}),
        ...(targetSelection.permissionMode
          ? { permissionMode: targetSelection.permissionMode }
          : {})
      }
    : undefined
  return structuredAgentSessionMessageSendMutation({
    sessionId,
    expectedRuntimeFence: fence,
    clientOperationId: createStructuredAgentSessionOperationId(() => uuid),
    body: structuredAgentSessionSendBody(text, refs),
    ...(delivery ? { delivery } : {}),
    ...(typedTarget ? { targetSelection: typedTarget } : {})
  })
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

export function parseUsageLimitContinueStatus(
  raw: object | null | undefined,
  capabilities: string[]
): ParsedUsageLimitContinue | null {
  if (!raw || typeof raw !== 'object') {
    return null
  }
  const fields = new Map<string, unknown>(Object.entries(raw))
  const rawTurnItemId = fields.get('turnItemId')
  const rawResetsAt = fields.get('resetsAt')
  const rawContinueAt = fields.get('continueAt')
  const rawLimitedAccount = fields.get('limitedAccount')
  const state = asUsageLimitContinueState(fields.get('state'))
  const turnItemId = typeof rawTurnItemId === 'string' ? rawTurnItemId.trim() : ''
  const resetsAt =
    typeof rawResetsAt === 'number' && Number.isFinite(rawResetsAt) ? rawResetsAt : undefined
  if (!turnItemId || resetsAt === undefined || !state) {
    return null
  }
  const parsed: ParsedUsageLimitContinue = {
    turnItemId,
    resetsAt,
    state,
    canCancel:
      state === 'scheduled' &&
      capabilities.includes(AGENT_SESSION_PHONE_USAGE_LIMIT_CONTINUE_CANCEL_RUNTIME_CAPABILITY),
    canResume:
      state === 'cancelled' &&
      capabilities.includes(AGENT_SESSION_USAGE_LIMIT_PHONE_RESUME_V1_CAPABILITY)
  }
  if (typeof rawContinueAt === 'number' && Number.isFinite(rawContinueAt)) {
    parsed.continueAt = rawContinueAt
  }
  if (typeof rawLimitedAccount === 'string') {
    parsed.limitedAccount = rawLimitedAccount
  }
  return parsed
}

export function usageLimitContinueMethod(enable: boolean): string {
  return enable
    ? AGENT_SESSION_RESUME_USAGE_LIMIT_CONTINUE_METHOD
    : AGENT_SESSION_CANCEL_USAGE_LIMIT_CONTINUE_METHOD
}

export function usageLimitContinueRequest(
  sessionId: string,
  turnItemId: string,
  resetsAt: number
): UsageLimitContinueRpcParams {
  return {
    sessionId,
    turnItemId,
    resetsAt
  }
}
