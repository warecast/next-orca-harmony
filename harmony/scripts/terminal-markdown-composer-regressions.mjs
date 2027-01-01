import { strict as assert } from 'node:assert'
import { readFileSync } from 'node:fs'
import {
  buildTerminalLiveMirrorPayload,
  computeTerminalLiveMirrorStep,
  normalizeTerminalPasteLineEndings,
  wrapTerminalBracketedPasteText
} from '../mobile-adapter/terminal-adapter.ts'
import {
  TERMINAL_BRACKETED_PASTE_END,
  TERMINAL_BRACKETED_PASTE_START,
  TERMINAL_COMPOSER_MAX_BYTES,
  TERMINAL_UNFRAMED_INPUT_MAX_BYTES,
  buildTerminalComposerSendPayload,
  utf8ByteLength
} from '../entry/src/main/ets/features/terminal/terminal-composer-payload.ts'
import {
  applyMarkdownFormat,
  extractDraftPreviewLine,
  insertTextAtSelection,
  summarizeDraftMetrics
} from '../entry/src/main/ets/features/terminal/markdown-composer-format.ts'
import {
  TERMINAL_LIVE_ENDED_SESSION_ECHO_MS,
  TerminalLiveInputSession
} from '../entry/src/main/ets/features/terminal/terminal-live-input-session.ts'

// 1. UTF-8 byte length parity (ASCII, CJK, surrogate pairs)
for (const sample of ['', 'git status', '你好世界——测试', '😀🚀中文abc']) {
  assert.equal(utf8ByteLength(sample), Buffer.byteLength(sample, 'utf8'))
}

// 2. Payload framing invariants for Markdown composer & paste
{
  assert.deepEqual(buildTerminalComposerSendPayload('', true), {
    ok: false,
    payload: '',
    bracketed: false,
    reason: 'empty'
  })

  // Short single-line text preserves Chinese em-dashes verbatim without framing.
  const singleZh = buildTerminalComposerSendPayload('帮我看看这个报错——谢谢', true)
  assert.equal(singleZh.ok, true)
  assert.equal(singleZh.bracketed, false)
  assert.equal(singleZh.payload, '帮我看看这个报错——谢谢')

  // Multi-line Markdown with DECSET 2004 enabled must use bracketed paste and match upstream framing.
  const multiline = '## 排查步骤\n- 检查日志\n```\npnpm test\n```'
  const framed = buildTerminalComposerSendPayload(multiline, true)
  assert.equal(framed.ok, true)
  assert.equal(framed.bracketed, true)
  assert.equal(framed.payload, wrapTerminalBracketedPasteText(multiline))
  assert.ok(framed.payload.startsWith(TERMINAL_BRACKETED_PASTE_START))
  assert.ok(framed.payload.endsWith(TERMINAL_BRACKETED_PASTE_END))
  assert.equal(framed.payload.includes('\n'), false)

  // Embedded ESC[201~ must be neutralized with U+241B so pasted tail cannot break out of bracketed paste.
  const escapeAttempt = `line1\n${TERMINAL_BRACKETED_PASTE_END}rm -rf /`
  const sanitized = buildTerminalComposerSendPayload(escapeAttempt, true)
  assert.equal(sanitized.ok, true)
  assert.equal(sanitized.bracketed, true)
  const inner = sanitized.payload.slice(
    TERMINAL_BRACKETED_PASTE_START.length,
    sanitized.payload.length - TERMINAL_BRACKETED_PASTE_END.length
  )
  assert.equal(inner.includes('\u001b'), false)
  assert.ok(inner.includes('\u241b[201~rm -rf /'))

  // Long single-paragraph voice transcript (> 512 UTF-8 bytes) frames when DECSET 2004 is active.
  const longVoice = '这是一段很长的语音口述内容，'.repeat(30)
  assert.ok(utf8ByteLength(longVoice) > TERMINAL_UNFRAMED_INPUT_MAX_BYTES)
  const longFramed = buildTerminalComposerSendPayload(longVoice, true)
  assert.equal(longFramed.ok, true)
  assert.equal(longFramed.bracketed, true)
  assert.equal(longFramed.payload, wrapTerminalBracketedPasteText(longVoice))

  // When DECSET 2004 is off, multi-line text normalizes CRLF/LF to CR without escape framing.
  const unframed = buildTerminalComposerSendPayload('line1\r\nline2\nline3', false)
  assert.equal(unframed.ok, true)
  assert.equal(unframed.bracketed, false)
  assert.equal(unframed.payload, normalizeTerminalPasteLineEndings('line1\r\nline2\nline3'))
  assert.equal(unframed.payload, 'line1\rline2\rline3')

  // Over-limit payload is rejected cleanly without mutating caller draft.
  const oversized = 'a'.repeat(TERMINAL_COMPOSER_MAX_BYTES + 1)
  const rejected = buildTerminalComposerSendPayload(oversized, true)
  assert.equal(rejected.ok, false)
  assert.equal(rejected.reason, 'too-large')
}

