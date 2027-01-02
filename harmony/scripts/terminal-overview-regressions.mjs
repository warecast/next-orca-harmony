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

// 4. Quick-switch overview lives in TerminalKeyDock header/menus and immersiveActionsMenu, keeping top-right cluster <= 4 pills.
const paneSrc = readFileSync(
  new URL('../entry/src/main/ets/features/terminal/TerminalPane.ets', import.meta.url),
  'utf8'
)
const dockSrc = readFileSync(
  new URL('../entry/src/main/ets/features/terminal/TerminalKeyDock.ets', import.meta.url),
  'utf8'
)
assert.ok(
  !paneSrc.includes("top: '42%'"),
  'TerminalPane must remove the mid-right 42% floating overview tab'
)
const toolbarStart = paneSrc.indexOf('Row({ space: 8 }) {')
const toolbarEnd = paneSrc.indexOf('right: this.overlayInsets().rightVp', toolbarStart)
assert.ok(
  toolbarStart !== -1 && toolbarEnd > toolbarStart,
  'TerminalPane must render the top-right viewport controls Row'
)
const toolbarBody = paneSrc.slice(toolbarStart, toolbarEnd)
const allButtons = (toolbarBody.match(/\bButton\s*\(/g) ?? []).length
const immersiveOnlyButtons = toolbarBody.includes('if (this.immersive)') ? 1 : 0
const normalOnlyButtons = (toolbarBody.match(/!this\.immersive/g) ?? []).length
const normalRenderedPills = allButtons - immersiveOnlyButtons
const immersiveRenderedPills = allButtons - Math.min(2, normalOnlyButtons)
assert.ok(
  normalRenderedPills <= 4 && immersiveRenderedPills <= 4,
  `Top-right floating cluster must render <= 4 pills (normal=${normalRenderedPills}, immersive=${immersiveRenderedPills})`
)
assert.ok(
  toolbarBody.includes('this.toggleWidthMode()') &&
    toolbarBody.includes('this.onToggleImmersive()') &&
    toolbarBody.includes('.bindMenu(this.immersiveActionsMenu())'),
  'Top-right floating cluster must retain Fit/px, immersiveActionsMenu, and Immersive toggle'
)
assert.ok(
  paneSrc.includes("t('terminal.keyDock.overviewHandleA11y')") &&
    paneSrc.includes('onOpenOverview: () => this.captureOverviewSnapshotAndOpen()'),
  'TerminalPane must expose overviewHandleA11y in immersiveActionsMenu and wire onOpenOverview to TerminalKeyDock'
)
assert.ok(
  dockSrc.includes('if (this.showOverviewHandle)') &&
    dockSrc.includes('AppIcons.TABS') &&
    dockSrc.includes("t('terminal.keyDock.overviewHandleA11y')") &&
    dockSrc.includes('this.onOpenOverview()'),
  'TerminalKeyDock header/menus must gate overviewHandleA11y on showOverviewHandle with AppIcons.TABS and invoke onOpenOverview()'
)

console.log(
  'Terminal overview filter, sorting, bounded LRU eviction, tail preview, and fused dock/menu switcher invariants passed'
)
