import type {
  AgentSessionCancelResult,
  AgentSessionMutationResult,
  AgentSessionSendResult
} from '../../src/shared/agent-session/agent-session-wire'
import {
  AGENT_SESSION_ATTACHMENT_MAX_BYTES,
  agentSessionAttachmentAppends,
  base64DecodedByteLength
} from '../../src/shared/agent-session/agent-session-attachments'
import {
  createStructuredAgentSessionOperationId,
  structuredAgentSessionPayloadFingerprint
} from '../../src/shared/agent-session/lifecycle/operations/structured-agent-session-mutation'
import {
  type StructuredAgentSessionAttachment,
  structuredAgentSessionMessageSendMutation,
  structuredAgentSessionSendBody
} from '../../src/shared/agent-session/requests/structured-agent-session-send-mutation'
import { structuredAgentSessionSendEvidence } from '../../src/shared/agent-session/requests/structured-agent-session-send-evidence'
import { agentSessionWriteNoticeParts } from '../../src/shared/agent-session/failures/agent-session-refusal-notice'
import { mobileAgentSessionWriteNoticeText } from '../../mobile/src/session/native-chat/agent-session/agent-session-write-notice-copy'
import { translate } from '../../mobile/src/i18n/mobile-i18n'

export { AGENT_SESSION_ATTACHMENT_MAX_BYTES, base64DecodedByteLength }
export { AGENT_SESSION_CONVERSATION_STOP_RUNTIME_CAPABILITY } from '../../src/shared/agent-session/lifecycle/stopping/agent-session-stop-capabilities'
export { AGENT_SESSION_QUEUED_MESSAGES_RUNTIME_CAPABILITY } from '../../src/shared/agent-session/capabilities/agent-session-runtime-capabilities'

export type MessageSendDetail = {
  outcome: 'accepted' | 'rejected' | 'unknown'
  queued?: boolean
  refusalCode?: string
  refusalMessage?: string
}

export function attachmentUploadChunks(
  contentBase64: string
): { offset: number; contentBase64: string }[] {
  return [...agentSessionAttachmentAppends(contentBase64)]
}

export function messageRequest(
  sessionId: string,
  fence: number,
  text: string,
  uuid: string,
  attachments?: { path: string; previewUri: string }[],
  delivery?: 'queue-if-active'
) {
  const refs: StructuredAgentSessionAttachment[] = (attachments ?? []).map((item) => ({
    path: item.path,
    previewUri: item.previewUri
  }))
  return structuredAgentSessionMessageSendMutation({
    sessionId,
    expectedRuntimeFence: fence,
    clientOperationId: createStructuredAgentSessionOperationId(() => uuid),
    body: structuredAgentSessionSendBody(text, refs),
    ...(delivery ? { delivery } : {})
  })
}

export function messageSendDetail(
  response:
    | { ok: true; result: AgentSessionMutationResult<AgentSessionSendResult> }
    | { ok: false; error?: { code?: string; message?: string } }
): MessageSendDetail {
  const evidence = structuredAgentSessionSendEvidence(
    response.ok
      ? { kind: 'result', result: response.result }
      : { kind: 'thrown', rpcCode: response.error?.code, error: response.error }
  )
  if (evidence.kind === 'recorded') {
    const queued =
      response.ok &&
      response.result.ok &&
      response.result.value !== null &&
      typeof response.result.value === 'object' &&
      'queued' in response.result.value
    return queued ? { outcome: 'accepted', queued: true } : { outcome: 'accepted' }
  }
  if (evidence.kind === 'not-recorded') {
    const refusalCode =
      response.ok && !response.result.ok
        ? response.result.refusal.code
        : !response.ok
          ? response.error?.code
          : undefined
    const refusalMessage = mobileAgentSessionWriteNoticeText(
      agentSessionWriteNoticeParts(evidence.failure, 'composer-send'),
      translate
    )
    return {
      outcome: 'rejected',
      ...(refusalCode ? { refusalCode } : {}),
      ...(refusalMessage ? { refusalMessage } : {})
    }
  }
  return { outcome: 'unknown' }
}

export function messageOutcome(
  response:
    | { ok: true; result: AgentSessionMutationResult<AgentSessionSendResult> }
    | { ok: false; error?: { code?: string; message?: string } }
) {
  return messageSendDetail(response).outcome
}

const CANCEL_REJECTED_RPC_CODES: ReadonlySet<string> = new Set([
  'method_not_found',
  'method_not_supported',
  'invalid_argument',
  'unauthorized'
])

export function cancelRequest(sessionId: string, fence: number, uuid: string, turnId?: string) {
  const fields: Record<string, unknown> = turnId ? { turnId } : {}
  return {
    envelope: {
      sessionId,
      clientOperationId: createStructuredAgentSessionOperationId(() => uuid),
      expectedRuntimeFence: fence,
      payloadFingerprint: structuredAgentSessionPayloadFingerprint({
        method: 'agentSession.cancel',
        sessionId,
        fields
      })
    },
    ...fields
  }
}

export function cancelOutcome(
  response:
    | { ok: true; result: AgentSessionMutationResult<AgentSessionCancelResult> }
    | { ok: false; error?: { code?: string } }
): 'accepted' | 'rejected' | 'unknown' {
  if (!response.ok) {
    const code = response.error?.code
    return code !== undefined && CANCEL_REJECTED_RPC_CODES.has(code) ? 'rejected' : 'unknown'
  }
  const { result } = response
  if (result.ok) {
    return result.value?.cancelled === true ? 'accepted' : 'unknown'
  }
  return result.refusal.code === 'agent_session_operation_unknown' ? 'unknown' : 'rejected'
}
