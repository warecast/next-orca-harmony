export type LiveViewCardDensity = 'single' | 'miniCards' | 'twoLine' | 'compactOneLine'

export type LiveViewVisualMode = 'large' | 'small'

export type LiveViewPhaseKind = 'running' | 'approval' | 'completed' | 'error'

export type LiveViewRowBrief = {
  p: string
}

export type LiveViewHeaderCounts = {
  approvalCount: number
  runningCount: number
  errorCount: number
  completedCount: number
  unfinishedCount: number
  totalCount: number
}

export type LiveViewExpandedLabels = {
  done: string
  unfinished: string
  approval: string
  running: string
  error: string
}

export type LiveViewOverflowBreakdown = {
  hiddenCompleted: number
  hiddenUnfinished: number
  totalHidden: number
}

export const LIVE_VIEW_DOT_APPROVAL = 'live_view_dot_approval.png'
export const LIVE_VIEW_DOT_RUNNING = 'live_view_dot_running.png'
export const LIVE_VIEW_DOT_DONE = 'live_view_dot_done.png'
export const LIVE_VIEW_DOT_ERROR = 'live_view_dot_error.png'

/**
 * Adaptive vertical density budget for LiveViewCardPage:
 * - 1 session -> rich single-session card (title + status detail + optional progress)
 * - 2 sessions -> two-line rows (title + agent/host subtitle) when height >= 68vp
 * - 3+ sessions -> compact single-line rows (up to 3 rows + overflow pill)
 */
export function resolveLiveViewVisualMode(availableHeightVp: number): LiveViewVisualMode {
  return availableHeightVp > 0 && availableHeightVp < 42 ? 'small' : 'large'
}

export function computeAttentionCount(counts: LiveViewHeaderCounts): number {
  return Math.max(0, counts.approvalCount + counts.errorCount)
}

export function formatHostSummary(hostNames: readonly string[], fallback: string = ''): string {
  const unique: string[] = []
  const seen = new Set<string>()
  for (let i = 0; i < hostNames.length; i++) {
    const clean = hostNames[i].trim()
    if (!clean) {
      continue
    }
    const key = clean.toLowerCase()
    if (!seen.has(key)) {
      seen.add(key)
      unique.push(clean)
    }
  }
  if (unique.length === 0) {
    return fallback.trim()
  }
  if (unique.length === 1) {
    return unique[0]
  }
  return `${unique[0]} +${unique.length - 1}`
}

export function extractHostInitial(hostName: string): string {
  const trimmed = hostName.trim()
  if (trimmed.length === 0) {
    return 'P'
  }
  const match = /[A-Za-z0-9\u4e00-\u9fff]/.exec(trimmed)
  if (!match) {
    return 'P'
  }
  return match[0].toUpperCase()
}

export function formatLiveViewOverflowSummary(
  overflow: LiveViewOverflowBreakdown,
  _counts: LiveViewHeaderCounts,
  labels: LiveViewExpandedLabels
): string {
  if (overflow.totalHidden <= 0) {
    return ''
  }
  const parts: string[] = []
  if (overflow.hiddenUnfinished > 0) {
    parts.push(`${labels.unfinished} +${overflow.hiddenUnfinished}`)
  }
  if (overflow.hiddenCompleted > 0) {
    parts.push(`${labels.done} +${overflow.hiddenCompleted}`)
  }
  return parts.join(' · ')
}

export function resolveLiveViewCardDensity(
  sessionCount: number,
  availableHeightVp: number,
  availableWidthVp: number = 0
): LiveViewCardDensity {
  if (sessionCount <= 1) {
    return 'single'
  }
  if (
    sessionCount >= 2 &&
    availableWidthVp >= 240 &&
    (availableHeightVp <= 0 || availableHeightVp >= 58)
  ) {
    return 'miniCards'
  }
  if (sessionCount === 2 && (availableHeightVp <= 0 || availableHeightVp >= 68)) {
    return 'twoLine'
  }
  return 'compactOneLine'
}

export function resolveLiveViewMaxRows(
  density: LiveViewCardDensity,
  availableHeightVp: number
): number {
  if (density === 'single') {
    return 1
  }
  if (density === 'miniCards') {
    return 2
  }
  if (density === 'twoLine') {
    return 2
  }
  return availableHeightVp > 0 && availableHeightVp < 52 ? 2 : 3
}

export function computeLiveViewOverflowBreakdown(
  visibleRows: LiveViewRowBrief[],
  counts: LiveViewHeaderCounts
): LiveViewOverflowBreakdown {
  let shownCompleted = 0
  let shownUnfinished = 0
  for (let i = 0; i < visibleRows.length; i++) {
    if (visibleRows[i].p === 'completed') {
      shownCompleted++
    } else {
      shownUnfinished++
    }
  }
  const hiddenCompleted = Math.max(0, counts.completedCount - shownCompleted)
  const hiddenUnfinished = Math.max(0, counts.unfinishedCount - shownUnfinished)
  return {
    hiddenCompleted,
    hiddenUnfinished,
    totalHidden: hiddenCompleted + hiddenUnfinished
  }
}

