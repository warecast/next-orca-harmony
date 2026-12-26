import { smartKeys, terminalKeyProfile } from '../mobile-adapter/session-controls.ts'
import { strict as assert } from 'node:assert'
function tab(agentType, state, extra = {}, title = agentType) {
  return { type: 'terminal', title, terminal: 'test', agentStatus: { agentType, state, ...extra } }
}
const keys = (...args) => smartKeys(tab(...args))
const agy = (state) => keys('antigravity', state)
assert.deepEqual(
  agy('working').map((k) => k.writes),
  [['\x1b'], [], ['\x1bs']]
)
assert.deepEqual(
  agy('done').map((k) => k.id),
  ['agy-btw', 'agy-board']
)
for (const state of ['blocked', 'waiting']) {
  assert.deepEqual(
    agy(state).map((k) => k.writes),
    [['\x1b[A'], ['\x1b[B'], ['\t'], ['\r']]
  )
}
assert.deepEqual(smartKeys(tab('antigravity', 'done', {}, 'zsh')), [])
assert.deepEqual(smartKeys({ type: 'terminal', title: 'agy', terminal: 'test' }), [])
assert.equal(
  terminalKeyProfile({
    type: 'terminal',
    terminal: 'test',
    title: 'x',
    launchAgent: 'antigravity'
  }),
  'antigravity'
)
const answer = keys('codex', 'waiting', {
  toolName: 'request_user_input_async',
  interactivePrompt: JSON.stringify({ questions: [{ title: 'test', options: ['A', 'B'] }] })
})
assert.deepEqual(
  answer.map((k) => k.id),
  ['answer', 'option1', 'option2', 'enter', 'skip']
)
assert.equal(answer[0].primary, true)
assert.deepEqual(answer[0].writes, ['\x1b[1;2D'])
assert.deepEqual(keys('codex', 'working').find((k) => k.id === 'edit').writes, answer[0].writes)
for (const noAlways of [true, false]) {
  assert.equal(
    keys('claude', 'blocked', {
      interactivePrompt: JSON.stringify({ approval: { tool: 'test', noAlways } })
    }).some((k) => k.id === 'always'),
    !noAlways
  )
}
import { phoneKey } from '../mobile-adapter/terminal-adapter.ts'
for (const [k, expected] of Object.entries({
  ctrlC: '\x03',
  tab: '\t',
  escape: '\x1b',
  arrowLeft: '\x1b[D',
  arrowRight: '\x1b[C',
  arrowUp: '\x1b[A',
  arrowDown: '\x1b[B',
  enter: '\r'
})) {
  assert.equal(phoneKey(k).bytes, expected)
}
for (let n = 1; n <= 26; n++) {
  const letter = String.fromCharCode(96 + n)
  assert.equal(phoneKey(letter, true, false).bytes, String.fromCharCode(n))
  assert.equal(phoneKey(letter, false, true).bytes, `\x1b${letter}`)
}
console.log('60 key encodings passed')

import {
  COMPACT_DOCK_KEYS,
  DEFAULT_WIDE_DOCK_KEYS,
  WIDE_DOCK_KEY_POOL,
  dockShortKeyLabel,
  isWideDockDefaultSelection,
  resolveTerminalDockLayout,
  toggleWideDockKeySelection
} from '../entry/src/main/ets/features/terminal/terminal-dock-layout.ts'

for (const id of WIDE_DOCK_KEY_POOL) {
  assert.ok(dockShortKeyLabel(id), `wide dock key ${id} must have a short label`)
  if (id !== 'ctrl' && id !== 'shift' && id !== 'alt' && id !== 'dpad') {
    assert.ok(phoneKey(id).bytes.length > 0, `wide dock key ${id} must encode to bytes`)
  }
}
const compactLayout = resolveTerminalDockLayout(390, true, [], [])
assert.equal(compactLayout.isWideDock, false)
assert.equal(compactLayout.isWideDrawer, false)
assert.deepEqual(compactLayout.stripKeys, COMPACT_DOCK_KEYS)

const wideDefault = resolveTerminalDockLayout(860, true, [], [])
assert.equal(wideDefault.isWideDock, true)
assert.equal(wideDefault.isWideDrawer, true)
assert.equal(wideDefault.shortcutColumns, 5)
assert.equal(wideDefault.keyColumns, 6)
assert.deepEqual(wideDefault.stripKeys, DEFAULT_WIDE_DOCK_KEYS)

const wideDisabled = resolveTerminalDockLayout(1100, false, [], [])
assert.equal(wideDisabled.isWideDock, false)
assert.deepEqual(wideDisabled.stripKeys, COMPACT_DOCK_KEYS)

const wideFiltered = resolveTerminalDockLayout(900, true, ['ctrl', 'ctrlC', 'f1'], ['ctrlC'])
assert.deepEqual(wideFiltered.stripKeys, ['ctrl', 'f1'])

const toggled = toggleWideDockKeySelection([], 'f12', true)
assert.equal(toggled.includes('f12'), true)
assert.equal(isWideDockDefaultSelection(toggled), false)
assert.equal(isWideDockDefaultSelection([]), true)
assert.deepEqual(toggleWideDockKeySelection(['ctrl'], 'ctrl', false), ['ctrl'])
console.log('Wide terminal dock layout invariants passed')

