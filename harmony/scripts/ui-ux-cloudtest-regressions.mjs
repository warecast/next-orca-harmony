import assert from 'node:assert/strict'
import { readdirSync, readFileSync } from 'node:fs'
import { join, relative, resolve } from 'node:path'

const harmonyRoot = resolve(import.meta.dirname, '..')
const etsRoot = resolve(harmonyRoot, 'entry/src/main/ets')

function walkEts(dir) {
  const out = []
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = join(dir, entry.name)
    if (entry.isDirectory()) {
      out.push(...walkEts(full))
    } else if (entry.name.endsWith('.ets')) {
      out.push(full)
    }
  }
  return out
}

const files = walkEts(etsRoot)

// 1. AppIconSize.MIN_FRAME must stay >= 12 vp (Huawei UX mandatory >= 8 vp, recommended >= 12 vp)
const appThemeSrc = readFileSync(join(etsRoot, 'ui/AppTheme.ets'), 'utf8')
assert.ok(
  appThemeSrc.includes('static readonly MIN_FRAME: number = 12;'),
  'AppTheme.ets must define AppIconSize.MIN_FRAME = 12'
)

// 2. Every chevron SymbolGlyph across entry/src/main/ets must enforce .constraintSize(...)
const chevronRe =
  /chevron_right|chevron_left|chevron_down|chevron_up|CHEVRON_RIGHT|CHEVRON_LEFT|CHEVRON_DOWN|CHEVRON_UP/
const unguardedChevrons = []
const subMinFontGlyphs = []

for (const file of files) {
  const rel = relative(etsRoot, file)
  const lines = readFileSync(file, 'utf8').split('\n')
  for (let i = 0; i < lines.length; i += 1) {
    if (!/SymbolGlyph\s*\(/.test(lines[i])) {
      continue
    }
    const indLen = (lines[i].match(/^(\s*)/) || ['', ''])[1].length
    let depth = 0
    let closed = false
    let j = i
    while (j < lines.length) {
      if (!closed) {
        for (const ch of lines[j]) {
          if (ch === '(') {
            depth += 1
          } else if (ch === ')') {
            depth -= 1
            if (depth === 0) {
              closed = true
              break
            }
          }
        }
        j += 1
        continue
      }
      const trimmed = lines[j].trim()
      if (trimmed === '' || trimmed.startsWith('//')) {
        j += 1
        continue
      }
      const lInd = (lines[j].match(/^(\s*)/) || ['', ''])[1].length
      if (trimmed.startsWith('.') || lInd > indLen) {
        j += 1
        continue
      }
      break
    }
    const stmt = lines.slice(i, j).join('\n')
    if (chevronRe.test(stmt) && !stmt.includes('.constraintSize(')) {
      unguardedChevrons.push(`${rel}:${i + 1}`)
    }
    if (
      /\.fontSize\((?:[1-9]|1[01])\)/.test(stmt) &&
      !rel.startsWith('formability/') &&
      rel !== 'pages/LiveViewCardPage.ets'
    ) {
      subMinFontGlyphs.push(`${rel}:${i + 1}`)
    }
    i = j - 1
  }
}

assert.deepEqual(
  unguardedChevrons,
  [],
  `Chevron SymbolGlyphs missing .constraintSize(): ${unguardedChevrons.join(', ')}`
)
assert.deepEqual(
  subMinFontGlyphs,
  [],
  `App SymbolGlyphs using <12vp literal fontSize: ${subMinFontGlyphs.join(', ')}`
)

// 3. Vertical standalone Scroll containers on core screens must specify edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
const verticalScreenPrefixes = [
  'features/settings/',
  'features/ssh/',
  'features/mcp/',
  'features/files/',
  'features/source-control/',
  'features/herdr/',
  'features/tmux/',
  'features/rex/'
]
const missingEdgeScreens = []

for (const file of files) {
  const rel = relative(etsRoot, file)
  if (!verticalScreenPrefixes.some((p) => rel.startsWith(p))) {
    continue
  }
  const src = readFileSync(file, 'utf8')
  const hasScroll = /\bScroll\s*\(/.test(src)
  if (!hasScroll) {
    continue
  }
  const hasHorizontalOnly =
    (src.match(/\bScroll\s*\(/g) || []).length ===
    (src.match(/\.scrollable\(ScrollDirection\.Horizontal\)/g) || []).length
  if (hasHorizontalOnly) {
    if (!src.includes('.edgeEffect(EdgeEffect.Spring')) {
      missingEdgeScreens.push(rel)
    }
  } else if (!src.includes('.edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })')) {
    missingEdgeScreens.push(rel)
  }
}
assert.deepEqual(
  missingEdgeScreens,
  [],
  `Vertical screens missing spring alwaysEnabled edgeEffect: ${missingEdgeScreens.join(', ')}`
)

// 4. Full-screen transition durations must stay >= 200ms (220 / 260 / 300 by form factor)
const indexSrc = readFileSync(join(etsRoot, 'pages/Index.ets'), 'utf8')
assert.ok(
  indexSrc.includes('dismissOnboardingTransitionDuration()'),
  'Index.ets must define dismissOnboardingTransitionDuration()'
)
assert.ok(indexSrc.includes('return 300;'), 'Index.ets xl transition must be >= 300ms')
assert.ok(indexSrc.includes('return 260;'), 'Index.ets lg transition must be >= 250ms')
assert.ok(indexSrc.includes('return 220;'), 'Index.ets compact transition must be >= 200ms')

const homeSrc = readFileSync(join(etsRoot, 'features/home/HomeScreen.ets'), 'utf8')
assert.equal(
  homeSrc.includes('duration: 180'),
  false,
  'HomeScreen.ets must not use sub-200ms tab transition duration'
)

console.log('UI/UX CloudTest regression invariants passed')
