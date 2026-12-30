import assert from 'node:assert/strict'
import { readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'
import {
  pinchedTerminalTextScale,
  terminalFontPxForScale,
  terminalTextScaleForPx
} from '../entry/src/main/ets/application/terminal-font-scale.ts'
import { SingleFlightGenerationGuard } from '../entry/src/main/ets/backends/core/single-flight-guard.ts'
import {
  allowsMobilePushDelivery,
  DEFAULT_NOTIFICATION_DELIVERY,
  mobilePushAlertContent,
  readPushNotificationIdentity,
  reservePhoneAlertCooldown
} from '../entry/src/main/ets/notifications/notification-delivery-policy.ts'
import {
  AttentionEdgeTracker,
  computeSshReconnectDelayMs,
  extractSshHostKeyChallenge
} from '../entry/src/main/ets/backends/core/ssh-session-store-helpers.ts'
import {
  encodeSecretEnvelope,
  parseSecretEnvelope
} from '../entry/src/main/ets/security/secret-envelope.ts'
import {
  mergeLiveViewCandidates,
  projectUnifiedItemsToLiveViewCandidates
} from '../entry/src/main/ets/liveview/multi-backend-live-view.ts'
import {
  mapStructuredEventToAttention,
  normalizeStructuredPermissionRequest
} from '../entry/src/main/ets/backends/core/structured-agent-port.ts'

// 1. Secret envelope backward compatibility: dot (Orca/Herdr) and v1-colon (tmux).
{
  const dot = encodeSecretEnvelope('dot', 'nonceB64==', 'cipherAndTagB64==')
  assert.equal(dot, 'nonceB64==.cipherAndTagB64==')
  assert.deepEqual(parseSecretEnvelope('dot', dot), {
    nonceB64: 'nonceB64==',
    cipherAndTagB64: 'cipherAndTagB64=='
  })
  assert.equal(parseSecretEnvelope('dot', 'v1:a:b'), null)
  assert.equal(parseSecretEnvelope('dot', '.missing'), null)

  const colon = encodeSecretEnvelope('v1-colon', 'nonceB64==', 'cipherAndTagB64==')
  assert.equal(colon, 'v1:nonceB64==:cipherAndTagB64==')
  assert.deepEqual(parseSecretEnvelope('v1-colon', colon), {
    nonceB64: 'nonceB64==',
    cipherAndTagB64: 'cipherAndTagB64=='
  })
  assert.equal(parseSecretEnvelope('v1-colon', 'v2:a:b'), null)
  assert.equal(parseSecretEnvelope('v1-colon', 'nonce.cipher'), null)
}

// 2. Single HUKS vault gate: only security/huks-secret-vault.ets may import @kit.UniversalKeystoreKit.
{
  const huksFiles = []
  const scan = (dir) => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name)
      if (entry.isDirectory()) {
        scan(full)
      } else if (entry.name.endsWith('.ets') || entry.name.endsWith('.ts')) {
        const text = readFileSync(full, 'utf8')
        if (text.includes('@kit.UniversalKeystoreKit')) {
          huksFiles.push(path.relative(path.resolve('harmony/entry/src/main/ets'), full))
        }
      }
    }
  }
  scan(path.resolve('harmony/entry/src/main/ets'))
  assert.deepEqual(huksFiles, ['security/huks-secret-vault.ets'])
}

// 3. Single-track terminal gate: TerminalPane and terminal-surface-controller must not import DirectTransport.
{
  for (const rel of [
    'harmony/entry/src/main/ets/features/terminal/TerminalPane.ets',
    'harmony/entry/src/main/ets/features/terminal/TerminalSurfaceView.ets',
    'harmony/entry/src/main/ets/application/terminal-surface-controller.ets'
  ]) {
    const content = readFileSync(path.resolve(rel), 'utf8')
    assert.equal(
      content.includes('transport/direct-transport'),
      false,
      `${rel} must not import transport/direct-transport`
    )
    assert.equal(
      content.includes('session-command-service'),
      false,
      `${rel} must not import session-command-service`
    )
  }
}

