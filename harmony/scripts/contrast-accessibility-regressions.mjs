import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import path from 'node:path'

function parseHex(hex) {
  const clean = hex.replace(/^#/, '')
  if (clean.length === 8) {
    return {
      a: Number.parseInt(clean.slice(0, 2), 16) / 255,
      r: Number.parseInt(clean.slice(2, 4), 16),
      g: Number.parseInt(clean.slice(4, 6), 16),
      b: Number.parseInt(clean.slice(6, 8), 16)
    }
  }
  return {
    a: 1,
    r: Number.parseInt(clean.slice(0, 2), 16),
    g: Number.parseInt(clean.slice(2, 4), 16),
    b: Number.parseInt(clean.slice(4, 6), 16)
  }
}

function blend(fg, bg) {
  const a = fg.a
  return {
    a: 1,
    r: Math.round(fg.r * a + bg.r * (1 - a)),
    g: Math.round(fg.g * a + bg.g * (1 - a)),
    b: Math.round(fg.b * a + bg.b * (1 - a))
  }
}

function withOpacity(color, opacity, bg) {
  return blend({ ...color, a: color.a * opacity }, bg)
}

function relativeLuminance({ r, g, b }) {
  const channels = [r, g, b].map((value) => {
    const s = value / 255
    return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4
  })
  return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
}

function contrastRatio(fg, bg) {
  const l1 = relativeLuminance(fg)
  const l2 = relativeLuminance(bg)
  return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05)
}

function loadColorMap(filePath) {
  const raw = JSON.parse(readFileSync(path.resolve(filePath), 'utf8'))
  return Object.fromEntries(raw.color.map((entry) => [entry.name, entry.value]))
}

function checkButtonSourceForDisabledOpacity(label, src) {
  if (src.includes('DISABLED_OPACITY')) {
    throw new Error(`${label} must not use AppFeedback.DISABLED_OPACITY on filled controls`)
  }
  if (
    !src.includes('orca_button_disabled_fg') ||
    (!src.includes('orca_button_disabled_bg') && label !== 'AppSheetHeader')
  ) {
    throw new Error(`${label} must use dedicated disabled color resources`)
  }
}

function extractStructBody(src, structName) {
  const start = src.indexOf(`export struct ${structName}`)
  assert.notEqual(start, -1, `Missing struct ${structName}`)
  const nextExport = src.indexOf('\n@ComponentV2', start + 1)
  return nextExport === -1 ? src.slice(start) : src.slice(start, nextExport)
}

const WHITE = parseHex('#FFFFFF')

function assertColorPairs(mode, map) {
  const card = parseHex(map.orca_card)
  const pairs = [
    ['orca_button_disabled_fg', 'orca_button_disabled_bg', 4.5],
    ['orca_button_disabled_fg', 'orca_sheet_surface', 4.5],
    ['orca_button_primary_fg', 'orca_button_primary_bg', 4.5],
    ['orca_button_secondary_fg', 'orca_button_secondary_bg', 4.5],
    ['orca_foreground', 'orca_background', 4.5],
    ['orca_foreground', 'orca_grouped', 4.5],
    ['orca_foreground', 'orca_card', 4.5],
    ['orca_muted', 'orca_background', 4.5],
    ['orca_muted', 'orca_grouped', 4.5],
    ['orca_muted', 'orca_card', 4.5],
    ['orca_muted', 'orca_composer_control', 4.5],
    ['orca_text_tertiary', 'orca_background', 4.5],
    ['orca_text_tertiary', 'orca_grouped', 4.5],
    ['orca_text_tertiary', 'orca_card', 4.5],
    ['orca_text_tertiary', 'orca_composer_control', 4.5],
    ['orca_button_primary_fg', 'orca_merge_green', 4.5],
    ['orca_working', 'orca_accent', 4.5],
    ['orca_destructive', 'orca_card', 4.5],
    ['orca_destructive', 'orca_diff_deleted_bg', 4.5],
    ['orca_question_text', 'orca_question_tint', 4.5]
  ]
  for (const [fgName, bgName, minRatio] of pairs) {
    assert.ok(map[fgName], `${mode}: missing color ${fgName}`)
    assert.ok(map[bgName], `${mode}: missing color ${bgName}`)
    const bg = blend(parseHex(map[bgName]), card)
    const fg = blend(parseHex(map[fgName]), bg)
    const ratio = contrastRatio(fg, bg)
    assert.ok(
      ratio >= minRatio,
      `${mode}: ${fgName} (${map[fgName]}) on ${bgName} (${map[bgName]}) contrast ${ratio.toFixed(2)} < ${minRatio}`
    )
  }
}

