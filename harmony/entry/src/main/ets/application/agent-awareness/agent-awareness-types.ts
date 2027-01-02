export type AgentAttentionState = 'needs_you' | 'working' | 'error' | 'done' | 'idle'

export type NeedYouKind = 'permission' | 'question' | 'input' | 'auth' | 'error' | 'general'

export type AgentSignalSource =
  | 'structured'
  | 'osc7501'
  | 'osc_notification'
  | 'osc_title'
  | 'heuristic'

export type NeedYouOption = {
  id: string
  label: string
  isPrimary?: boolean
  isDestructive?: boolean
}

export type NeedYouAction = {
  actionId: string
  revision: number
  kind: NeedYouKind
  title: string
  prompt: string
  options: NeedYouOption[]
  /**
   * True only when the underlying backend provides a verifiable structured
   * RPC receipt. Terminal-only protocols MUST keep this false and route to
   * the terminal + TUI quick action bar instead of guessing keystrokes.
   */
  canSubmitDirectly: boolean
  submitHint: string
}

export type AgentSnapshot = {
  key: string
  backend: string
  hostId: string
  hostName: string
  targetId: string
  title: string
  subtitle: string
  preview: string
  agentType: string
  state: AgentAttentionState
  needYou: NeedYouAction | null
  workspacePath: string
  worktreeName: string
  branchName: string
  prNumber: string
  diffCount: number
  activityAt: number
  isFinished: boolean
  isBackgroundCli: boolean
  source: AgentSignalSource
}

export type AgentAttentionCounts = {
  needsYou: number
  working: number
  error: number
  done: number
  totalActive: number
}

export function signalSourcePriority(source: AgentSignalSource): number {
  switch (source) {
    case 'structured':
      return 4
    case 'osc7501':
      return 3
    case 'osc_notification':
      return 2
    case 'osc_title':
      return 1
    case 'heuristic':
      return 0
  }
}

export function attentionStateRank(state: AgentAttentionState): number {
  switch (state) {
    case 'needs_you':
      return 0
    case 'error':
      return 1
    case 'working':
      return 2
    case 'done':
      return 3
    case 'idle':
      return 4
  }
}

export function needYouKindLabel(kind: NeedYouKind, isZh: boolean): string {
  switch (kind) {
    case 'permission':
      return isZh ? '待授权' : 'Permission'
    case 'question':
      return isZh ? '待回答' : 'Question'
    case 'input':
      return isZh ? '待补充' : 'Input needed'
    case 'auth':
      return isZh ? '待登录' : 'Auth required'
    case 'error':
      return isZh ? '需要排查' : 'Needs attention'
    case 'general':
      return isZh ? '待处理' : 'Needs you'
  }
}
