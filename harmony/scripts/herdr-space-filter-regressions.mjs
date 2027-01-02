import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import path from 'node:path'
import {
  isVisibleInAgentsTab,
  isVisibleInWorkspacesTab,
  splitHerdrFeedBuckets
} from '../entry/src/main/ets/application/unified-inbox.ts'
import { groupHerdrTerminalsByProject } from '../entry/src/main/ets/backends/herdr/herdr-projects.ts'
import {
  extractHerdrSpaceName,
  filterHerdrHostTerminals,
  HERDR_LOCAL_MACHINE_FILTER,
  hostHasHerdrSpaces,
  isHerdrBackgroundCliTerminal
} from '../entry/src/main/ets/backends/herdr/herdr-space-filter.ts'
import {
  parseHerdrTerminal,
  projectHerdrTerminalToUnified
} from '../entry/src/main/ets/backends/herdr/herdr-state.ts'

// 1. Space name extraction strips tab suffix and never leaks opaque IDs.
assert.equal(extractHerdrSpaceName({ where: 'orca-harmony / 2' }), 'orca-harmony')
assert.equal(extractHerdrSpaceName({ where: 'workspace' }), 'workspace')
assert.equal(extractHerdrSpaceName({ 'herdr.space': 'sp_0123456789abcdef' }), '')
assert.equal(extractHerdrSpaceName({}), '')

// 2. Grouping merges panes sharing the same herdr.space ID across different cwds.
const paneA = parseHerdrTerminal({
  address: 't1',
  cwd: '/repo/orca-harmony',
  labels: { 'herdr.space': 'sp_alpha', where: 'orca-harmony / 1' },
  state: 'live',
  status: { state: 'working' },
  status_ms: 200
})
const paneB = parseHerdrTerminal({
  address: 't2',
  cwd: '/repo/orca-harmony/harmony',
  labels: { 'herdr.space': 'sp_alpha', where: 'orca-harmony / 2' },
  state: 'live'
})
assert.ok(paneA && paneB)
const spaceGroups = groupHerdrTerminalsByProject(
  [
    { hostId: 'h1', hostName: 'Mac', term: paneA },
    { hostId: 'h1', hostName: 'Mac', term: paneB }
  ],
  '',
  true
)
assert.equal(spaceGroups.length, 1)
assert.equal(spaceGroups[0].name, 'orca-harmony')
assert.equal(spaceGroups[0].items.length, 2)
assert.equal(spaceGroups[0].items[0].groupName, 'orca-harmony')
assert.equal(spaceGroups[0].items[0].groupKey, 'sp_alpha')
assert.ok(spaceGroups[0].items[0].subtitle.startsWith('orca-harmony / 1'))

// 3. Background CLI hiding applies only on hosts using Herdr Spaces.
const bgIdle = parseHerdrTerminal({
  address: 't3',
  cwd: '/tmp',
  labels: { polaris_managed: '1' },
  state: 'live'
})
const bgBlocked = parseHerdrTerminal({
  address: 't4',
  cwd: '/tmp',
  labels: { polaris_managed: '1' },
  state: 'live',
  status: { state: 'blocked', kind: 'permission' }
})
const remoteTerm = parseHerdrTerminal({
  address: 'win/t5',
  cwd: 'C:\\repo',
  labels: { 'herdr.space': 'sp_win', where: 'win-box / 1' },
  state: 'live'
})
const finishedTerm = parseHerdrTerminal({
  address: 't6',
  cwd: '/repo',
  labels: { 'herdr.space': 'sp_alpha', where: 'orca-harmony / 3' },
  state: 'finished',
  finished_ms: 100
})
assert.ok(bgIdle && bgBlocked && remoteTerm && finishedTerm)

const desktopTerms = [paneA, paneB, bgIdle, bgBlocked, remoteTerm, finishedTerm]
assert.equal(hostHasHerdrSpaces(desktopTerms), true)
assert.equal(isHerdrBackgroundCliTerminal(bgIdle, true), true)
assert.equal(isHerdrBackgroundCliTerminal(bgBlocked, true), false)
assert.equal(hostHasHerdrSpaces([bgIdle, bgBlocked]), false)
assert.equal(isHerdrBackgroundCliTerminal(bgIdle, false), false)

// 4. Host filter helper enforces showAll, agentsOnly, local-only, and remote machine filters.
assert.deepEqual(
  filterHerdrHostTerminals(desktopTerms, false, false, '').map((t) => t.address),
  ['t1', 't2', 't4', 'win/t5']
)
assert.deepEqual(
  filterHerdrHostTerminals(desktopTerms, true, false, '').map((t) => t.address),
  ['t1', 't2', 't3', 't4', 'win/t5', 't6']
)
assert.deepEqual(
  filterHerdrHostTerminals(desktopTerms, false, true, '').map((t) => t.address),
  ['t1', 't4']
)
assert.deepEqual(
  filterHerdrHostTerminals(desktopTerms, false, false, HERDR_LOCAL_MACHINE_FILTER).map(
    (t) => t.address
  ),
  ['t1', 't2', 't4']
)
assert.deepEqual(
  filterHerdrHostTerminals(desktopTerms, false, false, 'win').map((t) => t.address),
  ['win/t5']
)

