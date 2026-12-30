import assert from 'node:assert/strict'
import { readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'
import {
  countUnifiedAttention,
  filterUnifiedInbox,
  sortUnifiedInbox
} from '../entry/src/main/ets/application/unified-inbox.ts'
import { createDefaultBackendRegistry } from '../entry/src/main/ets/backends/core/backend-registry.ts'
import {
  BACKEND_HERDR,
  BACKEND_ORCA,
  BACKEND_SSH,
  BACKEND_TMUX
} from '../entry/src/main/ets/backends/core/backend-types.ts'
import {
  encodePtyInputControl,
  encodePtyResizeControl,
  normalizePtyDimensions,
  parsePtyServerControl,
  projectPtyHostToUnified,
  PTY_DEFAULT_COLS,
  PTY_DEFAULT_ROWS,
  PTY_MAX_COLS,
  PTY_MAX_ROWS,
  PTY_MIN_COLS,
  PTY_MIN_ROWS
} from '../entry/src/main/ets/backends/ssh/ssh-pty-protocol.ts'

// 1. Static isolation gate: backends/ssh/ must never import Orca transport/mobile/store modules.
{
  const absDir = path.resolve('harmony/entry/src/main/ets/backends/ssh')
  const files = readdirSync(absDir).filter((f) => f.endsWith('.ts') || f.endsWith('.ets'))
  assert.ok(files.length >= 5, `expected ssh backend files, got ${files.length}`)
  const forbiddenImportRe = /(?:mobile\/orca-mobile|transport\/direct-transport|backends\/orca\/)/
  for (const file of files) {
    const content = readFileSync(path.join(absDir, file), 'utf8')
    assert.equal(
      forbiddenImportRe.test(content),
      false,
      `isolation violation: backends/ssh/${file} must not import Orca internals`
    )
  }
}

// 2. Backend registry includes enabled BACKEND_SSH descriptor.
{
  const registry = createDefaultBackendRegistry()
  const ssh = registry.get(BACKEND_SSH)
  assert.ok(ssh, 'BACKEND_SSH must be registered in createDefaultBackendRegistry()')
  assert.equal(ssh.enabled, true)
  assert.equal(ssh.transport, 'ssh')
  assert.equal(ssh.capabilities.terminal, true)
  assert.equal(ssh.capabilities.osc7501Status, true)
}

// 3. PTY protocol helpers: dimension clamping, control messages, and exit parsing.
{
  assert.deepEqual(normalizePtyDimensions(0, -5), {
    cols: PTY_DEFAULT_COLS,
    rows: PTY_DEFAULT_ROWS
  })
  assert.deepEqual(normalizePtyDimensions(10, 2), { cols: PTY_MIN_COLS, rows: PTY_MIN_ROWS })
  assert.deepEqual(normalizePtyDimensions(999, 999), { cols: PTY_MAX_COLS, rows: PTY_MAX_ROWS })
  assert.deepEqual(normalizePtyDimensions(120.4, 36.6), { cols: 120, rows: 37 })

  assert.deepEqual(JSON.parse(encodePtyResizeControl(10, 500)), {
    type: 'resize',
    cols: PTY_MIN_COLS,
    rows: PTY_MAX_ROWS
  })
  assert.deepEqual(JSON.parse(encodePtyInputControl('ls -la\r')), {
    type: 'input',
    data: 'ls -la\r'
  })

  assert.deepEqual(parsePtyServerControl('{"type":"exit","code":0}'), { type: 'exit' })
  assert.deepEqual(parsePtyServerControl('{"type":"ping"}'), { type: 'unknown' })
  assert.deepEqual(parsePtyServerControl('not-json'), { type: 'unknown' })
  assert.deepEqual(parsePtyServerControl('   '), { type: 'unknown' })
}

// 4. UnifiedInbox projection & 4-backend sort/filter/count invariants.
{
  const sshWorking = projectPtyHostToUnified(
    's1',
    'Prod Bastion',
    'ops@10.0.0.5:22',
    'needs_you',
    'sudo prompt',
    'Waiting for password',
    300,
    true
  )
  assert.equal(sshWorking.backend, BACKEND_SSH)
  assert.equal(sshWorking.key, 'ssh:s1:pty')
  assert.equal(sshWorking.attention, 'needs_you')
  assert.equal(sshWorking.blockedKind, 'permission')
  assert.equal(sshWorking.isFinished, false)

  const sshOffline = projectPtyHostToUnified(
    's2',
    'Backup',
    'ops@10.0.0.6:22',
    'needs_you',
    '',
    '',
    500,
    false
  )
  assert.equal(sshOffline.attention, 'idle')
  assert.equal(sshOffline.isFinished, true)
  assert.equal(sshOffline.title, 'Backup')

  const merged = sortUnifiedInbox([
    {
      key: 'orca:f1',
      backend: BACKEND_ORCA,
      hostId: 'o1',
      hostName: 'Mac',
      title: 'Orca chat',
      subtitle: 'repo',
      preview: '',
      attention: 'done',
      blockedKind: '',
      activityAt: 100,
      isFinished: true,
      workspace: 'w',
      pane: 'p',
      terminalAddress: '',
      orcaFeedId: 'f1'
    },
    {
      key: 'herdr:h1:t1',
      backend: BACKEND_HERDR,
      hostId: 'h1',
      hostName: 'Dev',
      title: 'Herdr',
      subtitle: 't1',
      preview: '',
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
      key: 'tmux:t1:%0',
      backend: BACKEND_TMUX,
      hostId: 't1',
      hostName: 'Linux',
      title: 'tmux',
      subtitle: '%0',
      preview: '',
      attention: 'idle',
      blockedKind: '',
      activityAt: 150,
      isFinished: true,
      workspace: '',
      pane: '%0',
      terminalAddress: '%0',
      orcaFeedId: ''
    },
    sshWorking,
    sshOffline
  ])
  assert.deepEqual(
    merged.map((m) => m.key),
    ['ssh:s1:pty', 'herdr:h1:t1', 'orca:f1', 'ssh:s2:pty', 'tmux:t1:%0']
  )
  assert.equal(filterUnifiedInbox(merged, 'all', BACKEND_SSH).length, 2)
  assert.deepEqual(countUnifiedAttention(merged), {
    needsYou: 1,
    working: 1,
    error: 0,
    totalActive: 2
  })
}

// 5. All ssh.* keys referenced by ssh-pty-backend-plugin.ets exist in en/ssh.json and zh/ssh.json.
{
  const pluginSrc = readFileSync(
    path.resolve('harmony/entry/src/main/ets/backends/ssh/ssh-pty-backend-plugin.ets'),
    'utf8'
  )
  const keyMatches = [...pluginSrc.matchAll(/['"](ssh\.[A-Za-z0-9_]+\.[A-Za-z0-9_.]+)['"]/g)].map(
    (m) => m[1]
  )
  assert.ok(keyMatches.length >= 6, `expected ssh.* keys in plugin, got ${keyMatches.length}`)
  for (const locale of ['en', 'zh']) {
    const catalog = JSON.parse(
      readFileSync(path.resolve(`harmony/i18n/locales/${locale}/ssh.json`), 'utf8')
    )
    const hasKey = (fullKey) => {
      let cur = catalog
      for (const seg of fullKey.split('.')) {
        if (cur === null || typeof cur !== 'object' || !Object.hasOwn(cur, seg)) {
          return false
        }
        cur = cur[seg]
      }
      return typeof cur === 'string' && cur.length > 0
    }
    for (const key of keyMatches) {
      assert.equal(hasKey(key), true, `missing i18n key ${key} in ${locale}/ssh.json`)
    }
  }
}

console.log('SSH PTY backend protocol, registry, isolation, and i18n invariants passed')
