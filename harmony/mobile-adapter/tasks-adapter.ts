import { MOBILE_TASKS_CAPABILITY } from '../../mobile/src/tasks/screen-state/mobile-tasks-capability'
import {
  getTaskPresetQuery,
  isTaskViewPresetId
} from '../../src/shared/work-items/task-preset-query'
import {
  filterAvailableTaskProviders,
  normalizeVisibleTaskProviders,
  type TaskProvider
} from '../../src/shared/work-items/task-providers'
import {
  taskGitHubWorkItemListSchema,
  taskGitLabWorkItemListSchema,
  taskLinearIssueListSchema
} from '../../mobile/src/tasks/providers/task-source-search-reply-schema'
import { gitlabTodoListSchema } from '../../mobile/src/tasks/task-list/task-list-reply-schema'
import { jiraIssueListSchema } from '../../mobile/src/tasks/providers/jira/jira-reply-schema'
import { formatUpdatedAt } from '../../mobile/src/tasks/item-detail/mobile-tasks-item-mapping'
import {
  githubWorkItemDetailSchema,
  gitlabWorkItemDetailSchema
} from '../../mobile/src/tasks/item-detail/task-item-detail-reply-schema'
import { resolveHydratedTaskViewState } from '../../mobile/src/tasks/task-list/mobile-tasks-hydrated-view-state'
import { translate } from '../../mobile/src/i18n/mobile-i18n'

export { MOBILE_TASKS_CAPABILITY, getTaskPresetQuery, isTaskViewPresetId }

type TaskProviderKind = 'github' | 'gitlab' | 'gitlabTodo' | 'linear' | 'jira'
const rec = (v: unknown): Record<string, unknown> =>
  v && typeof v === 'object' ? (v as Record<string, unknown>) : {}
const rows = (v: unknown) => (Array.isArray(v) ? v.map(rec) : [])
const str = (v: unknown, fb = ''): string => (typeof v === 'string' ? v : fb)
const strArr = (v: unknown) =>
  Array.isArray(v) ? v.filter((x): x is string => typeof x === 'string') : []
const sub = (v: unknown, k: string) => rec(rec(v)[k] ?? v)
const HOSTED_STYLE: Record<string, [string, string]> = {
  merged: ['Merged', '#a371f7'],
  draft: ['Draft', '#3fb950'],
  closed: ['Closed', '#8b949e']
}
const TASK_DEF = {
  itemId: '',
  itemType: 'issue',
  number: 0,
  identifier: '',
  statusColor: '#58a6ff',
  state: 'open',
  repoId: '',
  repoName: '',
  url: '',
  labels: [] as string[],
  priority: 0,
  assigneeName: '',
  branchName: '',
  workspaceId: ''
}
type TaskCore = {
  key: string
  provider: TaskProviderKind
  title: string
  subtitle: string
  status: string
  updatedAt: string
}
const mk = (p: Partial<typeof TASK_DEF> & TaskCore) => ({
  ...TASK_DEF,
  ...p,
  age: p.updatedAt ? formatUpdatedAt(p.updatedAt) : ''
})
export type TaskItemEntry = ReturnType<typeof mk>

