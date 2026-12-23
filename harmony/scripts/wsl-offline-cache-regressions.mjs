import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { transform } from 'esbuild'

async function loadTs(path) {
  const source = readFileSync(new URL(`../entry/src/main/ets/${path}.ts`, import.meta.url), 'utf8')
  const { code } = await transform(source, { loader: 'ts', format: 'esm' })
  return import(`data:text/javascript;base64,${Buffer.from(code).toString('base64')}`)
}

const {
  classifyRelayedHostUnavailableReason,
  collectUnavailableRelayedHosts,
  relayedHostNoticeKey
} = await loadTs('application/relayed-host-notice')
const { buildTranscriptCacheKey, compactTranscriptRowsForCache, pruneTranscriptSnapshots } =
  await loadTs('persistence/session-transcript-snapshot')

// classifyRelayedHostUnavailableReason
assert.equal(
  classifyRelayedHostUnavailableReason({
    hostId: 'wsl:ubuntu',
    label: 'Ubuntu',
    relay: 'unavailable',
    isWsl: true,
    wslDistro: 'Ubuntu',
    stoppedOnDesktop: true,
    unavailableOnDesktop: false
  }),
  'stopped'
)
assert.equal(
  classifyRelayedHostUnavailableReason({
    hostId: 'srv:remote',
    label: 'Remote',
    relay: 'update-needed',
    isWsl: false,
    wslDistro: '',
    stoppedOnDesktop: false,
    unavailableOnDesktop: false
  }),
  'update-needed'
)
assert.equal(
  classifyRelayedHostUnavailableReason({
    hostId: 'srv:down',
    label: 'Down',
    relay: 'ready',
    isWsl: false,
    wslDistro: '',
    stoppedOnDesktop: false,
    unavailableOnDesktop: true
  }),
  'unavailable'
)
assert.equal(
  classifyRelayedHostUnavailableReason({
    hostId: 'wsl:live',
    label: 'Ubuntu-Live',
    relay: 'ready',
    isWsl: true,
    wslDistro: 'Ubuntu-Live',
    stoppedOnDesktop: false,
    unavailableOnDesktop: false
  }),
  null
)

// collectUnavailableRelayedHosts: skips disconnected desktops, respects filter, sorts stopped < update-needed < unavailable then label
const desktopHosts = [
  { id: 'desk-1', name: 'Desktop One' },
  { id: 'desk-2', name: 'Desktop Two' },
  { id: 'desk-offline', name: 'Offline Desktop' }
]
const connectedIds = ['desk-1', 'desk-2']
const relayedByHost = new Map([
  [
    'desk-1',
    [
      {
        hostId: 'srv:b',
        label: 'Beta Down',
        relay: 'unavailable',
        isWsl: false,
        wslDistro: '',
        stoppedOnDesktop: false,
        unavailableOnDesktop: true
      },
      {
        hostId: 'wsl:u22',
        label: 'Ubuntu-22.04',
        relay: 'unavailable',
        isWsl: true,
        wslDistro: 'Ubuntu-22.04',
        stoppedOnDesktop: true,
        unavailableOnDesktop: false
      },
      {
        hostId: 'wsl:live',
        label: 'Ubuntu-24.04',
        relay: 'ready',
        isWsl: true,
        wslDistro: 'Ubuntu-24.04',
        stoppedOnDesktop: false,
        unavailableOnDesktop: false
      }
    ]
  ],
  [
    'desk-2',
    [
      {
        hostId: 'srv:old',
        label: 'Legacy Server',
        relay: 'update-needed',
        isWsl: false,
        wslDistro: '',
        stoppedOnDesktop: false,
        unavailableOnDesktop: false
      },
      {
        hostId: 'wsl:arch',
        label: 'Arch',
        relay: 'unavailable',
        isWsl: true,
        wslDistro: 'Arch',
        stoppedOnDesktop: true,
        unavailableOnDesktop: false
      }
    ]
  ],
  [
    'desk-offline',
    [
      {
        hostId: 'wsl:ignored',
        label: 'Ignored',
        relay: 'unavailable',
        isWsl: true,
        wslDistro: 'Ignored',
        stoppedOnDesktop: true,
        unavailableOnDesktop: false
      }
    ]
  ]
])
const cachedByDesktop = new Map([['desk-1', new Set(['wsl:u22'])]])

