import assert from 'node:assert/strict'
import { computerSections } from '../mobile-adapter/workspace-cards.ts'

const makeRow = (worktreeId, repoId, repo, displayName) => ({
  worktreeId,
  repoId,
  repo,
  displayName,
  path: `/tmp/${repo}`,
  branch: 'main',
  isActive: false,
  isArchived: false,
  isPinned: false,
  unread: false,
  liveTerminalCount: 0,
  lastOutputAt: 0,
  workspaceKind: 'worktree',
  agents: []
})

const rows = [
  makeRow('wt-a', 'repo-a', 'alpha', 'alpha-main'),
  makeRow('wt-b', 'repo-b', 'beta', 'beta-main')
]

const ui = { groupBy: 'repo' }
const emptySettings = {}
const platform = { platform: 'darwin' }

const reversed = computerSections(rows, '', ui, emptySettings, [], platform, ['repo-b', 'repo-a'])
assert.equal(reversed.length, 2)
assert.deepEqual(
  reversed.map((section) => section.title),
  ['beta', 'alpha']
)

const forward = computerSections(rows, '', ui, emptySettings, [], platform, ['repo-a', 'repo-b'])
assert.equal(forward.length, 2)
assert.deepEqual(
  forward.map((section) => section.title),
  ['alpha', 'beta']
)

const emptyOrder = computerSections(rows, '', ui, emptySettings, [], platform, [])
assert.equal(emptyOrder.length, 2)

const undefinedOrder = computerSections(rows, '', ui, emptySettings, [], platform)
assert.equal(undefinedOrder.length, 2)

console.log('Workspace repoOrder rank map regression invariants passed')
