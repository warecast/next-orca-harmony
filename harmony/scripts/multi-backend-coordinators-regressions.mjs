import assert from 'node:assert/strict'
import { selectUnifiedLiveViewSnapshot } from '../entry/src/main/ets/application/multi-backend-liveview-coordinator.ts'
import {
  assembleMultiBackendWidgetSummary,
  buildWidgetSyncSignature
} from '../entry/src/main/ets/application/multi-backend-widget-coordinator.ts'
import {
  mapStructuredEventToAttention,
  normalizeStructuredPermissionRequest
} from '../entry/src/main/ets/backends/core/structured-agent-port.ts'
import {
  mergeLiveViewCandidates,
  projectUnifiedItemsToLiveViewCandidates
} from '../entry/src/main/ets/liveview/multi-backend-live-view.ts'

// 1. Multi-backend unified LiveView candidate projection & merge invariants.
{
  const projected = projectUnifiedItemsToLiveViewCandidates([
    {
      key: 'herdr:h1:t1',
      backend: 'herdr',
      hostId: 'h1',
      hostName: 'DevBox',
      title: 'Approve rm',
      subtitle: 't1',
      preview: '',
      attention: 'needs_you',
      blockedKind: 'permission',
      activityAt: 200,
      isFinished: false,
      workspace: '',
      pane: '',
      terminalAddress: 't1',
      orcaFeedId: ''
    },
    {
      key: 'tmux:t1:%0',
      backend: 'tmux',
      hostId: 't1',
      hostName: 'Linux',
      title: 'cargo build',
      subtitle: '%0',
      preview: '',
      attention: 'working',
      blockedKind: '',
      activityAt: 300,
      isFinished: false,
      workspace: '',
      pane: '%0',
      terminalAddress: '%0',
      orcaFeedId: ''
    },
    {
      key: 'ssh:s1:pty',
      backend: 'ssh',
      hostId: 's1',
      hostName: 'Bastion',
      title: 'Deploy failed',
      subtitle: 'pty',
      preview: '',
      attention: 'error',
      blockedKind: '',
      activityAt: 400,
      isFinished: false,
      workspace: '',
      pane: 'pty',
      terminalAddress: 'pty',
      orcaFeedId: ''
    },
    {
      key: 'ssh:s2:pty',
      backend: 'ssh',
      hostId: 's2',
      hostName: 'IdleBox',
      title: 'Shell',
      subtitle: 'pty',
      preview: '',
      attention: 'idle',
      blockedKind: '',
      activityAt: 999,
      isFinished: true,
      workspace: '',
      pane: 'pty',
      terminalAddress: 'pty',
      orcaFeedId: ''
    },
    {
      key: 'herdr:h2:t2',
      backend: 'herdr',
      hostId: 'h2',
      hostName: 'DoneBox',
      title: 'Done',
      subtitle: 't2',
      preview: '',
      attention: 'done',
      blockedKind: '',
      activityAt: 888,
      isFinished: true,
      workspace: '',
      pane: '',
      terminalAddress: 't2',
      orcaFeedId: ''
    }
  ])
  assert.equal(projected.length, 3, 'idle/done items must be filtered out of LiveView')
  assert.equal(projected[0].agentName, 'Herdr')
  assert.equal(projected[0].phase, 'approval')
  assert.equal(projected[1].agentName, 'tmux')
  assert.equal(projected[2].agentName, 'SSH')

  const merged = mergeLiveViewCandidates(
    [
      {
        key: 'orca:o1',
        backend: 'orca',
        priority: 1,
        activityAt: 500,
        hostId: 'o1',
        hostName: 'Mac',
        worktreeId: 'w1',
        paneKey: 'p1',
        agentName: 'claude',
        agentType: 'claude',
        isBot: false,
        title: 'Orca running',
        phase: 'running'
      },
      {
        key: 'herdr:h1:t1',
        backend: 'herdr',
        priority: 0,
        activityAt: 100,
        hostId: 'h1',
        hostName: 'DevBox',
        worktreeId: '',
        paneKey: 't1',
        agentName: 'Herdr',
        agentType: 'Herdr',
        isBot: false,
        title: 'Duplicate',
        phase: 'approval'
      }
    ],
    projected
  )
  assert.deepEqual(
    merged.map((m) => m.key),
    ['herdr:h1:t1', 'orca:o1', 'tmux:t1:%0', 'ssh:s1:pty']
  )
}

