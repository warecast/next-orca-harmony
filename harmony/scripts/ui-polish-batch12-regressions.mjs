import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { transform } from 'esbuild'

async function loadTs(path) {
  const source = readFileSync(new URL(`../entry/src/main/ets/${path}.ts`, import.meta.url), 'utf8')
  const { code } = await transform(source, { loader: 'ts', format: 'esm' })
  return import(`data:text/javascript;base64,${Buffer.from(code).toString('base64')}`)
}

const { stripAnsiEscapeCodes, parseAcpPlanChecklist, shouldCollapseMessageText } = await loadTs(
  'application/chat-output-format'
)
const { filterFeedCrossHostSearch } = await loadTs('application/feed-quick-search')

// stripAnsiEscapeCodes strips CSI colors and OSC hyperlinks while keeping plain output intact
assert.equal(
  stripAnsiEscapeCodes('\x1b[31merror:\x1b[0m build \x1b[1;32mok\x1b[m'),
  'error: build ok'
)
assert.equal(
  stripAnsiEscapeCodes('\x1b]8;;https://example.com\x07link\x1b]8;;\x07 done'),
  'link done'
)
assert.equal(stripAnsiEscapeCodes('plain text line\nsecond line'), 'plain text line\nsecond line')

// parseAcpPlanChecklist distinguishes pure ACP checklists from mixed prose plans
assert.deepEqual(
  parseAcpPlanChecklist('- [x] Read code\n- [~] Edit component\n* [ ] Run checks\n\n- [X] Verify'),
  [
    { status: 'done', label: 'Read code' },
    { status: 'running', label: 'Edit component' },
    { status: 'pending', label: 'Run checks' },
    { status: 'done', label: 'Verify' }
  ]
)
assert.equal(parseAcpPlanChecklist('Plan summary:\n- [ ] Step 1'), null)
assert.equal(parseAcpPlanChecklist('   \n  '), null)

// shouldCollapseMessageText only collapses when at least minHiddenLines would hide
assert.equal(shouldCollapseMessageText('one\ntwo\nthree\nfour\nfive', 3, 3, 42), false)
assert.equal(shouldCollapseMessageText('one\ntwo\nthree\nfour\nfive\nsix', 3, 3, 42), true)
assert.equal(shouldCollapseMessageText('x'.repeat(200), 3, 3, 40), false)
assert.equal(shouldCollapseMessageText('x'.repeat(201), 3, 3, 40), true)

// filterFeedCrossHostSearch matches multi-token queries across hosts and prioritizes online + active
const entries = [
  {
    kind: 'workspace',
    id: 'w-off',
    hostId: 'h2',
    hostName: 'Linux Box',
    title: 'orca-api',
    subtitle: 'feat/auth',
    active: true,
    offline: true
  },
  {
    kind: 'bot',
    id: 'b-idle',
    hostId: 'h1',
    hostName: 'Mac Studio',
    title: 'orca triage',
    subtitle: 'idle bot',
    active: false,
    offline: false
  },
  {
    kind: 'agent',
    id: 'a-live',
    hostId: 'h1',
    hostName: 'Mac Studio',
    title: 'orca mobile fix',
    subtitle: 'running tests',
    active: true,
    offline: false
  },
  {
    kind: 'workspace',
    id: 'w-other',
    hostId: 'h1',
    hostName: 'Mac Studio',
    title: 'docs',
    subtitle: 'notes',
    active: true,
    offline: false
  }
]
assert.deepEqual(
  filterFeedCrossHostSearch('orca', entries, 10).map((e) => e.id),
  ['a-live', 'b-idle', 'w-off']
)
assert.deepEqual(
  filterFeedCrossHostSearch('studio orca', entries, 10).map((e) => e.id),
  ['a-live', 'b-idle']
)
assert.deepEqual(
  filterFeedCrossHostSearch('orca', entries, 2).map((e) => e.id),
  ['a-live', 'b-idle']
)

console.log('UI polish batch 1 & 2 regressions passed')