import {
  buildTerminalAttachmentPastePayload,
  buildTerminalAttachmentPasteWrites,
  normalizeClipboardUploadBase64,
  sliceClipboardUploadChunks
} from '../entry/src/main/ets/features/terminal/terminal-attachment-paste.ts'
assert.equal(normalizeClipboardUploadBase64('data:image/png;base64,QUJD'), 'QUJD')
assert.throws(() => normalizeClipboardUploadBase64(''))
assert.throws(() => normalizeClipboardUploadBase64('not valid!'))
const chunks = sliceClipboardUploadChunks('ABCDEFGH', 4)
assert.deepEqual(chunks, [
  { offset: 0, contentBase64: 'ABCD' },
  { offset: 4, contentBase64: 'EFGH' }
])
assert.equal(
  buildTerminalAttachmentPastePayload('/tmp/orca-paste/shot 1.png', 'claude'),
  '\x1b[200~/tmp/orca-paste/shot 1.png\x1b[201~'
)
assert.equal(
  buildTerminalAttachmentPastePayload('/tmp/orca-paste/shot 1.png', ''),
  '\x1b[200~/tmp/orca-paste/shot\\ 1.png\x1b[201~'
)
assert.equal(
  buildTerminalAttachmentPastePayload('C:\\Temp\\my file.txt', 'codex'),
  '\x1b[200~"C:\\Temp\\my file.txt"\x1b[201~'
)
assert.equal(
  buildTerminalAttachmentPastePayload('/tmp/a b.txt', 'pi'),
  '\x1b[200~@"/tmp/a b.txt"\x1b[201~'
)
assert.equal(
  buildTerminalAttachmentPastePayload('/tmp/has\x1bseq.txt', 'claude'),
  '\x1b[200~/tmp/has\u241bseq.txt\x1b[201~'
)
assert.deepEqual(buildTerminalAttachmentPasteWrites(['/tmp/1.png', '/tmp/2.png'], 'claude'), [
  '\x1b[200~/tmp/1.png\x1b[201~',
  '\x1b[200~/tmp/2.png\x1b[201~ '
])
assert.deepEqual(buildTerminalAttachmentPasteWrites(['/tmp/1.txt', '/tmp/2.txt'], ''), [
  '\x1b[200~/tmp/1.txt\x1b[201~ ',
  '\x1b[200~/tmp/2.txt\x1b[201~ '
])
console.log('Terminal attachment paste and chunking invariants passed')
import {
  formatQuotedPrompt,
  composerReceipt
} from '../entry/src/main/ets/features/composer/quote-state.ts'
assert.equal(
  formatQuotedPrompt({ text: ' A\r\n\r\nB ', sourceLabel: '' }, ' C '),
  '> A\n>\n> B\n\nC'
)
for (const [accepted, sameSession, sameQuote, sameDraft, expected] of [
  [false, true, true, true, [false, false, false]],
  [true, false, true, true, [false, false, false]],
  [true, true, false, true, [true, false, true]],
  [true, true, true, false, [true, true, false]],
  [true, true, true, true, [true, true, true]]
]) {
  const result = composerReceipt(accepted, sameSession, sameQuote, true, sameDraft)
  assert.deepEqual([result.accepted, result.clearQuote, result.clearDraft], expected)
}
assert.equal(composerReceipt(true, true, true, false, true).clearDraft, false)
console.log('Agent prompt routing and quote receipt invariants passed')

import {
  buildSelectableListModel,
  parseMarkdownBlocks
} from '../entry/src/main/ets/features/markdown/markdown-parser.ts'
{
  const orderedBlocks = parseMarkdownBlocks(
    '1. First **item**\n2. Second `code` item\n   1. Nested item'
  )
  assert.equal(orderedBlocks.length, 1)
  assert.equal(orderedBlocks[0].kind, 'list')
  const model = buildSelectableListModel(orderedBlocks[0].listItems)
  assert.equal(
    model.spans.map((s) => s.text).join(''),
    model.plainText,
    'selectable list span text must match plainText 1:1 for quote TextRange slicing'
  )
  assert.equal(model.plainText, '1. First item\n2. Second code item\n  1. Nested item')
  assert.equal(model.spans.filter((s) => s.kind === 'marker' && s.orderedMarker).length, 3)
}

import {
  AGENT_SESSION_QUEUED_MESSAGES_RUNTIME_CAPABILITY,
  messageRequest,
  messageSendDetail
} from '../mobile-adapter/session-message-adapter.ts'
{
  assert.equal(AGENT_SESSION_QUEUED_MESSAGES_RUNTIME_CAPABILITY, 'agent-session.queued-messages.v2')
  const queuedReq = messageRequest(
    'orca-session:test',
    3,
    'follow up',
    '12345678-1234-4234-8234-1234567890ab',
    [],
    'queue-if-active'
  )
  assert.equal(queuedReq.delivery, 'queue-if-active')
  const fenceMismatch = messageSendDetail({
    ok: true,
    result: {
      ok: false,
      fence: 4,
      refusal: {
        code: 'agent_session_fence_mismatch',
        message: 'Session fence changed'
      }
    }
  })
  assert.equal(fenceMismatch.outcome, 'rejected')
  assert.equal(fenceMismatch.refusalCode, 'agent_session_fence_mismatch')
  assert.ok((fenceMismatch.refusalMessage ?? '').length > 0)
}
console.log('Ordered list selection and structured send detail invariants passed')

await import('./multihost-regressions.mjs')
await import('./markdown-regressions.mjs')
await import('./turn-collapse-regressions.mjs')
await import('./bot-group-regressions.mjs')
await import('./bot-item-guard-regressions.mjs')
await import('./feed-context-and-bot-chats-regressions.mjs')
await import('./wsl-offline-cache-regressions.mjs')
await import('./ui-polish-batch12-regressions.mjs')
