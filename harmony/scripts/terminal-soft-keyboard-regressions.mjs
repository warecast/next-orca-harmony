import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { formatAdaptiveHostPath } from '../entry/src/main/ets/features/terminal/terminal-dock-layout.ts'
import {
  AGENT_GRID_ROWS,
  TERMINAL_BOTTOM_ROW,
  TERMINAL_NUMBER_ROW,
  TERMINAL_QWERTY_ROWS,
  TERMINAL_SYMBOL_ROWS,
  TERMINAL_UTILITY_ROW,
  activeSoftModifierLabel,
  consumeArmedSoftModifiers,
  defaultSoftKeyboardModifiers,
  encodeSoftKeyboardKey,
  resolveSoftKeyDisplayLabel,
  toggleSoftModifier
} from '../entry/src/main/ets/features/terminal/terminal-soft-keyboard.ts'

// 1. Structural grid checks.
assert.equal(AGENT_GRID_ROWS.length, 3)
assert.equal(AGENT_GRID_ROWS[0].length, 3)
assert.equal(AGENT_GRID_ROWS[1].length, 3)
assert.equal(AGENT_GRID_ROWS[2].length, 3)
assert.equal(TERMINAL_UTILITY_ROW.length, 7)
assert.equal(TERMINAL_NUMBER_ROW.length, 10)
assert.equal(TERMINAL_QWERTY_ROWS.length, 3)
assert.equal(TERMINAL_SYMBOL_ROWS.length, 3)
assert.equal(TERMINAL_BOTTOM_ROW.length, 10)

// 2. One-shot vs double-tap locked modifier state machine.
assert.equal(toggleSoftModifier('off', false), 'armed')
assert.equal(toggleSoftModifier('armed', false), 'off')
assert.equal(toggleSoftModifier('off', true), 'locked')
assert.equal(toggleSoftModifier('armed', true), 'locked')
assert.equal(toggleSoftModifier('locked', false), 'off')
assert.equal(toggleSoftModifier('locked', true), 'off')

const consumed = consumeArmedSoftModifiers({
  ctrl: 'armed',
  shift: 'locked',
  alt: 'off',
  fn: 'armed'
})
assert.deepEqual(consumed, {
  ctrl: 'off',
  shift: 'locked',
  alt: 'off',
  fn: 'off'
})
assert.equal(activeSoftModifierLabel(consumed), 'Shift*')

// 3. Key byte encoding (Ctrl/Alt/Shift/Fn/CSI).
const base = defaultSoftKeyboardModifiers()
assert.equal(encodeSoftKeyboardKey('escape', base).bytes, '\x1b')
assert.equal(encodeSoftKeyboardKey('shiftTab', base).bytes, '\x1b[Z')
assert.equal(encodeSoftKeyboardKey('tab', { ...base, shift: 'armed' }).bytes, '\x1b[Z')
assert.equal(encodeSoftKeyboardKey('c', { ...base, ctrl: 'armed' }).bytes, '\x03')
assert.equal(encodeSoftKeyboardKey('s', { ...base, alt: 'armed' }).bytes, '\x1bs')
assert.equal(encodeSoftKeyboardKey('a', { ...base, shift: 'armed' }).bytes, 'A')
assert.equal(encodeSoftKeyboardKey('1', { ...base, shift: 'armed' }).bytes, '!')
assert.equal(encodeSoftKeyboardKey('1', { ...base, fn: 'armed' }).bytes, '\x1bOP')
assert.equal(encodeSoftKeyboardKey('5', { ...base, fn: 'armed' }).bytes, '\x1b[15~')
assert.equal(encodeSoftKeyboardKey('arrowUp', base).bytes, '\x1b[A')
assert.equal(encodeSoftKeyboardKey('arrowRight', { ...base, ctrl: 'armed' }).bytes, '\x1b[1;5C')
assert.equal(encodeSoftKeyboardKey('delete', { ...base, shift: 'armed' }).bytes, '\x1b[3;2~')
assert.equal(encodeSoftKeyboardKey('ctrl', base).consumeOneShot, false)
assert.equal(encodeSoftKeyboardKey('layer_sym', base).bytes, '')

// 4. Label switching for Shift / Fn layers.
assert.equal(resolveSoftKeyDisplayLabel(TERMINAL_NUMBER_ROW[0], base), '1')
assert.equal(resolveSoftKeyDisplayLabel(TERMINAL_NUMBER_ROW[0], { ...base, shift: 'armed' }), '!')
assert.equal(resolveSoftKeyDisplayLabel(TERMINAL_NUMBER_ROW[0], { ...base, fn: 'armed' }), 'F1')

