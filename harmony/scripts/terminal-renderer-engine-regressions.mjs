import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { existsSync, readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'
import { TerminalOutputModeTracker } from '../entry/src/main/ets/application/terminal-output-mode-tracker.ts'
import {
  DEFAULT_TERMINAL_RENDERER_ENGINE,
  normalizeTerminalRendererEngine,
  parseHexColorToArgb,
  resolveGhosttyThemeName,
  sanitizeGhosttySurfaceId
} from '../entry/src/main/ets/application/terminal-renderer-engine.ts'
import { TERMINAL_COLOR_THEMES } from '../entry/src/main/ets/features/terminal/terminal-color-themes.ts'

assert.equal(DEFAULT_TERMINAL_RENDERER_ENGINE, 'arkweb')
assert.equal(normalizeTerminalRendererEngine(undefined), 'arkweb')
assert.equal(normalizeTerminalRendererEngine(''), 'arkweb')
assert.equal(normalizeTerminalRendererEngine('arkweb'), 'arkweb')
assert.equal(normalizeTerminalRendererEngine('unknown'), 'arkweb')
assert.equal(normalizeTerminalRendererEngine('ghostty'), 'ghostty')

assert.equal(parseHexColorToArgb('#1a1b26', 0xff000000), 0xff1a1b26)
assert.equal(parseHexColorToArgb('#fff', 0xff000000), 0xffffffff)
assert.equal(parseHexColorToArgb('#80112233', 0xff000000), 0x80112233)
assert.equal(parseHexColorToArgb('not-a-color', 0xff123456), 0xff123456)
assert.equal(parseHexColorToArgb(undefined, 0xff123456), 0xff123456)

const idA = sanitizeGhosttySurfaceId('ghostty', 'host:1/a', 'term 01', 1)
const idB = sanitizeGhosttySurfaceId('ghostty', 'host:1/a', 'term 01', 2)
assert.notEqual(idA, idB)
assert.match(idA, /^[a-zA-Z0-9_-]+$/)
assert.match(idB, /^[a-zA-Z0-9_-]+$/)

// Theme mapping covers all 10 TerminalColorThemeId values and points to bundled theme files.
const ghosttyThemesDir = path.resolve('harmony/libghostty-ohos/src/main/resources/rawfile/themes')
for (const spec of TERMINAL_COLOR_THEMES) {
  const darkTheme = resolveGhosttyThemeName(spec.id, true)
  const lightTheme = resolveGhosttyThemeName(spec.id, false)
  assert.ok(darkTheme.length > 0)
  assert.ok(lightTheme.length > 0)
  if (existsSync(ghosttyThemesDir)) {
    assert.equal(
      existsSync(path.join(ghosttyThemesDir, darkTheme)),
      true,
      `Missing bundled Ghostty theme for ${spec.id} (dark): ${darkTheme}`
    )
    assert.equal(
      existsSync(path.join(ghosttyThemesDir, lightTheme)),
      true,
      `Missing bundled Ghostty theme for ${spec.id} (light): ${lightTheme}`
    )
  }
}
assert.equal(resolveGhosttyThemeName('auto', true), 'Aizen_Dark')
assert.equal(resolveGhosttyThemeName('auto', false), 'Aizen_Light')
assert.equal(resolveGhosttyThemeName('tokyo-night', true), 'TokyoNight')
assert.equal(resolveGhosttyThemeName('solarized-light', false), 'iTerm2_Solarized_Light')

// Output mode tracker: DEC private modes, split chunks, mouse precedence, Kitty stack, modifyOtherKeys, RIS.
const tracker = new TerminalOutputModeTracker()
assert.equal(tracker.feed('plain hello'), false)
assert.equal(tracker.feed('\x1b[?1;1049;2004h'), true)
assert.deepEqual(tracker.getSnapshot(), {
  bracketedPasteMode: true,
  altScreen: true,
  mouseTrackingMode: 'none',
  kittyKeyboardFlags: 0,
  applicationCursorKeysMode: true,
  modifyOtherKeys: 0
})
assert.equal(tracker.feed('\x1b[?1049h'), false)

// Split-chunk mouse mode sequence (?1002h split across chunks)
assert.equal(tracker.feed('\x1b[?10'), false)
assert.equal(tracker.feed('02h'), true)
assert.equal(tracker.getSnapshot().mouseTrackingMode, 'drag')
// Disabling a non-active mouse mode must not clear active mode
assert.equal(tracker.feed('\x1b[?1000l'), false)
assert.equal(tracker.getSnapshot().mouseTrackingMode, 'drag')
assert.equal(tracker.feed('\x1b[?1002l'), true)
assert.equal(tracker.getSnapshot().mouseTrackingMode, 'none')

// Kitty keyboard protocol push/set/pop
assert.equal(tracker.feed('\x1b[>1u'), true)
assert.equal(tracker.getSnapshot().kittyKeyboardFlags, 1)
assert.equal(tracker.feed('\x1b[>8u'), true)
assert.equal(tracker.getSnapshot().kittyKeyboardFlags, 8)
assert.equal(tracker.feed('\x1b[=4;2u'), true)
assert.equal(tracker.getSnapshot().kittyKeyboardFlags, 12)
assert.equal(tracker.feed('\x1b[=4;3u'), true)
assert.equal(tracker.getSnapshot().kittyKeyboardFlags, 8)
assert.equal(tracker.feed('\x1b[<1u'), true)
assert.equal(tracker.getSnapshot().kittyKeyboardFlags, 1)
assert.equal(tracker.feed('\x1b[<u'), true)
assert.equal(tracker.getSnapshot().kittyKeyboardFlags, 0)

// modifyOtherKeys
assert.equal(tracker.feed('\x1b[>4;2m'), true)
assert.equal(tracker.getSnapshot().modifyOtherKeys, 2)
assert.equal(tracker.feed('\x1b[>4m'), true)
assert.equal(tracker.getSnapshot().modifyOtherKeys, 0)

// ESC c (RIS) resets all modes
assert.equal(tracker.feed('\x1bc'), true)
assert.deepEqual(tracker.getSnapshot(), {
  bracketedPasteMode: false,
  altScreen: false,
  mouseTrackingMode: 'none',
  kittyKeyboardFlags: 0,
  applicationCursorKeysMode: false,
  modifyOtherKeys: 0
})

// Privacy & freeze guards: strip comments before asserting GhosttyTerminalSurfaceView and Route B HAR constraints.
const stripComments = (source) => source.replace(/\/\*[\s\S]*?\*\/|\/\/.*$/gm, '')
const ghosttyViewCode = stripComments(
  readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/terminal/GhosttyTerminalSurfaceView.ets'),
    'utf8'
  )
)
assert.equal(
  /\bTerminalSurface\b/.test(ghosttyViewCode),
  false,
  'GhosttyTerminalSurfaceView must not import/embed upstream TerminalSurface (direct pasteboard read)'
)
assert.equal(
  /\b(?:getDataSync|hasDataSync|getData)\s*\(/.test(ghosttyViewCode),
  false,
  'GhosttyTerminalSurfaceView must not call direct pasteboard read APIs'
)
assert.equal(
  /\.defaultFocus\s*\(\s*true\s*\)/.test(ghosttyViewCode),
  false,
  'GhosttyTerminalSurfaceView must not set defaultFocus(true) on XComponent'
)

const routeBEtsDir = path.resolve('harmony/libghostty-ohos/src/main/ets')
if (existsSync(routeBEtsDir)) {
  for (const name of readdirSync(routeBEtsDir)) {
    if (!name.endsWith('.ets')) {
      continue
    }
    const content = stripComments(readFileSync(path.join(routeBEtsDir, name), 'utf8'))
    assert.equal(
      /\b(?:getDataSync|hasDataSync|getData)\s*\(/.test(content),
      false,
      `Route B HAR file ${name} must not call direct pasteboard read APIs`
    )
  }
  const routeBController = stripComments(
    readFileSync(path.join(routeBEtsDir, 'TerminalController.ets'), 'utf8')
  )
  assert.equal(
    /\bsetInterval\s*\(/.test(routeBController),
    false,
    'Route B TerminalController must use event-driven setLinkCallback instead of setInterval polling'
  )
  assert.match(routeBController, /setLinkCallback/)
  assert.match(routeBController, /isViewportAtBottom/)
}

// Verify prepare-ghostty-vt helper dry-run succeeds cleanly.
execFileSync('node', [path.resolve('harmony/scripts/prepare-ghostty-vt.mjs'), '--dry-run'], {
  stdio: 'pipe'
})

console.log('Terminal renderer engine regressions passed')