const allNotices = collectUnavailableRelayedHosts(
  desktopHosts,
  connectedIds,
  relayedByHost,
  cachedByDesktop
)
assert.deepEqual(
  allNotices.map((n) => [n.desktopHostId, n.hostId, n.reason, n.hasCachedSnapshot]),
  [
    ['desk-2', 'wsl:arch', 'stopped', false],
    ['desk-1', 'wsl:u22', 'stopped', true],
    ['desk-2', 'srv:old', 'update-needed', false],
    ['desk-1', 'srv:b', 'unavailable', false]
  ]
)

const filteredNotices = collectUnavailableRelayedHosts(
  desktopHosts,
  connectedIds,
  relayedByHost,
  cachedByDesktop,
  'desk-1'
)
assert.deepEqual(
  filteredNotices.map((n) => [n.hostId, n.reason, n.hasCachedSnapshot]),
  [
    ['wsl:u22', 'stopped', true],
    ['srv:b', 'unavailable', false]
  ]
)

assert.equal(relayedHostNoticeKey('desk-1', 'srv:b'), 'desk-1::srv:b')
const afterDismiss = collectUnavailableRelayedHosts(
  desktopHosts,
  connectedIds,
  relayedByHost,
  cachedByDesktop,
  '',
  new Set([relayedHostNoticeKey('desk-1', 'srv:b')])
)
assert.deepEqual(
  afterDismiss.map((n) => [n.desktopHostId, n.hostId]),
  [
    ['desk-2', 'wsl:arch'],
    ['desk-1', 'wsl:u22'],
    ['desk-2', 'srv:old']
  ]
)

// buildTranscriptCacheKey & compactTranscriptRowsForCache
assert.equal(buildTranscriptCacheKey('desk-1', '', 'sess-1'), 'desk-1::local::sess-1')
assert.equal(buildTranscriptCacheKey('desk-1', 'wsl:u22', 'sess-1'), 'desk-1::wsl:u22::sess-1')

const compacted = compactTranscriptRowsForCache(
  [
    { id: 'r0', role: 'user', text: '   ' },
    { id: 'r1', role: 'user', text: 'first message', at: 10 },
    {
      id: 'r2',
      role: 'assistant',
      category: 'message',
      text: 'abcdef',
      timestamp: '10:00',
      at: 20,
      senderName: 'Codex',
      status: 'done',
      rich: true
    },
    { id: 'r3', role: 'assistant', text: 'ok' }
  ],
  2,
  5
)
assert.deepEqual(compacted, [
  {
    id: 'r2',
    role: 'assistant',
    category: 'message',
    text: 'abcd…',
    timestamp: '10:00',
    at: 20,
    senderName: 'Codex',
    status: 'done',
    rich: true
  },
  {
    id: 'r3',
    role: 'assistant',
    category: 'assistant',
    text: 'ok',
    timestamp: '',
    at: 0
  }
])

// pruneTranscriptSnapshots: sorts newest-first, enforces maxSessions and maxTotalBytes
const sOld = {
  key: 'old',
  savedAt: 100,
  title: 'Old',
  workspaceId: 'w1',
  hostId: 'h1',
  executionHostId: 'wsl:1',
  sessionId: 's1',
  rows: []
}
const sMid = { ...sOld, key: 'mid', savedAt: 200 }
const sNew = { ...sOld, key: 'new', savedAt: 300, title: 'x'.repeat(200) }

assert.deepEqual(
  pruneTranscriptSnapshots([sOld, sNew, sMid], 2, 10000).map((s) => s.key),
  ['new', 'mid']
)
const byteCapped = pruneTranscriptSnapshots([sOld, sNew, sMid], 10, 420)
assert.equal(byteCapped.length, 1)
assert.equal(byteCapped[0].key, 'new')

console.log('WSL offline notice and transcript cache regressions passed')
