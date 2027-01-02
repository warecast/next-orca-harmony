import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'

const ROOT = resolve(import.meta.dirname, '..')
const ETS = resolve(ROOT, 'entry/src/main/ets')

const VOLATILE_KEY_TOKENS = [
  'activityAt',
  '.title',
  '.preview',
  'promptLen',
  'contextLen',
  'blockedKind',
  'feedItemRenderKey',
  'agentRowRenderKey'
]

function extractKeyCallbacks(source) {
  const keys = []
  const marker = '.key('
  let idx = 0
  while ((idx = source.indexOf(marker, idx)) !== -1) {
    let depth = 1
    let pos = idx + marker.length
    while (pos < source.length && depth > 0) {
      const ch = source[pos]
      if (ch === '(') {
        depth++
      } else if (ch === ')') {
        depth--
      }
      pos++
    }
    keys.push(source.slice(idx, pos))
    idx = pos
  }
  return keys
}

export function assertStableListKeySource(source, fileLabel) {
  assert.ok(
    !source.includes('feedItemRenderKey'),
    `${fileLabel}: must not retain volatile feedItemRenderKey helper`
  )
  assert.ok(
    !source.includes('agentRowRenderKey'),
    `${fileLabel}: must not retain volatile agentRowRenderKey helper`
  )

  const keyCallbacks = extractKeyCallbacks(source)
  assert.ok(
    keyCallbacks.length > 0,
    `${fileLabel}: expected at least one Repeat .key(...) generator`
  )

  for (const keyExpr of keyCallbacks) {
    for (const token of VOLATILE_KEY_TOKENS) {
      assert.ok(
        !keyExpr.includes(token),
        `${fileLabel}: Repeat .key(...) must not include volatile field "${token}" (got: ${keyExpr})`
      )
    }
  }
}

