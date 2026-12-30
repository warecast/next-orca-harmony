import assert from 'node:assert/strict'
import { existsSync, readFileSync } from 'node:fs'
import path from 'node:path'
import {
  DEFAULT_CARD_META_SLOTS,
  assignCardMetaFieldSlot,
  summarizeCardMetaSlots
} from '../entry/src/main/ets/application/card-meta-slots.ts'
import {
  computeAttentionCount,
  formatHostSummary,
  resolveLiveViewVisualMode
} from '../entry/src/main/ets/liveview/live-view-card-layout.ts'
import { projectUnifiedItemsToLiveViewCandidates } from '../entry/src/main/ets/liveview/multi-backend-live-view.ts'

const read = (rel) => readFileSync(path.resolve(rel), 'utf8')

// 1. Live View expanded visual mode & status-ring helpers.
{
  assert.equal(resolveLiveViewVisualMode(0), 'large')
  assert.equal(resolveLiveViewVisualMode(36), 'small')
  assert.equal(resolveLiveViewVisualMode(41), 'small')
  assert.equal(resolveLiveViewVisualMode(42), 'large')
  assert.equal(resolveLiveViewVisualMode(68), 'large')
  assert.equal(resolveLiveViewVisualMode(120), 'large')

  assert.equal(formatHostSummary([]), '')
  assert.equal(formatHostSummary([], 'Fallback Box'), 'Fallback Box')
  assert.equal(formatHostSummary(['Demo Box']), 'Demo Box')
  assert.equal(formatHostSummary(['Demo Box', 'demo box']), 'Demo Box')
  assert.equal(formatHostSummary(['Demo Box', 'Build #2', 'GPU-01']), 'Demo Box +2')

  assert.equal(
    computeAttentionCount({
      approvalCount: 2,
      runningCount: 1,
      errorCount: 1,
      completedCount: 3,
      unfinishedCount: 4,
      totalCount: 7
    }),
    3
  )
}

// 2. Shared compact meta slot summarization respects Left/Right/Hidden configuration.
{
  const defaultSummary = summarizeCardMetaSlots(DEFAULT_CARD_META_SLOTS, {
    host: 'Demo Box',
    cwd: '…/podpilot',
    statusLabel: 'Running',
    statusState: 'working',
    pr: '142'
  })
  assert.deepEqual(defaultSummary, {
    leftText: '…/podpilot · Demo Box',
    rightText: '#142',
    statusSide: 'right',
    statusLabel: 'Running',
    statusState: 'working',
    statusSolid: false
  })

  const customCfg = assignCardMetaFieldSlot(
    assignCardMetaFieldSlot(DEFAULT_CARD_META_SLOTS, 'status', 'left'),
    'host',
    'hidden'
  )
  const customSummary = summarizeCardMetaSlots(customCfg, {
    host: 'Demo Box',
    cwd: '…/podpilot',
    statusLabel: 'Approve',
    statusState: 'needs_you',
    statusSolid: true,
    pr: '#99'
  })
  assert.deepEqual(customSummary, {
    leftText: '…/podpilot',
    rightText: '#99',
    statusSide: 'left',
    statusLabel: 'Approve',
    statusState: 'needs_you',
    statusSolid: true
  })
}

// 3. Multi-backend Live View projection carries rich metadata while preserving agentName.
{
  const projected = projectUnifiedItemsToLiveViewCandidates([
    {
      key: 'herdr:h1:t1',
      backend: 'herdr',
      hostId: 'h1',
      hostName: 'Dev Box',
      title: 'api-auth',
      subtitle: 't1',
      preview: 'Run go test?',
      attention: 'needs_you',
      blockedKind: 'permission',
      activityAt: 200,
      isFinished: false,
      workspace: '/projects/api',
      pane: '',
      terminalAddress: 't1',
      orcaFeedId: '',
      agentType: 'claude',
      cwd: '…/projects/api',
      worktree: 'feat/auth',
      prNumber: '#42'
    }
  ])
  assert.equal(projected.length, 1)
  assert.equal(projected[0].agentName, 'Herdr')
  assert.equal(projected[0].agentType, 'claude')
  assert.equal(projected[0].cwd, '…/projects/api')
  assert.equal(projected[0].detail, 'Run go test?')
  assert.equal(projected[0].worktree, 'feat/auth')
  assert.equal(projected[0].pr, '#42')
}

// 4. LiveViewCardPage, live-view-service, OrcaFormAbility, and OrcaWidgetCard share unified design.
{
  const lvPage = read('harmony/entry/src/main/ets/pages/LiveViewCardPage.ets')
  assert.equal(lvPage.includes('resolveLiveViewCardDensity'), true)
  assert.equal(lvPage.includes('miniCards'), true)
  assert.equal(lvPage.includes('liveStatusRing'), true)
  assert.equal(lvPage.includes('ProgressType.Ring'), true)
  assert.equal(lvPage.includes('statusRingCounter'), true)
  assert.equal(lvPage.includes('effectiveHostSummary'), true)
  assert.equal(lvPage.includes('resolveLiveViewVisualMode'), true)

  const lvSvc = read('harmony/entry/src/main/ets/platform/live-view-service.ets')
  assert.equal(lvSvc.includes('loadCardMetaSlots'), true)
  assert.equal(lvSvc.includes('summarizeCardMetaSlots'), true)
  assert.equal(lvSvc.includes('hostSummary'), true)
  assert.equal(lvSvc.includes('live_view_podpilot_badge.png'), true)
  assert.equal(lvSvc.includes('live_view_orca'), false)
  assert.equal(
    existsSync(
      path.resolve('harmony/entry/src/main/resources/rawfile/live_view_podpilot_badge.png')
    ),
    true
  )
  assert.equal(
    existsSync(path.resolve('harmony/entry/src/main/resources/rawfile/live_view_orca_badge.png')),
    false
  )
  assert.equal(
    existsSync(path.resolve('harmony/entry/src/main/resources/rawfile/live_view_orca.png')),
    false
  )

  const widgetCard = read('harmony/entry/src/main/ets/formability/OrcaWidgetCard.ets')
  assert.equal(widgetCard.includes('resolveAgentIcon'), false)
  assert.equal(widgetCard.includes('widgetStatusRing'), true)
  assert.equal(widgetCard.includes('ProgressType.Ring'), true)
  assert.equal(widgetCard.includes('widgetRingCounter'), true)
  assert.equal(widgetCard.includes('widgetFeedCard'), true)
  assert.equal(widgetCard.includes('hostSummary'), true)

  const formAbility = read('harmony/entry/src/main/ets/formability/OrcaFormAbility.ets')
  assert.equal(formAbility.includes('loadCardMetaSlots'), true)
  assert.equal(formAbility.includes('summarizeCardMetaSlots'), true)
  assert.equal(formAbility.includes('formatHostSummary'), true)
}

console.log('Live View and Home Widget unified card design invariants passed')
