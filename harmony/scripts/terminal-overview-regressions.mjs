import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import {
  BoundedLruCache,
  countOverviewItems,
  filterAndSortOverviewItems,
  normalizePreviewTailLines
} from '../entry/src/main/ets/application/terminal-overview-model.ts'

const sampleItems = [
  {
    key: 't1',
    kind: 'terminal',
    backend: 'ssh',
    hostId: 'h1',
    hostName: 'Dev',
    workspaceId: 'w1',
    workspaceName: 'app',
    targetId: 't1',
    title: 'Shell',
    subtitle: 'Dev',
    agentType: '',
    liveState: 'idle',
    statusLabel: 'Idle',
    isActive: false,
    previewLines: [],
    activityAt: 100
  },
  {
    key: 'a1',
    kind: 'agent',
    backend: 'orca',
    hostId: 'h1',
    hostName: 'Dev',
    workspaceId: 'w1',
    workspaceName: 'app',
    targetId: 'a1',
    title: 'Claude task',
    subtitle: 'Dev',
    agentType: 'claude',
    liveState: 'needs_you',
    statusLabel: 'Needs you',
    isActive: false,
    previewLines: [],
    activityAt: 200
  },
  {
    key: 't2',
    kind: 'terminal',
    backend: 'herdr',
    hostId: 'h2',
    hostName: 'Build',
    workspaceId: 'w2',
    workspaceName: 'core',
    targetId: 't2',
    title: 'Active pane',
    subtitle: 'Build',
    agentType: '',
    liveState: 'working',
    statusLabel: 'Working',
    isActive: true,
    previewLines: [],
    activityAt: 50
  }
]

// 1. Counts & filtering/sorting.
assert.deepEqual(countOverviewItems(sampleItems), { all: 3, agent: 1, terminal: 2 })
assert.deepEqual(
  filterAndSortOverviewItems(sampleItems, 'all').map((i) => i.key),
  ['t2', 'a1', 't1'],
  'active item must sort first, then attention rank'
)
assert.deepEqual(
  filterAndSortOverviewItems(sampleItems, 'agent').map((i) => i.key),
  ['a1']
)
assert.deepEqual(
  filterAndSortOverviewItems(sampleItems, 'terminal').map((i) => i.key),
  ['t2', 't1']
)

// 2. Bounded LRU cache releases evicted items cleanly.
const evicted = []
const cache = new BoundedLruCache(2, (val) => evicted.push(val))
cache.set('k1', 'v1')
cache.set('k2', 'v2')
assert.equal(cache.get('k1'), 'v1') // refresh k1
cache.set('k3', 'v3') // evicts k2
assert.equal(cache.size(), 2)
assert.equal(cache.has('k2'), false)
assert.equal(cache.has('k1'), true)
assert.deepEqual(evicted, ['v2'])
cache.clear()
assert.equal(cache.size(), 0)
assert.deepEqual(evicted, ['v2', 'v1', 'v3'])

// 3. Tail preview lines normalized & bounded.
const lines = normalizePreviewTailLines(['', '  ', 'line1  ', 'line2', 'line3'], 2)
assert.deepEqual(lines, ['line2', 'line3'])

// 4. Quick-switch overview button lives in the top-right toolbar, not a mid-right floating tab.
const paneSrc = readFileSync(
  new URL('../entry/src/main/ets/features/terminal/TerminalPane.ets', import.meta.url),
  'utf8'
)
assert.ok(
  !paneSrc.includes("top: '42%'"),
  'TerminalPane must remove the mid-right 42% floating overview tab'
)
const toolbarStart = paneSrc.indexOf('Row({ space: 6 }) {')
const toolbarEnd = paneSrc.indexOf(
  '.position({ right: AppSpacing.SM, top: AppSpacing.SM })',
  toolbarStart
)
assert.ok(
  toolbarStart !== -1 && toolbarEnd > toolbarStart,
  'TerminalPane must render the top-right viewport controls Row'
)
const toolbarBody = paneSrc.slice(toolbarStart, toolbarEnd)
const fitIdx = toolbarBody.indexOf('this.toggleWidthMode()')
const overviewIdx = toolbarBody.indexOf('this.captureOverviewSnapshotAndOpen()')
const immersiveIdx = toolbarBody.indexOf('this.onToggleImmersive()')
assert.ok(
  fitIdx !== -1 && overviewIdx > fitIdx && immersiveIdx > overviewIdx,
  'Quick-switch overview button must sit in the top-right toolbar between Fit/px and Immersive toggle'
)
assert.ok(
  toolbarBody.includes('if (this.showOverviewHandle)') &&
    toolbarBody.includes('AppIcons.TABS') &&
    toolbarBody.includes("t('terminal.keyDock.overviewHandleA11y')"),
  'Top-right toolbar overview button must gate on showOverviewHandle with AppIcons.TABS and a11y label'
)

console.log(
  'Terminal overview filter, sorting, bounded LRU eviction, tail preview, and top-toolbar switcher invariants passed'
)