function assertUsesRepeatForRow(source, fileLabel, componentName, minCount = 1) {
  const repeatMatches = source.match(/Repeat\(/g) ?? []
  assert.ok(
    repeatMatches.length >= minCount,
    `${fileLabel}: expected at least ${minCount} Repeat(...) call(s) for ${componentName}, got ${repeatMatches.length}`
  )
  // Walk each ForEach(...) call and ensure none wraps the status-ring row component.
  const marker = 'ForEach('
  let idx = 0
  while ((idx = source.indexOf(marker, idx)) !== -1) {
    let depth = 1
    let pos = idx + marker.length
    while (pos < source.length && depth > 0) {
      const ch = source[pos]
      if (ch === '(') {
        depth++
      } else if (ch === ')') {
        depth--
      }
      pos++
    }
    const block = source.slice(idx, pos)
    assert.ok(
      !block.includes(`${componentName}(`),
      `${fileLabel}: ${componentName} must be rendered via Repeat(...).key(...) instead of ForEach(...)`
    )
    idx = pos
  }
}

// Prove-It-Fails self-tests
assert.throws(
  () =>
    assertStableListKeySource(
      `Repeat(this.items).each((ri) => {}).key((hItem) => \`\${hItem.key}:\${hItem.activityAt}:\${hItem.title}\`)`,
      'synthetic-volatile-key'
    ),
  /volatile field/
)
assert.throws(
  () =>
    assertStableListKeySource(
      `function feedItemRenderKey() {}\nRepeat(this.items).each(() => {}).key((item) => item.id)`,
      'synthetic-legacy-helper'
    ),
  /feedItemRenderKey/
)
assert.throws(
  () =>
    assertUsesRepeatForRow(
      `ForEach(this.items, (item) => { UnifiedFeedRow({ item }) }, (item) => item.key)`,
      'synthetic-foreach-row',
      'UnifiedFeedRow',
      1
    ),
  /Repeat/
)

// Production assertions
export function assertNodeScopedRingAnimationSource(source, fileLabel) {
  const start = source.indexOf('export struct AgentStatusRingWrapper')
  assert.ok(start !== -1, `${fileLabel}: missing AgentStatusRingWrapper`)
  const end = source.indexOf('export struct AgentStatusAvatar', start)
  const body = end === -1 ? source.slice(start) : source.slice(start, end)
  assert.ok(
    !body.includes('animateTo('),
    `${fileLabel}: AgentStatusRingWrapper must not use global UIContext animateTo() (captures sibling layout changes into iterations: -1)`
  )
  assert.ok(
    /Progress\([^)]*\)\s*\.rotate\(\{\s*angle:\s*this\.spinAngle\s*\}\)\s*\.animation\(/.test(body),
    `${fileLabel}: Progress must attach .animation(...) immediately after .rotate({ angle: this.spinAngle }) and before .width()/.color()`
  )
  assert.ok(
    body.includes('duration: 0') && body.includes('iterations: -1'),
    `${fileLabel}: AgentStatusRingWrapper must support both infinite spin (iterations: -1) and immediate stop (duration: 0)`
  )
  assert.ok(
    body.includes('onDisAppear(') && body.includes('this.ringMounted'),
    `${fileLabel}: AgentStatusRingWrapper must gate spin start on Progress mount lifecycle`
  )
}

export function assertHomeSplitPaneInitialFallbackSource(source, fileLabel) {
  const match = source.match(/private\s+isInSplitPane\(\):\s*boolean\s*\{([\s\S]*?)\n  \}/)
  assert.ok(match, `${fileLabel}: missing HomeScreen.isInSplitPane()`)
  const body = match[1]
  assert.ok(
    body.includes('this.metrics.windowWidthVp < 560'),
    `${fileLabel}: isInSplitPane() fallback must return true on Frame 0 when windowWidthVp < 560`
  )
  assert.ok(
    body.includes("this.metrics.windowBreakpoint === 'sm'"),
    `${fileLabel}: isInSplitPane() fallback must treat sm breakpoint as compact when width is not yet measured`
  )
}

assert.throws(
  () =>
    assertNodeScopedRingAnimationSource(
      `export struct AgentStatusRingWrapper { syncSpin() { this.getUIContext().animateTo({ iterations: -1 }, () => {}); } }`,
      'synthetic-global-animateTo'
    ),
  /animateTo/
)
assert.throws(
  () =>
    assertNodeScopedRingAnimationSource(
      `export struct AgentStatusRingWrapper { build() { Progress({ value: 26 }).width(40).rotate({ angle: this.spinAngle }).animation({ iterations: -1 }) } }`,
      'synthetic-unscoped-width-animation'
    ),
  /immediately after \.rotate/
)
assert.throws(
  () =>
    assertHomeSplitPaneInitialFallbackSource(
      `  private isInSplitPane(): boolean {\n    if (this.localWidthVp > 0) {\n      return this.localWidthVp < 560;\n    }\n    return this.metrics.windowBreakpoint === 'lg' || this.metrics.windowBreakpoint === 'xl';\n  }`,
      'synthetic-frame0-sm-flip'
    ),
  /windowWidthVp < 560/
)

const avatarSrc = readFileSync(resolve(ETS, 'ui/AgentStatusAvatar.ets'), 'utf8')
assert.ok(
  avatarSrc.includes("@Monitor('state', 'dimmed')"),
  'AgentStatusAvatar.ets: AgentStatusRingWrapper must monitor both state and dimmed'
)
assertNodeScopedRingAnimationSource(avatarSrc, 'AgentStatusAvatar.ets')

const homeScreenSrc = readFileSync(resolve(ETS, 'features/home/HomeScreen.ets'), 'utf8')
assertHomeSplitPaneInitialFallbackSource(homeScreenSrc, 'HomeScreen.ets')

const feedSrc = readFileSync(resolve(ETS, 'features/home/FeedTabView.ets'), 'utf8')
assertStableListKeySource(feedSrc, 'FeedTabView.ets')
assertUsesRepeatForRow(feedSrc, 'FeedTabView.ets', 'FeedActionCard', 2)
assertUsesRepeatForRow(feedSrc, 'FeedTabView.ets', 'UnifiedFeedRow', 2)

const agentsSrc = readFileSync(resolve(ETS, 'features/home/AgentsTabView.ets'), 'utf8')
assertStableListKeySource(agentsSrc, 'AgentsTabView.ets')
assertUsesRepeatForRow(agentsSrc, 'AgentsTabView.ets', 'AgentRowItem', 5)
assertUsesRepeatForRow(agentsSrc, 'AgentsTabView.ets', 'UnifiedAgentRow', 5)

const botsSrc = readFileSync(resolve(ETS, 'features/home/BotsTabView.ets'), 'utf8')
assert.ok(
  !botsSrc.includes('botRowRenderKey'),
  'BotsTabView.ets: must not retain volatile botRowRenderKey helper'
)
assertStableListKeySource(botsSrc, 'BotsTabView.ets')
assertUsesRepeatForRow(botsSrc, 'BotsTabView.ets', 'BotRowCard', 1)

const unifiedRowsSrc = readFileSync(resolve(ETS, 'features/home/UnifiedInboxRows.ets'), 'utf8')
assertStableListKeySource(unifiedRowsSrc, 'UnifiedInboxRows.ets')
assertUsesRepeatForRow(unifiedRowsSrc, 'UnifiedInboxRows.ets', 'UnifiedAgentRow', 1)

// Bug A: AppSearchHeader must not use flex-growing Blank().width(...) or inline-search before width is measured.
export function assertSearchHeaderLayoutSource(source, fileLabel) {
  const start = source.indexOf('export struct AppSearchHeader')
  assert.ok(start !== -1, `${fileLabel}: missing AppSearchHeader`)
  const body = source.slice(start)
  assert.ok(
    !/Blank\(\)\s*\.width\(/.test(body),
    `${fileLabel}: AppSearchHeader must not use Blank().width(...) spacer (fights layoutWeight(1) title)`
  )
  assert.ok(
    !/if\s*\(\s*this\.barWidthVp\s*===\s*0\s*\)\s*\{\s*return\s+this\.breakpoint/.test(body),
    `${fileLabel}: useInlineSearch must return false when barWidthVp === 0 to avoid first-frame jump`
  )
}
assert.throws(
  () =>
    assertSearchHeaderLayoutSource(
      'export struct AppSearchHeader { Blank().width(44) }',
      'synthetic-blank'
    ),
  /Blank/
)
assert.throws(
  () =>
    assertSearchHeaderLayoutSource(
      "export struct AppSearchHeader { if (this.barWidthVp === 0) { return this.breakpoint === 'lg'; } }",
      'synthetic-inline'
    ),
  /useInlineSearch/
)
assertSearchHeaderLayoutSource(
  readFileSync(resolve(ETS, 'ui/StatusViews.ets'), 'utf8'),
  'StatusViews.ets'
)

// Bug B: Herdr history coalescing, Ghostty init replay, and terminal refit deduplication.
const herdrDriverSrc = readFileSync(
  resolve(ETS, 'backends/herdr/herdr-terminal-stream-driver.ets'),
  'utf8'
)
assert.ok(
  herdrDriverSrc.includes("initFrame['initialData'] = initialData"),
  'herdr-terminal-stream-driver.ets: must coalesce initial history into initFrame.initialData'
)
assert.ok(
  herdrDriverSrc.includes('lastRequestedCols') && herdrDriverSrc.includes('lastRequestedRows'),
  'herdr-terminal-stream-driver.ets: must deduplicate outgoing resize requests'
)
const ghosttyViewSrc = readFileSync(
  resolve(ETS, 'features/terminal/GhosttyTerminalSurfaceView.ets'),
  'utf8'
)
assert.ok(
  ghosttyViewSrc.includes("cmdType === 'init'") &&
    ghosttyViewSrc.includes('this.controller.resetScroll()'),
  'GhosttyTerminalSurfaceView.ets: must handle init initialData snapshot and reset scroll to bottom'
)
const termCtrlSrc = readFileSync(
  resolve(ETS, 'application/terminal-surface-controller.ets'),
  'utf8'
)
assert.ok(
  termCtrlSrc.includes('lastFittedCols') && termCtrlSrc.includes('lastFittedRows'),
  'terminal-surface-controller.ets: must skip redundant fit() calls when cols/rows are unchanged'
)
assert.ok(
  termCtrlSrc.includes('props.keyboardVisible && this.viewportAtBottom'),
  'terminal-surface-controller.ets: must gate auto-scroll-to-bottom on viewportAtBottom'
)

// Bug C: Settings selected row ownership & static Settings destinations decoupled from shell.rev ticks.
const swipeRowsSrc = readFileSync(resolve(ETS, 'ui/SwipeRows.ets'), 'utf8')
assert.ok(
  swipeRowsSrc.includes('@Param selected: boolean = false;') &&
    swipeRowsSrc.includes('normalBgColor()'),
  'SwipeRows.ets: SettingsRowItem must own @Param selected and use normalBgColor() in stateStyles'
)
const settingsMenuSrc = readFileSync(
  resolve(ETS, 'features/settings/SettingsMenuSections.ets'),
  'utf8'
)
assert.ok(
  !settingsMenuSrc.includes(
    '.backgroundColor(this.selected ? appAccent.selectedBg : Color.Transparent)'
  ),
  'SettingsMenuSections.ets: SettingsDestinationRow must not wrap SettingsRowItem in competing selectedBg'
)
const indexSrc = readFileSync(resolve(ETS, 'pages/Index.ets'), 'utf8')
for (const pageName of [
  'AppearanceSettings',
  'TerminalSettings',
  'TailscaleSettings',
  'SecuritySettings',
  'AboutSettings'
]) {
  const re = new RegExp(`${pageName}\\(\\{[\\s\\S]{0,180}?rev:\\s*this\\.shell\\.rev`)
  assert.ok(
    !re.test(indexSrc),
    `Index.ets: static settings page ${pageName} must not subscribe to high-frequency shell.rev`
  )
}

console.log(
  'Agent status ring, header layout, Herdr/TUI scroll stability, and Settings highlight invariants passed'
)