// 4. Legacy HUKS alias and Preferences store name preservation check.
{
  const orcaStore = readFileSync(
    path.resolve('harmony/entry/src/main/ets/persistence/host-store.ets'),
    'utf8'
  )
  assert.ok(orcaStore.includes("'orca.harmony.host-secrets.v1'"))
  assert.ok(orcaStore.includes("'orca-harmony-hosts'"))

  const herdrStore = readFileSync(
    path.resolve('harmony/entry/src/main/ets/backends/herdr/herdr-host-store.ets'),
    'utf8'
  )
  assert.ok(herdrStore.includes("'podpilot.herdr.host-secrets.v1'"))
  assert.ok(herdrStore.includes("'podpilot-herdr-hosts'"))
  assert.ok(herdrStore.includes("envelopeFormat: 'dot'"))

  const tmuxStore = readFileSync(
    path.resolve('harmony/entry/src/main/ets/backends/tmux/tmux-host-store.ets'),
    'utf8'
  )
  assert.ok(tmuxStore.includes("'podpilot.tmux.host-secrets.v1'"))
  assert.ok(tmuxStore.includes("'podpilot_tmux_hosts'"))
  assert.ok(tmuxStore.includes("envelopeFormat: 'v1-colon'"))
}

// 5. Shared SSH reconnect backoff, host-key challenge extraction, and attention edge tracker.
{
  assert.equal(computeSshReconnectDelayMs(1, 2000, 4, 30000), 2000)
  assert.equal(computeSshReconnectDelayMs(2, 2000, 4, 30000), 4000)
  assert.equal(computeSshReconnectDelayMs(5, 2000, 4, 30000), 30000)
  assert.equal(computeSshReconnectDelayMs(9, 1500, 5, 30000), 30000)

  assert.deepEqual(extractSshHostKeyChallenge('host_key_unknown', 'SHA256:abc', 'ssh-ed25519'), {
    errorCode: 'host_key_unknown',
    fingerprint: 'SHA256:abc',
    keyType: 'ssh-ed25519'
  })
  assert.deepEqual(extractSshHostKeyChallenge('host_key_mismatch', 'SHA256:def', 'rsa'), {
    errorCode: 'host_key_mismatch',
    fingerprint: 'SHA256:def',
    keyType: 'rsa'
  })
  assert.equal(extractSshHostKeyChallenge('auth_failed', 'SHA256:abc', 'ssh-ed25519'), null)

  const tracker = new AttentionEdgeTracker()
  assert.equal(tracker.observe('h1:p1', 'working'), false)
  assert.equal(tracker.observe('h1:p1', 'needs_you'), true)
  assert.equal(tracker.observe('h1:p1', 'needs_you'), false)
  assert.equal(tracker.observe('h1:p1', 'done'), false)
  assert.equal(tracker.observe('h1:p1', 'needs_you'), true)
  tracker.deleteHostPrefix('h1')
  assert.equal(tracker.observe('h1:p1', 'needs_you'), true)
}

// 6. Concurrent open() generation guard drops stale callbacks.
{
  const guard = new SingleFlightGenerationGuard()
  const delivered = []
  const gen1 = guard.next()
  const gen2 = guard.next()
  const onCallback = (gen, payload) => {
    if (guard.isCurrent(gen)) {
      delivered.push(payload)
    }
  }
  onCallback(gen1, 'stale-output-1')
  onCallback(gen2, 'live-output-2')
  onCallback(gen1, 'stale-error-1')
  assert.deepEqual(delivered, ['live-output-2'])
}

// 7. P0 SSH pair config i18n keys must all exist in the matching English locale JSON.
{
  const flattenKeys = (obj, prefix = '', out = new Set()) => {
    for (const [k, v] of Object.entries(obj)) {
      const next = prefix ? `${prefix}.${k}` : k
      if (v && typeof v === 'object' && !Array.isArray(v)) {
        flattenKeys(v, next, out)
      } else {
        out.add(next)
      }
    }
    return out
  }
  const cases = [
    [
      'harmony/entry/src/main/ets/backends/herdr/herdr-backend-plugin.ets',
      'harmony/i18n/locales/en/herdr.json'
    ],
    [
      'harmony/entry/src/main/ets/backends/tmux/tmux-backend-plugin.ets',
      'harmony/i18n/locales/en/tmux.json'
    ]
  ]
  for (const [pluginRel, localeRel] of cases) {
    const pluginSrc = readFileSync(path.resolve(pluginRel), 'utf8')
    const localeKeys = flattenKeys(JSON.parse(readFileSync(path.resolve(localeRel), 'utf8')))
    const block = /getSshPairConfig\(\)[\s\S]*?return\s*\{([\s\S]*?)\}/.exec(pluginSrc)
    assert.ok(block, `${pluginRel} must define getSshPairConfig()`)
    const matches = [...block[1].matchAll(/\b\w+Key:\s*'([^']+)'/g)]
    assert.ok(matches.length >= 5, `${pluginRel} must declare all 5 explicit pair i18n keys`)
    for (const m of matches) {
      assert.ok(localeKeys.has(m[1]), `${pluginRel} references missing i18n key "${m[1]}"`)
    }
  }
}

