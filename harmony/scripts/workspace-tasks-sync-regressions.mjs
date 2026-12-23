import assert from 'node:assert/strict'
import {
  classifyRecordedHostedRepoChange,
  combineHostedSyncAction,
  diffTaskRepoSelection,
  hasDroppedHostedRepo,
  mergeTaskItemsByKey,
  resolveHostedTaskSourceSignature,
  sortTaskItems
} from '../mobile-adapter/task-grouping.ts'

function task(overrides) {
  return {
    key: overrides.key,
    provider: overrides.provider ?? 'github',
    itemId: overrides.itemId ?? overrides.key,
    itemType: overrides.itemType ?? 'issue',
    number: overrides.number ?? 1,
    identifier: overrides.identifier ?? '#1',
    title: overrides.title ?? overrides.key,
    subtitle: '',
    status: overrides.status ?? 'Open',
    statusColor: '#3fb950',
    state: overrides.state ?? 'open',
    repoId: overrides.repoId ?? 'r1',
    repoName: overrides.repoName ?? 'alpha',
    url: '',
    labels: overrides.labels ?? [],
    priority: 0,
    assigneeName: '',
    branchName: '',
    workspaceId: overrides.workspaceId ?? '',
    updatedAt: overrides.updatedAt ?? '2026-12-20T00:00:00Z',
    age: ''
  }
}

// 1. #78062: sortTaskItems('repository') groups by project key and site-qualifies Jira projects
const grouped = sortTaskItems(
  [
    task({ key: 'gh-r2-new', repoId: 'r2', repoName: 'Acme', updatedAt: '2026-12-22T00:00:00Z' }),
    task({ key: 'gh-r1-old', repoId: 'r1', repoName: 'acme', updatedAt: '2026-12-19T00:00:00Z' }),
    task({ key: 'gh-r1-new', repoId: 'r1', repoName: 'acme', updatedAt: '2026-12-21T00:00:00Z' }),
    task({
      key: 'jira-s2',
      provider: 'jira',
      repoId: '10000',
      repoName: 'Platform',
      workspaceId: 'site-b',
      updatedAt: '2026-12-22T12:00:00Z'
    }),
    task({
      key: 'jira-s1-old',
      provider: 'jira',
      repoId: '10000',
      repoName: 'Platform',
      workspaceId: 'site-a',
      updatedAt: '2026-12-18T00:00:00Z'
    }),
    task({
      key: 'jira-s1-new',
      provider: 'jira',
      repoId: '10000',
      repoName: 'Platform',
      workspaceId: 'site-a',
      updatedAt: '2026-12-20T00:00:00Z'
    })
  ],
  'repository'
)
assert.deepEqual(
  grouped.map((i) => i.key),
  ['gh-r1-new', 'gh-r1-old', 'gh-r2-new', 'jira-s1-new', 'jira-s1-old', 'jira-s2']
)

// 2. #78069: diffTaskRepoSelection detects late arrival, dropped repo, and blocks transient widening
assert.deepEqual(
  diffTaskRepoSelection(
    [{ id: 'local-1', executionHostId: 'local', isGit: true }],
    [
      { id: 'local-1', executionHostId: 'local', isGit: true },
      { id: 'srv-1', executionHostId: 'ssh:srv', isGit: true }
    ],
    []
  ),
  { catalogChanged: true, reposChanged: true, droppedRepos: false, widenedFromSelection: false }
)

assert.deepEqual(
  diffTaskRepoSelection(
    [
      { id: 'local-1', executionHostId: 'local', isGit: true },
      { id: 'srv-1', executionHostId: 'ssh:srv', isGit: true }
    ],
    [{ id: 'local-1', executionHostId: 'local', isGit: true }],
    ['srv-1']
  ),
  { catalogChanged: true, reposChanged: true, droppedRepos: true, widenedFromSelection: true }
)

