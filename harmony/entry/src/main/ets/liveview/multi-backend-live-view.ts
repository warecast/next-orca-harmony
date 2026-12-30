import type { UnifiedInboxItem } from '../application/unified-inbox'

export type ExternalLiveViewPhase = 'approval' | 'running' | 'error'

export type ExternalLiveViewCandidate = {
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
  isBot: boolean
  title: string
  phase: ExternalLiveViewPhase
}

function backendDisplayLabel(backend: string): string {
  const normalized = backend.trim().toLowerCase()
  if (normalized === 'herdr') {
    return 'Herdr'
  }
  if (normalized === 'tmux') {
    return 'tmux'
  }
  if (normalized === 'ssh') {
    return 'SSH'
  }
  return backend.trim() || 'Agent'
}

/**
 * Projects active or errored UnifiedInboxItem records from non-Orca backends
 * into LiveView candidates. Idle and completed items are excluded.
 */
export function projectUnifiedItemsToLiveViewCandidates(
  items: UnifiedInboxItem[]
): ExternalLiveViewCandidate[] {
  const out: ExternalLiveViewCandidate[] = []
  for (let i = 0; i < items.length; i++) {
    const item = items[i]
    let priority = -1
    let phase: ExternalLiveViewPhase = 'running'
    if (item.attention === 'needs_you') {
      priority = 0
      phase = 'approval'
    } else if (item.attention === 'working') {
      priority = 1
      phase = 'running'
    } else if (item.attention === 'error') {
      priority = 2
      phase = 'error'
    } else {
      continue
    }
    const label = backendDisplayLabel(item.backend)
    out.push({
      key: item.key,
      backend: item.backend,
      priority,
      activityAt: item.activityAt,
      hostId: item.hostId,
      hostName: item.hostName,
      worktreeId: item.workspace,
      paneKey: item.terminalAddress || item.pane,
      agentName: label,
      agentType: item.agentType || label,
      cwd: item.cwd || item.subtitle || '',
      detail: item.preview || '',
      worktree: item.worktree || '',
      pr: item.prNumber || '',
      isBot: false,
      title: item.title || item.hostName || label,
      phase
    })
  }
  return out
}

/**
 * Deduplicates Orca and external backend LiveView candidates by key, sorting by
 * priority ascending (approval < running < error < completed) then activityAt desc.
 */
export function mergeLiveViewCandidates<
  T extends { key: string; priority: number; activityAt: number }
>(orcaCandidates: T[], externalCandidates: T[]): T[] {
  const seen = new Set<string>()
  const merged: T[] = []
  for (let i = 0; i < orcaCandidates.length; i++) {
    const item = orcaCandidates[i]
    if (!seen.has(item.key)) {
      seen.add(item.key)
      merged.push(item)
    }
  }
  for (let i = 0; i < externalCandidates.length; i++) {
    const item = externalCandidates[i]
    if (!seen.has(item.key)) {
      seen.add(item.key)
      merged.push(item)
    }
  }
  merged.sort((a: T, b: T) => {
    if (a.priority !== b.priority) {
      return a.priority - b.priority
    }
    return b.activityAt - a.activityAt
  })
  return merged
}