export function parseTaskHydrationSettings(
  settingsRaw: unknown,
  uiRaw: unknown,
  preflightRaw: unknown,
  linearRaw: unknown,
  jiraRaw: unknown
) {
  const s = sub(settingsRaw, 'settings')
  const resume = sub(sub(uiRaw, 'ui'), 'taskResumeState')
  const lin = rec(linearRaw)
  const jir = rec(jiraRaw)
  const gitlabInstalled = sub(preflightRaw, 'glab').installed === true
  const linearConnected = lin.connected === true
  const linearWorkspaces = rows(lin.workspaces)
    .filter((o) => !!str(o.id))
    .map((o) => ({
      id: str(o.id),
      name: str(o.organizationName) || str(o.displayName) || str(o.id)
    }))
  const jiraSites = rows(jir.sites)
    .filter((o) => !!str(o.id))
    .map((o) => ({ id: str(o.id), name: str(o.displayName), siteUrl: str(o.siteUrl) }))
  const pref = normalizeVisibleTaskProviders(
    Array.isArray(s.visibleTaskProviders) ? (s.visibleTaskProviders as TaskProvider[]) : undefined
  )
  const avail = filterAvailableTaskProviders(pref, { gitlabInstalled, linearConnected })
  const visibleProviders =
    pref.includes('linear') && !avail.includes('linear') ? [...avail, 'linear' as const] : avail
  const hydratedView = resolveHydratedTaskViewState({
    settings: s,
    resume,
    requestedTaskSource: undefined,
    visibleProviders
  })
  return {
    visibleProviders,
    gitlabInstalled,
    linearConnected,
    linearWorkspaces,
    jiraConnected: jir.connected === true,
    jiraSites,
    defaultProvider: hydratedView.provider,
    defaultPreset: hydratedView.githubPreset,
    defaultKind: hydratedView.githubKind,
    defaultLinearFilter: hydratedView.linearFilter,
    defaultJiraFilter: hydratedView.jiraFilter,
    defaultRepoSelection: strArr(s.defaultRepoSelection),
    selectedLinearWorkspaceId:
      str(lin.selectedWorkspaceId) || str(lin.activeWorkspaceId) || linearWorkspaces[0]?.id || '',
    selectedJiraSiteId: str(jir.selectedSiteId) || str(jir.activeSiteId) || 'all',
    githubQuery: hydratedView.query || str(resume.githubItemsQuery),
    linearQuery: str(resume.linearQuery),
    jiraQuery: str(resume.jiraQuery),
    defaultTuiAgent: str(s.defaultTuiAgent, 'claude')
  }
}

function hostedItems(
  provider: 'github' | 'gitlab',
  repoId: string,
  repoName: string,
  raw: unknown
): TaskItemEntry[] {
  const isGl = provider === 'gitlab'
  let items
  if (isGl) {
    const page = taskGitLabWorkItemListSchema.parse(raw)
    if (page.error?.type && page.error.type !== 'not_found') {
      throw new Error(
        page.error.message ||
          translate('harmony.tasks.gitlabLoadFailed', 'Failed to load GitLab tasks')
      )
    }
    items = page.items
  } else {
    items = taskGitHubWorkItemListSchema.parse(raw).items
  }
  return items.map((item) => {
    const number = item.number ?? 0
    const itemType = item.type === 'mr' || item.type === 'pr' ? item.type : 'issue'
    const identifier = `${isGl && itemType === 'mr' ? '!' : '#'}${number}`
    const state = item.state ?? (isGl ? 'opened' : 'open')
    const [status, statusColor] = HOSTED_STYLE[state] ?? ['Open', '#3fb950']
    return mk({
      key: `${provider}:${repoId}:${itemType}:${number}`,
      provider,
      itemId: item.id ?? `${itemType}:${number}`,
      itemType,
      number,
      identifier,
      title: item.title || identifier,
      subtitle: `${repoName} ${identifier}`,
      status,
      statusColor,
      state,
      repoId,
      repoName,
      url: item.url ?? '',
      labels: item.labels,
      updatedAt: item.updatedAt ?? ''
    })
  })
}
export const githubTaskItemsFromReply = (r: string, n: string, x: unknown) =>
  hostedItems('github', r, n, x)
export const gitlabTaskItemsFromReply = (r: string, n: string, x: unknown) =>
  hostedItems('gitlab', r, n, x)

export const gitlabTodoItemsFromReply = (raw: unknown): TaskItemEntry[] =>
  (gitlabTodoListSchema.parse(raw) ?? []).map((t) => {
    const ref = t.targetIid ? `${t.targetType === 'MergeRequest' ? '!' : '#'}${t.targetIid}` : ''
    return mk({
      key: `gitlab-todo:${t.id}`,
      provider: 'gitlabTodo',
      itemId: String(t.id),
      itemType: t.targetType ?? 'todo',
      number: t.targetIid ?? 0,
      identifier: ref,
      title: t.targetTitle || t.targetUrl,
      subtitle: `${t.projectPath}${ref ? ` ${ref}` : ''}`,
      status: t.actionName.replace(/_/g, ' ') || 'Todo',
      state: t.state ?? 'pending',
      repoName: t.projectPath,
      url: t.targetUrl,
      updatedAt: t.updatedAt
    })
  })

