import assert from 'node:assert/strict'
import { readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'
import {
  countUnifiedAttention,
  filterUnifiedInbox,
  sortUnifiedInbox
} from '../entry/src/main/ets/application/unified-inbox.ts'
import {
  BACKEND_HERDR,
  BACKEND_ORCA,
  BACKEND_TMUX
} from '../entry/src/main/ets/backends/core/backend-types.ts'
import {
  classifyTmuxPaneAttention,
  computeNormalizedPaneRects,
  encodeTmuxSendKeysHex,
  parseTmuxPanesOutput,
  parseTmuxSessionsOutput,
  parseTmuxWindowsOutput,
  projectTmuxPaneToUnified,
  quoteTmuxArg,
  sortTmuxPanesForInbox,
  TmuxControlParser,
  unescapeTmuxOctal
} from '../entry/src/main/ets/backends/tmux/tmux-protocol.ts'

// 1. Static isolation gate: backends/tmux/ must NEVER import orca-mobile or direct-transport.
{
  const absDir = path.resolve('harmony/entry/src/main/ets/backends/tmux')
  const files = readdirSync(absDir).filter((f) => f.endsWith('.ts') || f.endsWith('.ets'))
  assert.ok(files.length >= 5, `expected tmux backend files, got ${files.length}`)
  const forbiddenImportRe = /(?:mobile\/orca-mobile|transport\/direct-transport)/
  for (const file of files) {
    const content = readFileSync(path.join(absDir, file), 'utf8')
    assert.equal(
      forbiddenImportRe.test(content),
      false,
      `isolation violation: backends/tmux/${file} must not import orca-mobile or direct-transport`
    )
  }
}

// 2. Octal unescaping (ASCII, CRLF, ESC, backslash, multi-byte UTF-8 CJK).
{
  assert.equal(unescapeTmuxOctal('ok\\015\\012'), 'ok\r\n')
  assert.equal(unescapeTmuxOctal('\\033]7501;state=working\\007'), '\x1b]7501;state=working\x07')
  assert.equal(unescapeTmuxOctal('a\\134b'), 'a\\b')
  // "中" = E4 B8 AD -> octal 344 270 255
  assert.equal(unescapeTmuxOctal('\\344\\270\\255'), '中')
}

// 3. send-keys -H hex encoding & chunking (including Shift+Enter CSI u and CJK).
{
  assert.deepEqual(encodeTmuxSendKeysHex('%0', '\x1b[13;2u'), [
    'send-keys -H -t %0 1b 5b 31 33 3b 32 75'
  ])
  assert.deepEqual(encodeTmuxSendKeysHex('%1', 'hi\r', 2), [
    'send-keys -H -t %1 68 69',
    'send-keys -H -t %1 0d'
  ])
  assert.deepEqual(encodeTmuxSendKeysHex('%2', '中'), ['send-keys -H -t %2 e4 b8 ad'])
  assert.deepEqual(encodeTmuxSendKeysHex('%0', ''), [])
  assert.equal(quoteTmuxArg("dev box's\n"), "'dev box'\\''s'")
}

// 4. Control-mode parser: startup %begin/%end, command block, %output, %extended-output, topology & %pause/%exit.
{
  const parser = new TmuxControlParser()
  assert.deepEqual(parser.feedLine('%begin 100 1 0'), [])
  assert.deepEqual(parser.feedLine('%end 100 1 0'), [
    { type: 'block', block: { ok: true, timestamp: '100', commandNumber: 1, flags: 0, lines: [] } }
  ])

  assert.deepEqual(parser.feedLine('%begin 101 2 1'), [])
  assert.deepEqual(parser.feedLine('$0\twork\t2\t1'), [])
  const errBlock = parser.feedLine('%error 101 2 1')
  assert.equal(errBlock.length, 1)
  assert.equal(errBlock[0].type, 'block')
  assert.equal(errBlock[0].block.ok, false)
  assert.deepEqual(errBlock[0].block.lines, ['$0\twork\t2\t1'])

  assert.deepEqual(parser.feedLine('%output %0 hi\\012'), [
    { type: 'output', paneId: '%0', rawEscaped: 'hi\\012', text: 'hi\n', extended: false }
  ])
  assert.deepEqual(parser.feedLine('%extended-output %1 12 : ok\\015\\012'), [
    { type: 'output', paneId: '%1', rawEscaped: 'ok\\015\\012', text: 'ok\r\n', extended: true }
  ])
  assert.deepEqual(parser.feedLine('%layout-change @0 abcd,80x24,0,0,0 *'), [
    { type: 'layout-change', windowId: '@0', layout: 'abcd,80x24,0,0,0' }
  ])
  assert.deepEqual(parser.feedLine('%pause %1'), [{ type: 'pause', paneId: '%1' }])
  assert.deepEqual(parser.feedLine('%exit detached'), [{ type: 'exit', reason: 'detached' }])
}

// 5. Topology parsing, normalized Pane Map rects, attention priority, and 3-backend UnifiedInbox.
{
  const sessions = parseTmuxSessionsOutput(['$0\twork\t1\t1'])
  const windows = parseTmuxWindowsOutput([
    '$0\t@0\t1\tdev\t1\t0\t1\t0\tlayout0',
    '$0\t@1\t2\tbellwin\t0\t1\t0\t0\tlayout1'
  ])
  const panes = parseTmuxPanesOutput([
    '$0\t@0\t%0\t0\thost\tbash\t/Volumes/Data/Projects/app\t40\t24\t0\t0\t1',
    '$0\t@0\t%1\t1\thost\tcodex\t/Volumes/Data/Projects/app\t40\t24\t40\t0\t0',
    '$0\t@1\t%2\t0\thost\tzsh\t/tmp\t80\t24\t0\t0\t0'
  ])
  assert.equal(sessions.length, 1)
  assert.equal(windows.length, 2)
  assert.equal(panes.length, 3)

  // OSC 7501 overrides window activity flag.
  panes[1].status = { state: 'blocked', kind: 'permission', msg: 'Approve?', observedAt: 500 }

  const winMap = new Map(windows.map((w) => [w.windowId, w]))
  assert.equal(classifyTmuxPaneAttention(panes[0], winMap.get('@0')), 'working')
  assert.equal(classifyTmuxPaneAttention(panes[1], winMap.get('@0')), 'needs_you')
  assert.equal(classifyTmuxPaneAttention(panes[2], winMap.get('@1')), 'needs_you')

  const rects = computeNormalizedPaneRects([panes[0], panes[1]], winMap.get('@0'))
  assert.equal(rects.length, 2)
  assert.equal(rects[0].x, 0)
  assert.equal(rects[0].w, 0.5)
  assert.equal(rects[1].x, 0.5)
  assert.equal(rects[1].attention, 'needs_you')

  const sortedPanes = sortTmuxPanesForInbox(panes, winMap)
  assert.deepEqual(
    sortedPanes.map((p) => p.paneId),
    ['%1', '%2', '%0']
  )

  const tmuxUnified = projectTmuxPaneToUnified(
    't1',
    'LinuxBox',
    panes[1],
    winMap.get('@0'),
    sessions[0]
  )
  assert.equal(tmuxUnified.backend, BACKEND_TMUX)
  assert.equal(tmuxUnified.attention, 'needs_you')
  assert.ok(tmuxUnified.subtitle.includes('work · 1:dev · %1'))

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
    tmuxUnified
  ])
  assert.deepEqual(
    merged.map((m) => m.key),
    ['tmux:t1:%1', 'herdr:h1:t1', 'orca:f1']
  )
  assert.equal(filterUnifiedInbox(merged, 'all', BACKEND_TMUX).length, 1)
  assert.deepEqual(countUnifiedAttention(merged), {
    needsYou: 1,
    working: 1,
    error: 0,
    totalActive: 2
  })
}

