import assert from 'node:assert/strict'
import { readdirSync, readFileSync } from 'node:fs'
import { join, relative, resolve } from 'node:path'

const ROOT = resolve(import.meta.dirname, '..')
const ETS = resolve(ROOT, 'entry/src/main/ets')

function collectEtsFiles(dir, out = []) {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = join(dir, entry.name)
    if (entry.isDirectory()) {
      collectEtsFiles(full, out)
    } else if (entry.name.endsWith('.ets')) {
      out.push(full)
    }
  }
  return out
}

function extractConstDecl(source, name) {
  const re = new RegExp(`export const ${name}\\b[\\s\\S]*?;`)
  const match = source.match(re)
  assert.ok(match, `AppMotion.ets: missing export const ${name}`)
  return match[0]
}

export function assertAppMotionContract(source) {
  const requiredExports = [
    'DURATION_FAST',
    'DURATION_STANDARD',
    'DURATION_PANEL',
    'FLUID_CURVE',
    'SPRING_SNAPPY',
    'SPRING_SMOOTH',
    'SPRING_BOUNCY',
    'INLINE_SWAP_TRANSITION',
    'PANEL_TRANSITION',
    'CARD_APPEAR_TRANSITION',
    'CONTROL_SWAP_TRANSITION',
    'BANNER_TRANSITION',
    'TOP_BANNER_TRANSITION',
    'STEP_SLIDE_TRANSITION',
    'SCRIM_TRANSITION',
    'START_DRAWER_TRANSITION'
  ]

  for (const name of requiredExports) {
    extractConstDecl(source, name)
    assert.ok(
      new RegExp(`static readonly ${name}\\b`).test(source),
      `AppMotion.ets: AppMotion class must expose static readonly ${name}`
    )
  }

  assert.ok(
    !source.includes('TransitionEffect.scale('),
    'AppMotion.ets: must not use TransitionEffect.scale(...) (causes inward scale-squeeze pop-ins)'
  )
  assert.ok(
    !source.includes('TransitionEffect.move(TransitionEdge.BOTTOM)') &&
      !source.includes('TransitionEffect.move(TransitionEdge.TOP)'),
    'AppMotion.ets: banners and panels must use bounded translate instead of full-viewport move(TOP/BOTTOM)'
  )
  assert.ok(
    !source.includes('curves.interpolatingSpring('),
    'AppMotion.ets: must not use underdamped interpolatingSpring (use critically damped curves)'
  )

  for (const swapName of ['INLINE_SWAP_TRANSITION', 'CONTROL_SWAP_TRANSITION']) {
    const decl = extractConstDecl(source, swapName)
    assert.ok(
      decl.includes('TransitionEffect.OPACITY') &&
        !decl.includes('translate(') &&
        !decl.includes('scale(') &&
        !decl.includes('move('),
      `AppMotion.ets: ${swapName} must be pure opacity without scale/translate/move`
    )
  }

  for (const springName of ['SPRING_SNAPPY', 'SPRING_SMOOTH']) {
    const decl = extractConstDecl(source, springName)
    assert.ok(
      /curves\.springMotion\([^,]+,\s*1(?:\.0)?\)/.test(decl),
      `AppMotion.ets: ${springName} must be critically damped (dampingFraction = 1.0)`
    )
  }
}

