import { type AgentSnapshot, needYouKindLabel } from './agent-awareness/agent-awareness-types'
import { countAgentAttention, sortAgentSnapshots } from './agent-awareness/agent-signal-normalizer'
import { abbreviateWorkspacePath } from './workspace-path-format'

export type NativeReminderHighlight = {
  key: string
  backend: string
  hostId: string
  hostName: string
  targetId: string
  badge: string
  headline: string
  detail: string
  tone: 'needs_you' | 'error' | 'working' | 'done' | 'idle'
}

export type NativeReminderSummary = {
  hasActionable: boolean
  needsYouCount: number
  workingCount: number
  errorCount: number
  capsuleTitle: string
  capsuleSubtitle: string
  primary: NativeReminderHighlight | null
  highlights: NativeReminderHighlight[]
}

function summarizeWorkspace(path: string, worktree: string): string {
  if (worktree.trim().length > 0) {
    return worktree.trim()
  }
  const abbr = abbreviateWorkspacePath(path)
  if (abbr.length === 0) {
    return ''
  }
  const parts = abbr.split(/[\\/]/).filter((s: string) => s.length > 0)
  // oxlint-disable-next-line unicorn/prefer-at -- ArkTS target lib < ES2022 lacks Array.prototype.at()
  return parts.length > 0 ? parts[parts.length - 1] : abbr
}

/**
 * Pure protocol-agnostic reminder synthesizer powering HarmonyOS LiveView,
 * Form Widgets, and Local Notifications even with 0 Orca hosts paired.
 */
export function buildNativeReminderSummary(
  snapshots: readonly AgentSnapshot[],
  isZh: boolean,
  maxHighlights: number = 4
): NativeReminderSummary {
  const counts = countAgentAttention(snapshots)
  const ordered = sortAgentSnapshots(snapshots).filter(
    (s: AgentSnapshot) => !s.isBackgroundCli && !s.isFinished
  )
  const highlights: NativeReminderHighlight[] = []
  for (let i = 0; i < ordered.length && highlights.length < maxHighlights; i++) {
    const s = ordered[i]
    const ws = summarizeWorkspace(s.workspacePath, s.worktreeName)
    const badge =
      s.needYou !== null
        ? needYouKindLabel(s.needYou.kind, isZh)
        : s.state === 'working'
          ? isZh
            ? '运行中'
            : 'Working'
          : s.state === 'error'
            ? isZh
              ? '异常'
              : 'Error'
            : isZh
              ? '已完成'
              : 'Done'
    const headlineParts: string[] = [s.title || s.agentType || s.hostName || 'Agent']
    if (ws.length > 0 && !headlineParts[0].includes(ws)) {
      headlineParts.push(ws)
    }
    const detail = s.needYou?.prompt || s.preview || s.subtitle || s.hostName
    highlights.push({
      key: s.key,
      backend: s.backend,
      hostId: s.hostId,
      hostName: s.hostName,
      targetId: s.targetId,
      badge,
      headline: headlineParts.join(' · '),
      detail,
      tone: s.state
    })
  }
  const primary = highlights.length > 0 ? highlights[0] : null
  let capsuleTitle = isZh ? 'PodPilot 运行中' : 'PodPilot Active'
  let capsuleSubtitle = ''
  if (counts.needsYou > 0) {
    capsuleTitle = isZh ? `${counts.needsYou} 项需要你处理` : `${counts.needsYou} need you`
    capsuleSubtitle = primary ? `${primary.badge} · ${primary.headline}` : ''
  } else if (counts.error > 0) {
    capsuleTitle = isZh ? `${counts.error} 项异常` : `${counts.error} error`
    capsuleSubtitle = primary ? primary.headline : ''
  } else if (counts.working > 0) {
    capsuleTitle = isZh ? `${counts.working} 个 Agent 运行中` : `${counts.working} working`
    capsuleSubtitle = primary ? primary.headline : ''
  }
  return {
    hasActionable: counts.needsYou > 0 || counts.working > 0 || counts.error > 0,
    needsYouCount: counts.needsYou,
    workingCount: counts.working,
    errorCount: counts.error,
    capsuleTitle,
    capsuleSubtitle,
    primary,
    highlights
  }
}
