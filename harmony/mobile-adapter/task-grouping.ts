import { taskTime } from '../../mobile/src/tasks/item-detail/mobile-tasks-item-mapping'
import {
  getLinearPriorityLabel,
  getLinearPriorityRank
} from '../../mobile/src/tasks/hosted-review/mobile-tasks-hosted-review'
import { translate } from '../../mobile/src/i18n/mobile-i18n'
import type { TaskItemEntry } from './tasks-adapter'

export type TaskRepoIdentity = {
  id: string
  executionHostId?: string
  isGit?: boolean
}

export type TaskRepoSelectionDiff = {
  catalogChanged: boolean
  reposChanged: boolean
  droppedRepos: boolean
  widenedFromSelection: boolean
}

const taskProjectBucket = (item: TaskItemEntry): { key: string; label: string } => {
  const label = item.repoName || item.repoId || item.provider
  if (item.provider === 'jira') {
    // Separate Jira sites reuse numeric project ids (e.g. 10000).
    const base = item.repoId || item.repoName
    return { key: item.workspaceId ? `${item.workspaceId}:${base}` : base, label }
  }
  if (item.provider === 'gitlabTodo') {
    return { key: item.repoName, label }
  }
  return { key: `${item.provider}:${item.repoId || item.repoName}`, label }
}

const newestFirst = (items: TaskItemEntry[]): TaskItemEntry[] =>
  items
    .map((item) => ({ item, at: taskTime(item.updatedAt) }))
    .sort((a, b) => b.at - a.at)
    .map(({ item }) => item)

export const sortTaskItems = (items: TaskItemEntry[], sortBy: 'updated' | 'repository') => {
  if (sortBy !== 'repository' || items.length === 0) {
    return newestFirst(items)
  }
  const collator = new Intl.Collator(undefined, { sensitivity: 'base' })
  const buckets = new Map<string, { key: string; label: string; rows: TaskItemEntry[] }>()
  for (const item of newestFirst(items)) {
    const meta = taskProjectBucket(item)
    const bucket = buckets.get(meta.key)
    if (bucket) {
      bucket.rows.push(item)
    } else {
      buckets.set(meta.key, { key: meta.key, label: meta.label, rows: [item] })
    }
  }
  return [...buckets.values()]
    .sort(
      (left, right) =>
        collator.compare(left.label, right.label) ||
        (left.key < right.key ? -1 : left.key > right.key ? 1 : 0)
    )
    .flatMap((bucket) => bucket.rows)
}

const repoIdentity = (repo: TaskRepoIdentity): string => `${repo.executionHostId ?? ''}\0${repo.id}`

export function diffTaskRepoSelection(
  previousRepos: TaskRepoIdentity[],
  nextRepos: TaskRepoIdentity[],
  selectedRepoIds: string[]
): TaskRepoSelectionDiff {
  const prevGit = previousRepos.filter((repo) => repo.isGit !== false)
  const nextGit = nextRepos.filter((repo) => repo.isGit !== false)
  const prevCatalogSig = prevGit.map(repoIdentity).sort().join('\n')
  const nextCatalogSig = nextGit.map(repoIdentity).sort().join('\n')
  const catalogChanged = prevCatalogSig !== nextCatalogSig
  const selected = new Set(selectedRepoIds)
  const prevMatched = selected.size > 0 ? prevGit.filter((repo) => selected.has(repo.id)) : prevGit
  const nextMatched = selected.size > 0 ? nextGit.filter((repo) => selected.has(repo.id)) : nextGit
  const widenedFromSelection =
    selected.size > 0 && prevMatched.length > 0 && nextMatched.length === 0
  const prevEffective = new Set(prevMatched.map(repoIdentity))
  const nextEffective = new Set(nextMatched.map(repoIdentity))
  let droppedRepos = false
  for (const key of prevEffective) {
    if (!nextEffective.has(key)) {
      droppedRepos = true
      break
    }
  }
  const reposChanged = droppedRepos || nextEffective.size !== prevEffective.size
  return {
    catalogChanged,
    reposChanged,
    droppedRepos,
    widenedFromSelection
  }
}

export function mergeTaskItemsByKey(
  existing: TaskItemEntry[],
  incoming: TaskItemEntry[]
): TaskItemEntry[] {
  const indexByKey = new Map<string, number>()
  const merged = existing.slice()
  for (let i = 0; i < merged.length; i++) {
    indexByKey.set(merged[i].key, i)
  }
  for (const item of incoming) {
    const idx = indexByKey.get(item.key)
    if (idx !== undefined) {
      merged[idx] = item
    } else {
      indexByKey.set(item.key, merged.length)
      merged.push(item)
    }
  }
  return merged
}

export function groupLinearTaskItems(items: TaskItemEntry[], groupBy: string, orderBy: string) {
  const col = orderBy === 'identifier' ? new Intl.Collator(undefined, { numeric: true }) : null
  const rank = (x: TaskItemEntry) => (orderBy === 'updated' ? 0 : getLinearPriorityRank(x.priority))
  const ordered = items
    .filter((i) => i.provider === 'linear')
    .sort(
      (a, b) =>
        (col ? col.compare(a.identifier, b.identifier) : rank(a) - rank(b)) ||
        taskTime(b.updatedAt) - taskTime(a.updatedAt)
    )
  const sections: Record<
    string,
    { key: string; label: string; color: string; items: TaskItemEntry[] }
  > = {}
  const un = translate('tasks.reviewerLinear.unassigned', 'Unassigned')
  const all = translate('tasks.reviewerLinear.issues', 'Issues')
  for (const i of ordered) {
    const [key, label, color] =
      groupBy === 'none'
        ? ['all', all, '#58a6ff']
        : groupBy === 'status'
          ? [`status:${i.status}`, i.status, i.statusColor]
          : groupBy === 'assignee'
            ? [`assignee:${i.assigneeName || 'unassigned'}`, i.assigneeName || un, '#58a6ff']
            : groupBy === 'priority'
              ? [
                  `priority:${i.priority}`,
                  getLinearPriorityLabel(i.priority),
                  i.priority === 1 ? '#f85149' : '#58a6ff'
                ]
              : [`team:${i.repoId}`, i.repoName, i.statusColor]
    sections[key] = sections[key] ?? { key, label, color, items: [] }
    sections[key].items.push(i)
  }
  return Object.values(sections)
}
