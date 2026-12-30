import assert from 'node:assert/strict'
import { readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'
import {
  countUnifiedAttention,
  filterUnifiedInbox,
  sortUnifiedInbox
} from '../entry/src/main/ets/application/unified-inbox.ts'
import {
  createDefaultBackendRegistry,
  defaultBackendRegistry
} from '../entry/src/main/ets/backends/core/backend-registry.ts'
import {
  BACKEND_HERDR,
  BACKEND_ORCA,
  BACKEND_REX,
  BACKEND_TMUX,
  REX_BACKEND_DESCRIPTOR,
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
    'harmony/entry/src/main/ets/backends/tmux'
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

  // Reserved Rex protocol stays disabled/invisible in default registry until Stage 3 spike.
  assert.equal(defaultBackendRegistry.has(BACKEND_REX), false)
  assert.equal(defaultBackendRegistry.supports(BACKEND_REX, 'terminal'), false)
  assert.equal(REX_BACKEND_DESCRIPTOR.enabled, false)

  // Dynamic registration works without mutating default registry.
  const custom = createDefaultBackendRegistry()
  custom.register({
    ...REX_BACKEND_DESCRIPTOR,
    enabled: true
  })
  assert.equal(custom.supports(BACKEND_REX, 'paneTopology'), true)
  assert.equal(custom.supports(BACKEND_REX, 'osc7501Status'), true)
  assert.equal(defaultBackendRegistry.has(BACKEND_REX), false)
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

console.log('BackendRegistry, UnifiedInbox extensibility, and shared SSH config invariants passed')
