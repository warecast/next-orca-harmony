import assert from 'node:assert/strict'
import { buildAgentList } from '../../mobile/src/agents/agent-list-model.ts'
import { validateHostname } from '../../mobile/src/transport/hosts/host-endpoint-hostname.ts'
import { markdownPlainLine } from '../../src/shared/markdown/markdown-plain-line.ts'
import { reservePhoneAlertCooldown } from '../../src/shared/notifications/notification-burst-cooldown.ts'

const NOW = 1_000_000
const makeAgentEntry = (paneKey, status, unread, childOf) => ({
  worktreeId: 'wt-1',
  workspaceName: 'ws',
  repo: 'repo',
  branch: 'main',
  agent: {
    paneKey,
    parentPaneKey: childOf ?? null,
    state: 'done',
    agentType: 'claude',
    prompt: paneKey,
    taskTitle: null,
    displayName: null,
    lastAssistantMessage: null,
    toolName: null,
    toolInput: null,
    interrupted: false,
    stateStartedAt: NOW,
    updatedAt: NOW,
    activity: {
      listed: true,
      status,
      unread,
      clearable: false,
      sortAt: NOW,
      title: paneKey,
      ...(childOf ? { childOf } : {})
    }
  }
})

{
  const input = {
    hosts: [{ id: 'h1' }],
    hostStates: { h1: 'connected' },
    worktreeInfo: {
      h1: {
        hostId: 'h1',
        totalWorktrees: 1,
        activeCount: 1,
        agents: [
          makeAgentEntry('lead', 'done', false),
          makeAgentEntry('worker-read', 'done', false, 'lead'),
          makeAgentEntry('worker-unread', 'done', true, 'lead')
        ]
      }
    },
    now: NOW
  }
  const { sections } = buildAgentList(input, {
    view: { groupBy: 'desktop', unreadOnly: true, showWorkers: true },
    hostFilter: null,
    query: ''
  })
  assert.equal(sections.length, 1)
  assert.equal(sections[0].rows.length, 1)
  assert.deepEqual(
    sections[0].rows[0].workers.map((worker) => worker.key),
    ['h1:worker-unread']
  )
}

{
  const t = (key, fallback) => fallback ?? key
  assert.equal(validateHostname('my_dev_box.local', t), null)
  assert.notEqual(validateHostname('bad host', t), null)
  assert.notEqual(validateHostname('127.0.0.999', t), null)
}

{
  const recent = new Map()
  const first = reservePhoneAlertCooldown(
    recent,
    'h1:wt-1',
    { paneKey: 'pane-a', source: 'agent-task-complete', agentState: 'finished' },
    NOW
  )
  assert.ok(Array.isArray(first) && first.includes('h1:wt-1'))

  const siblingNeedsInput = reservePhoneAlertCooldown(
    recent,
    'h1:wt-1',
    { paneKey: 'pane-b', source: 'agent-task-complete', agentState: 'needs-input' },
    NOW + 100
  )
  assert.ok(Array.isArray(siblingNeedsInput) && siblingNeedsInput.length === 1)

  const duplicatePaneB = reservePhoneAlertCooldown(
    recent,
    'h1:wt-1',
    { paneKey: 'pane-b', source: 'agent-task-complete', agentState: 'needs-input' },
    NOW + 200
  )
  assert.equal(duplicatePaneB, null)

  const siblingFinished = reservePhoneAlertCooldown(
    recent,
    'h1:wt-1',
    { paneKey: 'pane-c', source: 'agent-task-complete', agentState: 'finished' },
    NOW + 300
  )
  assert.equal(siblingFinished, null)
}

{
  assert.equal(markdownPlainLine('Tom &amp; Jerry'), 'Tom & Jerry')
  assert.equal(markdownPlainLine('Use `&amp;` literally'), 'Use &amp; literally')
  assert.equal(markdownPlainLine('~~~ts const x = 1 ~~~'), 'const x = 1')
  assert.equal(markdownPlainLine('~~~sh echo ok'), 'echo ok')
}

console.log(
  'Upstream sync (v2026.12.4) unread worker filter, hostname underscore, sibling needs-input cooldown, and markdown plain-line invariants passed'
)
