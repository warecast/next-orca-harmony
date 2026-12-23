export const MOBILE_TASKS_CAPABILITY: string
export type TaskProviderId = 'github' | 'gitlab' | 'linear' | 'jira'
export type TaskViewPresetId = 'issues' | 'my_issues' | 'prs' | 'my_prs' | 'review_requested'
export type TaskItemProvider = 'github' | 'gitlab' | 'gitlabTodo' | 'linear' | 'jira'
export type TaskLinearWorkspace = { id: string; name: string }
export type TaskJiraSite = { id: string; name: string; siteUrl: string }
export type TaskHydrationSettings = {
  visibleProviders: TaskProviderId[]
  gitlabInstalled: boolean
  linearConnected: boolean
  linearWorkspaces: TaskLinearWorkspace[]
  jiraConnected: boolean
  jiraSites: TaskJiraSite[]
  defaultProvider: TaskProviderId
  defaultPreset: TaskViewPresetId
  defaultKind?: 'issues' | 'prs'
  defaultLinearFilter?: string
  defaultJiraFilter?: string
  defaultRepoSelection: string[]
  selectedLinearWorkspaceId: string
  selectedJiraSiteId: string
  githubQuery: string
  linearQuery: string
  jiraQuery: string
  defaultTuiAgent: string
}
export type TaskItemEntry = {
  key: string
  provider: TaskItemProvider
  itemId: string
  itemType: string
  number: number
  identifier: string
  title: string
  subtitle: string
  status: string
  statusColor: string
  state: string
  repoId: string
  repoName: string
  url: string
  labels: string[]
  priority: number
  assigneeName: string
  branchName: string
  workspaceId: string
  updatedAt: string
  age: string
}
export type TaskSectionGroup = {
  key: string
  label: string
  color: string
  items: TaskItemEntry[]
}
export type TaskCommentEntry = {
  id: string
  author: string
  body: string
  createdAt: string
  age: string
}
export type TaskItemDetail = {
  body: string
  labels: string[]
  assignees: string[]
  state: string
  url: string
  mergeable: string
  comments: TaskCommentEntry[]
}
export type TaskWorkspaceCreateArgs = {
  item: TaskItemEntry
  targetRepoId: string
  setupDecision?: 'run' | 'skip' | 'inherit'
  agent?: string
  workspaceName?: string
  note?: string
  baseBranch?: string
}
export function buildTaskWorkspaceCreateParams(args: TaskWorkspaceCreateArgs): object
export function getTaskPresetQuery(preset: TaskViewPresetId): string
export function isTaskViewPresetId(value: string): boolean
export function parseTaskHydrationSettings(
  settingsRaw: object,
  uiRaw: object,
  preflightRaw: object,
  linearRaw: object,
  jiraRaw: object
): TaskHydrationSettings
export function githubTaskItemsFromReply(
  repoId: string,
  repoName: string,
  raw: object
): TaskItemEntry[]
export function gitlabTaskItemsFromReply(
  repoId: string,
  repoName: string,
  raw: object
): TaskItemEntry[]
export function gitlabTodoItemsFromReply(raw: object): TaskItemEntry[]
export function linearTaskItemsFromReply(raw: object): TaskItemEntry[]
export function jiraTaskItemsFromReply(raw: object): TaskItemEntry[]
export type TaskRepoIdentity = {
  id: string
  executionHostId?: string
  isGit?: boolean
}
export type RecordedHostedSnapshotAction = 'keep' | 'invalidate' | 'reset'
export type TaskRepoSelectionDiff = {
  catalogChanged: boolean
  reposChanged: boolean
  droppedRepos: boolean
  widenedFromSelection: boolean
}
export function resolveHostedTaskSourceSignature(
  repos: TaskRepoIdentity[],
  selectedRepoIds: string[]
): string
export function hasDroppedHostedRepo(previousSignature: string, nextSignature: string): boolean
export function classifyRecordedHostedRepoChange(
  recordedSignature: string,
  nextRepos: TaskRepoIdentity[],
  selectedRepoIds: string[]
): RecordedHostedSnapshotAction
export function combineHostedSyncAction(
  recordedAction: RecordedHostedSnapshotAction,
  inFlightAction: RecordedHostedSnapshotAction
): RecordedHostedSnapshotAction
export function sortTaskItems(
  items: TaskItemEntry[],
  sortBy: 'updated' | 'repository'
): TaskItemEntry[]
export function diffTaskRepoSelection(
  previousRepos: TaskRepoIdentity[],
  nextRepos: TaskRepoIdentity[],
  selectedRepoIds: string[]
): TaskRepoSelectionDiff
export function mergeTaskItemsByKey(
  existing: TaskItemEntry[],
  incoming: TaskItemEntry[]
): TaskItemEntry[]
export function groupLinearTaskItems(
  items: TaskItemEntry[],
  groupBy: string,
  orderBy: string
): TaskSectionGroup[]
export function parseTaskDetailFromReply(
  provider: string,
  raw: object,
  commentsRaw?: object
): TaskItemDetail
