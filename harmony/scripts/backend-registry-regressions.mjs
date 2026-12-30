import assert from 'node:assert/strict'
import { readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'
import {
  countUnifiedAttention,
  filterUnifiedInbox,
  sortUnifiedInbox
} from '../entry/src/main/ets/application/unified-inbox.ts'
import { mergeMultiBackendWidgetSummary } from '../entry/src/main/ets/application/multi-backend-widget-summary.ts'
import {
  createDefaultBackendRegistry,
  defaultBackendRegistry
} from '../entry/src/main/ets/backends/core/backend-registry.ts'
import {
  BackendRuntimeRegistry,
  resolveNotificationTarget
} from '../entry/src/main/ets/backends/core/backend-runtime-registry.ts'
import {
  BACKEND_HERDR,
  BACKEND_ORCA,
  BACKEND_REX,
  BACKEND_SSH,
  BACKEND_TMUX,
  REX_BACKEND_DESCRIPTOR,
  SSH_BACKEND_DESCRIPTOR,
  TMUX_BACKEND_DESCRIPTOR
} from '../entry/src/main/ets/backends/core/backend-types.ts'
import {
  abbreviatePath,
  buildAuthorizedKeysInstallCommand,
  buildSshHostId,
  escapePosixSingleQuoted,
  parseSshHostRecord,
  validateSshHostDraft
} from '../entry/src/main/ets/backends/core/ssh-host-config.ts'

// 1. Static isolation gate: backends/core/, backends/herdr/, and backends/tmux/ must never import orca-mobile or direct-transport.
{
  const forbiddenImportRe = /(?:mobile\/orca-mobile|transport\/direct-transport)/
  for (const relDir of [
    'harmony/entry/src/main/ets/backends/core',
    'harmony/entry/src/main/ets/backends/herdr',
    'harmony/entry/src/main/ets/backends/tmux',
    'harmony/entry/src/main/ets/backends/ssh',
    'harmony/entry/src/main/ets/backends/rex'
  ]) {
    const absDir = path.resolve(relDir)
    const files = readdirSync(absDir).filter((f) => f.endsWith('.ts') || f.endsWith('.ets'))
    assert.ok(files.length > 0, `expected files in ${relDir}`)
    for (const file of files) {
      const content = readFileSync(path.join(absDir, file), 'utf8')
      assert.equal(
        forbiddenImportRe.test(content),
        false,
        `isolation violation: ${relDir}/${file} must not import orca-mobile or direct-transport`
      )
    }
  }
}

// 2. BackendRegistry defaults, capabilities, and Opt-in & Invisible reserved protocols.
{
  assert.deepEqual(defaultBackendRegistry.enabledKinds().sort(), [
    BACKEND_HERDR,
    BACKEND_ORCA,
    BACKEND_REX,
    BACKEND_SSH,
    BACKEND_TMUX
  ])
  assert.equal(defaultBackendRegistry.supports(BACKEND_ORCA, 'structuredChat'), true)
  assert.equal(defaultBackendRegistry.supports(BACKEND_ORCA, 'approvals'), true)
  assert.equal(defaultBackendRegistry.supports(BACKEND_ORCA, 'offlinePush'), true)
  assert.equal(defaultBackendRegistry.supports(BACKEND_HERDR, 'terminal'), true)
  assert.equal(defaultBackendRegistry.supports(BACKEND_HERDR, 'agentStatus'), true)
  assert.equal(defaultBackendRegistry.supports(BACKEND_HERDR, 'osc7501Status'), true)
  assert.equal(defaultBackendRegistry.supports(BACKEND_HERDR, 'structuredChat'), false)
  assert.equal(defaultBackendRegistry.supports(BACKEND_HERDR, 'offlinePush'), false)
  assert.equal(defaultBackendRegistry.supports(BACKEND_TMUX, 'terminal'), true)
  assert.equal(defaultBackendRegistry.supports(BACKEND_TMUX, 'paneTopology'), true)
  assert.equal(defaultBackendRegistry.supports(BACKEND_TMUX, 'osc7501Status'), true)
  assert.equal(defaultBackendRegistry.supports(BACKEND_TMUX, 'structuredChat'), false)
  assert.equal(TMUX_BACKEND_DESCRIPTOR.enabled, true)
  assert.equal(defaultBackendRegistry.supports(BACKEND_SSH, 'terminal'), true)
  assert.equal(defaultBackendRegistry.supports(BACKEND_SSH, 'osc7501Status'), true)
  assert.equal(defaultBackendRegistry.supports(BACKEND_SSH, 'structuredChat'), false)
  assert.equal(SSH_BACKEND_DESCRIPTOR.enabled, true)

  // Rex 1.0.1 backend is now active via SSH Unix-socket bridge.
  assert.equal(defaultBackendRegistry.has(BACKEND_REX), true)
  assert.equal(defaultBackendRegistry.supports(BACKEND_REX, 'terminal'), true)
  assert.equal(defaultBackendRegistry.supports(BACKEND_REX, 'paneTopology'), true)
  assert.equal(defaultBackendRegistry.supports(BACKEND_REX, 'osc7501Status'), true)
  assert.equal(REX_BACKEND_DESCRIPTOR.enabled, true)

  // Dynamic registration of an experimental protocol works without mutating default registry.
  const custom = createDefaultBackendRegistry()
  custom.register({
    kind: 'experimental-acp',
    displayName: 'ACP',
    transport: 'custom',
    capabilities: {
      structuredChat: true,
      terminal: false,
      paneTopology: false,
      agentStatus: true,
      approvals: true,
      workspaceFiles: false,
      offlinePush: false,
      osc7501Status: false
    },
    enabled: true
  })
  assert.equal(custom.supports('experimental-acp', 'structuredChat'), true)
  assert.equal(defaultBackendRegistry.has('experimental-acp'), false)
}

// 3. UnifiedInbox handles a synthetic 3rd backend ('tmux') without modifying unified-inbox.ts.
{
  const items = [
    {
      key: 'orca:f1',
      backend: BACKEND_ORCA,
      hostId: 'o1',
      hostName: 'Workstation',
      title: 'Orca chat',
      subtitle: 'repo',
      preview: 'Done',
      attention: 'done',
      blockedKind: '',
      activityAt: 100,
      isFinished: true,
      workspace: 'w1',
      pane: 'p1',
      terminalAddress: '',
      orcaFeedId: 'f1'
    },
    {
      key: 'herdr:h1:t1',
      backend: BACKEND_HERDR,
      hostId: 'h1',
      hostName: 'BuildBox',
      title: 'Herdr task',
      subtitle: 't1',
      preview: 'Compiling',
      attention: 'working',
      blockedKind: '',
      activityAt: 200,
      isFinished: false,
      workspace: '',
      pane: '',
      terminalAddress: 't1',
      orcaFeedId: ''
    },
    {
      key: 'tmux:m1:%3',
      backend: BACKEND_TMUX,
      hostId: 'm1',
      hostName: 'LinuxDev',
      title: 'tmux pane %3',
      subtitle: 'dev:0.1',
      preview: 'Approve?',
      attention: 'needs_you',
      blockedKind: 'permission',
      activityAt: 300,
      isFinished: false,
      workspace: '',
      pane: '%3',
      terminalAddress: '%3',
      orcaFeedId: ''
    }
  ]

  const sorted = sortUnifiedInbox(items)
  assert.deepEqual(
    sorted.map((item) => item.key),
    ['tmux:m1:%3', 'herdr:h1:t1', 'orca:f1']
  )
  assert.deepEqual(
    filterUnifiedInbox(sorted, 'all', BACKEND_TMUX).map((item) => item.key),
    ['tmux:m1:%3']
  )
  assert.deepEqual(countUnifiedAttention(sorted), {
    needsYou: 1,
    working: 1,
    error: 0,
    totalActive: 2
  })
}

// 4. Shared ssh-host-config validation, escaping, ID & parsing invariants.
{
  assert.equal(buildSshHostId('TMUX', 'Dev.Local', 2222, 'alice'), 'tmux:alice@dev.local:2222')
  assert.equal(escapePosixSingleQuoted("a'b"), "a'\\''b")
  assert.ok(buildAuthorizedKeysInstallCommand('ssh-ed25519 AAAA test').includes('authorized_keys'))
  assert.equal(buildAuthorizedKeysInstallCommand('   '), '')
  assert.equal(abbreviatePath('/a/b/c/d'), '…/c/d')
  assert.equal(abbreviatePath('/a/b'), '/a/b')

  const badHost = validateSshHostDraft(
    {
      name: '',
      host: ' ',
      portText: '22',
      username: 'alice',
      dialVia: 'direct',
      remoteCommand: ''
    },
    'tmux.pair'
  )
  assert.equal(badHost.ok, false)
  assert.equal(badHost.error, 'tmux.pair.errorHostRequired')

  const badPort = validateSshHostDraft(
    {
      name: 'dev',
      host: '10.0.0.2',
      portText: '70000',
      username: 'alice',
      dialVia: 'tailscale',
      remoteCommand: ''
    },
    'tmux.pair'
  )
  assert.equal(badPort.ok, false)
  assert.equal(badPort.error, 'tmux.pair.errorInvalidPort')

  const parsed = parseSshHostRecord({
    id: 'tmux:alice@10.0.0.2:22',
    host: '10.0.0.2',
    username: 'alice',
    port: 99999,
    dialVia: 'tailscale'
  })
  assert.ok(parsed !== null)
  assert.equal(parsed.port, 22)
  assert.equal(parsed.name, '10.0.0.2')
  assert.equal(parsed.dialVia, 'tailscale')
}

// 5. unified-inbox.ts must not reverse-import any concrete backend, and ets/ must contain zero sentinel worktreeIds.
{
  const unifiedInboxSrc = readFileSync(
    path.resolve('harmony/entry/src/main/ets/application/unified-inbox.ts'),
    'utf8'
  )
  assert.equal(
    /backends\/(?:herdr|tmux|orca)/.test(unifiedInboxSrc),
    false,
    'unified-inbox.ts must remain protocol-agnostic'
  )

  const sentinelHits = []
  const scanSentinels = (dir) => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name)
      if (entry.isDirectory()) {
        scanSentinels(full)
      } else if (entry.name.endsWith('.ets') || entry.name.endsWith('.ts')) {
        const text = readFileSync(full, 'utf8')
        if (
          text.includes("'__herdr__'") ||
          text.includes("'__tmux__'") ||
          text.includes('`__herdr__`') ||
          text.includes('`__tmux__`')
        ) {
          sentinelHits.push(path.relative(path.resolve('harmony/entry/src/main/ets'), full))
        }
      }
    }
  }
  scanSentinels(path.resolve('harmony/entry/src/main/ets'))
  assert.deepEqual(
    sentinelHits,
    [],
    `unexpected sentinel worktreeIds in: ${sentinelHits.join(', ')}`
  )
}

