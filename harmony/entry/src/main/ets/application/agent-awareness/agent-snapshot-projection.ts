import type { UnifiedInboxItem } from '../unified-inbox'
import {
  type AgentAttentionCounts,
  type AgentSignalSource,
  type AgentSnapshot,
  attentionStateRank,
  type NeedYouAction
} from './agent-awareness-types'
import { classifyNeedYouKind, detectAgentTypeFromText } from './agent-signal-normalizer'

export function fromUnifiedInboxItem(
  item: UnifiedInboxItem,
  supportsDirectSubmit: boolean = false
): AgentSnapshot {
  const canSubmit = supportsDirectSubmit && item.orcaFeedId.length > 0
  let needYou: NeedYouAction | null = null
  if (item.attention === 'needs_you' || item.attention === 'error') {
    const kind = classifyNeedYouKind(item.blockedKind, `${item.title} ${item.preview}`)
    needYou = {
      actionId:
        item.orcaFeedId || `${item.backend}:${item.hostId}:${item.terminalAddress || item.key}`,
      revision: Math.max(1, item.activityAt),
      kind,
      title: item.title,
      prompt: item.preview || item.subtitle,
      options: [],
      canSubmitDirectly: canSubmit,
      submitHint: canSubmit ? 'direct' : 'open_terminal'
    }
  }
  const source: AgentSignalSource =
    item.orcaFeedId.length > 0
      ? 'structured'
      : item.backend === 'herdr' || item.backend === 'rex'
        ? 'osc7501'
        : 'osc_title'
  return {
    key: item.key,
    backend: item.backend,
    hostId: item.hostId,
    hostName: item.hostName,
    targetId: item.terminalAddress || item.pane || item.workspace || item.key,
    title: item.title,
    subtitle: item.subtitle,
    preview: item.preview,
    agentType: item.agentType || detectAgentTypeFromText(`${item.title} ${item.subtitle}`),
    state: item.attention,
    needYou,
    workspacePath: item.cwd || item.workspace || '',
    worktreeName: item.worktree || '',
    branchName: '',
    prNumber: item.prNumber || '',
    diffCount: item.diffCount ?? 0,
    activityAt: item.activityAt,
    isFinished: item.isFinished,
    isBackgroundCli: item.isBackgroundCli === true,
    source
  }
}

export function sortAgentSnapshots(items: readonly AgentSnapshot[]): AgentSnapshot[] {
  const copy = items.slice()
  copy.sort((a: AgentSnapshot, b: AgentSnapshot): number => {
    const rankDiff = attentionStateRank(a.state) - attentionStateRank(b.state)
    if (rankDiff !== 0) {
      return rankDiff
    }
    if (b.activityAt !== a.activityAt) {
      return b.activityAt - a.activityAt
    }
    return a.key < b.key ? -1 : a.key > b.key ? 1 : 0
  })
  return copy
}

export function countAgentAttention(items: readonly AgentSnapshot[]): AgentAttentionCounts {
  let needsYou = 0
  let working = 0
  let error = 0
  let done = 0
  let totalActive = 0
  for (let i = 0; i < items.length; i++) {
    const item = items[i]
    if (item.isBackgroundCli) {
      continue
    }
    if (!item.isFinished) {
      totalActive += 1
    }
    if (item.state === 'needs_you') {
      needsYou += 1
    } else if (item.state === 'working') {
      working += 1
    } else if (item.state === 'error') {
      error += 1
    } else if (item.state === 'done' && !item.isFinished) {
      done += 1
    }
  }
  return { needsYou, working, error, done, totalActive }
}
