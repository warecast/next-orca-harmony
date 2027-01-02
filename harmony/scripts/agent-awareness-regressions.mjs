import assert from 'node:assert/strict'
import {
  classifyNeedYouKind,
  classifyOscNotificationSignal,
  classifyOscTitleSignal,
  countAgentAttention,
  fromUnifiedInboxItem,
  mergeAgentSignal,
  normalizeOsc7501Signal,
  sortAgentSnapshots
} from '../entry/src/main/ets/application/agent-awareness/agent-signal-normalizer.ts'
import {
  AgentSubmissionGuard,
  ReminderNoiseBudget
} from '../entry/src/main/ets/application/agent-awareness/agent-attention-coordinator.ts'
import { buildNativeReminderSummary } from '../entry/src/main/ets/application/native-reminder-summary.ts'
import { TerminalOscObserver } from '../entry/src/main/ets/backends/core/terminal-osc-observer.ts'

// 1. Extended OSC 0 / 2 / 9 / 99 / 777 parsing (chunk-safe)
{
  const titles = []
  const notes = []
  const observer = new TerminalOscObserver({
    onTitle: (ev) => titles.push(ev),
    onNotification: (ev) => notes.push(ev)
  })
  observer.feed('\x1b]2;\u280b Claude Code - working\x07', 100)
  observer.feed('\x1b]9;Claude needs permission to run rm\x1b\\', 200)
  observer.feed('\x1b]9;4;1;50\x07', 210) // progress ignored
  observer.feed('\x1b]777;notify;Codex;Please sign in\x07', 300)
  observer.feed('\x1b]99;i=1:u=2:p=title;Approval required\x1b\\', 400)

  assert.equal(titles.length, 1)
  assert.equal(titles[0].code, '2')
  assert.equal(notes.length, 3)
  assert.equal(notes[0].code, '9')
  assert.equal(notes[1].code, '777')
  assert.equal(notes[1].title, 'Codex')
  assert.equal(notes[2].code, '99')
  assert.equal(notes[2].urgency, 'critical')

  const tSig = classifyOscTitleSignal(titles[0])
  assert.ok(tSig)
  assert.equal(tSig.state, 'working')
  assert.equal(tSig.agentType, 'claude')

  const permSig = classifyOscNotificationSignal(notes[0])
  assert.ok(permSig)
  assert.equal(permSig.state, 'needs_you')
  assert.equal(permSig.needYouKind, 'permission')

  const authSig = classifyOscNotificationSignal(notes[1])
  assert.ok(authSig)
  assert.equal(authSig.needYouKind, 'auth')
}

// 2. Layered signal priority: OSC 7501 beats weak title update
{
  const osc7501 = normalizeOsc7501Signal({
    state: 'blocked',
    kind: 'question',
    msg: 'Pick migration strategy',
    title: 'Codex',
    app: 'codex',
    id: 's1',
    observedAt: 1000
  })
  const weakTitle = classifyOscTitleSignal({
    code: '2',
    title: 'Codex',
    observedAt: 2000
  })
  assert.ok(weakTitle)
  const merged = mergeAgentSignal(osc7501, weakTitle, 60_000)
  assert.equal(merged.state, 'needs_you')
  assert.equal(merged.source, 'osc7501')
  assert.equal(merged.needYouKind, 'question')

  // Fresh signal after stale window overrides older signal
  const afterStale = mergeAgentSignal(osc7501, { ...weakTitle, observedAt: 120_000 }, 60_000)
  assert.equal(afterStale.source, 'osc_title')
}

// 3. Need-You kind classification & terminal-only safety invariant
{
  assert.equal(classifyNeedYouKind('permission', ''), 'permission')
  assert.equal(classifyNeedYouKind('', 'Please sign in with OAuth'), 'auth')
  assert.equal(classifyNeedYouKind('', 'Waiting for your input'), 'input')
  assert.equal(classifyNeedYouKind('', 'Which option should I pick?'), 'question')

  const herdrItem = fromUnifiedInboxItem(
    {
      key: 'herdr:h1:t1',
      backend: 'herdr',
      hostId: 'h1',
      hostName: 'devbox',
      title: 'Claude Code',
      subtitle: 'devbox',
      preview: 'Allow bash npm test?',
      attention: 'needs_you',
      blockedKind: 'permission',
      activityAt: 5000,
      isFinished: false,
      workspace: '/home/dev/podpilot',
      pane: 't1',
      terminalAddress: 't1',
      orcaFeedId: ''
    },
    true
  )
  assert.equal(herdrItem.needYou?.canSubmitDirectly, false)
  assert.equal(herdrItem.needYou?.submitHint, 'open_terminal')

  const guard = new AgentSubmissionGuard()
  assert.equal(guard.begin(herdrItem.key, herdrItem.needYou), null)

  // Structured item allows single-flight submit & blocks double-tap / stale revision
  const orcaItem = fromUnifiedInboxItem(
    {
      key: 'orca:h2:p1',
      backend: 'orca',
      hostId: 'h2',
      hostName: 'mac-mini',
      title: 'Codex',
      subtitle: 'mac-mini',
      preview: 'Approve patch?',
      attention: 'needs_you',
      blockedKind: 'approval',
      activityAt: 7000,
      isFinished: false,
      workspace: '/Users/dev/app',
      pane: 'p1',
      terminalAddress: '',
      orcaFeedId: 'feed-123'
    },
    true
  )
  const ticket1 = guard.begin(orcaItem.key, orcaItem.needYou)
  assert.ok(ticket1)
  assert.equal(guard.begin(orcaItem.key, orcaItem.needYou), null)
  assert.equal(guard.complete({ ...ticket1, generation: 999 }, true), false)
  assert.equal(guard.complete(ticket1, true), true)
  assert.equal(guard.begin(orcaItem.key, orcaItem.needYou), null)

  // Noise budget suppresses foreground target & cooldown duplicates
  const budget = new ReminderNoiseBudget(15_000)
  assert.equal(
    budget.evaluate(herdrItem, {
      enabled: true,
      viewingBackend: 'herdr',
      viewingHostId: 'h1',
      viewingTargetId: 't1',
      nowMs: 1000
    }).reason,
    'suppressed_viewing'
  )
  assert.equal(budget.evaluate(herdrItem, { enabled: true, nowMs: 1000 }).shouldNotify, true)
  assert.equal(
    budget.evaluate(herdrItem, { enabled: true, nowMs: 5000 }).reason,
    'suppressed_cooldown'
  )
  assert.equal(budget.evaluate(herdrItem, { enabled: true, nowMs: 20_000 }).shouldNotify, true)

  // Zero-Orca native reminder synthesis
  const ordered = sortAgentSnapshots([herdrItem])
  const counts = countAgentAttention(ordered)
  assert.equal(counts.needsYou, 1)
  const summary = buildNativeReminderSummary(ordered, true, 4)
  assert.equal(summary.hasActionable, true)
  assert.equal(summary.needsYouCount, 1)
  assert.ok(summary.capsuleTitle.includes('1'))
  assert.ok(summary.primary?.badge === '待授权')
  assert.ok(summary.primary?.headline.includes('podpilot'))
}

console.log(
  'Agent Awareness, OSC 0/2/9/99/777, submission guard, and native reminder checks passed'
)