// 5. Agents and Workspaces tab visibility rules.
const workingItem = projectHerdrTerminalToUnified('h1', 'Mac', paneA, true)
const idleShellItem = projectHerdrTerminalToUnified('h1', 'Mac', paneB, true)
const bgIdleItem = projectHerdrTerminalToUnified('h1', 'Mac', bgIdle, true)
const doneItem = projectHerdrTerminalToUnified('h1', 'Mac', finishedTerm, true)
const orcaIdleItem = { ...idleShellItem, backend: 'orca', isBackgroundCli: undefined }

assert.equal(isVisibleInAgentsTab(workingItem), true)
assert.equal(isVisibleInAgentsTab(idleShellItem), false)
assert.equal(isVisibleInAgentsTab(bgIdleItem), false)
assert.equal(isVisibleInAgentsTab(doneItem), false)
assert.equal(isVisibleInAgentsTab(orcaIdleItem), true)

assert.equal(isVisibleInWorkspacesTab(workingItem, true), true)
assert.equal(isVisibleInWorkspacesTab(workingItem, false), true)
assert.equal(isVisibleInWorkspacesTab(idleShellItem, true), false)
assert.equal(isVisibleInWorkspacesTab(idleShellItem, false), false)
assert.equal(isVisibleInWorkspacesTab(orcaIdleItem, true), true)
assert.equal(isVisibleInWorkspacesTab(bgIdleItem, true), false)
assert.equal(isVisibleInWorkspacesTab(bgIdleItem, false), false)
assert.equal(isVisibleInWorkspacesTab(doneItem, true), false)
assert.equal(isVisibleInWorkspacesTab(doneItem, false), true)

const feedBuckets = splitHerdrFeedBuckets(
  [
    workingItem,
    idleShellItem,
    bgIdleItem,
    { ...workingItem, key: 'herdr:h1:bg-working', isBackgroundCli: true },
    doneItem
  ],
  Date.now()
)
assert.deepEqual(
  feedBuckets.running.map((i) => i.key),
  [workingItem.key]
)
assert.equal(feedBuckets.needsYou.length, 0)
assert.equal(feedBuckets.completed.length, 0)

// 6. Static wiring checks.
const agentsSrc = readFileSync(
  path.resolve('harmony/entry/src/main/ets/features/home/AgentsTabView.ets'),
  'utf8'
)
const workspacesSrc = readFileSync(
  path.resolve('harmony/entry/src/main/ets/features/home/WorkspacesTabView.ets'),
  'utf8'
)
const herdrHostSrc = readFileSync(
  path.resolve('harmony/entry/src/main/ets/features/herdr/HerdrHostScreen.ets'),
  'utf8'
)
const feedSrc = readFileSync(
  path.resolve('harmony/entry/src/main/ets/features/home/FeedTabView.ets'),
  'utf8'
)
const controlStripSrc = readFileSync(
  path.resolve('harmony/entry/src/main/ets/features/home/HomeTabControlStrip.ets'),
  'utf8'
)
const orcaStoreSrc = readFileSync(
  path.resolve('harmony/entry/src/main/ets/backends/orca/orca-backend-store.ets'),
  'utf8'
)
assert.equal(agentsSrc.includes('isVisibleInAgentsTab'), true)
assert.equal(agentsSrc.includes('margin({ bottom: AppSpacing.MD })'), true)
assert.equal(agentsSrc.includes("h.backend === 'herdr'"), true)
assert.equal(workspacesSrc.includes('isVisibleInWorkspacesTab'), true)
assert.equal(workspacesSrc.includes('item.isBackgroundCli !== true'), true)
assert.equal(workspacesSrc.includes('margin({ bottom: AppSpacing.MD })'), true)
assert.equal(workspacesSrc.includes('this.shell.peekAggregateHostStats()'), true)
assert.equal(workspacesSrc.includes('this.store.catalogStore.connectedIds.length === 0'), false)
assert.equal(workspacesSrc.includes("this.shell.reconnectAll('orca')"), true)
assert.equal(workspacesSrc.includes("this.shell.refreshAllExternalHosts('orca')"), true)
assert.equal(feedSrc.includes('this.shell.peekAggregateHostStats()'), true)
assert.equal(feedSrc.includes('this.store.connectedIds.length === 0'), false)
assert.equal(feedSrc.includes("this.shell.reconnectAll('orca')"), true)
assert.equal(feedSrc.includes("this.shell.refreshAllExternalHosts('orca')"), true)
assert.equal(controlStripSrc.includes('this.shell.peekAggregateHostStats()'), true)
assert.equal(controlStripSrc.includes('this.store.getAggregateHostStats()'), true)
assert.equal(controlStripSrc.includes('this.connectedCount === 0'), false)
assert.equal(controlStripSrc.includes('triggerExternalReconnectAll'), true)
assert.equal(orcaStoreSrc.includes('resetHostPathHealth(host.id)'), true)
assert.equal(herdrHostSrc.includes('filterHerdrHostTerminals'), true)
assert.equal(herdrHostSrc.includes('HERDR_LOCAL_MACHINE_FILTER'), true)

console.log('Herdr Space grouping, idle shell, background CLI, and local filter invariants passed')
