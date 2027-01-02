import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import path from 'node:path'
import {
  buildAgentTuiQuickActions,
  encodeNamedTerminalKey,
  wrapBracketedPaste
} from '../entry/src/main/ets/application/terminal-key-encoder.ts'
import {
  getTerminalSurfaceCapabilities,
  isNativeTerminalSurface,
  resolveTerminalSurfaceAdapterKind
} from '../entry/src/main/ets/application/terminal-surface-adapter.ts'
import { computeTerminalOverlayInsets } from '../entry/src/main/ets/features/terminal/terminal-immersive-insets.ts'
import {
  encodeDirectImeDeleteLeft,
  encodeDirectImeDeleteRight,
  encodeDirectImeMoveCursor,
  resolveDirectImeInsertText,
  shouldIgnoreHardwareDeleteDuplicate
} from '../entry/src/main/ets/features/terminal/terminal-direct-ime-logic.ts'

// 1. Key encoding across cursor modes & modifiers
assert.equal(encodeNamedTerminalKey('arrowUp'), '\x1b[A')
assert.equal(encodeNamedTerminalKey('arrowUp', { applicationCursorKeysMode: true }), '\x1bOA')
assert.equal(encodeNamedTerminalKey('shiftTab'), '\x1b[Z')
assert.equal(encodeNamedTerminalKey('c', undefined, true, false), '\x03')
assert.equal(encodeNamedTerminalKey('b', undefined, false, true), '\x1bb')
assert.equal(encodeNamedTerminalKey('escape'), '\x1b')

// 2. Bracketed paste safety (strips spoofed terminator)
assert.equal(wrapBracketedPaste('hello\x1b[201~evil', true), '\x1b[200~helloevil\x1b[201~')
assert.equal(wrapBracketedPaste('plain', false), 'plain')

// 3. Context-aware Agent TUI chips
const perm = buildAgentTuiQuickActions('claude', 'needs_you', 'permission', true)
assert.equal(perm[0].id, 'approve')
assert.equal(perm[0].primary, true)
assert.equal(perm[1].id, 'deny')
assert.equal(perm[1].destructive, true)

const q = buildAgentTuiQuickActions('codex', 'needs_you', 'question', false)
assert.ok(q.some((c) => c.id === 'opt1') && q.some((c) => c.id === 'opt3'))

const work = buildAgentTuiQuickActions('claude', 'working', '', true)
assert.ok(work.some((c) => c.id === 'ctrlC') && work.some((c) => c.id === 'esc'))

const idle = buildAgentTuiQuickActions('claude', 'idle', '', true)
assert.ok(idle.some((c) => c.id === 'shiftTab'))
assert.deepEqual(buildAgentTuiQuickActions('', 'idle', '', true), [])

// 4. Terminal surface adapter seam (pure TS, zero @kit.*)
assert.equal(resolveTerminalSurfaceAdapterKind('arkweb', false), 'arkweb')
assert.equal(resolveTerminalSurfaceAdapterKind('ghostty', false), 'ghostty')
assert.equal(resolveTerminalSurfaceAdapterKind('ghostty', true), 'arkweb')
assert.equal(isNativeTerminalSurface('arkweb'), false)
assert.equal(isNativeTerminalSurface('ghostty'), true)
assert.equal(isNativeTerminalSurface('ghostty-vt-next'), true)
assert.equal(getTerminalSurfaceCapabilities('arkweb').directPasteboardRead, false)
assert.equal(getTerminalSurfaceCapabilities('ghostty').directPasteboardRead, false)
assert.equal(getTerminalSurfaceCapabilities('ghostty-vt-next').directPasteboardRead, false)

const stripComments = (source) => source.replace(/\/\*[\s\S]*?\*\/|\/\/.*$/gm, '')

const adapterSrc = stripComments(
  readFileSync(
    path.resolve('harmony/entry/src/main/ets/application/terminal-surface-adapter.ts'),
    'utf8'
  )
)
assert.equal(/@kit\./.test(adapterSrc), false, 'terminal-surface-adapter.ts must not import @kit.*')
assert.equal(
  /backends\/orca\//.test(adapterSrc),
  false,
  'terminal-surface-adapter.ts must not import backends/orca/'
)