// 8. Pure notification delivery policy & terminal font scale invariants.
{
  assert.equal(
    allowsMobilePushDelivery(DEFAULT_NOTIFICATION_DELIVERY, {
      type: 'notification',
      source: 'agent-task-complete',
      agentState: 'finished',
      desktopAway: true
    }),
    true
  )
  assert.equal(
    allowsMobilePushDelivery(
      { ...DEFAULT_NOTIFICATION_DELIVERY, onlyWhenAgentNeedsInput: true },
      {
        type: 'notification',
        source: 'agent-task-complete',
        agentState: 'finished',
        desktopAway: true
      }
    ),
    false
  )
  assert.equal(
    allowsMobilePushDelivery(
      { ...DEFAULT_NOTIFICATION_DELIVERY, onlyWhenAgentNeedsInput: true },
      {
        type: 'notification',
        source: 'agent-task-complete',
        agentState: 'blocked',
        desktopAway: true
      }
    ),
    true
  )
  const content = mobilePushAlertContent({
    type: 'notification',
    source: 'agent-task-complete',
    agentState: 'waiting',
    notificationSeq: 4,
    notificationEpoch: 'ep-1',
    title: '  Title   here  ',
    body: 'Body text'
  })
  assert.equal(content?.agentState, 'needs-input')
  assert.equal(content?.title, 'Title here')
  assert.equal(
    mobilePushAlertContent({
      type: 'notification',
      source: 'unknown-source',
      notificationSeq: 1,
      notificationEpoch: 'ep-1',
      title: 'x',
      body: 'y'
    }),
    null
  )
  const recent = new Map()
  assert.deepEqual(
    reservePhoneAlertCooldown(
      recent,
      'ws1',
      { paneKey: 'p1', source: 'agent-task-complete', agentState: 'done' },
      1000
    ),
    ['ws1', '["ws1","p1"]']
  )
  assert.equal(
    reservePhoneAlertCooldown(
      recent,
      'ws1',
      { paneKey: 'p2', source: 'agent-task-complete', agentState: 'done' },
      2000
    ),
    null
  )
  assert.deepEqual(
    reservePhoneAlertCooldown(
      recent,
      'ws1',
      { paneKey: 'p2', source: 'agent-task-complete', agentState: 'waiting' },
      2000
    ),
    ['["ws1","p2"]']
  )
  assert.deepEqual(
    readPushNotificationIdentity({
      notificationId: 'n1',
      notificationEpoch: 'e1',
      notificationSeq: 3
    }),
    { notificationId: 'n1', notificationEpoch: 'e1', notificationSeq: 3 }
  )
  assert.equal(
    readPushNotificationIdentity({
      notificationId: '',
      notificationEpoch: 'e1',
      notificationSeq: 3
    }),
    null
  )
  assert.equal(terminalFontPxForScale(1), 13)
  assert.equal(terminalFontPxForScale(5), 26)
  assert.equal(terminalFontPxForScale(0.1), 8)
  assert.equal(terminalTextScaleForPx(13), 1)
  assert.equal(pinchedTerminalTextScale(1, 1.03), 1)
  assert.equal(terminalFontPxForScale(pinchedTerminalTextScale(1, 1.2)), 16)
}

// 9. Multi-backend unified LiveView candidate projection & merge invariants.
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

// 10. ACP-aligned StructuredAgentPort normalization and attention mapping.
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

console.log(
  'Wave 1 substrate invariants (HUKS vault, envelopes, SSH helpers, terminal single-track) passed'
)
