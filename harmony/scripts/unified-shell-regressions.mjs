import assert from 'node:assert/strict'
import { existsSync, readFileSync } from 'node:fs'
import path from 'node:path'
import { mergeMultiBackendWidgetSummary } from '../entry/src/main/ets/application/multi-backend-widget-summary.ts'
import {
  countUnifiedAttention,
  filterUnifiedByQuery,
  filterUnifiedInbox,
  normalizeOrcaAttentionBucket,
  projectHerdrTerminalToUnified,
  sortUnifiedInbox,
  splitHerdrFeedBuckets
} from '../entry/src/main/ets/application/unified-inbox.ts'
import { parseHerdrTerminal } from '../entry/src/main/ets/backends/herdr/herdr-state.ts'

// 1. Single high-craft shell invariant + static isolation gate.
{
  assert.equal(
    existsSync(path.resolve('harmony/entry/src/main/ets/features/unified/UnifiedConsoleShell.ets')),
    false
  )
  const src = readFileSync(
    path.resolve('harmony/entry/src/main/ets/application/unified-inbox.ts'),
    'utf8'
  )
  assert.equal(src.includes('mobile/orca-mobile'), false)
  assert.equal(src.includes('transport/direct-transport'), false)
}

// 2. Orca attention normalization.
assert.equal(normalizeOrcaAttentionBucket('idle', 2, false), 'needs_you')
assert.equal(normalizeOrcaAttentionBucket('waiting_approval', 0, false), 'needs_you')
assert.equal(normalizeOrcaAttentionBucket('blocked', 0, false), 'needs_you')
assert.equal(normalizeOrcaAttentionBucket('streaming', 0, false), 'working')
assert.equal(normalizeOrcaAttentionBucket('failed', 0, false), 'error')
assert.equal(normalizeOrcaAttentionBucket('done', 0, false), 'done')
assert.equal(normalizeOrcaAttentionBucket('done', 0, true), 'idle')

// 3. Cross-backend projection, priority sorting, filtering & counts.
{
  const herdrBlocked = parseHerdrTerminal({
    address: 't1',
    name: 'fix-bug',
    cwd: '/Volumes/Data/Projects/app',
    state: 'running',
    status: { state: 'blocked', kind: 'permission', msg: 'Run tests?' },
    status_ms: 100
  })
  const herdrDone = parseHerdrTerminal({
    address: 't2',
    state: 'finished',
    finished_ms: 200
  })
  assert.ok(herdrBlocked && herdrDone)
  const h1 = projectHerdrTerminalToUnified('h1', 'Mac Studio', herdrBlocked)
  const h2 = projectHerdrTerminalToUnified('h1', 'Mac Studio', herdrDone)
  assert.equal(h1.backend, 'herdr')
  assert.equal(h1.attention, 'needs_you')
  assert.equal(h1.blockedKind, 'permission')
  assert.ok(h1.subtitle.includes('…/Projects/app'))
  assert.equal(h2.isFinished, true)

  const oNeeds = {
    key: 'orca:f1',
    backend: 'orca',
    hostId: 'o1',
    hostName: 'DevBox',
    title: 'PR review',
    subtitle: 'repo',
    preview: 'Approve command?',
    attention: 'needs_you',
    blockedKind: '',
    activityAt: 500,
    isFinished: false,
    workspace: 'ws1',
    pane: 'p1',
    terminalAddress: '',
    orcaFeedId: 'f1'
  }
  const oWork = {
    key: 'orca:f2',
    backend: 'orca',
    hostId: 'o1',
    hostName: 'DevBox',
    title: 'Refactor',
    subtitle: 'repo',
    preview: 'Running…',
    attention: 'working',
    blockedKind: '',
    activityAt: 400,
    isFinished: false,
    workspace: 'ws1',
    pane: 'p2',
    terminalAddress: '',
    orcaFeedId: 'f2'
  }

  const sorted = sortUnifiedInbox([h2, oWork, h1, oNeeds])
  assert.deepEqual(
    sorted.map((item) => item.key),
    ['orca:f1', 'herdr:h1:t1', 'orca:f2', 'herdr:h1:t2']
  )

  assert.equal(filterUnifiedInbox(sorted, 'active', 'all').length, 3)
  assert.equal(filterUnifiedInbox(sorted, 'needs_you', 'all').length, 2)
  assert.equal(filterUnifiedInbox(sorted, 'working', 'all').length, 1)
  assert.equal(filterUnifiedInbox(sorted, 'all', 'herdr').length, 2)
  assert.equal(filterUnifiedInbox(sorted, 'all', 'orca').length, 2)

  assert.deepEqual(countUnifiedAttention(sorted), {
    needsYou: 2,
    working: 1,
    error: 0,
    totalActive: 3
  })

  // 4. Native Feed bucketing & query filtering.
  const buckets = splitHerdrFeedBuckets(sorted)
  assert.deepEqual(
    buckets.needsYou.map((item) => item.key),
    ['orca:f1', 'herdr:h1:t1']
  )
  assert.deepEqual(
    buckets.running.map((item) => item.key),
    ['orca:f2']
  )
  assert.equal(filterUnifiedByQuery(sorted, '').length, 4)
  assert.deepEqual(
    filterUnifiedByQuery(sorted, 'fix-bug').map((item) => item.key),
    ['herdr:h1:t1']
  )
  assert.deepEqual(
    filterUnifiedByQuery(sorted, 'mac studio').map((item) => item.key),
    ['herdr:h1:t1', 'herdr:h1:t2']
  )
  assert.equal(filterUnifiedByQuery(sorted, 'nonexistent').length, 0)

  // 5. Multi-backend widget summary merges counts and sorts focus items by urgency.
  const mergedWidget = mergeMultiBackendWidgetSummary(
    {
      hostCount: 1,
      onlineHostCount: 1,
      activeAgents: 1,
      pendingApprovals: 0,
      items: [
        {
          title: 'Orca chat',
          subtitle: 'Mac',
          tone: 'running',
          badge: 'Run',
          hostId: 'o1',
          worktreeId: 'w1',
          paneKey: 'p1',
          targetTab: 'feed',
          canCancel: true
        }
      ]
    },
    [
      { hostCount: 2, onlineHostCount: 1, activeCount: 1, pendingCount: 1 },
      { hostCount: 1, onlineHostCount: 1, activeCount: 0, pendingCount: 1 }
    ],
    [
      {
        title: 'Herdr approval',
        subtitle: 'DevBox',
        tone: 'attention',
        badge: 'Needs you',
        hostId: 'h1',
        worktreeId: '__herdr__',
        paneKey: 't1',
        targetTab: 'feed',
        canCancel: false
      }
    ],
    4
  )
  assert.equal(mergedWidget.hostCount, 4)
  assert.equal(mergedWidget.onlineHostCount, 3)
  assert.equal(mergedWidget.activeAgents, 2)
  assert.equal(mergedWidget.pendingApprovals, 2)
  assert.equal(mergedWidget.items[0].worktreeId, '__herdr__')
}

console.log(
  'Unified shell removal, cross-backend projection, Feed bucketing, query filter, and counts invariants passed'
)
