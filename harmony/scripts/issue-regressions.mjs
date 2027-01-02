import { smartKeys, terminalKeyProfile } from '../mobile-adapter/session-controls.ts'
import {
  conversationKey,
  livePrompt,
  SessionTurnStops
} from '../entry/src/main/ets/application/session-turn-handoff.ts'
import {
  evaluateQueueBatchEligibility,
  AGENT_SESSION_QUEUE_BATCH_LIVE_V1_CAPABILITY
} from '../mobile-adapter/session-transition-requests.ts'

{
  const a = conversationKey('host-A', 'same')
  const b = conversationKey('host-B', 'same')
  assert.notEqual(conversationKey('a:b', 'c'), conversationKey('a', 'b:c'))
  const stops = new SessionTurnStops()
  const ticket = stops.begin(a, 't1', 5)
  assert.ok(ticket)
  assert.equal(stops.begin(a, 't1', 5), null)
  assert.equal(stops.observe(b, '', 8), false)
  stops.reply(ticket, false)
  assert.equal(stops.observe(a, '', 4), true)
  assert.equal(stops.observe(a, 't1', 6), true)
  assert.equal(stops.observe(a, 't2', 6), false)
  const next = stops.begin(a, 't2', 6)
  stops.reply(ticket, true)
  assert.equal(stops.waiting(a), true)
  stops.reply(next, true)
  assert.equal(stops.waiting(a), false)
  const anonymous = stops.begin(b, '', 8)
  assert.equal(stops.observe(b, '', 8), true)
  stops.reply(anonymous, false)
  assert.equal(stops.observe(b, '', 8), false)
  const card = { itemId: 'same', revision: 1 }
  assert.equal(livePrompt([card], card, 51, 50), true)
  assert.equal(livePrompt([card], card, 50, 50), false)
  assert.equal(livePrompt([{ ...card }], card, undefined, 50), false)
  const caps = ['agent-session.queue-batch.v1']
  const batch = (stopping = false, prompt = false) =>
    evaluateQueueBatchEligibility(caps, 'rev', ['a', 'b'], true, 't1', true, stopping, prompt)
  assert.equal(batch().eligible, false)
  caps.push(AGENT_SESSION_QUEUE_BATCH_LIVE_V1_CAPABILITY)
  assert.deepEqual(batch(), { eligible: true, live: true, block: '' })
  assert.equal(batch(true).eligible, false)
  assert.equal(batch(false, true).eligible, false)
}
import { strict as assert } from 'node:assert'
import { mock } from 'node:test'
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
  buildTerminalAttachmentPastePayload('C:\\Temp\\my dir\\', 'codex'),
  '\x1b[200~"C:\\Temp\\my dir\\\\"\x1b[201~'
)
assert.equal(
  buildTerminalAttachmentPastePayload('C:\\Temp\\a\\"b.txt', 'codex'),
  '\x1b[200~"C:\\Temp\\a\\\\\\"b.txt"\x1b[201~'
)
assert.equal(
  buildTerminalAttachmentPastePayload('/tmp/a b.txt', 'pi'),
  '\x1b[200~@"/tmp/a b.txt"\x1b[201~'
)
assert.equal(
  buildTerminalAttachmentPastePayload('/tmp/a \\"b\'c.txt', 'pi'),
  '\x1b[200~@"/tmp/a \\\\\\"b\'c.txt"\x1b[201~'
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
  cancelOutcome,
  cancelRequest,
  messageRequest,
  messageSendDetail
} from '../mobile-adapter/session-message-adapter.ts'
{
  const operationId = 'a8ecb5fb-25af-4d8c-87ed-bd1f713db13d'
  // Operation IDs include the millisecond as well as the UUID. Only the turn should vary.
  const clock = mock.method(Date, 'now', () => 1_750_000_000_000)
  try {
    const request = cancelRequest('s', 12, operationId, 'turn-A')
    assert.equal(request.turnId, 'turn-A')
    assert.equal(request.envelope.expectedRuntimeFence, 12)
    const otherTurn = cancelRequest('s', 12, operationId, 'turn-B')
    assert.equal(request.envelope.clientOperationId, otherTurn.envelope.clientOperationId)
    assert.notEqual(request.envelope.payloadFingerprint, otherTurn.envelope.payloadFingerprint)
  } finally {
    clock.mock.restore()
  }
  const answer = (cancelled) => ({ ok: true, result: { ok: true, value: { cancelled } } })
  assert.equal(cancelOutcome(answer(false)), 'unknown')
  assert.equal(cancelOutcome(answer(true)), 'accepted')
  assert.equal(cancelOutcome({ ok: false, error: { code: 'unauthorized' } }), 'rejected')
  assert.equal(cancelOutcome({ ok: false, error: { code: 'timeout' } }), 'unknown')
}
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

