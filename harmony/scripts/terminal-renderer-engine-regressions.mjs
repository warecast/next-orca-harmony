import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import path from 'node:path'
import {
  DEFAULT_TERMINAL_RENDERER_ENGINE,
  normalizeTerminalRendererEngine,
  parseHexColorToArgb,
  sanitizeGhosttySurfaceId
} from '../entry/src/main/ets/application/terminal-renderer-engine.ts'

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

// Privacy guard: strip comments before asserting GhosttyTerminalSurfaceView bypasses upstream TerminalSurface.
const ghosttyViewCode = readFileSync(
  path.resolve('harmony/entry/src/main/ets/features/terminal/GhosttyTerminalSurfaceView.ets'),
  'utf8'
).replace(/\/\*[\s\S]*?\*\/|\/\/.*$/gm, '')
assert.equal(
  /\bTerminalSurface\b/.test(ghosttyViewCode),
  false,
  'GhosttyTerminalSurfaceView must not import/embed upstream TerminalSurface (direct pasteboard read)'
)
assert.equal(
  /\b(?:getDataSync|hasDataSync)\b/.test(ghosttyViewCode),
  false,
  'GhosttyTerminalSurfaceView must not call direct pasteboard read APIs'
)

console.log('Terminal renderer engine regressions passed')
