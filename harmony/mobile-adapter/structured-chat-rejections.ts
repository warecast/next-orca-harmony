import { isAgentSessionContextClear } from '../../src/shared/agent-session/conversation-context/agent-session-context-clear'
import { agentSessionVisibleFailureFacts } from '../../src/shared/agent-session/failures/agent-session-visible-failures'
import type { AgentSessionRefusalReference } from '../../src/shared/agent-session/failures/agent-session-wire-refusals'
import { structuredAgentSessionRecordedRejectionParts } from '../../src/shared/agent-session/failures/structured-agent-session-rejection-words'
import { agentJournalSubmissionKey } from '../../src/shared/agent-session/journal/agent-session-journal-item-key'
import type {
  AgentJournalRenderItem,
  AgentJournalSubmission
} from '../../src/shared/agent-session/journal/agent-session-journal-types'
import {
  structuredAgentSessionCommandItemIds,
  structuredAgentSessionRejectedShownInPlace
} from '../../src/shared/agent-session/view/structured-agent-session-message-projection'
import { translate } from '../../mobile/src/i18n/mobile-i18n'
import { mobileAgentSessionWriteNoticeText } from '../../mobile/src/session/native-chat/agent-session/agent-session-write-notice-copy'
import { agentSessionReadFailureRefusal } from '../../mobile/src/session/native-chat/agent-session/mobile-structured-agent-session-rpc'

export type MobileStructuredRejectedSubmission = {
  clientMessageId: string
  itemId: string
  reason: string
  resolvedAt: number
}

export function isPermanentReadRefusal(refusal: AgentSessionRefusalReference | undefined): boolean {
  const reason = refusal?.details?.reason
  return (
    (refusal?.code === 'structured_agent_session_unsupported' &&
      (reason === undefined ||
        reason === 'clientCapabilityMissing' ||
        reason === 'hostDisabled' ||
        reason === 'hostUnsupported')) ||
    (refusal?.code === 'agent_session_identity_required' && reason === 'recordMissing') ||
    (refusal?.code === 'agent_session_journal_unreadable' &&
      (reason === 'journalCorrupt' || reason === 'journalWrittenByNewerOrca'))
  )
}

export function describeStructuredReadError(error: unknown): string {
  const refusal = agentSessionReadFailureRefusal(error)
  const parts: string[] = []
  if (refusal) {
    parts.push(`refusalCode=${refusal.code}`)
    if (refusal.details?.reason) {
      parts.push(`reason=${refusal.details.reason}`)
    }
  }
  if (error && typeof error === 'object') {
    const code = 'code' in error && typeof error.code === 'string' ? error.code : ''
    const message = 'message' in error && typeof error.message === 'string' ? error.message : ''
    if (code) {
      parts.push(`${error instanceof Error ? 'rpcCode' : 'code'}=${code}`)
    }
    if (message) {
      parts.push(`message=${message}`)
    }
  } else if (error !== undefined) {
    parts.push(`raw=${String(error)}`)
  }
  return parts.join(' ') || 'unknown'
}

export function projectRejectedSubmissions(
  visibleItems: readonly AgentJournalRenderItem[],
  submissions: readonly AgentJournalSubmission[]
): MobileStructuredRejectedSubmission[] {
  const clearSequences = visibleItems
    .filter((item) => isAgentSessionContextClear(item.body))
    .map((item) => item.sequence)
  const { shown: rejectedInPlace } = structuredAgentSessionRejectedShownInPlace(
    submissions,
    structuredAgentSessionCommandItemIds(visibleItems),
    clearSequences
  )
  const visibleFailures = agentSessionVisibleFailureFacts(visibleItems)
  const rejectedSubmissions: MobileStructuredRejectedSubmission[] = []
  for (const submission of submissions) {
    const itemId = agentJournalSubmissionKey(submission.clientMessageId)
    if (!rejectedInPlace.has(itemId)) {
      continue
    }
    const notice = mobileAgentSessionWriteNoticeText(
      structuredAgentSessionRecordedRejectionParts(submission, {}, visibleFailures),
      translate
    )
    rejectedSubmissions.push({
      clientMessageId: submission.clientMessageId,
      itemId,
      reason: notice || submission.reason || '',
      resolvedAt: submission.resolvedAt ?? submission.submittedAt
    })
  }
  return rejectedSubmissions
}