assert.deepEqual(
  diffTaskRepoSelection(
    [{ id: 'srv-1', executionHostId: 'ssh:srv', isGit: true }],
    [
      { id: 'srv-1', executionHostId: 'ssh:srv', isGit: true },
      { id: 'srv-2', executionHostId: 'ssh:srv', isGit: true }
    ],
    ['srv-1']
  ),
  { catalogChanged: true, reposChanged: false, droppedRepos: false, widenedFromSelection: false }
)

assert.deepEqual(
  diffTaskRepoSelection(
    [
      { id: 'srv-1', executionHostId: 'ssh:srv', isGit: true },
      { id: 'srv-2', executionHostId: 'ssh:srv', isGit: true }
    ],
    [{ id: 'srv-1', executionHostId: 'ssh:srv', isGit: true }],
    []
  ),
  { catalogChanged: true, reposChanged: true, droppedRepos: true, widenedFromSelection: false }
)

// 3. #78011: mergeTaskItemsByKey updates matching entries in place and appends new entries
const merged = mergeTaskItemsByKey(
  [
    task({ key: 'a', title: 'Old A', status: 'Open', workspaceId: '' }),
    task({ key: 'b', title: 'Keep B', status: 'Open' })
  ],
  [
    task({ key: 'a', title: 'New A', status: 'Closed', workspaceId: 'wt-1' }),
    task({ key: 'c', title: 'Added C', status: 'Open' })
  ]
)
assert.deepEqual(
  merged.map((i) => [i.key, i.title, i.status, i.workspaceId]),
  [
    ['a', 'New A', 'Closed', 'wt-1'],
    ['b', 'Keep B', 'Open', ''],
    ['c', 'Added C', 'Open', '']
  ]
)

// 4. #78464: recorded & in-flight hosted repo source signatures and classification
const sigLocal = resolveHostedTaskSourceSignature(
  [
    { id: 'local-1', executionHostId: 'local', isGit: true },
    { id: 'folder-1', executionHostId: 'local', isGit: false },
    { id: 'local-1', executionHostId: 'local', isGit: true }
  ],
  []
)
assert.equal(sigLocal, 'local\0local-1')
assert.equal(hasDroppedHostedRepo('local\0local-1\nssh:srv\0srv-1', 'local\0local-1'), true)
assert.equal(hasDroppedHostedRepo('local\0local-1', 'local\0local-1\nssh:srv\0srv-1'), false)
assert.equal(
  classifyRecordedHostedRepoChange(
    'local\0local-1',
    [{ id: 'local-1', executionHostId: 'local', isGit: true }],
    []
  ),
  'keep'
)
assert.equal(
  classifyRecordedHostedRepoChange(
    'local\0local-1',
    [
      { id: 'local-1', executionHostId: 'local', isGit: true },
      { id: 'srv-1', executionHostId: 'ssh:srv', isGit: true }
    ],
    []
  ),
  'invalidate'
)
assert.equal(
  classifyRecordedHostedRepoChange(
    'local\0local-1\nssh:srv\0srv-1',
    [{ id: 'local-1', executionHostId: 'local', isGit: true }],
    []
  ),
  'reset'
)
assert.equal(
  classifyRecordedHostedRepoChange(
    'ssh:srv\0srv-1',
    [{ id: 'local-1', executionHostId: 'local', isGit: true }],
    ['srv-1']
  ),
  'keep'
)
assert.equal(
  classifyRecordedHostedRepoChange(
    'local\0local-1',
    [{ id: 'local-2', executionHostId: 'local', isGit: true }],
    ['srv-missing']
  ),
  'reset'
)
assert.equal(combineHostedSyncAction('reset', 'keep'), 'reset')
assert.equal(combineHostedSyncAction('keep', 'reset'), 'invalidate')
assert.equal(combineHostedSyncAction('keep', 'invalidate'), 'invalidate')
assert.equal(combineHostedSyncAction('keep', 'keep'), 'keep')

console.log('workspace-tasks-sync-regressions passed')