// 2. ACP-aligned StructuredAgentPort normalization and attention mapping.
{
  assert.equal(
    normalizeStructuredPermissionRequest('acp', '', 'r1', 'Write file', '', [], 100),
    null
  )
  const req = normalizeStructuredPermissionRequest(
    'acp',
    'sess-1',
    'req-9',
    '',
    'Run pnpm test',
    [
      { id: 'allow', label: 'Allow once', kind: 'allow_once' },
      { id: '', label: 'Bad option', kind: 'custom' },
      { id: 'deny', label: 'Deny', kind: 'deny' }
    ],
    200
  )
  assert.deepEqual(req, {
    requestId: 'req-9',
    backend: 'acp',
    sessionId: 'sess-1',
    title: 'Permission required',
    detail: 'Run pnpm test',
    options: [
      { id: 'allow', label: 'Allow once', kind: 'allow_once' },
      { id: 'deny', label: 'Deny', kind: 'deny' }
    ],
    observedAt: 200
  })
  assert.equal(
    mapStructuredEventToAttention({
      backend: 'acp',
      sessionId: 's1',
      kind: 'state_update',
      text: '',
      state: 'blocked',
      observedAt: 1
    }),
    'needs_you'
  )
  assert.equal(
    mapStructuredEventToAttention({
      backend: 'acp',
      sessionId: 's1',
      kind: 'agent_message_chunk',
      text: 'hi',
      observedAt: 2
    }),
    'working'
  )
  assert.equal(
    mapStructuredEventToAttention({
      backend: 'acp',
      sessionId: 's1',
      kind: 'state_update',
      text: '',
      state: 'done',
      observedAt: 3
    }),
    'done'
  )
}