// 5. TerminalPane decoupling & AgentTuiActionBar mount
const paneSrc = stripComments(
  readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/terminal/TerminalPane.ets'),
    'utf8'
  )
)
assert.match(paneSrc, /\bAgentTuiActionBar\s*\(/, 'TerminalPane.ets must mount AgentTuiActionBar')
assert.equal(
  /backends\/orca\//.test(paneSrc),
  false,
  'TerminalPane.ets must have zero backends/orca/ imports'
)
assert.equal(
  /\bSessionTab\b/.test(paneSrc),
  false,
  'TerminalPane.ets must use TerminalSplitTab instead of SessionTab'
)
assert.match(paneSrc, /\bTerminalSplitTab\b/, 'TerminalPane.ets must reference TerminalSplitTab')

// 6. GhosttyTerminalSurfaceView focus handoff & fallback safety
const ghosttySrc = stripComments(
  readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/terminal/GhosttyTerminalSurfaceView.ets'),
    'utf8'
  )
)
assert.equal(
  /\bfocusControl\.requestFocus\s*\(/.test(ghosttySrc),
  false,
  'GhosttyTerminalSurfaceView must use getUIContext().getFocusController().requestFocus()'
)
assert.match(
  ghosttySrc,
  /getFocusController\(\)\.requestFocus\(this\.surfaceId\)/,
  'GhosttyTerminalSurfaceView must request focus via window-scoped FocusController'
)
assert.match(
  ghosttySrc,
  /\.focusOnTouch\(!this\.markdownComposerEnabled\)/,
  'GhosttyTerminalSurfaceView must gate focusOnTouch on !markdownComposerEnabled'
)
assert.match(
  ghosttySrc,
  /bindNative\([\s\S]{0,160}catch[\s\S]{0,160}emitFallback/,
  'GhosttyTerminalSurfaceView must catch bindNative errors and fall back to ArkWeb'
)
assert.match(
  ghosttySrc,
  /cursorBlink:\s*false/,
  'GhosttyTerminalSurfaceView must disable cursorBlink to avoid typing flicker'
)

// 7. Immersive overlay safe-area insets
assert.deepEqual(computeTerminalOverlayInsets(false, 40, 0, 0), { topVp: 8, rightVp: 8 })
assert.deepEqual(computeTerminalOverlayInsets(true, 40, 0, 0), { topVp: 54, rightVp: 8 })
assert.deepEqual(computeTerminalOverlayInsets(true, 40, 88, 0), { topVp: 8, rightVp: 8 })
assert.deepEqual(computeTerminalOverlayInsets(true, 0, 0, 0), { topVp: 8, rightVp: 8 })
assert.deepEqual(computeTerminalOverlayInsets(true, 40, 0, 24), { topVp: 54, rightVp: 32 })

assert.match(
  paneSrc,
  /computeTerminalOverlayInsets\s*\(/,
  'TerminalPane.ets must compute immersive overlay insets via computeTerminalOverlayInsets'
)
assert.equal(
  /\.position\(\{\s*right:\s*AppSpacing\.SM,\s*top:\s*AppSpacing\.SM\s*\}\)/.test(paneSrc),
  false,
  'TerminalPane.ets must not hardcode immersive overlay position without statusBarHeightVp'
)

// 8. Zero-buffer direct IME encoding & TerminalKeyDock guard
const applyShift = (ch) => (ch >= 'a' && ch <= 'z' ? ch.toUpperCase() : ch)
const encodeCombo = (ch, ctrl, alt) => {
  if (ctrl && ch.toLowerCase() === 'c') {
    return '\x03'
  }
  if (alt && ch.toLowerCase() === 'b') {
    return '\x1bb'
  }
  return ''
}
assert.deepEqual(
  resolveDirectImeInsertText(
    'ls -la',
    { ctrl: false, alt: false, shift: false },
    true,
    applyShift,
    encodeCombo
  ),
  { bytes: 'ls -la', consumedModifiers: false }
)
assert.deepEqual(
  resolveDirectImeInsertText(
    '你好😀',
    { ctrl: false, alt: false, shift: false },
    true,
    applyShift,
    encodeCombo
  ),
  { bytes: '你好😀', consumedModifiers: false }
)
assert.deepEqual(
  resolveDirectImeInsertText(
    'c',
    { ctrl: true, alt: false, shift: false },
    true,
    applyShift,
    encodeCombo
  ),
  { bytes: '\x03', consumedModifiers: true }
)
assert.deepEqual(
  resolveDirectImeInsertText(
    'b',
    { ctrl: false, alt: true, shift: false },
    true,
    applyShift,
    encodeCombo
  ),
  { bytes: '\x1bb', consumedModifiers: true }
)
assert.deepEqual(
  resolveDirectImeInsertText(
    'a',
    { ctrl: false, alt: false, shift: true },
    true,
    applyShift,
    encodeCombo
  ),
  { bytes: 'A', consumedModifiers: true }
)
assert.deepEqual(
  resolveDirectImeInsertText(
    '\n',
    { ctrl: false, alt: false, shift: false },
    true,
    applyShift,
    encodeCombo
  ),
  { bytes: '\r', consumedModifiers: false }
)
const multilineDirect = resolveDirectImeInsertText(
  'line1\nline2',
  { ctrl: false, alt: false, shift: false },
  true,
  applyShift,
  encodeCombo
)
assert.equal(multilineDirect.consumedModifiers, false)
assert.equal(multilineDirect.bytes, '\x1b[200~line1\rline2\x1b[201~')

assert.equal(encodeDirectImeDeleteLeft(1), '\x7f')
assert.equal(encodeDirectImeDeleteLeft(3), '\x7f\x7f\x7f')
assert.equal(encodeDirectImeDeleteRight(1), '\x1b[3~')
assert.equal(encodeDirectImeMoveCursor('up'), '\x1b[A')
assert.equal(encodeDirectImeMoveCursor('down'), '\x1b[B')
assert.equal(encodeDirectImeMoveCursor('left'), '\x1b[D')
assert.equal(encodeDirectImeMoveCursor('right'), '\x1b[C')
assert.equal(shouldIgnoreHardwareDeleteDuplicate(1000, 1020), true)
assert.equal(shouldIgnoreHardwareDeleteDuplicate(1000, 1040), false)
assert.equal(shouldIgnoreHardwareDeleteDuplicate(0, 10), false)

const keyDockSrc = stripComments(
  readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/terminal/TerminalKeyDock.ets'),
    'utf8'
  )
)
assert.ok(
  keyDockSrc.includes('.opacity(0.01)') &&
    keyDockSrc.includes('.hitTestBehavior(HitTestMode.None)') &&
    keyDockSrc.includes(
      '.onKeyPreIme((event: KeyEvent): boolean => this.handleLiveKeyPreIme(event))'
    ) &&
    keyDockSrc.includes('text: this.liveInputText'),
  'TerminalKeyDock.ets must host the single-owner hidden TextArea Live IME bridge with onKeyPreIme'
)
assert.equal(
  /\bTerminalDirectImeBridge\b/.test(keyDockSrc),
  false,
  'TerminalKeyDock.ets must not mount a competing TerminalDirectImeBridge alongside the hidden TextArea'
)

const directImeBridgeSrc = stripComments(
  readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/terminal/terminal-direct-ime-bridge.ets'),
    'utf8'
  )
)
const previewCallIdx = directImeBridgeSrc.indexOf('this.bindPreviewListeners()')
const attachCallIdx = directImeBridgeSrc.indexOf('this.controller.attachWithUIContext(')
const attachedCallIdx = directImeBridgeSrc.indexOf('this.bindAttachedListeners()')
assert.ok(
  previewCallIdx !== -1 && attachCallIdx > previewCallIdx,
  'TerminalDirectImeBridge must register preview callbacks before attachWithUIContext()'
)
assert.ok(
  attachedCallIdx > attachCallIdx,
  'TerminalDirectImeBridge must register insertText/deleteLeft callbacks after attach() resolves to avoid 12800009'
)

console.log(
  'Terminal key encoder, surface adapter, TerminalPane decoupling, immersive insets, direct IME, and Agent TUI action bar checks passed'
)
