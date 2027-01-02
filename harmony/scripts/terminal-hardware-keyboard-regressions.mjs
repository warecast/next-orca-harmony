import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import {
  encodeHarmonyHardwareKey,
  isComposerSendShortcut
} from '../entry/src/main/ets/features/terminal/terminal-hardware-keyboard.ts'

// 1. Control & editing keys must intercept pre-IME and emit terminal bytes.
const base = { ctrl: false, alt: false, shift: false }
assert.deepEqual(encodeHarmonyHardwareKey({ keyCode: 2055, ...base }), {
  bytes: '\x7f',
  interceptPreIme: true,
  consumeDockModifiers: true
})
assert.equal(
  encodeHarmonyHardwareKey({ keyCode: 2055, ctrl: false, alt: true, shift: false }).bytes,
  '\x1b\x7f'
)
assert.equal(encodeHarmonyHardwareKey({ keyCode: 2071, ...base }).bytes, '\x1b[3~')
assert.equal(encodeHarmonyHardwareKey({ keyCode: 2054, ...base }).bytes, '\r')
assert.equal(encodeHarmonyHardwareKey({ keyCode: 2119, ...base }).bytes, '\r')
assert.equal(encodeHarmonyHardwareKey({ keyCode: 2049, ...base }).bytes, '\t')
assert.equal(
  encodeHarmonyHardwareKey({ keyCode: 2049, ctrl: false, alt: false, shift: true }).bytes,
  '\x1b[Z'
)
assert.equal(encodeHarmonyHardwareKey({ keyCode: 2070, ...base }).bytes, '\x1b')

// 2. Navigation & function keys + modifiers.
assert.equal(encodeHarmonyHardwareKey({ keyCode: 2012, ...base }).bytes, '\x1b[A')
assert.equal(
  encodeHarmonyHardwareKey({ keyCode: 2015, ctrl: true, alt: false, shift: false }).bytes,
  '\x1b[1;5C'
)
assert.equal(encodeHarmonyHardwareKey({ keyCode: 2081, ...base }).bytes, '\x1b[H')
assert.equal(encodeHarmonyHardwareKey({ keyCode: 2082, ...base }).bytes, '\x1b[F')
assert.equal(encodeHarmonyHardwareKey({ keyCode: 2068, ...base }).bytes, '\x1b[5~')
assert.equal(encodeHarmonyHardwareKey({ keyCode: 2069, ...base }).bytes, '\x1b[6~')
assert.equal(encodeHarmonyHardwareKey({ keyCode: 2083, ...base }).bytes, '\x1b[2~')
assert.equal(encodeHarmonyHardwareKey({ keyCode: 2090, ...base }).bytes, '\x1bOP')
assert.equal(encodeHarmonyHardwareKey({ keyCode: 2094, ...base }).bytes, '\x1b[15~')
assert.equal(encodeHarmonyHardwareKey({ keyCode: 2101, ...base }).bytes, '\x1b[24~')

// 3. Ctrl / Alt combos & printable fallbacks.
assert.deepEqual(
  encodeHarmonyHardwareKey({ keyCode: 2019, ctrl: true, alt: false, shift: false }),
  {
    bytes: '\x03',
    interceptPreIme: true,
    consumeDockModifiers: true
  }
)
assert.equal(
  encodeHarmonyHardwareKey({ keyCode: 2020, ctrl: true, alt: false, shift: false }).bytes,
  '\x04'
)
assert.equal(
  encodeHarmonyHardwareKey({ keyCode: 2028, ctrl: true, alt: false, shift: false }).bytes,
  '\x0c'
)
assert.equal(
  encodeHarmonyHardwareKey({ keyCode: 2050, ctrl: true, alt: false, shift: false }).bytes,
  '\x00'
)
assert.equal(
  encodeHarmonyHardwareKey({ keyCode: 2022, ctrl: false, alt: true, shift: false }).bytes,
  '\x1bf'
)
assert.deepEqual(encodeHarmonyHardwareKey({ keyCode: 2017, ...base }), {
  bytes: 'a',
  interceptPreIme: false,
  consumeDockModifiers: false
})
assert.equal(
  encodeHarmonyHardwareKey({ keyCode: 2017, ctrl: false, alt: false, shift: true }).bytes,
  'A'
)
assert.equal(encodeHarmonyHardwareKey({ keyCode: 2001, unicode: 0x21, ...base }).bytes, '!')
assert.equal(encodeHarmonyHardwareKey({ keyCode: 0, unicode: 0x4e2d, ...base }).bytes, '中')
assert.equal(encodeHarmonyHardwareKey({ keyCode: 0, unicode: 0x7f, ...base }).bytes, '')
assert.equal(
  encodeHarmonyHardwareKey({ keyCode: 2072, ctrl: true, alt: false, shift: false }).bytes,
  ''
)

// 3b. Composer Ctrl+Enter send shortcut.
assert.equal(isComposerSendShortcut({ keyCode: 2054, ctrl: true, alt: false, shift: false }), true)
assert.equal(isComposerSendShortcut({ keyCode: 2119, ctrl: true, alt: false, shift: false }), true)
assert.equal(
  isComposerSendShortcut({ keyCode: 2054, ctrl: false, alt: false, shift: false }),
  false
)
assert.equal(isComposerSendShortcut({ keyCode: 2054, ctrl: true, alt: true, shift: false }), false)
assert.equal(isComposerSendShortcut({ keyCode: 2054, ctrl: true, alt: false, shift: true }), false)

