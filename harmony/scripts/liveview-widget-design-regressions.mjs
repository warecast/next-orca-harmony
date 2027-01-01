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
  extractHostInitial,
  formatHostSummary,
  formatLiveViewOverflowSummary,
  resolveLiveViewMaxRows,
  resolveLiveViewVisualMode
} from '../entry/src/main/ets/liveview/live-view-card-layout.ts'
import { selectUnifiedLiveViewSnapshot } from '../entry/src/main/ets/application/multi-backend-liveview-coordinator.ts'
import { projectUnifiedItemsToLiveViewCandidates } from '../entry/src/main/ets/liveview/multi-backend-live-view.ts'
import {
  buildStructuredNotificationContent,
  isOpaqueTerminalTitle,
  localizeBlockedKind,
  resolveReadableSessionTitle
} from '../entry/src/main/ets/notifications/notification-content-builder.ts'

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

  // M5 2-column miniCards, host initial badge, overflow summary, and completed-state retention.
  assert.equal(resolveLiveViewMaxRows('miniCards', 80), 2)
  assert.equal(extractHostInitial('Floyd Dev'), 'F')
  assert.equal(extractHostInitial(''), 'P')
  assert.equal(
    formatLiveViewOverflowSummary(
      { hiddenCompleted: 2, hiddenUnfinished: 0, totalHidden: 2 },
      {
        approvalCount: 0,
        runningCount: 0,
        errorCount: 0,
        completedCount: 4,
        unfinishedCount: 0,
        totalCount: 4
      },
      { done: '已完成', unfinished: '进行中', approval: '待审批', running: '运行中', error: '出错' }
    ),
    '已完成 +2'
  )
  const doneOnly = [
    {
      key: 'done-1',
      backend: 'orca',
      priority: 3,
      activityAt: 200,
      hostId: 'h1',
      hostName: 'Floyd Dev',
      worktreeId: 'w1',
      paneKey: 'p1',
      agentName: 'Claude',
      agentType: 'claude',
      isBot: false,
      title: 'Finished task',
      phase: 'completed',
      startedAtMs: 200
    }
  ]
  assert.equal(selectUnifiedLiveViewSnapshot([], [], doneOnly, 300, 16), null)
  assert.equal(
    selectUnifiedLiveViewSnapshot([], [], doneOnly, 300, 16, true)?.primary.key,
    'done-1'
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

  const feedStore = read('harmony/entry/src/main/ets/backends/orca/orca-feed-store.ets')
  const publishStart = feedStore.indexOf('private async publishWidgetStatus(')
  const publishEnd = feedStore.indexOf('beginUserLiveView(', publishStart)
  assert.ok(publishStart !== -1 && publishEnd > publishStart, 'publishWidgetStatus must exist')
  const publishBody = feedStore.slice(publishStart, publishEnd)
  const assembleIdx = publishBody.indexOf('assembleMultiBackendWidgetSummary(')
  const sigIdx = publishBody.indexOf('buildWidgetSyncSignature(')
  assert.ok(
    assembleIdx !== -1 && sigIdx > assembleIdx,
    'publishWidgetStatus must merge external backends before building widget signature'
  )
  const completedStart = feedStore.indexOf('handleAgentTaskCompleted(')
  const completedEnd = feedStore.indexOf('async syncLiveViewStatus(', completedStart)
  assert.ok(
    completedStart !== -1 && completedEnd > completedStart,
    'handleAgentTaskCompleted must exist'
  )
  assert.equal(
    feedStore.slice(completedStart, completedEnd).includes('syncFormWidgetStatus(true)'),
    true,
    'handleAgentTaskCompleted must trigger immediate widget sync'
  )

  const shellStore = read('harmony/entry/src/main/ets/state/ShellStore.ets')
  const contribStart = shellStore.indexOf('collectExternalWidgetContributions(')
  const contribEnd = shellStore.indexOf('getTerminalDriver(', contribStart)
  assert.ok(contribStart !== -1 && contribEnd > contribStart)
  assert.equal(
    shellStore.slice(contribStart, contribEnd).includes('completedCount'),
    true,
    'collectExternalWidgetContributions must forward completedCount'
  )

  const orcaStore = read('harmony/entry/src/main/ets/backends/orca/orca-backend-store.ets')
  const activityStart = orcaStore.indexOf('private async handleHostActivitySignal(')
  const activityEnd = orcaStore.indexOf('dispose(): void', activityStart)
  assert.ok(activityStart !== -1 && activityEnd > activityStart)
  assert.equal(
    orcaStore.slice(activityStart, activityEnd).includes('activityRefreshPending'),
    true,
    'handleHostActivitySignal must queue concurrent refresh signals via activityRefreshPending'
  )
}

