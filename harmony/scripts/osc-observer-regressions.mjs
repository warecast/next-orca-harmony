import assert from 'node:assert/strict'
import {
  decodeOsc52ClipboardText,
  MAX_OSC52_BYTES
} from '../entry/src/main/ets/backends/core/osc52-clipboard.ts'
import {
  osc7501StateToAttention,
  parseOsc7501Payload,
  TerminalOscObserver,
  unwrapTmuxDcsPassthrough
} from '../entry/src/main/ets/backends/core/terminal-osc-observer.ts'
import { parseOsc7577Payload } from '../entry/src/main/ets/backends/core/osc7577-resume-parse.ts'

// 1. Payload parsing & normalization across all states.
{
  const w = parseOsc7501Payload('state=working;msg=Compiling', 100)
  assert.deepEqual(w, {
    state: 'working',
    kind: '',
    msg: 'Compiling',
    title: '',
    app: '',
    id: '',
    observedAt: 100
  })
  assert.equal(osc7501StateToAttention('working'), 'working')

  const b = parseOsc7501Payload('state=blocked;kind=permission;msg=Allow rm?', 200)
  assert.deepEqual(b, {
    state: 'blocked',
    kind: 'permission',
    msg: 'Allow rm?',
    title: '',
    app: '',
    id: '',
    observedAt: 200
  })
  assert.equal(osc7501StateToAttention('blocked'), 'needs_you')

  assert.equal(parseOsc7501Payload('state=done')?.state, 'finished')
  assert.equal(osc7501StateToAttention('finished'), 'done')

  assert.equal(parseOsc7501Payload('state=error')?.state, 'failed')
  assert.equal(osc7501StateToAttention('failed'), 'error')

  assert.equal(parseOsc7501Payload('state=waiting')?.state, 'blocked')
  assert.equal(parseOsc7501Payload('idle')?.state, 'idle')
  assert.equal(parseOsc7501Payload('state=unknown'), null)
  assert.equal(parseOsc7501Payload(''), null)

  // Official OSC 7501 colon-separated spec with Base64 UTF-8 title/msg, app, id, progress, clear, and 4096B cap.
  const specBlocked = parseOsc7501Payload(
    'state=blocked:kind=permission:app=claude-code:id=build/test:progress=42:title=5a6h5om5:msg=QXBwbHkgMyB0byBhZGQ/',
    300
  )
  assert.deepEqual(specBlocked, {
    state: 'blocked',
    kind: 'permission',
    msg: 'Apply 3 to add?',
    title: '审批',
    app: 'claude-code',
    id: 'build/test',
    progress: 42,
    observedAt: 300
  })
  assert.deepEqual(parseOsc7501Payload('state=clear:id=build/test', 400), {
    state: 'idle',
    kind: '',
    msg: '',
    title: '',
    app: '',
    id: 'build/test',
    cleared: true,
    observedAt: 400
  })
  assert.equal(parseOsc7501Payload('state=done:progress=100', 500)?.progress, undefined)
  assert.equal(parseOsc7501Payload(`state=working:msg=${'A'.repeat(4100)}`, 600), null)
}

// 2. DCS passthrough unwrapping (doubled ESC inside \x1bPtmux;...\x1b\\).
{
  const wrapped = 'before\x1bPtmux;\x1b\x1b]7501;state=working;msg=Hi\x07\x1b\\after'
  assert.equal(unwrapTmuxDcsPassthrough(wrapped), 'before\x1b]7501;state=working;msg=Hi\x07after')
}

