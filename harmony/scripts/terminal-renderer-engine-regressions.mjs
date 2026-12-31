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

// Route B C++ responsiveness & rendering guards.
const routeBCppDir = path.resolve('harmony/libghostty-ohos/src/main/cpp')
if (existsSync(routeBCppDir)) {
  const cmake = readFileSync(path.join(routeBCppDir, 'CMakeLists.txt'), 'utf8')
  assert.match(cmake, /-O2/, 'Route B CMakeLists.txt must enable -O2 optimization')
  assert.match(
    cmake,
    /native_vsync/,
    'Route B CMakeLists.txt must link native_vsync for fling pacing'
  )

  const napi = readFileSync(path.join(routeBCppDir, 'napi_init.cpp'), 'utf8')
  assert.match(
    napi,
    /!m_touchDidScroll/,
    'Route B napi_init.cpp must guard LONG_PRESS_MS with !m_touchDidScroll'
  )
  assert.match(napi, /m_flingActive/, 'Route B napi_init.cpp must implement inertial fling state')
  assert.match(
    napi,
    /StopFling/,
    'Route B napi_init.cpp must cancel fling on new touch or teardown'
  )
  assert.match(
    napi,
    /std::atomic<bool>\s+m_imeVisible/,
    'Route B napi_init.cpp must store m_imeVisible atomically to avoid IMF self-deadlock'
  )
  const imeStatusMatch = napi.match(/void\s+HandleImeKeyboardStatus\s*\([^)]*\)\s*\{([^}]*)\}/)
  assert.ok(imeStatusMatch, 'Route B napi_init.cpp must define HandleImeKeyboardStatus')
  assert.equal(
    imeStatusMatch[1].includes('m_surfaceMutex'),
    false,
    'HandleImeKeyboardStatus must not lock m_surfaceMutex (synchronous IMF callback deadlock)'
  )

  const rendererCpp = readFileSync(
    path.join(routeBCppDir, 'renderer/native_drawing_renderer.cpp'),
    'utf8'
  )
  assert.match(rendererCpp, /m_backingPixels/, 'Route B renderer must retain CPU backing pixels')
  assert.match(
    rendererCpp,
    /m_prevRowHashes/,
    'Route B renderer must skip clean rows via row hashes'
  )

  const terminalCpp = readFileSync(path.join(routeBCppDir, 'terminal/terminal.cpp'), 'utf8')
  assert.match(
    terminalCpp,
    /GHOSTTY_TERMINAL_DATA_MOUSE_TRACKING/,
    'Route B terminal.cpp must route wheel scrolls when mouse tracking is active'
  )
  assert.match(
    terminalCpp,
    /GHOSTTY_TERMINAL_SCREEN_ALTERNATE/,
    'Route B terminal.cpp must route arrow scrolls on alternate screen'
  )
  assert.match(
    terminalCpp,
    /ForwardedToPty/,
    'Route B terminal.cpp must report ForwardedToPty scroll result'
  )
  assert.match(
    terminalCpp,
    /GHOSTTY_RENDER_STATE_ROW_DATA_DIRTY/,
    'Route B terminal.cpp must skip clean rows using native dirty flags'
  )
  assert.match(
    terminalCpp,
    /setSubpixelScrollOffset/,
    'Route B terminal.cpp must support sub-pixel scroll offset'
  )
  assert.match(
    rendererCpp,
    /OH_Drawing_TextBlobCreateFromPosText/,
    'Route B renderer must use direct TextBlob fast path for ASCII runs'
  )
  assert.match(
    rendererCpp,
    /m_bufferSyncedGen/,
    'Route B renderer must track per-buffer dirty-Y sync generations'
  )
  assert.match(
    napi,
    /std::atomic<bool>\s+m_cursorBlinkEnabled/,
    'Route B napi_init.cpp must store m_cursorBlinkEnabled atomically for lock-free render-loop polling'
  )
  assert.equal(
    napi.includes('m_renderer && m_renderer->cursorBlinkEnabled()'),
    false,
    'StartRenderLoop must not dereference m_renderer without holding m_surfaceMutex'
  )
  const cleanupMatch = napi.match(/void\s+CleanupSurfaceLocked\s*\(\)\s*\{([\s\S]*?)\n    \}/)
  assert.ok(cleanupMatch, 'Route B napi_init.cpp must define CleanupSurfaceLocked')
  const detachIdx = cleanupMatch[1].indexOf('m_terminal->setRenderer(nullptr)')
  const deleteIdx = cleanupMatch[1].indexOf('delete m_renderer')
  assert.ok(
    detachIdx !== -1 && deleteIdx > detachIdx,
    'CleanupSurfaceLocked must detach m_terminal->setRenderer(nullptr) before deleting m_renderer'
  )

  const richComposerSrc = readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/composer/RichComposer.ets'),
    'utf8'
  )
  assert.match(
    richComposerSrc,
    /deviceInfo\.apiAvailable\(23\)[\s\S]{0,160}createCollaborationServiceMenuItems/,
    'RichComposer.ets must guard createCollaborationServiceMenuItems with deviceInfo.apiAvailable(23)'
  )
}

// Verify prepare-ghostty-vt helper dry-run succeeds cleanly.
execFileSync('node', [path.resolve('harmony/scripts/prepare-ghostty-vt.mjs'), '--dry-run'], {
  stdio: 'pipe'
})
execFileSync(
  'node',
  [path.resolve('harmony/scripts/prepare-ghostty-vt.mjs'), '--from-ohpm', '--dry-run'],
  { stdio: 'pipe' }
)

console.log('Terminal renderer engine regressions passed')
