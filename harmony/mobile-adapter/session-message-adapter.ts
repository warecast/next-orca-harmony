import type {
  AgentSessionMutationResult,
  AgentSessionSendResult
} from '../../src/shared/agent-session/agent-session-wire'
import { createStructuredAgentSessionOperationId } from '../../src/shared/agent-session/lifecycle/operations/structured-agent-session-mutation'
import {
  structuredAgentSessionMessageSendMutation,
  structuredAgentSessionSendBody
} from '../../src/shared/agent-session/requests/structured-agent-session-send-mutation'
import { structuredAgentSessionSendEvidence } from '../../src/shared/agent-session/requests/structured-agent-session-send-evidence'

export function messageRequest(sessionId: string, fence: number, text: string, uuid: string) {
  return structuredAgentSessionMessageSendMutation({
    sessionId,
    expectedRuntimeFence: fence,
    clientOperationId: createStructuredAgentSessionOperationId(() => uuid),
    body: structuredAgentSessionSendBody(text, [])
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
