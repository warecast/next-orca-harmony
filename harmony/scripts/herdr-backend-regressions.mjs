import assert from 'node:assert/strict'
import { readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'
import {
  abbreviateHerdrCwd,
  buildAuthorizedKeysInstallCommand,
  buildHerdrHostId,
  escapePosixSingleQuoted,
  parseHerdrHostRecord,
  validateHerdrHostDraft
} from '../entry/src/main/ets/backends/herdr/herdr-host-config.ts'
import {
  decodeHerdrFrame,
  decodeHerdrResizePayload,
  encodeHerdrCreditPayload,
  encodeHerdrFocusPayload,
  encodeHerdrFrame,
  encodeHerdrResizePayload,
  HERDR_KIND_AUTOMATIC_INPUT,
  HERDR_KIND_CLOSE,
  HERDR_KIND_CREDIT,
  HERDR_KIND_DATA,
  HERDR_KIND_FOCUS,
  HERDR_KIND_RESIZE,
  HERDR_MAX_PAYLOAD_BYTES,
  SingleFlightGenerationGuard
} from '../entry/src/main/ets/backends/herdr/herdr-framing.ts'
import { applyHerdrEvent } from '../entry/src/main/ets/backends/herdr/herdr-events.ts'
import {
  deriveHerdrProjectIdentity,
  groupHerdrTerminalsByProject
} from '../entry/src/main/ets/backends/herdr/herdr-projects.ts'
import {
  classifyHerdrAttention,
  herdrDisplayTitle,
  herdrLiveStateForTerminal,
  parseHerdrTerminal,
  projectHerdrTerminalToUnified,
  sortHerdrTerminalsForInbox
} from '../entry/src/main/ets/backends/herdr/herdr-state.ts'

// 1. Static isolation gate: backends/herdr/ must NEVER import orca-mobile or DirectTransport.
{
  const herdrDir = path.resolve('harmony/entry/src/main/ets/backends/herdr')
  const files = readdirSync(herdrDir).filter((f) => f.endsWith('.ts') || f.endsWith('.ets'))
  assert.ok(files.length >= 6, `expected herdr backend files, got ${files.length}`)
  const forbiddenImportRe = /(?:mobile\/orca-mobile|transport\/direct-transport)/
  for (const file of files) {
    const content = readFileSync(path.join(herdrDir, file), 'utf8')
    assert.equal(
      forbiddenImportRe.test(content),
      false,
      `isolation violation: backends/herdr/${file} must not import orca-mobile or direct-transport`
    )
  }
}

// 2. Wire framing codec round-trip & limits.
{
  const payload = new Uint8Array([0x7b, 0x7d])
  const encoded = encodeHerdrFrame(42, HERDR_KIND_DATA, payload)
  assert.equal(encoded.byteLength, 11)
  const decoded = decodeHerdrFrame(encoded)
  assert.ok(decoded !== null)
  assert.equal(decoded.channel, 42)
  assert.equal(decoded.kind, HERDR_KIND_DATA)
  assert.deepEqual(Array.from(decoded.payload), [0x7b, 0x7d])

  const emptyClose = encodeHerdrFrame(7, HERDR_KIND_CLOSE, new Uint8Array(0))
  const decodedClose = decodeHerdrFrame(emptyClose)
  assert.ok(
    decodedClose !== null && decodedClose.channel === 7 && decodedClose.payload.byteLength === 0
  )

  assert.equal(decodeHerdrFrame(new Uint8Array([1, 2, 3])), null)
  const oversized = new Uint8Array(9)
  new DataView(oversized.buffer).setUint32(5, HERDR_MAX_PAYLOAD_BYTES + 1, true)
  assert.equal(decodeHerdrFrame(oversized), null)

  const resize = encodeHerdrResizePayload(120, 42)
  assert.deepEqual(decodeHerdrResizePayload(resize), { cols: 120, rows: 42 })
  const resizeFrame = decodeHerdrFrame(encodeHerdrFrame(3, HERDR_KIND_RESIZE, resize))
  assert.ok(resizeFrame !== null && resizeFrame.kind === HERDR_KIND_RESIZE)

  const credit = encodeHerdrCreditPayload(65536)
  assert.equal(new DataView(credit.buffer).getUint32(0, true), 65536)
  assert.equal(
    decodeHerdrFrame(encodeHerdrFrame(3, HERDR_KIND_CREDIT, credit))?.kind,
    HERDR_KIND_CREDIT
  )

  assert.deepEqual(Array.from(encodeHerdrFocusPayload(true)), [1])
  assert.deepEqual(Array.from(encodeHerdrFocusPayload(false)), [0])
  assert.equal(
    decodeHerdrFrame(encodeHerdrFrame(3, HERDR_KIND_FOCUS, encodeHerdrFocusPayload(true)))?.kind,
    HERDR_KIND_FOCUS
  )
  assert.equal(
    decodeHerdrFrame(encodeHerdrFrame(3, HERDR_KIND_AUTOMATIC_INPUT, new Uint8Array([0x1b])))?.kind,
    HERDR_KIND_AUTOMATIC_INPUT
  )
}

// 3. Inbox attention sorting, OSC 7501 status parsing & federated machine address parsing.
{
  const blocked = parseHerdrTerminal({
    address: 'vps/t1',
    name: 'review',
    cwd: '/repo',
    foreground: { cwd: '/repo/sub' },
    state: 'running',
    status: { state: 'blocked', kind: 'permission', msg: 'Allow rm?' },
    status_ms: 200
  })
  const working = parseHerdrTerminal({
    address: 't2',
    state: 'running',
    status: { state: 'working', msg: 'Compiling' },
    status_ms: 300
  })
  const errored = parseHerdrTerminal({
    address: 't3',
    state: 'running',
    status: { state: 'error', msg: 'exit 1' },
    status_ms: 400
  })
  const done = parseHerdrTerminal({
    address: 't4',
    state: 'finished',
    finished_ms: 500
  })
  const idle = parseHerdrTerminal({
    address: 't5',
    state: 'running',
    status: { state: 'idle' },
    status_ms: 600
  })
  assert.ok(blocked && working && errored && done && idle)
  assert.equal(blocked.machineName, 'vps')
  assert.equal(blocked.foregroundCwd, '/repo/sub')
  assert.equal(blocked.status?.kind, 'permission')
  assert.equal(classifyHerdrAttention(blocked), 'needs_you')
  assert.equal(herdrLiveStateForTerminal(blocked), 'needs_you')
  assert.equal(done.isFinished, true)
  assert.equal(classifyHerdrAttention(done), 'done')

  const sorted = sortHerdrTerminalsForInbox([idle, done, errored, working, blocked])
  assert.deepEqual(
    sorted.map((t) => t.address),
    ['vps/t1', 't2', 't3', 't4', 't5']
  )
}

// 4. Monotonic events.subscribe seq handling & missed snapshot replacement.
{
  const map = new Map()
  const r1 = applyHerdrEvent(
    map,
    {
      kind: 'created',
      seq: 10,
      terminal: { address: 't1', state: 'running', status: { state: 'idle' } }
    },
    5
  )
  assert.equal(r1.changed, true)
  assert.equal(r1.lastSeq, 10)
  assert.equal(map.size, 1)

  // Stale seq must be ignored.
  const stale = applyHerdrEvent(
    map,
    {
      kind: 'status',
      seq: 9,
      terminal: 't1',
      status: { state: 'blocked', kind: 'question', msg: 'stale' }
    },
    r1.lastSeq
  )
  assert.equal(stale.changed, false)
  assert.equal(map.get('t1').status.state, 'idle')

  // Newer status event updates entry.
  const r2 = applyHerdrEvent(
    map,
    {
      kind: 'status',
      seq: 11,
      terminal: 't1',
      status: { state: 'blocked', kind: 'auth', msg: 'Login needed' },
      status_ms: 999
    },
    r1.lastSeq
  )
  assert.equal(r2.changed, true)
  assert.equal(map.get('t1').status.state, 'blocked')
  assert.equal(map.get('t1').status.kind, 'auth')

  // Missed snapshot replaces entire map even if seq resets/jumps.
  const r3 = applyHerdrEvent(
    map,
    {
      kind: 'missed',
      seq: 20,
      terminals: [{ address: 't9', state: 'running' }]
    },
    r2.lastSeq
  )
  assert.equal(r3.missed, true)
  assert.equal(r3.lastSeq, 20)
  assert.equal(map.has('t1'), false)
  assert.equal(map.has('t9'), true)

  // Heartbeat is a no-op.
  const hb = applyHerdrEvent(map, { kind: 'heartbeat', seq: 21 }, r3.lastSeq)
  assert.equal(hb.changed, false)
  assert.equal(hb.lastSeq, 20)
}

// 5. Single-flight generation guard (prevents stale attach overwrite).
{
  const guard = new SingleFlightGenerationGuard()
  const gen1 = guard.next()
  assert.equal(guard.isCurrent(gen1), true)
  const gen2 = guard.next()
  assert.equal(guard.isCurrent(gen1), false)
  assert.equal(guard.isCurrent(gen2), true)
  guard.invalidate()
  assert.equal(guard.isCurrent(gen2), false)
}

// 6. Host config validation, persistence parsing & POSIX single-quote escaping.
{
  assert.equal(
    validateHerdrHostDraft({
      name: '',
      host: '',
      portText: '22',
      username: 'dev',
      dialVia: 'direct',
      remoteCommand: ''
    }).ok,
    false
  )
  assert.equal(
    validateHerdrHostDraft({
      name: '',
      host: 'dev.local',
      portText: '70000',
      username: 'dev',
      dialVia: 'direct',
      remoteCommand: ''
    }).ok,
    false
  )
  const ok = validateHerdrHostDraft({
    name: '',
    host: ' 100.64.0.9 ',
    portText: '',
    username: ' alice ',
    dialVia: 'tailscale',
    remoteCommand: ''
  })
  assert.equal(ok.ok, true)
  assert.equal(ok.port, 22)
  assert.equal(ok.name, '100.64.0.9')
  assert.equal(buildHerdrHostId(ok.host, ok.port, ok.username), 'herdr:alice@100.64.0.9:22')

  const parsed = parseHerdrHostRecord({
    id: 'herdr:alice@100.64.0.9:22',
    host: '100.64.0.9',
    username: 'alice',
    port: 2222,
    dialVia: 'tailscale',
    hostKeyFingerprint: 'SHA256:abc',
    hostKeyType: 'ssh-ed25519'
  })
  assert.ok(parsed && parsed.port === 2222 && parsed.dialVia === 'tailscale')
  assert.equal(parsed.authMethod, 'key')

  const parsedPassword = parseHerdrHostRecord({
    id: 'herdr:bob@100.64.0.10:22',
    host: '100.64.0.10',
    username: 'bob',
    port: 22,
    dialVia: 'direct',
    authMethod: 'password',
    password: 'must-never-be-persisted'
  })
  assert.ok(parsedPassword && parsedPassword.authMethod === 'password')
  assert.equal('password' in parsedPassword, false)

  assert.equal(escapePosixSingleQuoted("a'b"), "a'\\''b")
  const cmd = buildAuthorizedKeysInstallCommand("ssh-ed25519 AAAAC3 user's-phone")
  assert.ok(cmd.includes("user'\\''s-phone"))
  assert.ok(cmd.includes('chmod 600 ~/.ssh/authorized_keys'))
  assert.equal(abbreviateHerdrCwd('/Volumes/Data/Projects/orca-harmony'), '…/Projects/orca-harmony')
}

// 6. Herdr project / workspace grouping & label precedence.
{
  const labeledProj = parseHerdrTerminal({
    address: 't10',
    cwd: '/Volumes/Data/Projects/repo-a',
    labels: { project: 'Alpha', ignored: 42 },
    state: 'running',
    status: { state: 'working' },
    status_ms: 100
  })
  const labeledWs = parseHerdrTerminal({
    address: 't11',
    cwd: '/Volumes/Data/Projects/repo-a/',
    labels: { workspace: 'BetaWS' },
    state: 'running',
    status: { state: 'idle' },
    status_ms: 150
  })
  const cwdTerm = parseHerdrTerminal({
    address: 't12',
    cwd: '/Volumes/Data/Projects/dotfiles/',
    state: 'running',
    status: { state: 'blocked', kind: 'question', msg: 'Proceed?' },
    status_ms: 200
  })
  const doneTerm = parseHerdrTerminal({
    address: 't13',
    cwd: '/Volumes/Data/Projects/old-repo',
    state: 'finished',
    finished_ms: 300
  })
  assert.ok(labeledProj && labeledWs && cwdTerm && doneTerm)
  assert.deepEqual(labeledProj.labels, { project: 'Alpha' })
  assert.deepEqual(deriveHerdrProjectIdentity(labeledProj), {
    name: 'Alpha',
    path: '/Volumes/Data/Projects/repo-a'
  })
  assert.deepEqual(deriveHerdrProjectIdentity(labeledWs), {
    name: 'BetaWS',
    path: '/Volumes/Data/Projects/repo-a'
  })
  assert.deepEqual(deriveHerdrProjectIdentity(cwdTerm), {
    name: 'dotfiles',
    path: '/Volumes/Data/Projects/dotfiles'
  })

  const entries = [
    { hostId: 'h1', hostName: 'Mac', term: labeledProj },
    { hostId: 'h1', hostName: 'Mac', term: labeledWs },
    { hostId: 'h1', hostName: 'Mac', term: cwdTerm },
    { hostId: 'h1', hostName: 'Mac', term: doneTerm }
  ]
  const activeGroups = groupHerdrTerminalsByProject(entries, '', true)
  assert.deepEqual(
    activeGroups.map((g) => g.name),
    ['dotfiles', 'Alpha']
  )
  assert.equal(activeGroups[0].needsYouCount, 1)
  assert.equal(activeGroups[1].items.length, 2)

  const filtered = groupHerdrTerminalsByProject(entries, 'old-repo', true)
  assert.deepEqual(
    filtered.map((g) => g.name),
    ['old-repo']
  )

  const projSrc = readFileSync(
    path.resolve('harmony/entry/src/main/ets/backends/herdr/herdr-projects.ts'),
    'utf8'
  )
  assert.equal(projSrc.includes('mobile/orca-mobile'), false)
  assert.equal(projSrc.includes('transport/direct-transport'), false)
}

// 8. Live hc 0.1.23 JSON-RPC 2.0 notification envelope handling + unified workspace projection.
{
  const map = new Map()
  let seq = 100

  // heartbeat is ignored without advancing seq.
  const hb = applyHerdrEvent(
    map,
    { jsonrpc: '2.0', method: 'heartbeat', params: { seq: 101 } },
    seq
  )
  assert.equal(hb.changed, false)
  assert.equal(hb.lastSeq, 100)

  // created event creates terminal from params.data.
  const created = applyHerdrEvent(
    map,
    {
      jsonrpc: '2.0',
      method: 'event',
      params: {
        type: 'created',
        seq: 102,
        terminal: 't1c5',
        data: {
          address: 't1c5',
          state: 'live',
          cwd: '/Volumes/Data/Projects/app',
          title: 'initial',
          status: null,
          status_ms: null
        }
      }
    },
    seq
  )
  assert.equal(created.changed, true)
  seq = created.lastSeq
  assert.equal(map.size, 1)
  assert.equal(classifyHerdrAttention(map.get('t1c5')), 'idle')

  // status: working -> done -> null transitions accurately.
  const stWork = applyHerdrEvent(
    map,
    {
      jsonrpc: '2.0',
      method: 'event',
      params: {
        type: 'status',
        seq: 103,
        terminal: 't1c5',
        data: { status: { state: 'working', msg: 'Running' }, status_ms: 1000 }
      }
    },
    seq
  )
  assert.equal(stWork.changed, true)
  seq = stWork.lastSeq
  assert.equal(classifyHerdrAttention(map.get('t1c5')), 'working')

  const stDone = applyHerdrEvent(
    map,
    {
      jsonrpc: '2.0',
      method: 'event',
      params: {
        type: 'status',
        seq: 104,
        terminal: 't1c5',
        data: { status: { state: 'done', msg: 'Finished' }, status_ms: 2000 }
      }
    },
    seq
  )
  assert.equal(stDone.changed, true)
  seq = stDone.lastSeq
  assert.equal(classifyHerdrAttention(map.get('t1c5')), 'done')

  // title, foreground, labels update metadata and projectHerdrTerminalToUnified sets workspace.
  const evTitle = applyHerdrEvent(
    map,
    {
      jsonrpc: '2.0',
      method: 'event',
      params: { type: 'title', seq: 105, terminal: 't1c5', data: { title: 'renamed' } }
    },
    seq
  )
  seq = evTitle.lastSeq
  const evFg = applyHerdrEvent(
    map,
    {
      jsonrpc: '2.0',
      method: 'event',
      params: {
        type: 'foreground',
        seq: 106,
        terminal: 't1c5',
        data: { cwd: '/Volumes/Data/Projects/sub', name: 'agy', pid: 42 }
      }
    },
    seq
  )
  seq = evFg.lastSeq
  const evLabels = applyHerdrEvent(
    map,
    {
      jsonrpc: '2.0',
      method: 'event',
      params: { type: 'labels', seq: 107, terminal: 't1c5', data: { labels: { env: 'dev' } } }
    },
    seq
  )
  seq = evLabels.lastSeq
  assert.equal(map.get('t1c5').title, 'renamed')
  assert.equal(map.get('t1c5').foregroundCwd, '/Volumes/Data/Projects/sub')
  assert.deepEqual(map.get('t1c5').labels, { env: 'dev' })
  assert.equal(
    projectHerdrTerminalToUnified('h1', 'Mac', map.get('t1c5')).workspace,
    '/Volumes/Data/Projects/sub'
  )

  // status: null clears status back to idle.
  const stClear = applyHerdrEvent(
    map,
    {
      jsonrpc: '2.0',
      method: 'event',
      params: {
        type: 'status',
        seq: 108,
        terminal: 't1c5',
        data: { status: null, status_ms: 3000 }
      }
    },
    seq
  )
  assert.equal(stClear.changed, true)
  seq = stClear.lastSeq
  assert.equal(classifyHerdrAttention(map.get('t1c5')), 'idle')

  // turn fallback clears a stuck working status if status event was missed.
  const stWorkAgain = applyHerdrEvent(
    map,
    {
      jsonrpc: '2.0',
      method: 'event',
      params: {
        type: 'status',
        seq: 109,
        terminal: 't1c5',
        data: { status: { state: 'working' }, status_ms: 4000 }
      }
    },
    seq
  )
  seq = stWorkAgain.lastSeq
  const evTurn = applyHerdrEvent(
    map,
    {
      jsonrpc: '2.0',
      method: 'event',
      params: { type: 'turn', seq: 110, terminal: 't1c5', data: { state: 'done', turn: 2 } }
    },
    seq
  )
  assert.equal(evTurn.changed, true)
  seq = evTurn.lastSeq
  assert.equal(classifyHerdrAttention(map.get('t1c5')), 'done')

  // finished marks terminal finished & clears status; removed deletes from map.
  const evFin = applyHerdrEvent(
    map,
    {
      jsonrpc: '2.0',
      method: 'event',
      params: { type: 'finished', seq: 111, terminal: 't1c5', data: { finished_ms: 5000 } }
    },
    seq
  )
  assert.equal(evFin.changed, true)
  seq = evFin.lastSeq
  assert.equal(map.get('t1c5').isFinished, true)
  assert.equal(map.get('t1c5').status, null)

  const evRm = applyHerdrEvent(
    map,
    {
      jsonrpc: '2.0',
      method: 'event',
      params: { type: 'removed', seq: 112, terminal: 't1c5', data: {} }
    },
    seq
  )
  assert.equal(evRm.changed, true)
  seq = evRm.lastSeq
  assert.equal(map.has('t1c5'), false)

  // missed notification signals missed: true even without inline terminals array.
  const missed = applyHerdrEvent(
    map,
    { jsonrpc: '2.0', method: 'missed', params: { seq: 150 } },
    seq
  )
  assert.equal(missed.missed, true)
  assert.equal(missed.changed, true)
  assert.equal(missed.lastSeq, 150)
}

// 9. Human-readable terminal title fallback & single PageHeaderBar without raw targetId title.
{
  const base = {
    address: 't99',
    name: '',
    title: '',
    cwd: '/Volumes/Data/Projects/demo-repo',
    foregroundCwd: '',
    state: 'live',
    template: '',
    cols: 80,
    rows: 24,
    createdMs: 0,
    finishedMs: 0,
    statusMs: 0,
    status: null,
    labels: {},
    machineName: '',
    isFinished: false
  }
  assert.equal(herdrDisplayTitle(base), 'demo-repo')
  assert.equal(herdrDisplayTitle({ ...base, cwd: 'D:\\work\\win-repo' }), 'win-repo')
  assert.equal(herdrDisplayTitle({ ...base, template: 'coder' }), 'coder')
  assert.equal(
    herdrDisplayTitle({
      ...base,
      template: 'coder',
      status: { state: 'working', kind: '', title: 'Fix API', msg: '', app: '', progress: null }
    }),
    'Fix API'
  )
  assert.equal(
    herdrDisplayTitle({
      ...base,
      title: 'Session Title',
      status: { state: 'working', kind: '', title: 'Fix API', msg: '', app: '', progress: null }
    }),
    'Session Title'
  )
  assert.equal(
    herdrDisplayTitle({ ...base, name: 'explicit-name', title: 'Session Title' }),
    'explicit-name'
  )
  assert.equal(herdrDisplayTitle({ ...base, cwd: '' }), 't99')

  const sshScreenSrc = readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/ssh/SshTerminalScreen.ets'),
    'utf8'
  )
  assert.equal(sshScreenSrc.includes('title: this.targetId'), false)
  assert.equal(sshScreenSrc.includes('title: this.snapshot.title'), true)
  assert.equal(
    sshScreenSrc.includes(
      'markdownComposerEnabled: this.shell.settingsState.terminalMarkdownComposer'
    ),
    true
  )
  assert.equal(sshScreenSrc.includes('onToggleMarkdownComposer:'), true)

  const herdrClientSrc = readFileSync(
    path.resolve('harmony/entry/src/main/ets/backends/herdr/herdr-client.ets'),
    'utf8'
  )
  assert.equal(herdrClientSrc.includes('pendingAttachFrames'), true)
  assert.equal(herdrClientSrc.includes('attachingInFlight'), true)
  assert.equal(herdrClientSrc.includes('MAX_PENDING_ATTACH_FRAMES'), true)
}

console.log(
  'Herdr backend isolation, framing, inbox sorting, event seq, config, and project grouping invariants passed'
)
