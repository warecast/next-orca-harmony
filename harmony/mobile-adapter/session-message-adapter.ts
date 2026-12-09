import type {
  AgentSessionMutationResult,
  AgentSessionSendResult
} from '../../src/shared/agent-session/agent-session-wire'
import {
  AGENT_SESSION_ATTACHMENT_MAX_BYTES,
  agentSessionAttachmentAppends,
  base64DecodedByteLength
} from '../../src/shared/agent-session/agent-session-attachments'
import { createStructuredAgentSessionOperationId } from '../../src/shared/agent-session/lifecycle/operations/structured-agent-session-mutation'
import {
  type StructuredAgentSessionAttachment,
  structuredAgentSessionMessageSendMutation,
  structuredAgentSessionSendBody
} from '../../src/shared/agent-session/requests/structured-agent-session-send-mutation'
import { structuredAgentSessionSendEvidence } from '../../src/shared/agent-session/requests/structured-agent-session-send-evidence'

export { AGENT_SESSION_ATTACHMENT_MAX_BYTES, base64DecodedByteLength }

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
  attachments?: { path: string; previewUri: string }[]
) {
  const refs: StructuredAgentSessionAttachment[] = (attachments ?? []).map((item) => ({
    path: item.path,
    previewUri: item.previewUri
  }))
  return structuredAgentSessionMessageSendMutation({
    sessionId,
    expectedRuntimeFence: fence,
    clientOperationId: createStructuredAgentSessionOperationId(() => uuid),
    body: structuredAgentSessionSendBody(text, refs)
  })
}

export function messageOutcome(
  response:
    | { ok: true; result: AgentSessionMutationResult<AgentSessionSendResult> }
    | { ok: false; error?: { code?: string } }
) {
  const evidence = structuredAgentSessionSendEvidence(
    response.ok
      ? { kind: 'result', result: response.result }
      : { kind: 'thrown', rpcCode: response.error?.code, error: response.error }
  )
  return evidence.kind === 'recorded'
    ? 'accepted'
    : evidence.kind === 'not-recorded'
      ? 'rejected'
      : 'unknown'
}
