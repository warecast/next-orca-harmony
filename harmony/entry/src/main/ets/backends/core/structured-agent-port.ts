import type { UnifiedAttentionBucket } from '../../application/unified-inbox'

/**
 * Protocol-agnostic structured agent chat & permission port aligned with
 * Agent Client Protocol (ACP) semantics (session/prompt, session/update,
 * session/request_permission). Zero Orca or concrete backend imports.
 */
export type StructuredAgentUpdateKind =
  | 'user_message_chunk'
  | 'agent_message_chunk'
  | 'agent_thought_chunk'
  | 'tool_call'
  | 'state_update'

export type StructuredPermissionOption = {
  id: string
  label: string
  kind: 'allow_once' | 'allow_always' | 'deny' | 'custom'
}

export type StructuredPermissionRequest = {
  requestId: string
  backend: string
  sessionId: string
  title: string
  detail: string
  options: StructuredPermissionOption[]
  observedAt: number
}

export type StructuredPermissionDecision = {
  requestId: string
  optionId: string
}

export type StructuredAgentEvent = {
  backend: string
  sessionId: string
  kind: StructuredAgentUpdateKind
  text: string
  toolCallId?: string
  state?: 'idle' | 'working' | 'blocked' | 'done' | 'error'
  observedAt: number
}

export type StructuredAgentPort = {
  readonly backend: string
  promptSession: (sessionId: string, text: string) => Promise<void>
  respondPermission: (sessionId: string, decision: StructuredPermissionDecision) => Promise<void>
  cancelTurn?: (sessionId: string) => Promise<void>
}

export function normalizeStructuredPermissionRequest(
  backend: string,
  sessionId: string,
  requestId: string,
  title: string,
  detail: string,
  options: StructuredPermissionOption[],
  observedAt: number
): StructuredPermissionRequest | null {
  const cleanReq = requestId.trim()
  const cleanSession = sessionId.trim()
  if (cleanReq.length === 0 || cleanSession.length === 0) {
    return null
  }
  const cleanOptions: StructuredPermissionOption[] = []
  for (let i = 0; i < options.length; i++) {
    const opt = options[i]
    const id = opt.id.trim()
    const label = opt.label.trim()
    if (id.length === 0 || label.length === 0) {
      continue
    }
    cleanOptions.push({ id, label, kind: opt.kind })
  }
  return {
    requestId: cleanReq,
    backend: backend.trim(),
    sessionId: cleanSession,
    title: title.trim() || 'Permission required',
    detail: detail.trim(),
    options: cleanOptions,
    observedAt
  }
}

export function mapStructuredEventToAttention(event: StructuredAgentEvent): UnifiedAttentionBucket {
  if (event.kind === 'state_update' && event.state) {
    if (event.state === 'blocked') {
      return 'needs_you'
    }
    if (event.state === 'working') {
      return 'working'
    }
    if (event.state === 'error') {
      return 'error'
    }
    if (event.state === 'done') {
      return 'done'
    }
    return 'idle'
  }
  if (
    event.kind === 'agent_message_chunk' ||
    event.kind === 'agent_thought_chunk' ||
    event.kind === 'tool_call'
  ) {
    return 'working'
  }
  return 'idle'
}