function assertAccentThemeContrasts(themesSrc) {
  const themeBlocks = [
    ...themesSrc.matchAll(
      /id:\s*'([^']+)'[\s\S]*?light:\s*(null|parseTokens\(\s*'([^']+)'(?:\s*,\s*(?:true|false))?\s*\))[\s\S]*?dark:\s*(null|parseTokens\(\s*'([^']+)'(?:\s*,\s*(?:true|false))?\s*\))/g
    )
  ]
  assert.ok(themeBlocks.length >= 7, 'Expected 7 accent theme specs')
  let checked = 0
  for (const match of themeBlocks) {
    const id = match[1]
    if (id === 'follow-icon') {
      continue
    }
    for (const [mode, spec] of [
      ['light', match[3]],
      ['dark', match[5]]
    ]) {
      assert.ok(spec, `Missing ${mode} tokens for accent theme ${id}`)
      const c = spec.split(' ')
      const accent = c[0]
      const gradientStart = c[2]
      const gradientEnd = c[3]
      const token = c[6]
      const tokenBg = c[7]
      const cardBg = c[9]
      const primaryBg = c[12] ?? c[0]

      for (const [label, fill] of [
        ['gradientStart', gradientStart],
        ['gradientEnd', gradientEnd],
        ['primaryBg', primaryBg]
      ]) {
        const ratio = contrastRatio(WHITE, parseHex(fill))
        assert.ok(
          ratio >= 4.5,
          `theme ${id} ${mode}: #FFFFFF on ${label} (${fill}) contrast ${ratio.toFixed(2)} < 4.5`
        )
      }

      const card = parseHex(cardBg)
      const tokenRatio = contrastRatio(parseHex(token), blend(parseHex(tokenBg), card))
      assert.ok(
        tokenRatio >= 4.5,
        `theme ${id} ${mode}: token (${token}) on tokenBg (${tokenBg}) contrast ${tokenRatio.toFixed(2)} < 4.5`
      )

      const accentRatio = contrastRatio(parseHex(accent), card)
      assert.ok(
        accentRatio >= 4,
        `theme ${id} ${mode}: accent (${accent}) on cardBg (${cardBg}) contrast ${accentRatio.toFixed(2)} < 4.0`
      )
      checked += 1
    }
  }
  assert.equal(checked, 12, 'Expected 6 concrete accent themes x 2 modes')
}

// Prove-It-Fails self-tests
{
  const pageBg = parseHex('#F4F6FB')
  const washedBg = withOpacity(parseHex('#2452F0'), 0.4, pageBg)
  const washedFg = withOpacity(WHITE, 0.4, pageBg)
  assert.ok(
    contrastRatio(washedFg, washedBg) < 3,
    'Self-test: opacity=0.4 white-on-gradient must be detected as < 3.0'
  )
  assert.ok(
    contrastRatio(WHITE, parseHex('#22C55E')) < 3,
    'Self-test: dark merge_green #22C55E with white must be detected as < 3.0'
  )
  assert.throws(() =>
    checkButtonSourceForDisabledOpacity(
      'SyntheticPrimaryButton',
      'Button().opacity(this.isEnabled ? 1 : AppFeedback.DISABLED_OPACITY)'
    )
  )
}

// 1. Light & dark color resources
const lightColors = loadColorMap('harmony/entry/src/main/resources/base/element/color.json')
const darkColors = loadColorMap('harmony/entry/src/main/resources/dark/element/color.json')
assertColorPairs('light', lightColors)
assertColorPairs('dark', darkColors)

// 2. All 6 concrete accent themes x light/dark
const themesSrc = readFileSync(
  path.resolve('harmony/entry/src/main/ets/ui/app-accent-themes.ts'),
  'utf8'
)
assertAccentThemeContrasts(themesSrc)

// 3. AppFeedback.DISABLED_OPACITY floor
const themeSrc = readFileSync(path.resolve('harmony/entry/src/main/ets/ui/AppTheme.ets'), 'utf8')
const opacityMatch = themeSrc.match(/DISABLED_OPACITY:\s*number\s*=\s*([0-9.]+)/)
assert.ok(opacityMatch, 'Missing AppFeedback.DISABLED_OPACITY')
const disabledOpacity = Number(opacityMatch[1])
assert.ok(
  disabledOpacity >= 0.65,
  `AppFeedback.DISABLED_OPACITY (${disabledOpacity}) must be >= 0.65`
)
for (const [mode, map] of [
  ['light', lightColors],
  ['dark', darkColors]
]) {
  const card = parseHex(map.orca_card)
  const mutedBlended = withOpacity(parseHex(map.orca_muted), disabledOpacity, card)
  const ratio = contrastRatio(mutedBlended, card)
  assert.ok(
    ratio >= 3,
    `${mode}: orca_muted at DISABLED_OPACITY (${disabledOpacity}) on orca_card contrast ${ratio.toFixed(2)} < 3.0`
  )
}