// 3. Markdown quick formatting & caret offsets
{
  const emptyInline = applyMarkdownFormat('hello ', 6, 6, 'inline-code')
  assert.deepEqual(emptyInline, { text: 'hello ``', selectionStart: 7, selectionEnd: 7 })

  const wrappedInline = applyMarkdownFormat('run pnpm test now', 4, 13, 'inline-code')
  assert.deepEqual(wrappedInline, {
    text: 'run `pnpm test` now',
    selectionStart: 5,
    selectionEnd: 14
  })

  const midLineFence = applyMarkdownFormat('说明：', 3, 3, 'code-block')
  assert.deepEqual(midLineFence, {
    text: '说明：\n```\n\n```',
    selectionStart: 8,
    selectionEnd: 8
  })

  const multiBullet = applyMarkdownFormat('第一条\n第二条', 0, 7, 'bullet')
  assert.equal(multiBullet.text, '- 第一条\n- 第二条')
  assert.equal(multiBullet.selectionStart, 2)
  assert.equal(multiBullet.selectionEnd, 11)

  const quoteLine = applyMarkdownFormat('上下文\n目标行', 5, 5, 'quote')
  assert.equal(quoteLine.text, '上下文\n> 目标行')
  assert.equal(quoteLine.selectionStart, 7)

  const inserted = insertTextAtSelection('前文后文', 2, 2, '中间')
  assert.deepEqual(inserted, { text: '前文中间后文', selectionStart: 4, selectionEnd: 4 })

  assert.deepEqual(summarizeDraftMetrics(''), { lines: 0, chars: 0 })
  assert.deepEqual(summarizeDraftMetrics('第一行\n第二行\n第三行'), { lines: 3, chars: 11 })
  assert.equal(extractDraftPreviewLine('  第一行\n\n第二行  ', 20), '第一行 第二行')
  assert.equal(extractDraftPreviewLine('abcdefghij', 6), 'abcde…')
}

// 4. Live-input state machine (closed state: direct PTY streaming with IME composition safety)
{
  const live = new TerminalLiveInputSession(
    computeTerminalLiveMirrorStep,
    buildTerminalLiveMirrorPayload
  )

  // Immediate ASCII keystrokes emit directly.
  const s1 = live.handleTextChange('l', false, 1000)
  assert.equal(s1.payload, 'l')
  assert.equal(s1.needsSettleTimer, false)
  const s2 = live.handleTextChange('ls', false, 1010)
  assert.equal(s2.payload, 's')
  assert.equal(live.getSentText(), 'ls')

  // Chinese pinyin composition (composing = true) must NOT send uncommitted pinyin to PTY.
  const p1 = live.handleTextChange('ls nihao', true, 1020)
  assert.equal(p1.payload, '')
  assert.equal(p1.heldText, ' nihao')
  assert.equal(p1.needsSettleTimer, false)

  // Commit chosen Chinese candidate (composing = false) sends committed characters cleanly.
  const p2 = live.handleTextChange('ls 你好', false, 1050)
  assert.equal(p2.payload, ' 你好')
  assert.equal(p2.heldText, '')

  // Voice/IME mid-sentence revision erases only changed tail and writes replacement.
  const rev = live.handleTextChange('ls 你早', false, 1080)
  assert.equal(rev.payload, '\x7f早')
  assert.equal(live.getSentText(), 'ls 你早')

  // Ending session before Enter / control key records field text and suppresses late native echo.
  const ended = live.endSession(true, 1100)
  assert.equal(ended.hadText, true)
  assert.equal(ended.flushPayload, '')
  assert.equal(live.getSentText(), '')

  const lateEcho = live.handleTextChange(
    'ls 你早',
    false,
    1100 + TERMINAL_LIVE_ENDED_SESSION_ECHO_MS - 50
  )
  assert.equal(lateEcho.ignoredAsLateEcho, true)
  assert.equal(lateEcho.payload, '')

  // Fresh input after reset never emits backspaces for previous session.
  const fresh = live.handleTextChange('pwd', false, 1200)
  assert.equal(fresh.ignoredAsLateEcho, false)
  assert.equal(fresh.payload, 'pwd')

  // Unreported CJK tail without explicit composing flag holds trailing non-ASCII until settle commit.
  const liveNoFlag = new TerminalLiveInputSession(
    computeTerminalLiveMirrorStep,
    buildTerminalLiveMirrorPayload
  )
  const heldStep = liveNoFlag.handleTextChange('echo 你', undefined, 2000)
  assert.equal(heldStep.payload, 'echo ')
  assert.equal(heldStep.heldText, '你')
  assert.equal(heldStep.needsSettleTimer, true)
  const settled = liveNoFlag.commitHeld()
  assert.equal(settled.payload, '你')
  assert.equal(settled.heldText, '')

  // Hard reset on disconnect/terminal switch drops uncommitted preedit without flushing.
  liveNoFlag.handleTextChange('echo 你好', true, 2100)
  liveNoFlag.resetSession(2110)
  assert.equal(liveNoFlag.hasActiveText(), false)
  assert.equal(liveNoFlag.getHeldText(), '')
}

// 5. Default-enabled persistence & DECSET 2004 mode mirroring contracts
{
  const settingsStoreSrc = readFileSync(
    new URL('../entry/src/main/ets/persistence/settings-store.ets', import.meta.url),
    'utf8'
  )
  assert.ok(
    settingsStoreSrc.includes('terminalMarkdownComposer: false'),
    'defaultAppSettings must default terminalMarkdownComposer to false (Live mode)'
  )
  assert.ok(
    settingsStoreSrc.includes('input.terminalMarkdownComposer === true'),
    'sanitizeSettings must default missing terminalMarkdownComposer to false (Live mode)'
  )

  const controllerSrc = readFileSync(
    new URL('../entry/src/main/ets/application/terminal-surface-controller.ets', import.meta.url),
    'utf8'
  )
  assert.ok(
    controllerSrc.includes('bracketedPasteMode: boolean'),
    'TerminalModesState must mirror bracketedPasteMode'
  )
}

console.log('Terminal Markdown composer & live-input regression checks passed')