// 4. Component wiring guards against flashing & swallowed external keys.
const composerSrc = readFileSync(
  new URL('../entry/src/main/ets/features/terminal/TerminalMarkdownComposer.ets', import.meta.url),
  'utf8'
)
assert.ok(
  composerSrc.includes('@Local private localDraft: string'),
  'composer must buffer keystrokes locally'
)
assert.ok(
  composerSrc.includes('.height(this.embeddedInDock ? (this.compactHeight ? 36 : 44)'),
  'embedded inline TextArea must use compact fixed height to prevent terminal relayout flash'
)
assert.ok(
  composerSrc.includes('event.stopPropagation()'),
  'composer TextArea must stop key bubbling'
)
assert.ok(!composerSrc.includes('commandModeActive'), 'command mode must be removed from composer')
const composerPreImeMatches = composerSrc.match(/\.onKeyPreIme\(/g) ?? []
assert.equal(
  composerPreImeMatches.length,
  2,
  'handleComposerKeyPreIme must be wired to both inline and sheet TextAreas'
)

const dockSrc = readFileSync(
  new URL('../entry/src/main/ets/features/terminal/TerminalKeyDock.ets', import.meta.url),
  'utf8'
)
assert.ok(dockSrc.includes('.opacity(0.01)') && dockSrc.includes('.onKeyPreIme('))
assert.ok(dockSrc.includes('.tabIndex(-1)'), 'hidden live TextArea must skip Tab traversal')
assert.ok(dockSrc.includes('interceptedPreImeKeys'), 'dock must consume KeyUp for intercepted keys')
assert.ok(dockSrc.includes('liveComposing'), 'dock must guard pre-IME against active composition')
assert.ok(dockSrc.includes('onReturnFocusToTerminal'), 'dock must return focus in Live mode')
assert.ok(!dockSrc.includes("import { KeyCode } from '@kit.InputKit'"), 'unused KeyCode import')

const surfaceSrc = readFileSync(
  new URL('../entry/src/main/ets/features/terminal/TerminalSurfaceView.ets', import.meta.url),
  'utf8'
)
assert.ok(
  surfaceSrc.includes('.onKeyPreIme((event: KeyEvent): boolean => this.onHardwareKey(event))')
)
assert.ok(surfaceSrc.includes('webFocusId'), 'Web surface must have a focus id')
assert.ok(
  surfaceSrc.includes('.focusable(true)') && surfaceSrc.includes('.focusOnTouch(true)'),
  'Web surface must be focusable and focus on touch'
)
assert.ok(surfaceSrc.includes('requestFocus:'), 'Web surface must expose requestFocus')

const ghosttySrc = readFileSync(
  new URL(
    '../entry/src/main/ets/features/terminal/GhosttyTerminalSurfaceView.ets',
    import.meta.url
  ),
  'utf8'
)
assert.ok(
  ghosttySrc.includes('.onKeyPreIme((event: KeyEvent): boolean => this.onHardwareKey(event))'),
  'Ghostty XComponent must wire onKeyPreIme'
)
assert.ok(ghosttySrc.includes('requestFocus:'), 'Ghostty surface must expose requestFocus')

const paneSrc = readFileSync(
  new URL('../entry/src/main/ets/features/terminal/TerminalPane.ets', import.meta.url),
  'utf8'
)
assert.ok(
  paneSrc.includes('interceptedSurfaceKeys'),
  'pane must consume KeyUp for intercepted keys'
)
assert.ok(paneSrc.includes('requestPrimarySurfaceFocus'), 'pane must auto-focus in Live mode')
const ghosttyKeyMatches = paneSrc.match(/onHardwareKey:/g) ?? []
assert.ok(ghosttyKeyMatches.length >= 4, 'all primary and split surfaces must wire onHardwareKey')

const rendererCpp = readFileSync(
  new URL('../libghostty-ohos/src/main/cpp/renderer/native_drawing_renderer.cpp', import.meta.url),
  'utf8'
)
assert.ok(
  rendererCpp.includes('bool IsFastAsciiCell('),
  'renderer must restrict fast PosText batching to narrow printable ASCII cells'
)
assert.ok(
  rendererCpp.includes('const float boxWidth = cellWidth * static_cast<float>(span);'),
  'non-ASCII/wide cells must render individually centered inside their cell box'
)
assert.ok(
  rendererCpp.includes('OH_Drawing_SetTextStyleLocale(textStyle, "zh-Hans");'),
  'typography fallback locale must use zh-Hans'
)

const ghosttyNapiCpp = readFileSync(
  new URL('../libghostty-ohos/src/main/cpp/napi_init.cpp', import.meta.url),
  'utf8'
)
assert.ok(
  ghosttyNapiCpp.includes('m_nativeImeEnabled') &&
    ghosttyNapiCpp.includes('if (!m_nativeImeEnabled) {\n            return;\n        }') &&
    ghosttyNapiCpp.includes('if (!m_terminal || !m_nativeImeEnabled)'),
  'napi_init.cpp must gate ShowImeLocked and DispatchKeyEvent on m_nativeImeEnabled'
)
assert.ok(
  ghosttySrc.includes('cursorBlink: false') &&
    ghosttySrc.includes('this.controller.setImeEnabled(false)'),
  'GhosttyTerminalSurfaceView must disable cursor blink and competing native IME'
)
assert.ok(
  dockSrc.includes('const shouldKeepLiveInputOpen = !this.moreOpen;') &&
    dockSrc.includes('this.requestLiveInputFocus();'),
  'returning from Markdown to Live must keep live input open without requiring another tap'
)

console.log(
  'Terminal hardware keyboard encoding, pre-IME routing, and anti-flash invariants passed'
)