import { readFileSync } from 'node:fs'
import {
  extractHostFileLinkPath,
  resolveMarkdownFileLinkTarget
} from '../mobile-adapter/markdown-file-link-adapter.ts'
import { parseInlineMarkdown } from '../entry/src/main/ets/features/markdown/markdown-inline.ts'
import { botChatsFromReply } from '../mobile-adapter/bot-chats.ts'
import { botItemDescriptionSnippet } from '../mobile-adapter/bot-rows.ts'
{
  assert.equal(
    resolveMarkdownFileLinkTarget('sandbox:/docs/plan.md', '', true)?.relativePath,
    'docs/plan.md'
  )
  assert.equal(
    resolveMarkdownFileLinkTarget('/docs/CONTRIBUTING.md', 'src/a.md', false)?.relativePath,
    'docs/CONTRIBUTING.md'
  )
  assert.equal(
    resolveMarkdownFileLinkTarget('C#/Program.cs#L12', '', true)?.relativePath,
    'C#/Program.cs'
  )
  assert.equal(resolveMarkdownFileLinkTarget('C#/Program.cs#L12', '', true)?.line, 12)
  assert.equal(
    resolveMarkdownFileLinkTarget('<docs/my guide.md>', '', true)?.relativePath,
    'docs/my guide.md'
  )
  assert.equal(resolveMarkdownFileLinkTarget('/Users/alice/secret.md', '', true), null)
  assert.equal(resolveMarkdownFileLinkTarget('/../escape.md', '', true), null)
  assert.equal(
    resolveMarkdownFileLinkTarget(
      'file:///app/work/repo/paper/fig1.pdf',
      '',
      true,
      '/app/work/repo'
    )?.relativePath,
    'paper/fig1.pdf'
  )
  assert.equal(
    resolveMarkdownFileLinkTarget(
      'file:///C:/Users/alice/repo/src/main.ts#L10',
      '',
      true,
      'C:\\Users\\alice\\repo\\'
    )?.relativePath,
    'src/main.ts'
  )
  assert.equal(
    resolveMarkdownFileLinkTarget(
      'file:///app/work/repo/../secret.txt',
      '',
      true,
      '/app/work/repo'
    ),
    null
  )
  assert.equal(
    extractHostFileLinkPath('file:///app/work/paper/fig1.pdf#L4'),
    '/app/work/paper/fig1.pdf'
  )
  assert.equal(
    extractHostFileLinkPath('file:///C:/Users/alice/fig1.png'),
    'C:/Users/alice/fig1.png'
  )
  assert.equal(extractHostFileLinkPath('https://example.com/a.pdf'), null)
  assert.equal(extractHostFileLinkPath('sandbox:/docs/plan.md'), null)
  // ArkWeb tall-bubble invariant: SYNC_RENDER prevents 7680px surface blanking and hides inner scrollbars.
  const markdownViewSrc = readFileSync(
    new URL('../entry/src/main/ets/features/markdown/MarkdownMessageView.ets', import.meta.url),
    'utf8'
  )
  assert.ok(markdownViewSrc.includes('renderMode: RenderMode.SYNC_RENDER'))
  assert.ok(markdownViewSrc.includes('.overScrollMode(OverScrollMode.NEVER)'))
  assert.ok(markdownViewSrc.includes('.verticalScrollBarAccess(false)'))
  // #114 (#84343): version fragments like #v1.2 split cleanly without breaking #3.7z filenames
  assert.equal(
    resolveMarkdownFileLinkTarget('bin/worker#v1.2', '', true)?.relativePath,
    'bin/worker'
  )
  assert.equal(
    resolveMarkdownFileLinkTarget('docs/guide.md:12#v1.2', '', true)?.relativePath,
    'docs/guide.md'
  )
  assert.equal(resolveMarkdownFileLinkTarget('docs/guide.md:12#v1.2', '', true)?.line, 12)
  assert.equal(
    resolveMarkdownFileLinkTarget('archive/#3.7z', '', true)?.relativePath,
    'archive/#3.7z'
  )

  const spacedSpans = parseInlineMarkdown(
    'See [guide](docs/my guide.md) and [spec](<docs/my spec.md>)'
  )
  const links = spacedSpans.filter((s) => s.kind === 'link')
  assert.equal(links.length, 2)
  assert.equal(links[0].url, 'docs/my guide.md')
  assert.equal(links[1].url, 'docs/my spec.md')

  // #121 (#78137 / #84432): bare URL prose & emphasis boundaries and bold bare URLs
  assert.deepEqual(parseInlineMarkdown('See https://example.com/path.'), [
    { kind: 'text', text: 'See ', url: '' },
    { kind: 'link', text: 'https://example.com/path', url: 'https://example.com/path' },
    { kind: 'text', text: '.', url: '' }
  ])
  assert.deepEqual(
    parseInlineMarkdown('查看 https://example.com/docs，以及 **https://orca.dev**'),
    [
      { kind: 'text', text: '查看 ', url: '' },
      { kind: 'link', text: 'https://example.com/docs', url: 'https://example.com/docs' },
      { kind: 'text', text: '，以及 ', url: '' },
      { kind: 'link', text: 'https://orca.dev', url: 'https://orca.dev', bold: true }
    ]
  )
  assert.deepEqual(parseInlineMarkdown('(https://en.wikipedia.org/wiki/Rust_(lang))'), [
    { kind: 'text', text: '(', url: '' },
    {
      kind: 'link',
      text: 'https://en.wikipedia.org/wiki/Rust_(lang)',
      url: 'https://en.wikipedia.org/wiki/Rust_(lang)'
    },
    { kind: 'text', text: ')', url: '' }
  ])
  assert.deepEqual(parseInlineMarkdown('https://'), [{ kind: 'text', text: 'https://', url: '' }])

  const chats = botChatsFromReply({
    chats: [{ id: 'c1', title: 'Side', createdAt: 1700000000000, lastActivityAt: 0 }]
  })
  assert.equal(chats[0]?.lastActivityAt, 1700000000000)
  assert.ok((chats[0]?.age ?? '').length > 0)
  assert.ok(botItemDescriptionSnippet('```inlineCode``` stays visible').includes('inlineCode'))
}
console.log('Upstream sync (#92-#100) markdown links, bot chats, and snippets invariants passed')

