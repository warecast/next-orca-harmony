import {
  mergeLiveViewCandidates,
  projectUnifiedItemsToLiveViewCandidates,
  type ExternalLiveViewCandidate
} from '../liveview/multi-backend-live-view'
import type { UnifiedInboxItem } from './unified-inbox'

export type LiveViewCandidateRecord = {
  key: string
  backend: string
  priority: number
  activityAt: number
  hostId: string
  hostName: string
  worktreeId: string
  paneKey: string
  agentName: string
  agentType: string
  cwd?: string
  detail?: string
  worktree?: string
  pr?: string
  botId?: string
  botMascot?: string
  isBot: boolean
  title: string
  phase: 'approval' | 'running' | 'error' | 'completed'
  startedAtMs: number
}

export type UnifiedLiveViewSelection = {
  primary: LiveViewCandidateRecord
  sessions: LiveViewCandidateRecord[]
  totalSessionCount: number
}

/**
 * Protocol-agnostic LiveView candidate selector shared across Orca and external
 * backends (Herdr, tmux, SSH). Returns null when no active approval/running item exists.
 */
export function selectUnifiedLiveViewSnapshot(
  orcaCandidates: LiveViewCandidateRecord[],
  externalItems: UnifiedInboxItem[],
  recentCompleted: LiveViewCandidateRecord[],
  nowMs: number,
  maxSessions: number = 16,
  keepRecentCompleted: boolean = false
): UnifiedLiveViewSelection | null {
  const projected: ExternalLiveViewCandidate[] =
    projectUnifiedItemsToLiveViewCandidates(externalItems)
  const externalRecords: LiveViewCandidateRecord[] = []
  for (let i = 0; i < projected.length; i++) {
    const ext = projected[i]
    externalRecords.push({
      key: ext.key,
      backend: ext.backend,
      priority: ext.priority,
      activityAt: ext.activityAt,
      hostId: ext.hostId,
      hostName: ext.hostName,
      worktreeId: ext.worktreeId,
      paneKey: ext.paneKey,
      agentName: ext.agentName,
      agentType: ext.agentType,
      cwd: ext.cwd,
      detail: ext.detail,
      worktree: ext.worktree,
      pr: ext.pr,
      isBot: ext.isBot,
      title: ext.title,
      phase: ext.phase,
      startedAtMs: ext.activityAt > 0 ? ext.activityAt : nowMs
    })
  }
  const merged = mergeLiveViewCandidates(orcaCandidates, externalRecords)
  const hasActiveWork = merged.some(
    (item: LiveViewCandidateRecord) => item.phase === 'approval' || item.phase === 'running'
  )
  if (!hasActiveWork || merged.length === 0) {
    if (keepRecentCompleted && recentCompleted.length > 0) {
      const sortedDone = mergeLiveViewCandidates(recentCompleted, [])
      return {
        primary: sortedDone[0],
        sessions: sortedDone.slice(0, maxSessions),
        totalSessionCount: sortedDone.length
      }
    }
    return null
  }
  const finalCandidates = mergeLiveViewCandidates(merged, recentCompleted)
  return {
    primary: finalCandidates[0],
    sessions: finalCandidates.slice(0, maxSessions),
    totalSessionCount: finalCandidates.length
  }
}