// 6. Synthetic 4th protocol ('mock-proto') flows through BackendRuntimeRegistry, UnifiedInbox, Widgets, and Notification routing.
{
  const registry = new BackendRuntimeRegistry()
  const mockItem = {
    key: 'mock-proto:m1:p9',
    backend: 'mock-proto',
    hostId: 'm1',
    hostName: 'MockBox',
    title: 'Mock approval',
    subtitle: 'p9',
    preview: 'Needs review',
    attention: 'needs_you',
    blockedKind: 'permission',
    activityAt: 999,
    isFinished: false,
    workspace: '',
    pane: 'p9',
    terminalAddress: 'p9',
    orcaFeedId: ''
  }
  const mockPlugin = {
    descriptor: {
      kind: 'mock-proto',
      displayName: 'MockProto',
      transport: 'custom',
      capabilities: {
        structuredChat: false,
        terminal: true,
        paneTopology: true,
        agentStatus: true,
        approvals: false,
        workspaceFiles: false,
        offlinePush: false,
        osc7501Status: true
      },
      enabled: true
    },
    getRevision: () => 7,
    listHosts: () => [
      {
        backend: 'mock-proto',
        hostId: 'm1',
        name: 'MockBox',
        subtitle: 'mock://m1',
        endpoint: 'm1',
        status: 'ready',
        connected: true,
        error: '',
        needsYouCount: 1,
        workingCount: 0,
        lastOpenedAt: 999
      }
    ],
    getHostStats: () => ({
      backend: 'mock-proto',
      hostCount: 1,
      onlineHostCount: 1,
      activeCount: 0,
      pendingCount: 1
    }),
    collectInboxItems: () => [mockItem],
    collectWidgetFocusItems: () => [
      {
        backend: 'mock-proto',
        title: 'Mock approval',
        subtitle: 'MockBox',
        tone: 'attention',
        badge: 'Action',
        hostId: 'm1',
        worktreeId: '',
        paneKey: 'p9',
        targetTab: 'feed',
        canCancel: false
      }
    ],
    connectHost: async () => {},
    disconnectHost: () => {},
    removeHost: async () => {}
  }

  registry.register(mockPlugin)
  assert.deepEqual(registry.enabledKinds(), ['mock-proto'])
  assert.equal(registry.supports('mock-proto', 'paneTopology'), true)
  assert.equal(registry.totalRevision(), 7)
  assert.equal(registry.collectAllHosts().length, 1)

  const stats = registry.aggregateHostStats()
  assert.equal(stats.hostCount, 1)
  assert.equal(stats.onlineHostCount, 1)
  assert.equal(stats.pendingCount, 1)

  const mergedWidget = mergeMultiBackendWidgetSummary(
    { hostCount: 0, onlineHostCount: 0, activeAgents: 0, pendingApprovals: 0, items: [] },
    stats.byBackend,
    registry.collectAllWidgetFocusItems(4),
    4
  )
  assert.equal(mergedWidget.pendingApprovals, 1)
  assert.equal(mergedWidget.items[0].backend, 'mock-proto')

  const inbox = sortUnifiedInbox(registry.collectAllInboxItems())
  assert.equal(inbox[0].key, 'mock-proto:m1:p9')

  assert.deepEqual(
    resolveNotificationTarget({ backend: 'mock-proto', hostId: 'm1', paneKey: 'p9' }),
    { backend: 'mock-proto', targetType: 'terminal', hostId: 'm1', targetId: 'p9' }
  )
  assert.deepEqual(
    resolveNotificationTarget({ hostId: 'o1', worktreeId: 'wt1', paneKey: 'pane1' }),
    { backend: 'orca', targetType: 'session', hostId: 'o1', targetId: 'pane1', extraId: 'wt1' }
  )
}

console.log('BackendRegistry, UnifiedInbox extensibility, and shared SSH config invariants passed')