import { createHash } from 'node:crypto'
import {
  encodeHmsCompatToken,
  normalizePushTokenUpdate,
  parseRemoteBackgroundDismissFields,
  resolveNotificationHostId,
  shouldFallbackToAndroidHmsRegistration,
  shouldFocusApprovalForPush,
  stripSupportedAppLinkPrefix
} from '../entry/src/main/ets/notifications/push-route-resolution.ts'
{
  assert.equal(
    stripSupportedAppLinkPrefix('https://podpilot.cn/session?hostId=h1&worktreeId=w1&paneKey=p1'),
    'session?hostId=h1&worktreeId=w1&paneKey=p1'
  )
  assert.equal(stripSupportedAppLinkPrefix('https://PODPILOT.CN/pair?code=abc'), 'pair?code=abc')
  assert.equal(stripSupportedAppLinkPrefix('https://podpilot.cn'), '')
  assert.equal(stripSupportedAppLinkPrefix('https://podpilot.cn?code=abc'), '?code=abc')
  assert.equal(stripSupportedAppLinkPrefix('orca://tasks'), 'tasks')
  assert.equal(stripSupportedAppLinkPrefix('https://orca.dev/host?hostId=h1'), 'host?hostId=h1')
  assert.equal(stripSupportedAppLinkPrefix('https://evil.example/session?hostId=h1'), null)

  const pubKeyBytes = Buffer.from('0123456789abcdef0123456789abcdef', 'utf8')
  const pubKeyB64 = pubKeyBytes.toString('base64')
  const expectedFp = createHash('sha256').update(pubKeyBytes).digest('base64url').slice(0, 16)
  const deriveFp = (b64) =>
    createHash('sha256').update(Buffer.from(b64, 'base64')).digest('base64url').slice(0, 16)

  const candidates = [
    { id: 'host-lan', publicKeyB64: pubKeyB64 },
    { id: 'host-relay', publicKeyB64: '', relayHostId: 'relayFp012345678' }
  ]
  assert.equal(resolveNotificationHostId(candidates, 'host-lan', 'other', deriveFp), 'host-lan')
  assert.equal(resolveNotificationHostId(candidates, '', expectedFp, deriveFp), 'host-lan')
  assert.equal(
    resolveNotificationHostId(candidates, '', 'relayFp012345678', deriveFp),
    'host-relay'
  )
  assert.equal(resolveNotificationHostId(candidates, '', 'unknownFp0000000', deriveFp), '')

  assert.equal(shouldFocusApprovalForPush('1', ''), true)
  assert.equal(shouldFocusApprovalForPush('', 'needs-input'), true)
  assert.equal(shouldFocusApprovalForPush('', 'finished'), false)

  assert.equal(encodeHmsCompatToken('IQAAA123'), 'hms:IQAAA123')
  assert.equal(encodeHmsCompatToken('hms:IQAAA123'), 'hms:IQAAA123')
  assert.equal(
    shouldFallbackToAndroidHmsRegistration(
      "Invalid option: expected one of 'ios'|'android' at platform"
    ),
    true
  )
  assert.equal(
    shouldFallbackToAndroidHmsRegistration('unknown method notifications.registerPush'),
    false
  )

  assert.deepEqual(
    parseRemoteBackgroundDismissFields('dismiss', '1527673937', 'ci3V0uddfDtu0OXI', 'note-1'),
    { notifyId: 1527673937, hostFingerprint: 'ci3V0uddfDtu0OXI', notificationId: 'note-1' }
  )
  assert.equal(parseRemoteBackgroundDismissFields('alert', '1527673937', 'fp', 'n1'), null)
  assert.equal(parseRemoteBackgroundDismissFields('dismiss', '0', 'fp', 'n1'), null)
  assert.equal(parseRemoteBackgroundDismissFields('dismiss', '-5', 'fp', 'n1'), null)
  assert.equal(parseRemoteBackgroundDismissFields('dismiss', '2147483648', 'fp', 'n1'), null)
  assert.equal(parseRemoteBackgroundDismissFields('dismiss', '12.5', 'fp', 'n1'), null)
  assert.equal(normalizePushTokenUpdate('tok-a', 'tok-a'), null)
  assert.equal(normalizePushTokenUpdate('tok-a', '  '), null)
  assert.equal(normalizePushTokenUpdate('tok-a', ' tok-b '), 'tok-b')
}
console.log(
  'Push Kit V1/V2-A route resolution, dismiss parsing, and token update invariants passed'
)