// 3. Protocol-agnostic Widget & LiveView coordinators.
{
  const sigA = buildWidgetSyncSignature({
    hostCount: 1,
    onlineHostCount: 1,
    activeAgents: 2,
    pendingApprovals: 1,
    language: 'zh',
    items: [
      {
        backend: 'orca',
        title: 'Task A',
        subtitle: 'Mac',
        tone: 'attention',
        badge: 'Action',
        hostId: 'h1',
        worktreeId: 'w1',
        paneKey: 'p1',
        targetTab: 'feed',
        canCancel: true
      }
    ]
  })
  const sigB = buildWidgetSyncSignature({
    hostCount: 1,
    onlineHostCount: 1,
    activeAgents: 2,
    pendingApprovals: 1,
    language: 'en',
    items: [
      {
        backend: 'orca',
        title: 'Task A',
        subtitle: 'Mac',
        tone: 'attention',
        badge: 'Action',
        hostId: 'h1',
        worktreeId: 'w1',
        paneKey: 'p1',
        targetTab: 'feed',
        canCancel: true
      }
    ]
  })
  assert.notEqual(sigA, sigB, 'widget sync signature must vary on language change')

  const sigBackendTmux = buildWidgetSyncSignature({
    hostCount: 1,
    onlineHostCount: 1,
    activeAgents: 2,
    pendingApprovals: 1,
    language: 'zh',
    items: [
      {
        backend: 'tmux',
        title: 'Task A',
        subtitle: 'Mac',
        tone: 'attention',
        badge: 'Action',
        hostId: 'h1',
        worktreeId: 'w1',
        paneKey: 'p1',
        targetTab: 'feed',
        canCancel: true
      }
    ]
  })
  assert.notEqual(sigA, sigBackendTmux, 'widget sync signature must vary on item backend change')

  const emptyOrca = {
    hostCount: 0,
    onlineHostCount: 0,
    activeAgents: 0,
    pendingApprovals: 0,
    completedCount: 0,
    language: 'zh',
    items: []
  }
  const mergedRunning = assembleMultiBackendWidgetSummary(
    emptyOrca,
    {
      extras: [
        { hostCount: 1, onlineHostCount: 1, activeCount: 1, pendingCount: 0, completedCount: 0 }
      ],
      items: [
        {
          backend: 'herdr',
          title: 'Build',
          subtitle: 'DevBox',
          tone: 'running',
          badge: 'Running',
          hostId: 'h1',
          worktreeId: '',
          paneKey: 't1',
          targetTab: 'feed',
          canCancel: false
        }
      ]
    },
    4
  )
  const mergedDone = assembleMultiBackendWidgetSummary(
    emptyOrca,
    {
      extras: [
        { hostCount: 1, onlineHostCount: 1, activeCount: 0, pendingCount: 0, completedCount: 1 }
      ],
      items: [
        {
          backend: 'herdr',
          title: 'Build',
          subtitle: 'DevBox',
          tone: 'done',
          badge: 'Done',
          hostId: 'h1',
          worktreeId: '',
          paneKey: 't1',
          targetTab: 'feed',
          canCancel: false
        }
      ]
    },
    4
  )
  const sigMergedRunning = buildWidgetSyncSignature({
    hostCount: mergedRunning.hostCount,
    onlineHostCount: mergedRunning.onlineHostCount,
    activeAgents: mergedRunning.activeAgents,
    pendingApprovals: mergedRunning.pendingApprovals,
    completedCount: mergedRunning.completedCount ?? 0,
    language: 'zh',
    items: mergedRunning.items
  })
  const sigMergedDone = buildWidgetSyncSignature({
    hostCount: mergedDone.hostCount,
    onlineHostCount: mergedDone.onlineHostCount,
    activeAgents: mergedDone.activeAgents,
    pendingApprovals: mergedDone.pendingApprovals,
    completedCount: mergedDone.completedCount ?? 0,
    language: 'zh',
    items: mergedDone.items
  })
  assert.notEqual(
    sigMergedRunning,
    sigMergedDone,
    'merged widget sync signature must change when external Herdr session finishes'
  )

  const widgetMerged = assembleMultiBackendWidgetSummary(
    {
      hostCount: 1,
      onlineHostCount: 1,
      activeAgents: 1,
      pendingApprovals: 0,
      language: 'zh',
      items: []
    },
    {
      extras: [{ hostCount: 2, onlineHostCount: 1, activeCount: 1, pendingCount: 1 }],
      items: [
        {
          backend: 'ssh',
          title: 'Bastion',
          subtitle: 'ops',
          tone: 'attention',
          badge: 'SSH',
          hostId: 's1',
          worktreeId: '',
          paneKey: 'pty',
          targetTab: 'feed',
          canCancel: false
        }
      ]
    },
    4
  )
  assert.equal(widgetMerged.hostCount, 3)
  assert.equal(widgetMerged.pendingApprovals, 1)
  assert.equal(widgetMerged.items[0].backend, 'ssh')

  assert.equal(selectUnifiedLiveViewSnapshot([], [], [], 1000), null)
  const lv = selectUnifiedLiveViewSnapshot(
    [
      {
        key: 'orca:o1',
        backend: 'orca',
        priority: 1,
        activityAt: 200,
        hostId: 'o1',
        hostName: 'Mac',
        worktreeId: 'w1',
        paneKey: 'p1',
        agentName: 'claude',
        agentType: 'claude',
        isBot: false,
        title: 'Running',
        phase: 'running',
        startedAtMs: 100
      }
    ],
    [
      {
        key: 'herdr:h1:t1',
        backend: 'herdr',
        hostId: 'h1',
        hostName: 'Dev',
        title: 'Approve?',
        subtitle: 't1',
        preview: '',
        attention: 'needs_you',
        blockedKind: 'permission',
        activityAt: 300,
        isFinished: false,
        workspace: '',
        pane: '',
        terminalAddress: 't1',
        orcaFeedId: ''
      }
    ],
    [
      {
        key: 'orca:done',
        backend: 'orca',
        priority: 3,
        activityAt: 500,
        hostId: '',
        hostName: 'Mac',
        worktreeId: '',
        paneKey: '',
        agentName: 'codex',
        agentType: 'codex',
        isBot: false,
        title: 'Finished',
        phase: 'completed',
        startedAtMs: 500
      }
    ],
    1000
  )
  assert.equal(lv?.primary.key, 'herdr:h1:t1')
  assert.equal(lv?.totalSessionCount, 3)
  assert.equal(lv?.sessions[2].key, 'orca:done')
}

console.log('Multi-backend LiveView, Widget, and StructuredAgentPort coordinator invariants passed')
