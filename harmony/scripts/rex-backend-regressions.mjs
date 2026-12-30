import assert from 'node:assert/strict'
import {
  REX_API_REVISION,
  REX_DATA_FRAME_HELLO,
  REX_DATA_FRAME_REJECT,
  REX_DATA_FRAME_WELCOME,
  RexTerminalStreamFilter,
  classifyRexAttention,
  decodeBase64Url16,
  encodeRexBlockMethodRequest,
  encodeRexBootstrapRequest,
  encodeRexDataConnectRequest,
  encodeRexDataHello,
  encodeRexHello,
  parseRexDataReject,
  parseRexDataWelcome,
  projectRexBlockToUnified
} from '../entry/src/main/ets/backends/rex/rex-protocol.ts'
import { createDefaultBackendRegistry } from '../entry/src/main/ets/backends/core/backend-registry.ts'
import { BACKEND_REX } from '../entry/src/main/ets/backends/core/backend-types.ts'

// 1. Control plane JSON encoders follow live Rex 1.0.1 schema.
{
  const hello = JSON.parse(encodeRexHello('PodPilot'))
  assert.equal(hello.type, 'hello')
  assert.equal(hello.api_revision, REX_API_REVISION)
  assert.equal(hello.client.name, 'PodPilot')

  const boot = JSON.parse(encodeRexBootstrapRequest('1'))
  assert.equal(boot.type, 'request')
  assert.equal(boot.method, 'session.bootstrap')
  assert.equal(boot.payload.event_scope, 'all')

  const conn = JSON.parse(encodeRexDataConnectRequest('2', 'session:a', 'block:b'))
  assert.equal(conn.method, 'data.connect')
  assert.equal(conn.payload.subprotocol, 'rex.data.terminal.v1')

  const resize = JSON.parse(
    encodeRexBlockMethodRequest('3', 'session:a', 'block:b', 'resize', { columns: 120, rows: 40 })
  )
  assert.equal(resize.method, 'block.method')
  assert.equal(resize.payload.method, 'resize')
  assert.equal(resize.payload.args.columns, 120)
  assert.equal(resize.payload.args.rows, 40)
}

// 2. Binary data plane ticket decode, HELLO encode, WELCOME/REJECT decode.
{
  const ticketBytes = Uint8Array.from([
    0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f
  ])
  const ticket = Buffer.from(ticketBytes).toString('base64url')
  assert.equal(ticket.length, 22)
  assert.deepEqual(decodeBase64Url16(ticket), ticketBytes)
  assert.equal(decodeBase64Url16('bad-ticket'), null)

  const hello = encodeRexDataHello(ticket)
  assert.ok(hello !== null)
  assert.equal(hello.byteLength, 17)
  assert.equal(hello[0], REX_DATA_FRAME_HELLO)
  assert.deepEqual(hello.slice(1), ticketBytes)

  const welcomeFrame = new Uint8Array(32)
  welcomeFrame[0] = REX_DATA_FRAME_WELCOME
  welcomeFrame[1] = 0xaa
  welcomeFrame[16] = 0xbb
  welcomeFrame[20] = 0x88
  welcomeFrame[21] = 0x13 // 5000 ms LE
  welcomeFrame[24] = 0x01
  welcomeFrame[25] = 0x01 // nonce = 257 LE
  const welcome = parseRexDataWelcome(welcomeFrame)
  assert.ok(welcome !== null)
  assert.equal(welcome.resumeMs, 5000)
  assert.equal(welcome.channelNonce, '257')
  assert.equal(welcome.reconnectTokenHex.startsWith('aa'), true)
  assert.equal(welcome.reconnectTokenHex.endsWith('bb'), true)

  const rejectFrame = Uint8Array.from([REX_DATA_FRAME_REJECT, 0x03])
  assert.deepEqual(parseRexDataReject(rejectFrame), { reason: 3, label: 'expired_ticket' })
  assert.equal(parseRexDataReject(new Uint8Array(1)), null)
}

// 3. Stream filter strips GHOSTSNP header and nonce-verified APC events, preserving plain output and spoofed APC.
{
  const filter = new RexTerminalStreamFilter('42', true)
  const part1 = filter.feed('GHOSTSNP\x00\x01binary')
  assert.equal(part1.text, '')
  const part2 = filter.feed('more\x1b_rex1;42;{"type":"resize","cols":80}\x1b\\hello ')
  assert.equal(part2.text, 'hello ')
  assert.equal(part2.apcEvents.length, 1)
  assert.equal(part2.apcEvents[0].kind, 'resize')

  // Split APC across chunks + wrong nonce passes through.
  const part3 = filter.feed('\x1b_rex1;42;{"type":')
  assert.equal(part3.text, '')
  const part4 = filter.feed('"child_exited"}\x1b\\world')
  assert.equal(part4.text, 'world')
  assert.equal(part4.apcEvents.length, 1)
  assert.equal(part4.apcEvents[0].kind, 'child_exited')

  const spoofed = filter.feed('\x1b_rex1;99;{"type":"resize"}\x1b\\')
  assert.equal(spoofed.apcEvents.length, 0)
  assert.equal(spoofed.text, '\x1b_rex1;99;{"type":"resize"}\x1b\\')
}

// 4. Unified inbox projection & registry enablement.
{
  const registry = createDefaultBackendRegistry()
  assert.equal(registry.supports(BACKEND_REX, 'terminal'), true)
  assert.equal(registry.supports(BACKEND_REX, 'paneTopology'), true)
  const item = projectRexBlockToUnified(
    'rex:u@h:22',
    'DevBox',
    {
      sessionId: 's1',
      windowId: 'w1',
      windowLabel: 'Main',
      blockId: 'b1',
      label: 'agent',
      creatorName: 'com.superlogical.terminal',
      flavor: 'shell',
      title: 'Claude Code',
      cwd: '/work',
      focused: true,
      statusState: 'blocked',
      statusKind: 'permission',
      statusMsg: 'Approve edit'
    },
    1234
  )
  assert.equal(item.backend, 'rex')
  assert.equal(item.attention, 'needs_you')
  assert.equal(item.terminalAddress, 's1/b1')
  assert.equal(
    classifyRexAttention({
      sessionId: 's1',
      windowId: 'w1',
      windowLabel: '',
      blockId: 'b2',
      label: '',
      creatorName: '',
      flavor: '',
      title: '',
      cwd: '',
      focused: false,
      statusState: 'working',
      statusKind: '',
      statusMsg: ''
    }),
    'working'
  )
}

console.log('Rex 1.0.1 backend protocol and stream filter invariants passed')