import {
  applyUserDisconnectedFlag,
  extractUserDisconnectedHostIds,
  filterRemovedHostNoticeKeys
} from '../entry/src/main/ets/persistence/host-disconnect-state.ts'
import {
  pruneQuestionDraftState,
  questionCardInstanceKey,
  questionFieldDraftKey
} from '../entry/src/main/ets/features/session/question-draft-state.ts'
{
  const hosts = [
    { id: 'h1', userDisconnected: true },
    { id: 'h2' },
    { id: 'h3', userDisconnected: false }
  ]
  assert.deepEqual(extractUserDisconnectedHostIds(hosts), ['h1'])
  assert.equal(applyUserDisconnectedFlag(hosts, 'h1', true), false)
  assert.equal(applyUserDisconnectedFlag(hosts, 'h2', true), true)
  assert.equal(hosts[1].userDisconnected, true)
  assert.equal(applyUserDisconnectedFlag(hosts, 'h1', false), true)
  assert.equal(hosts[0].userDisconnected, undefined)
  assert.deepEqual(filterRemovedHostNoticeKeys(['h1::srv1', 'h1::srv2', 'h2::srv1'], 'h1'), [
    'h2::srv1'
  ])

  const k1 = questionFieldDraftKey('item-1', 1, 'f1')
  const k2 = questionFieldDraftKey('item-1', 2, 'f1')
  assert.notEqual(k1, k2)
  assert.notEqual(questionCardInstanceKey('item-1', 1), questionCardInstanceKey('item-1', 2))
  const pruned = pruneQuestionDraftState(
    [{ itemId: 'item-1', revision: 2 }],
    { [k1]: ['opt-old'], [k2]: ['opt-new'] },
    { [k1]: 'old custom', [k2]: 'new custom' },
    [k1, k2]
  )
  assert.equal(pruned.changed, true)
  assert.deepEqual(pruned.selections, { [k2]: ['opt-new'] })
  assert.deepEqual(pruned.customInputs, { [k2]: 'new custom' })
  assert.deepEqual(pruned.skippedKeys, [k2])
}
console.log(
  'Upstream sync (#114-#121) host disconnect persistence, host cleanup, and repeated question draft invariants passed'
)