// 3. Streaming observer: BEL, ST, arbitrary chunk splits, OSC 7577, OSC 52 (skip '?').
{
  const statuses = []
  const resumes = []
  const clips = []
  const obs = new TerminalOscObserver({
    onStatus: (ev) => statuses.push(ev),
    onResume: (ev) => resumes.push(ev),
    onClipboard: (ev) => clips.push(ev)
  })

  // BEL-terminated split mid-payload.
  obs.feed('hello \x1b]7501;state=work', 1)
  obs.feed('ing;msg=Tests\x07 world', 2)

  // ST-terminated split right between ESC and backslash.
  obs.feed('\x1b]7501;state=blocked;kind=question;msg=Pick?\x1b', 3)
  obs.feed('\\done', 4)

  // Split right inside "\x1bPtmux;..." DCS passthrough.
  obs.feed('\x1bPtm', 5)
  obs.feed('ux;\x1b\x1b]7501;state=finished;msg=OK\x07\x1b\\', 6)

  // OSC 7577 resume.
  obs.feed('\x1b]7577;resume=codex:abc\x07', 7)

  // OSC 52 query ignored, write emitted.
  obs.feed('\x1b]52;c;?\x07', 8)
  obs.feed('\x1b]52;c;aGVsbG8=\x07', 9)

  assert.equal(statuses.length, 3)
  assert.deepEqual(statuses[0], {
    state: 'working',
    kind: '',
    msg: 'Tests',
    title: '',
    app: '',
    id: '',
    observedAt: 2
  })
  assert.deepEqual(statuses[1], {
    state: 'blocked',
    kind: 'question',
    msg: 'Pick?',
    title: '',
    app: '',
    id: '',
    observedAt: 4
  })
  assert.deepEqual(statuses[2], {
    state: 'finished',
    kind: '',
    msg: 'OK',
    title: '',
    app: '',
    id: '',
    observedAt: 6
  })
  assert.deepEqual(resumes, [{ payload: 'resume=codex:abc', observedAt: 7 }])
  assert.deepEqual(clips, [{ selection: 'c', base64: 'aGVsbG8=', observedAt: 9 }])

  // Unterminated oversized OSC must be dropped safely and recover.
  obs.feed(`\x1b]7501;${'x'.repeat(300 * 1024)}`, 10)
  obs.feed('\x1b]7501;state=idle\x07', 11)
  assert.equal(statuses.length, 4)
  assert.equal(statuses[3].state, 'idle')
}

// 4. OSC 52 strict base64 + UTF-8 clipboard decoder guards.
{
  assert.equal(decodeOsc52ClipboardText('aGVsbG8='), 'hello')
  // UTF-8 "中文" -> 5Lit5paH
  assert.equal(decodeOsc52ClipboardText('5Lit\n5paH'), '中文')
  assert.equal(decodeOsc52ClipboardText('?'), null)
  assert.equal(decodeOsc52ClipboardText(''), null)
  assert.equal(decodeOsc52ClipboardText('not!base64=='), null)
  assert.equal(decodeOsc52ClipboardText('AA=='), null) // NUL byte rejected
  assert.equal(decodeOsc52ClipboardText('A'.repeat(4 * (MAX_OSC52_BYTES + 1))), null)
}

// 5. OSC 7577 Program Resume structured payload parser & safety cap.
{
  // Base64('["claude","--resume","s1"]') = 'WyJjbGF1ZGUiLCItLXJlc3VtZSIsInMxIl0='
  // Base64('/tmp/app') = 'L3RtcC9hcHA='
  const parsed = parseOsc7577Payload(
    'pid=4242:time=2026-12-30T12:00:00Z:argv=WyJjbGF1ZGUiLCItLXJlc3VtZSIsInMxIl0=:cwd=L3RtcC9hcHA=:mac=abcdef',
    900
  )
  assert.deepEqual(parsed, {
    pid: 4242,
    time: '2026-12-30T12:00:00Z',
    argv: ['claude', '--resume', 's1'],
    cwd: '/tmp/app',
    mac: 'abcdef',
    clear: false,
    raw: 'pid=4242:time=2026-12-30T12:00:00Z:argv=WyJjbGF1ZGUiLCItLXJlc3VtZSIsInMxIl0=:cwd=L3RtcC9hcHA=:mac=abcdef',
    observedAt: 900
  })
  assert.equal(parseOsc7577Payload('pid=4242:clear=1', 901)?.clear, true)
  assert.equal(parseOsc7577Payload(`pid=1:cwd=${'A'.repeat(4100)}`, 902), null)
  assert.equal(parseOsc7577Payload('no-equals-here', 903), null)
}

console.log('Universal OSC 7501/7577/52 observer invariants passed')