// 5. Structural UX invariants for dock placement & mode-gated keyboard pages.
const dockSrc = readFileSync(
  new URL('../entry/src/main/ets/features/terminal/TerminalKeyDock.ets', import.meta.url),
  'utf8'
)
assert.ok(
  dockSrc.includes('!this.markdownComposerEnabled &&\n          this.showSmartRail') ||
    dockSrc.includes('!this.markdownComposerEnabled &&\n        this.showSmartRail'),
  'TerminalKeyDock must hide inline smart rail when markdown composer mode is active'
)
const buildStart = dockSrc.indexOf('  build() {')
assert.ok(buildStart !== -1, 'TerminalKeyDock build() must exist')
const buildBody = dockSrc.slice(buildStart)
const composerIdx = buildBody.indexOf('TerminalMarkdownComposer({')
const controlsCallIdx = buildBody.indexOf('this.modeControlsRow()')
const panelIdx = buildBody.indexOf('TerminalExtendedPanel({')
assert.ok(
  !buildBody.includes('this.statusLineRow()') && !dockSrc.includes('private statusLineRow()'),
  'TerminalKeyDock must omit the statusLineRow strip above quick-keys/composer'
)
assert.ok(
  composerIdx !== -1 && controlsCallIdx !== -1 && panelIdx !== -1,
  'TerminalKeyDock must mount composer, modeControlsRow, and TerminalExtendedPanel'
)
assert.ok(
  composerIdx < controlsCallIdx && controlsCallIdx < panelIdx,
  'Order must be composer -> modeControlsRow -> TerminalExtendedPanel'
)
assert.ok(
  dockSrc.includes('this.headerTitle') && dockSrc.includes('this.showHeaderBack'),
  'TerminalKeyDock modeControlsRow must dock the terminal title bar'
)
const rowStart = dockSrc.indexOf('private modeControlsRow()')
const rowEnd = dockSrc.indexOf('build() {', rowStart)
assert.ok(rowStart !== -1 && rowEnd > rowStart, 'modeControlsRow() must exist')
const rowBody = dockSrc.slice(rowStart, rowEnd)
const mdToggleIdx = rowBody.indexOf('toggleMarkdownComposerMode()')
const moreToggleIdx = rowBody.indexOf('toggleMore()')
const kbToggleIdx = rowBody.indexOf('toggleKeyboard()')
const dividerIdx = rowBody.indexOf('.vertical(true)')
const titleIdx = rowBody.indexOf('Text(this.headerTitle)')
assert.ok(
  titleIdx !== -1 &&
    dividerIdx > titleIdx &&
    mdToggleIdx > dividerIdx &&
    moreToggleIdx > mdToggleIdx &&
    kbToggleIdx > moreToggleIdx,
  'modeControlsRow must place terminal title/controls, then a vertical divider, then the 3 right-aligned shortcut buttons'
)
const controlsCalls = buildBody.match(/this\.modeControlsRow\(\)/g) ?? []
assert.equal(
  controlsCalls.length,
  1,
  'TerminalKeyDock must mount modeControlsRow once outside the Live/Markdown branch so it never jumps'
)
assert.ok(
  !buildBody.includes('inputMaxWidthVp'),
  'TerminalKeyDock must keep identical full width in Live and Markdown modes without inputMaxWidthVp squeeze'
)
assert.ok(
  dockSrc.includes('INLINE_SWAP_TRANSITION') &&
    dockSrc.includes('PANEL_TRANSITION') &&
    !dockSrc.includes('TransitionEffect.move(TransitionEdge.BOTTOM)'),
  'TerminalKeyDock must use zero-jump AppMotion INLINE_SWAP_TRANSITION and PANEL_TRANSITION'
)
const mdToggleFnStart = dockSrc.indexOf('private toggleMarkdownComposerMode(): void')
const mdToggleFnEnd = dockSrc.indexOf('private async handleSendMarkdownDraft', mdToggleFnStart)
assert.ok(mdToggleFnStart !== -1 && mdToggleFnEnd > mdToggleFnStart)
const mdToggleFnBody = dockSrc.slice(mdToggleFnStart, mdToggleFnEnd)
assert.ok(
  mdToggleFnBody.includes('animateTo({ duration: DURATION_PANEL, curve: FLUID_CURVE }'),
  'toggleMarkdownComposerMode must animate Live <-> Markdown transitions with AppMotion FLUID_CURVE'
)
assert.equal(
  formatAdaptiveHostPath('FloydDev', '/Volumes/Data/Projects/orca-harmony', 360),
  'FloydDev · /Volumes/Data/Projects/orca-harmony'
)
assert.equal(
  formatAdaptiveHostPath('FloydDev', '/Volumes/Data/Projects/orca-harmony', 210),
  'FloydDev · …/Projects/orca-harmony'
)
assert.equal(
  formatAdaptiveHostPath('FloydDev', '/Volumes/Data/Projects/orca-harmony', 110),
  'FloydDev · …/orca-harmony'
)
const composerSrc = readFileSync(
  new URL('../entry/src/main/ets/features/terminal/TerminalMarkdownComposer.ets', import.meta.url),
  'utf8'
)
assert.ok(
  composerSrc.includes('SheetSize.MEDIUM'),
  'TerminalMarkdownComposer expanded sheet must open at compact SheetSize.MEDIUM height'
)
assert.ok(
  dockSrc.includes('lastObservedImeHeightVp') && dockSrc.includes('Math.floor(avail * 0.60)'),
  'TerminalKeyDock must match observed IME height and cap stack at <= 60% of TerminalPane height'
)
assert.ok(
  dockSrc.includes('.opacity(0.01)') &&
    dockSrc.includes('.hitTestBehavior(HitTestMode.None)') &&
    !dockSrc.includes('liveInputPlaceholder'),
  'TerminalKeyDock must use an invisible direct-typing proxy TextArea in live mode'
)
assert.ok(
  composerSrc.includes('this.embeddedInDock ? TransitionEffect.IDENTITY : BANNER_TRANSITION'),
  'TerminalMarkdownComposer must not apply BANNER_TRANSITION when embedded in dock'
)
assert.ok(
  /Divider\(\)\s*\.color\(\$r\('app\.color\.orca_separator'\)\)/.test(buildBody) &&
    buildBody.includes(".backgroundColor($r('app.color.orca_surface_raised'))"),
  'Unified dock card must visually distinguish the persistent bottom modeControlsRow strip'
)
assert.ok(
  !dockSrc.includes('sessionTabs') && !dockSrc.includes('onSelectSessionTab'),
  'TerminalKeyDock must not render bottom single-conversation session tab switcher'
)