// 6. Static UI layout invariants: unified SSH terminal toolbar must not embed fullWidth OrcaSecondaryButtons.
{
  const termUi = readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/ssh/SshTerminalScreen.ets'),
    'utf8'
  )
  assert.ok(
    !termUi.includes('OrcaSecondaryButton('),
    'SshTerminalScreen toolbar must use compact icon buttons instead of fullWidth OrcaSecondaryButton'
  )
  assert.ok(
    termUi.includes('liveState: toLiveState(this.snapshot.liveState)'),
    'SshTerminalScreen must pass reactive liveState to TerminalPane'
  )

  const hostUi = readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/tmux/TmuxHostScreen.ets'),
    'utf8'
  )
  assert.ok(
    !hostUi.includes(
      "OrcaSecondaryButton({\n            label: t('tmux.host.refresh'),\n            onTap:"
    ),
    'TmuxHostScreen refresh button must not default to fullWidth: true inside Row'
  )
  assert.ok(
    !hostUi.includes(
      "OrcaSecondaryButton({\n            label: t('tmux.host.newWindow'),\n            onTap:"
    ),
    'TmuxHostScreen newWindow button must not default to fullWidth: true inside Row'
  )
  assert.ok(
    hostUi.includes('this.resolvedSplitPaneId()'),
    'TmuxHostScreen split layout must fall back to active/first pane when activePaneId is unset'
  )
}

console.log(
  'tmux control-mode protocol, isolation, pane map, and 3-backend inbox invariants passed'
)