export function computeLiveViewHeaderCounts(
  rows: LiveViewRowBrief[],
  fallbackPhase: string,
  totalCount: number
): LiveViewHeaderCounts {
  let approvalCount = 0
  let runningCount = 0
  let errorCount = 0
  let completedCount = 0

  if (rows.length > 0) {
    for (let i = 0; i < rows.length; i++) {
      const phase = rows[i].p
      if (phase === 'approval') {
        approvalCount++
      } else if (phase === 'running') {
        runningCount++
      } else if (phase === 'error') {
        errorCount++
      } else if (phase === 'completed') {
        completedCount++
      }
    }
    const remainder = Math.max(0, totalCount - rows.length)
    if (remainder > 0) {
      if (fallbackPhase === 'completed') {
        completedCount += remainder
      } else if (fallbackPhase === 'error') {
        errorCount += remainder
      } else {
        runningCount += remainder
      }
    }
  } else {
    const count = totalCount > 0 ? totalCount : 1
    if (fallbackPhase === 'approval') {
      approvalCount = count
    } else if (fallbackPhase === 'running') {
      runningCount = count
    } else if (fallbackPhase === 'error') {
      errorCount = count
    } else if (fallbackPhase === 'completed') {
      completedCount = count
    }
  }

  const unfinishedCount = approvalCount + runningCount + errorCount
  return {
    approvalCount,
    runningCount,
    errorCount,
    completedCount,
    unfinishedCount,
    totalCount: Math.max(unfinishedCount + completedCount, totalCount > 0 ? totalCount : 1)
  }
}

/**
 * Heeler-inspired minimal capsule numeric count paired with a colored status dot tailIcon.
 * Displays active/unfinished count while work is in progress, or completed count once done.
 */
export function formatLiveViewCapsuleTitle(counts: LiveViewHeaderCounts): string {
  if (counts.completedCount > 0 && counts.unfinishedCount > 0) {
    return `✓${counts.completedCount} ○${counts.unfinishedCount}`
  }
  if (counts.approvalCount > 0) {
    return `!${counts.unfinishedCount}`
  }
  if (counts.unfinishedCount > 0) {
    return `○${counts.unfinishedCount}`
  }
  if (counts.completedCount > 0) {
    return `✓${counts.completedCount}`
  }
  return String(Math.max(1, counts.totalCount))
}

export function resolveLiveViewCapsuleDotAsset(
  counts: LiveViewHeaderCounts,
  fallbackPhase: string
): string {
  if (counts.approvalCount > 0) {
    return LIVE_VIEW_DOT_APPROVAL
  }
  if (counts.errorCount > 0) {
    return LIVE_VIEW_DOT_ERROR
  }
  if (counts.runningCount > 0) {
    return LIVE_VIEW_DOT_RUNNING
  }
  if (counts.completedCount > 0) {
    return LIVE_VIEW_DOT_DONE
  }
  if (fallbackPhase === 'approval') {
    return LIVE_VIEW_DOT_APPROVAL
  }
  if (fallbackPhase === 'error') {
    return LIVE_VIEW_DOT_ERROR
  }
  if (fallbackPhase === 'completed') {
    return LIVE_VIEW_DOT_DONE
  }
  return LIVE_VIEW_DOT_RUNNING
}

/**
 * Label-first expanded card summary header, e.g. "完成 2 · 未完成 2", "完成 1", "未完成 2".
 */
export function formatLiveViewExpandedTitle(
  counts: LiveViewHeaderCounts,
  labels: LiveViewExpandedLabels
): string {
  const parts: string[] = []
  if (counts.completedCount > 0) {
    parts.push(`${labels.done} ${counts.completedCount}`)
  }
  if (counts.unfinishedCount > 0) {
    parts.push(`${labels.unfinished} ${counts.unfinishedCount}`)
  }
  if (parts.length > 0) {
    return parts.join(' · ')
  }
  return `${labels.unfinished} ${Math.max(1, counts.totalCount)}`
}

/**
 * Breakdown subtitle for the expanded Live View header without duplicating Row 1's session title.
 */
export function formatLiveViewExpandedSubtitle(
  counts: LiveViewHeaderCounts,
  labels: LiveViewExpandedLabels,
  hostName?: string
): string {
  const trimmedHost = (hostName || '').trim()
  if (counts.unfinishedCount === 1 && counts.completedCount === 0) {
    const singleLabel =
      counts.approvalCount > 0
        ? labels.approval
        : counts.errorCount > 0
          ? labels.error
          : labels.running
    return trimmedHost.length > 0 ? `${singleLabel} · ${trimmedHost}` : singleLabel
  }

  const parts: string[] = []
  if (counts.approvalCount > 0) {
    parts.push(`${labels.approval} ${counts.approvalCount}`)
  }
  if (counts.runningCount > 0) {
    parts.push(`${labels.running} ${counts.runningCount}`)
  }
  if (counts.errorCount > 0) {
    parts.push(`${labels.error} ${counts.errorCount}`)
  }
  if (parts.length > 0) {
    return parts.join(' · ')
  }
  return trimmedHost.length > 0 ? `${labels.done} · ${trimmedHost}` : labels.done
}