export function assertNoAdHocMotionInFile(source, relPath) {
  if (relPath === 'ui/AppMotion.ets') {
    return
  }
  assert.ok(
    !/curves\.(springMotion|interpolatingSpring|responsiveSpringMotion)\(/.test(source),
    `${relPath}: must not call raw curves.*Spring/springMotion outside ui/AppMotion.ets`
  )
  assert.ok(
    !source.includes('TransitionEffect.scale('),
    `${relPath}: must not use ad-hoc TransitionEffect.scale(...)`
  )
  assert.ok(
    !source.includes('TransitionEffect.move(TransitionEdge.BOTTOM)') &&
      !source.includes('TransitionEffect.move(TransitionEdge.TOP)'),
    `${relPath}: must not use full-viewport TransitionEffect.move(TOP/BOTTOM); use AppMotion primitives`
  )
}

// Prove-It-Fails self-tests
assert.throws(
  () =>
    assertAppMotionContract(
      `export const CONTROL_SWAP_TRANSITION = TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.9, y: 0.9 }));`
    ),
  /missing export const|TransitionEffect\.scale/
)
assert.throws(
  () =>
    assertNoAdHocMotionInFile(
      `this.getUIContext().animateTo({ curve: curves.springMotion() }, () => {});`,
      'features/session/Synthetic.ets'
    ),
  /raw curves\.\*Spring/
)
assert.throws(
  () =>
    assertNoAdHocMotionInFile(
      `.transition(TransitionEffect.move(TransitionEdge.BOTTOM).animation({ curve: SPRING_SNAPPY }))`,
      'features/terminal/Synthetic.ets'
    ),
  /TransitionEffect\.move\(TOP\/BOTTOM\)/
)

// Production assertions
const appMotionSrc = readFileSync(resolve(ETS, 'ui/AppMotion.ets'), 'utf8')
assertAppMotionContract(appMotionSrc)

const sessionScreenSrc = readFileSync(resolve(ETS, 'features/session/SessionScreen.ets'), 'utf8')
const reconnectIdx = sessionScreenSrc.indexOf('void this.handleReconnectHost();')
assert.ok(reconnectIdx !== -1, 'SessionScreen.ets: missing handleReconnectHost() banner')
const topBannerSlice = sessionScreenSrc.slice(reconnectIdx, reconnectIdx + 700)
assert.ok(
  topBannerSlice.includes('.transition(TOP_BANNER_TRANSITION)'),
  'SessionScreen.ets: top host-offline banner must use TOP_BANNER_TRANSITION'
)

const statusViewsSrc = readFileSync(resolve(ETS, 'ui/StatusViews.ets'), 'utf8')
const offlineBannerStart = statusViewsSrc.indexOf('export struct OfflineBanner')
assert.ok(offlineBannerStart !== -1, 'StatusViews.ets: missing OfflineBanner')
const offlineBannerEnd = statusViewsSrc.indexOf(
  'export struct SectionHeaderView',
  offlineBannerStart
)
const offlineBannerBody = statusViewsSrc.slice(offlineBannerStart, offlineBannerEnd)
assert.ok(
  offlineBannerBody.includes('.transition(CARD_APPEAR_TRANSITION)') &&
    !offlineBannerBody.includes('.transition(BANNER_TRANSITION)'),
  'StatusViews.ets: OfflineBanner must use CARD_APPEAR_TRANSITION instead of bottom BANNER_TRANSITION'
)

const richComposerSrc = readFileSync(resolve(ETS, 'features/composer/RichComposer.ets'), 'utf8')
assert.ok(
  richComposerSrc.includes('setComposerFocusedAnimated(') &&
    richComposerSrc.includes('duration: DURATION_PANEL, curve: FLUID_CURVE') &&
    richComposerSrc.includes('.transition(INLINE_SWAP_TRANSITION)'),
  'RichComposer.ets: resting bar <-> full composer swap must animate focus changes with FLUID_CURVE and INLINE_SWAP_TRANSITION'
)

const indexSrc = readFileSync(resolve(ETS, 'pages/Index.ets'), 'utf8')
assert.ok(
  indexSrc.includes('.transition(AppMotion.SCRIM_TRANSITION)') &&
    indexSrc.includes('.transition(AppMotion.START_DRAWER_TRANSITION)'),
  'Index.ets: sidebar scrim and start drawer must use AppMotion.SCRIM_TRANSITION and AppMotion.START_DRAWER_TRANSITION'
)

const codeBlockSrc = readFileSync(resolve(ETS, 'features/markdown/CodeBlockCard.ets'), 'utf8')
assert.ok(
  !codeBlockSrc.includes('.transition(CONTROL_SWAP_TRANSITION)'),
  'CodeBlockCard.ets: must not attach CONTROL_SWAP_TRANSITION to non-conditional copy button Row'
)

for (const file of collectEtsFiles(ETS)) {
  const relPath = relative(ETS, file).replace(/\\/g, '/')
  const src = readFileSync(file, 'utf8')
  assertNoAdHocMotionInFile(src, relPath)
}

console.log('App-wide motion system and zero-jump transition invariants passed')