// 4. Filled buttons must use dedicated disabled colors instead of opacity dimming
const primitivesSrc = readFileSync(
  path.resolve('harmony/entry/src/main/ets/ui/AppPrimitives.ets'),
  'utf8'
)
checkButtonSourceForDisabledOpacity(
  'AppPrimaryButton',
  extractStructBody(primitivesSrc, 'AppPrimaryButton')
)
checkButtonSourceForDisabledOpacity(
  'AppSecondaryButton',
  extractStructBody(primitivesSrc, 'AppSecondaryButton')
)

const sheetSrc = readFileSync(path.resolve('harmony/entry/src/main/ets/ui/AppSheet.ets'), 'utf8')
checkButtonSourceForDisabledOpacity('AppSheetHeader', extractStructBody(sheetSrc, 'AppSheetHeader'))

for (const [label, filePath, snippet] of [
  [
    'RichComposer stop/send',
    'harmony/entry/src/main/ets/features/composer/RichComposer.ets',
    "this.canSend() ? appAccent.primaryBg : $r('app.color.orca_button_disabled_bg')"
  ],
  [
    'TerminalMarkdownComposer send',
    'harmony/entry/src/main/ets/features/terminal/TerminalMarkdownComposer.ets',
    "this.canSendDraft() ? appAccent.primaryBg : $r('app.color.orca_button_disabled_bg')"
  ],
  [
    'SessionInteractiveCards resume',
    'harmony/entry/src/main/ets/features/session/SessionInteractiveCards.ets',
    "this.resuming ? $r('app.color.orca_button_disabled_bg') : appAccent.primaryBg"
  ]
]) {
  const src = readFileSync(path.resolve(filePath), 'utf8')
  assert.ok(src.includes(snippet), `${label}: missing dedicated disabled background`)
  assert.ok(
    src.includes('orca_button_disabled_fg'),
    `${label}: missing dedicated disabled foreground`
  )
}

// Ensure RichComposer stop/send and TerminalMarkdownComposer send blocks do not apply DISABLED_OPACITY
const richComposerSrc = readFileSync(
  path.resolve('harmony/entry/src/main/ets/features/composer/RichComposer.ets'),
  'utf8'
)
assert.equal(
  richComposerSrc.includes('this.stopping ? AppFeedback.DISABLED_OPACITY'),
  false,
  'RichComposer stop button must not dim with DISABLED_OPACITY'
)
assert.equal(
  richComposerSrc.includes(
    '.backgroundColor(appAccent.primaryBg)\n            .enabled(this.canSend())'
  ),
  false,
  'RichComposer send button must not dim primaryBg with DISABLED_OPACITY'
)
const mdComposerSrc = readFileSync(
  path.resolve('harmony/entry/src/main/ets/features/terminal/TerminalMarkdownComposer.ets'),
  'utf8'
)
assert.equal(
  mdComposerSrc.includes(
    '.backgroundColor(appAccent.primaryBg)\n      .enabled(this.canSendDraft())\n      .opacity(this.canSendDraft() ? 1 : AppFeedback.DISABLED_OPACITY)'
  ),
  false,
  'TerminalMarkdownComposer sendWithEnter button must not dim with DISABLED_OPACITY'
)
assert.equal(
  mdComposerSrc.includes(
    '.backgroundColor(appAccent.primaryBg)\n          .enabled(this.canSendDraft())\n          .opacity(this.canSendDraft() ? 1 : AppFeedback.DISABLED_OPACITY)'
  ),
  false,
  'TerminalMarkdownComposer circle send button must not dim with DISABLED_OPACITY'
)
const interactiveCardsSrc = readFileSync(
  path.resolve('harmony/entry/src/main/ets/features/session/SessionInteractiveCards.ets'),
  'utf8'
)
assert.equal(
  interactiveCardsSrc.includes('this.resuming ? AppFeedback.DISABLED_OPACITY'),
  false,
  'SessionInteractiveCards resume button must not dim with DISABLED_OPACITY'
)

console.log('Contrast accessibility regressions passed.')