export const linearTaskItemsFromReply = (raw: unknown): TaskItemEntry[] =>
  taskLinearIssueListSchema.parse(raw).map((i) =>
    mk({
      key: `linear:${i.workspaceId ?? 'workspace'}:${i.id}`,
      provider: 'linear',
      itemId: i.id,
      identifier: i.identifier,
      title: i.title,
      subtitle: `${i.identifier} · ${i.team.name}`,
      status: i.state.name,
      statusColor: i.state.color || '#58a6ff',
      state: i.state.type,
      repoId: i.team.id,
      repoName: i.team.name,
      url: i.url,
      labels: i.labels,
      priority: i.priority,
      assigneeName: i.assignee?.displayName ?? '',
      branchName: typeof i.branchName === 'string' ? i.branchName : '',
      workspaceId: i.workspaceId ?? '',
      updatedAt: i.updatedAt
    })
  )

export const jiraTaskItemsFromReply = (raw: unknown): TaskItemEntry[] =>
  jiraIssueListSchema.parse(raw).map((i) => {
    const p = i.project.name.trim() || i.project.key
    return mk({
      key: `jira:${i.siteId ?? 'site'}:${i.id}`,
      provider: 'jira',
      itemId: i.id,
      itemType: i.issueType.name || 'issue',
      identifier: i.key,
      title: i.title,
      subtitle: `${i.key} · ${p}`,
      status: i.status.name,
      state: i.status.categoryKey,
      repoId: i.project.id,
      repoName: p,
      url: i.url,
      labels: i.labels,
      assigneeName: i.assignee?.displayName ?? '',
      workspaceId: i.siteId ?? '',
      updatedAt: i.updatedAt
    })
  })

export function parseTaskDetailFromReply(provider: string, raw: unknown, commentsRaw?: unknown) {
  const validated =
    provider === 'github'
      ? (githubWorkItemDetailSchema.parse(raw) ?? {})
      : provider === 'gitlab'
        ? (gitlabWorkItemDetailSchema.parse(raw) ?? {})
        : raw
  const r = rec(validated)
  const rawRec = rec(raw)
  const item = rec(r.item)
  const rawItem = rec(rawRec.item)
  const hosted = provider === 'github' || provider === 'gitlab'
  return {
    body: str(hosted ? r.body : r.description),
    labels: strArr(hosted ? item.labels : r.labels),
    assignees: hosted ? strArr(r.assignees) : [str(rec(r.assignee).displayName)].filter(Boolean),
    state: hosted
      ? str(rawItem.state) || str(item.state)
      : str(rec(r.state).name) || str(rec(r.status).name),
    url: str(hosted ? item.url || rawItem.url : r.url),
    mergeable: hosted ? str(item.mergeable || rawItem.mergeable) : '',
    comments: rows(hosted ? r.comments : commentsRaw).flatMap((o) => {
      const at = str(o.createdAt)
      const c = {
        id: str(o.id),
        author: str(o.author) || str(rec(o.user).displayName) || str(rec(o.user).name),
        body: str(o.body),
        createdAt: at,
        age: at ? formatUpdatedAt(at) : ''
      }
      return c.id || c.body ? [c] : []
    })
  }
}

export function taskRows(result: unknown) {
  const page = taskGitHubWorkItemListSchema.parse(result)
  if (!page.items.length && page.errors && Object.keys(page.errors).length) {
    throw new Error(
      translate(
        'harmony.tasks.githubLoadFailed',
        'GitHub could not load work items for this repository'
      )
    )
  }
  return page.items.map((item) => ({
    title: item.title || `#${item.number}`,
    detail: [item.type, item.number && `#${item.number}`, item.state].filter(Boolean).join(' · '),
    workspace: '',
    pane: ''
  }))
}
