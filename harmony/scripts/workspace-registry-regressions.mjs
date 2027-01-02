import assert from 'node:assert/strict'
import {
  buildWorkspaceId,
  buildWorkspaceRefsFromSnapshots,
  filterAgentsByWorkspace,
  groupWorkspacesByProject,
  normalizeWorkspacePath
} from '../entry/src/main/ets/application/workspace/workspace-registry.ts'
import { filterVisibleExtensions } from '../entry/src/main/ets/backends/core/protocol-extension.ts'

// 1. Path normalization & worktree grouping
assert.equal(normalizeWorkspacePath('/home/dev/repo/'), '/home/dev/repo')
assert.equal(normalizeWorkspacePath('C:\\Users\\Dev\\app\\'), 'c:/Users/Dev/app')

const snapshots = [
  {
    key: 'herdr:h1:t1',
    backend: 'herdr',
    hostId: 'h1',
    hostName: 'linux-dev',
    targetId: 't1',
    title: 'Claude Code',
    subtitle: 'linux-dev',
    preview: 'Allow bash?',
    agentType: 'claude',
    state: 'needs_you',
    needYou: null,
    workspacePath: '/home/dev/podpilot/.worktrees/arch-v2',
    worktreeName: 'arch-v2',
    branchName: 'refactor/arch-v2',
    prNumber: '',
    diffCount: 0,
    activityAt: 2000,
    isFinished: false,
    isBackgroundCli: false,
    source: 'osc7501'
  },
  {
    key: 'tmux:h2:p1',
    backend: 'tmux',
    hostId: 'h2',
    hostName: 'mac-mini',
    targetId: 'p1',
    title: 'Codex',
    subtitle: 'mac-mini',
    preview: 'Running tests',
    agentType: 'codex',
    state: 'working',
    needYou: null,
    workspacePath: '/home/dev/podpilot',
    worktreeName: '',
    branchName: 'main',
    prNumber: '',
    diffCount: 0,
    activityAt: 1500,
    isFinished: false,
    isBackgroundCli: false,
    source: 'osc_title'
  }
]

const workspaces = buildWorkspaceRefsFromSnapshots(snapshots)
assert.equal(workspaces.length, 2)
assert.equal(workspaces[0].needsYouCount, 1)
assert.equal(workspaces[0].isWorktree, true)
assert.equal(workspaces[0].repoName, 'podpilot')

const groups = groupWorkspacesByProject(workspaces)
assert.equal(groups.length, 1)
assert.equal(groups[0].title, 'podpilot')
assert.equal(groups[0].totalNeedsYou, 1)
assert.equal(groups[0].totalWorking, 1)

// 2. Cross-module workspace filter
const targetId = buildWorkspaceId('herdr', 'h1', '/home/dev/podpilot/.worktrees/arch-v2')
assert.equal(filterAgentsByWorkspace(snapshots, targetId, 'all').length, 1)
assert.equal(filterAgentsByWorkspace(snapshots, '', 'tmux').length, 1)
assert.equal(filterAgentsByWorkspace(snapshots, targetId, 'tmux').length, 0)

// 3. Protocol extension Opt-in & Invisible gating
const exts = [
  {
    id: 'orca.bots',
    backend: 'orca',
    title: 'Bots',
    subtitle: '',
    iconId: 'bot_ext',
    badgeCount: 2,
    routeKey: 'bots'
  },
  {
    id: 'herdr.spaces',
    backend: 'herdr',
    title: 'Spaces',
    subtitle: '',
    iconId: 'workspace',
    badgeCount: 0,
    routeKey: 'spaces'
  }
]
assert.deepEqual(
  filterVisibleExtensions(exts, new Map([['herdr', 1]])).map((e) => e.id),
  ['herdr.spaces']
)
assert.deepEqual(
  filterVisibleExtensions(
    exts,
    new Map([
      ['orca', 1],
      ['herdr', 2]
    ])
  ).map((e) => e.id),
  ['orca.bots', 'herdr.spaces']
)

console.log('Workspace registry, project grouping, and protocol extension visibility checks passed')
