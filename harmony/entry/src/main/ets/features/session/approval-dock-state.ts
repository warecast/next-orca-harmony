export type ApprovalDockDisplayMode = 'hidden' | 'full' | 'compactDock'

export type ApprovalDockStateInput = {
  readOnlyOffline: boolean
  approvalCount: number
  questionCount: number
  pairedAskCount: number
  hasUsageLimit: boolean
  followChat: boolean
  dockForceExpanded: boolean
  keyboardVisible: boolean
}

export function totalPendingInteractiveCount(input: ApprovalDockStateInput): number {
  return (
    Math.max(0, input.approvalCount) +
    Math.max(0, input.questionCount) +
    Math.max(0, input.pairedAskCount)
  )
}

/**
 * Decides how pending approval/question cards should appear above RichComposer:
 * - 'hidden': nothing pending or session is offline read-only.
 * - 'compactDock': user scrolled up to read earlier context (!followChat) without explicitly
 *   expanding the full card, so a single <=48vp approval bar docks above RichComposer instead
 *   of eating up to 60% of the viewport.
 * - 'full': user is at the bottom (followChat) or explicitly expanded the dock bar.
 */
export function resolveApprovalDockMode(input: ApprovalDockStateInput): ApprovalDockDisplayMode {
  if (input.readOnlyOffline) {
    return 'hidden'
  }
  const pendingCount = totalPendingInteractiveCount(input)
  if (pendingCount === 0 && !input.hasUsageLimit) {
    return 'hidden'
  }
  if (!input.followChat && !input.dockForceExpanded && pendingCount > 0) {
    return 'compactDock'
  }
  if (input.keyboardVisible && !input.dockForceExpanded && !input.followChat && pendingCount > 0) {
    return 'compactDock'
  }
  return 'full'
}