await import('./multihost-regressions.mjs')
await import('./markdown-regressions.mjs')
await import('./turn-collapse-regressions.mjs')
await import('./bot-group-regressions.mjs')
await import('./bot-item-guard-regressions.mjs')
await import('./feed-context-and-bot-chats-regressions.mjs')
await import('./wsl-offline-cache-regressions.mjs')
await import('./ui-polish-batch12-regressions.mjs')
await import('./ui-ergonomics-105-110-regressions.mjs')

{
  const { computeCalVerVersionCode, computeNextCalVerVersion } =
    await import('./deveco-toolchain.mjs')
  assert.equal(computeCalVerVersionCode('0.1.46'), null)
  assert.equal(computeCalVerVersionCode('2026.12.1'), 202612001)
  assert.equal(computeCalVerVersionCode('2027.1.12'), 202701012)
  assert.deepEqual(computeNextCalVerVersion('0.1.46', 1000046, new Date('2026-12-28T03:00:00Z')), {
    versionName: '2026.12.1',
    versionCode: 202612001
  })
  assert.deepEqual(
    computeNextCalVerVersion('2026.12.1', 202612001, new Date('2026-12-28T06:00:00Z')),
    { versionName: '2026.12.2', versionCode: 202612002 }
  )
  assert.deepEqual(
    computeNextCalVerVersion('2026.12.15', 202612015, new Date('2027-01-01T03:00:00Z')),
    { versionName: '2027.1.1', versionCode: 202701001 }
  )
}
console.log('CalVer YYYY.M.N versionName and monotonic versionCode invariants passed')
await import('./upstream-sync-v2026-12-3-regressions.mjs')
await import('./security-guard-regressions.mjs')
await import('./terminal-markdown-composer-regressions.mjs')
await import('./workspace-repo-order-regressions.mjs')
await import('./upstream-sync-v2026-12-4-regressions.mjs')
await import('./ux-wave1-regressions.mjs')
await import('./ux-wave2a-regressions.mjs')
await import('./model-effort-options-regressions.mjs')
await import('./herdr-backend-regressions.mjs')
await import('./herdr-space-filter-regressions.mjs')
await import('./unified-shell-regressions.mjs')
await import('./card-meta-slots-regressions.mjs')
await import('./liveview-widget-design-regressions.mjs')
await import('./backend-registry-regressions.mjs')
await import('./substrate-regressions.mjs')
await import('./osc-observer-regressions.mjs')
await import('./tmux-backend-regressions.mjs')
await import('./ssh-pty-backend-regressions.mjs')
await import('./rex-backend-regressions.mjs')
await import('./multi-backend-coordinators-regressions.mjs')
await import('./terminal-renderer-engine-regressions.mjs')
await import('./source-control-regressions.mjs')
await import('./code-host-regressions.mjs')
await import('./app-icon-regressions.mjs')
await import('./upstream-sync-v2026-12-9-regressions.mjs')
await import('./tailscale-terminal-input-regressions.mjs')
await import('./status-ring-stability-regressions.mjs')
await import('./contrast-accessibility-regressions.mjs')
await import('./architecture-boundary-regressions.mjs')
await import('./ui-ux-cloudtest-regressions.mjs')
await import('./scroll-perf-regressions.mjs')
await import('./arkui-builder-param-regressions.mjs')
await import('./agc-ecosystem-kits-regressions.mjs')
await import('./ux-v2027-1-4-regressions.mjs')
await import('./accessibility-ux-regressions.mjs')
await import('./dev-quality-governance-regressions.mjs')
await import('./update-migration-regressions.mjs')
await import('./release-artifact-guard.mjs')