const panelSrc = readFileSync(
  new URL('../entry/src/main/ets/features/terminal/TerminalExtendedPanel.ets', import.meta.url),
  'utf8'
)
const agentStart = panelSrc.indexOf('private agentKeyboardPage()')
const termStart = panelSrc.indexOf('private terminalKeyboardPage()')
const kbTabStart = panelSrc.indexOf('private keyboardTabContent()')
const kbTabEnd = panelSrc.indexOf('private phrasesTabContent()')
assert.ok(
  agentStart !== -1 && termStart > agentStart && kbTabStart > termStart && kbTabEnd > kbTabStart
)
const agentBody = panelSrc.slice(agentStart, termStart)
assert.ok(
  !agentBody.includes('scrollBottom') && !agentBody.includes('selectAllText'),
  'agentKeyboardPage must not overlap keys with scrollBottom or selectAllText chips'
)
const termBody = panelSrc.slice(termStart, kbTabStart)
assert.ok(
  termBody.includes('.layoutWeight(0.85)') &&
    termBody.includes('.layoutWeight(0.95)') &&
    termBody.includes('.layoutWeight(1.05)') &&
    termBody.includes('.layoutWeight(1.08)'),
  'terminalKeyboardPage must flex-fit all rows proportionally'
)
assert.ok(
  panelSrc.includes('.height(this.maxHeightVp + this.bottomSafeInsetVp)'),
  'TerminalExtendedPanel must use exact maxHeightVp + bottomSafeInsetVp tray height'
)
const sshSrc = readFileSync(
  new URL('../entry/src/main/ets/features/ssh/SshTerminalScreen.ets', import.meta.url),
  'utf8'
)
assert.ok(
  !sshSrc.includes('AppStatusPill'),
  'SshTerminalScreen must not duplicate status pill in headerActions'
)
assert.ok(
  !sshSrc.includes('PageHeaderBar(') &&
    sshSrc.includes("headerTitle: this.hideHeader ? '' : this.snapshot.title") &&
    sshSrc.includes('topSafeInsetVp:'),
  'SshTerminalScreen must dock its header into TerminalPane and reserve status bar inset'
)
const paneSrc = readFileSync(
  new URL('../entry/src/main/ets/features/terminal/TerminalPane.ets', import.meta.url),
  'utf8'
)
assert.ok(
  paneSrc.includes('.padding({ top: this.effectiveTopInsetVp() })') &&
    paneSrc.includes('getWindowMetrics().statusBarHeightVp'),
  'TerminalPane must keep top controls below the status bar in immersive mode'
)
assert.ok(
  paneSrc.includes('.transition(TOP_BANNER_TRANSITION)'),
  'TerminalPane top recoverBanner must use TOP_BANNER_TRANSITION'
)
const kbTabBody = panelSrc.slice(kbTabStart, kbTabEnd)
assert.ok(
  kbTabBody.includes('if (this.composerActive)') &&
    kbTabBody.includes('this.agentKeyboardPage()') &&
    kbTabBody.includes('} else {\n        this.terminalKeyboardPage()'),
  'TerminalExtendedPanel must gate Agent/Terminal swipe on composerActive and show only terminal keyboard in live mode'
)

console.log('Terminal soft keyboard layout, sticky modifiers, and byte encoding invariants passed')