// 5. Notification content builder eliminates opaque titles like "T18 N" and covers WHO/WHERE/WHAT/OPTIONS.
{
  assert.equal(isOpaqueTerminalTitle('T18 N'), true)
  assert.equal(isOpaqueTerminalTitle('t18'), true)
  assert.equal(isOpaqueTerminalTitle('%12'), true)
  assert.equal(isOpaqueTerminalTitle('bash'), true)
  assert.equal(isOpaqueTerminalTitle('podpilot-core'), false)
  assert.equal(
    resolveReadableSessionTitle('T18 N', 'claude', '/work/orca-harmony', 'PodPilot'),
    'orca-harmony'
  )
  assert.equal(localizeBlockedKind('permission', true), '待审批')
  assert.equal(localizeBlockedKind('question', true), '待回答')
  assert.equal(localizeBlockedKind('permission', false), 'Approval')

  const notif = buildStructuredNotificationContent({
    rawTitle: 'T18 N',
    rawBody: 'Allow running pnpm test?',
    agentType: 'claude',
    hostName: 'Mac Studio',
    backendLabel: 'Herdr',
    cwd: '/work/orca-harmony',
    state: 'approval',
    blockedKind: 'permission',
    options: ['Allow once', 'Always allow', 'Deny'],
    isZh: true
  })
  assert.equal(notif.title.includes('T18'), false)
  assert.equal(notif.title.includes('Claude'), true)
  assert.equal(notif.title.includes('Mac Studio'), true)
  assert.equal(notif.preview.includes('pnpm test'), true)
  assert.equal(notif.expandedBody.includes('Allow once'), true)
  assert.equal(notif.additionalText.includes('待审批'), true)

  const homeTabCfg = read('harmony/entry/src/main/ets/features/home/HomeTabConfig.ets')
  assert.equal(homeTabCfg.includes("sys.symbol.robot'"), false, 'BOT tab must unify on robots_fill')
  assert.equal(
    (homeTabCfg.match(/robots_fill/g) || []).length,
    2,
    'BOT tab unselected & selected icons must both use robots_fill'
  )

  const lvPage = read('harmony/entry/src/main/ets/pages/LiveViewCardPage.ets')
  assert.equal(lvPage.includes('row.d || row.l'), true, 'LiveView miniCards must prioritize row.d')
  assert.equal(
    lvPage.includes('.vertical(true)'),
    true,
    'LiveView 2-col layout must render vertical divider'
  )
  assert.equal(
    lvPage.includes('effectiveHostInitial()'),
    true,
    'LiveView footer must render host initial badge'
  )
  assert.equal(
    lvPage.includes('effectiveOverflowSummary()'),
    true,
    'LiveView footer must render overflow summary'
  )

  const notifCtrl = read(
    'harmony/entry/src/main/ets/notifications/local-notification-controller.ets'
  )
  assert.equal(notifCtrl.includes('buildStructuredNotificationContent'), true)
  assert.equal(notifCtrl.includes('NOTIFICATION_CONTENT_LONG_TEXT'), true)
}

console.log('Live View and Home Widget unified card design invariants passed')
