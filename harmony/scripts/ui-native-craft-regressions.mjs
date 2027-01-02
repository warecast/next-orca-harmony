import assert from 'node:assert/strict'
import { existsSync, readdirSync, readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import path from 'node:path'
import {
  checkFourTierIconPlacement,
  checkGlassRegistryMapping,
  checkGlassWebpFiles,
  checkTailscaleRow2T,
  EXPECTED_GLASS_ASSETS,
  loadFourTierSources
} from './icon-assets-checks.mjs'

const ETS_ROOT = path.resolve('harmony/entry/src/main/ets')
const MEDIA_ROOT = path.resolve('harmony/entry/src/main/resources/base/media')
const DARK_MEDIA_ROOT = path.resolve('harmony/entry/src/main/resources/dark/media')

/**
 * Pure evaluators with negative self-tests ("Prove It Fails") protecting
 * HarmonyOS native glass chrome, settings row vertical alignment, and the
 * PodPilot clean-room SVG icon set.
 */
function checkGlassTabBar(homeSource) {
  const violations = []
  if (!homeSource.includes('HdsTabs(')) {
    violations.push('HomeScreen.ets must use HarmonyOS native HdsTabs (not plain Tabs)')
  }
  if (!homeSource.includes('.barFloatingStyle(')) {
    violations.push('HomeScreen.ets must configure .barFloatingStyle() for floating glass tab bar')
  }
  if (!homeSource.includes('hdsMaterial.MaterialType.IMMERSIVE')) {
    violations.push(
      'HomeScreen.ets must apply hdsMaterial.MaterialType.IMMERSIVE optical glass material'
    )
  }
  if (!homeSource.includes('hdsMaterial.MaterialLevel.ADAPTIVE')) {
    violations.push('HomeScreen.ets must apply hdsMaterial.MaterialLevel.ADAPTIVE glass level')
  }
  if (!homeSource.includes('.barOverlap(true)')) {
    violations.push(
      'HomeScreen.ets must keep .barOverlap(true) so content scrolls behind glass bar'
    )
  }
  if (/\.barBackgroundColor\s*\(\s*Color\.Transparent\s*\)/.test(homeSource)) {
    violations.push(
      'HomeScreen.ets must not set .barBackgroundColor(Color.Transparent) because it disables HdsTabs IMMERSIVE liquid-glass optical glow'
    )
  }
  if (homeSource.includes('CodeWorkbenchTab(')) {
    violations.push('HomeScreen.ets must keep CodeWorkbenchTab disabled for now')
  }
  if (!homeSource.includes('AppMotion.SPRING_BOUNCY') || !homeSource.includes('.scale({')) {
    violations.push('HomeScreen.ets must keep active-tab spring scale feedback on PodPilotIcon')
  }
  return violations
}

function checkTabOrderSheetIcons(tabOrderSource) {
  const violations = []
  if (!tabOrderSource.includes('PodPilotIcon(')) {
    violations.push('TabOrderSheet.ets must render PodPilotIcon to match HomeScreen tab bar icons')
  }
  const iconIdx = tabOrderSource.indexOf('.iconId !== undefined')
  const symbolIdx = tabOrderSource.indexOf('.symbolIcon !== undefined')
  if (iconIdx === -1) {
    violations.push('TabOrderSheet.ets must prefer tab.iconId over symbolIcon')
  } else if (symbolIdx !== -1 && iconIdx > symbolIdx) {
    violations.push('TabOrderSheet.ets must check iconId before falling back to symbolIcon')
  }
  return violations
}

function checkAppearanceCompactFoldersIcon(appearanceSource) {
  const violations = []
  const marker = appearanceSource.indexOf('settings.harmony.appearance.compactFolders')
  if (marker === -1) {
    return ['AppearanceSettings.ets missing compactFolders row']
  }
  const rowEnd = appearanceSource.indexOf('})', marker)
  const block =
    rowEnd === -1 ? appearanceSource.slice(marker) : appearanceSource.slice(marker, rowEnd)
  if (!block.includes('leadingSymbol:')) {
    violations.push(
      'AppearanceSettings.ets compactFolders row must set leadingSymbol for icon alignment'
    )
  }
  const afterRow = appearanceSource.slice(
    rowEnd === -1 ? marker : rowEnd,
    (rowEnd === -1 ? marker : rowEnd) + 120
  )
  if (!afterRow.includes('SETTINGS_DIVIDER_INSET_ICON')) {
    violations.push(
      'AppearanceSettings.ets divider after compactFolders must use SETTINGS_DIVIDER_INSET_ICON'
    )
  }
  return violations
}

function checkFormRowsAlignment(formRowsSource) {
  const violations = []
  for (const structName of ['AppToggleRow', 'AppSelectRow']) {
    const start = formRowsSource.indexOf(`export struct ${structName}`)
    if (start === -1) {
      violations.push(`AppFormRows.ets missing struct ${structName}`)
      continue
    }
    const nextStart = formRowsSource.indexOf('export struct ', start + 1)
    const block =
      nextStart === -1 ? formRowsSource.slice(start) : formRowsSource.slice(start, nextStart)
    if (!block.includes('.alignItems(VerticalAlign.Center)')) {
      violations.push(
        `AppFormRows.ets ${structName} must explicitly align items VerticalAlign.Center`
      )
    }
  }
  return violations
}

function checkSettingsRowAlignment(swipeRowsSource) {
  const violations = []
  const start = swipeRowsSource.indexOf('export struct SettingsRowItem')
  if (start === -1) {
    return ['SwipeRows.ets missing struct SettingsRowItem']
  }
  const nextStart = swipeRowsSource.indexOf('export struct ', start + 1)
  const block =
    nextStart === -1 ? swipeRowsSource.slice(start) : swipeRowsSource.slice(start, nextStart)
  if (!block.includes('.alignItems(VerticalAlign.Center)')) {
    violations.push(
      'SwipeRows.ets SettingsRowItem must explicitly align items VerticalAlign.Center'
    )
  }
  return violations
}

function checkCodeWorkbenchCraft(workbenchSource) {
  const violations = []
  if (!workbenchSource.includes('PodPilotIcon(')) {
    violations.push('CodeWorkbenchTab.ets must render crisp PodPilotIcon vector icons')
  }
  if (!workbenchSource.includes('Auto feed') && !workbenchSource.includes('自动聚合')) {
    violations.push('CodeWorkbenchTab.ets must reflect zero-pick auto-feed aggregation')
  }
  if (!workbenchSource.includes('isDemoModeEffective(')) {
    violations.push(
      'CodeWorkbenchTab.ets demo showcase must be gated strictly on isDemoModeEffective'
    )
  }
  if (
    !workbenchSource.includes('sidebarButtonOverlay') ||
    !workbenchSource.includes('showSidebarButton')
  ) {
    violations.push(
      'CodeWorkbenchTab.ets must honor showSidebarButton/sidebarButtonOverlay inset to prevent header overlap'
    )
  }
  return violations
}

function checkPodPilotIconTemplateMode(iconComponentSource) {
  if (!iconComponentSource.includes('.renderMode(ImageRenderMode.Template)')) {
    return [
      'PodPilotIcon.ets must set .renderMode(ImageRenderMode.Template) so fillColor tints SVGs'
    ]
  }
  return []
}

function checkIconRegistryPurity(registrySource, iconComponentSource) {
  const violations = []
  for (const [label, src] of [
    ['AppIconRegistry.ets', registrySource],
    ['PodPilotIcon.ets', iconComponentSource]
  ]) {
    if (/from\s+['"][^'"]*(?:backends|mobile|state)\//.test(src)) {
      violations.push(`${label} must not import from backends/, mobile/, or state/`)
    }
  }
  const mediaMatches = [...registrySource.matchAll(/mediaName:\s*'([^']+)'/g)].map((m) => m[1])
  if (mediaMatches.length < 15) {
    violations.push(
      `AppIconRegistry.ets expected >= 15 registered vector icons, found ${mediaMatches.length}`
    )
  }
  for (const requiredId of [
    'proto_orca',
    'proto_herdr',
    'proto_rex',
    'proto_tmux',
    'proto_ssh',
    'proto_tailscale',
    'bot_ext',
    'agent_working'
  ]) {
    if (!registrySource.includes(`id: '${requiredId}'`)) {
      violations.push(`AppIconRegistry.ets missing canonical icon entry '${requiredId}'`)
    }
  }
  if (!registrySource.includes("normalized === 'tailscale'")) {
    violations.push(
      "AppIconRegistry.ets resolveProtocolIconId must map 'tailscale' to 'proto_tailscale'"
    )
  }
  return { violations, mediaMatches }
}

function checkAppProtocolMetaCanonical(protocolMetaSource) {
  const violations = []
  for (const legacy of [
    'protocol_tailscale',
    'protocol_herdr',
    'protocol_rex',
    'protocol_tmux',
    'protocol_ssh'
  ]) {
    if (protocolMetaSource.includes(legacy)) {
      violations.push(`AppProtocolMeta.ets must not reference legacy media '${legacy}'`)
    }
  }
  for (const required of [
    'AppIcons.PROTO_TAILSCALE',
    'resolvePodPilotIcon',
    'resolveProtocolIconId',
    'iconId: PodPilotIconId'
  ]) {
    if (!protocolMetaSource.includes(required)) {
      violations.push(`AppProtocolMeta.ets must reference canonical '${required}'`)
    }
  }
  return violations
}

function checkIconUnificationSurface(fileLabel, source, requiredTokens, forbiddenTokens) {
  const violations = []
  for (const token of requiredTokens) {
    if (!source.includes(token)) {
      violations.push(`${fileLabel} must use canonical icon token '${token}'`)
    }
  }
  for (const token of forbiddenTokens) {
    if (source.includes(token)) {
      violations.push(`${fileLabel} must not retain drifted icon token '${token}'`)
    }
  }
  return violations
}

// Negative self-tests (Prove It Fails)
assert.ok(checkGlassTabBar('Tabs() {}').length >= 6, 'glass tab check must reject plain Tabs')
assert.ok(
  checkGlassTabBar(
    'HdsTabs() {} .barFloatingStyle() hdsMaterial.MaterialType.IMMERSIVE hdsMaterial.MaterialLevel.ADAPTIVE .barOverlap(true) .barBackgroundColor(Color.Transparent) AppMotion.SPRING_BOUNCY .scale({ x: 1 })'
  ).some((v) => v.includes('barBackgroundColor')),
  'glass tab check must reject .barBackgroundColor(Color.Transparent)'
)
assert.ok(
  checkGlassTabBar(
    'HdsTabs() {} .barFloatingStyle() hdsMaterial.MaterialType.IMMERSIVE hdsMaterial.MaterialLevel.ADAPTIVE .barOverlap(true) CodeWorkbenchTab({}) AppMotion.SPRING_BOUNCY .scale({ x: 1 })'
  ).some((v) => v.includes('CodeWorkbenchTab')),
  'glass tab check must reject re-enabling CodeWorkbenchTab'
)
assert.ok(
  checkTabOrderSheetIcons('if (x.symbolIcon !== undefined) {}').length === 2,
  'TabOrderSheet check must reject symbolIcon-only icons'
)
assert.ok(
  checkAppearanceCompactFoldersIcon(
    "AppToggleRow({ title: t('settings.harmony.appearance.compactFolders') }) AppSettingsDivider()"
  ).length === 2,
  'AppearanceSettings check must reject missing leadingSymbol and divider inset'
)
assert.ok(
  checkFormRowsAlignment(
    'export struct AppToggleRow { Row() {} }\nexport struct AppSelectRow { Row() {} }'
  ).length === 2,
  'form rows check must reject missing VerticalAlign.Center'
)
assert.ok(
  checkSettingsRowAlignment('export struct SettingsRowItem { Row() {} }').length === 1,
  'settings row check must reject missing VerticalAlign.Center'
)
assert.ok(
  checkCodeWorkbenchCraft('Column() {}').length === 4,
  'code workbench check must reject missing PodPilotIcon, auto-feed, demo guard, or sidebar overlay inset'
)
assert.equal(
  checkPodPilotIconTemplateMode('Image(x).fillColor(c)').length,
  1,
  'PodPilotIcon check must reject missing ImageRenderMode.Template'
)
assert.ok(
  checkIconRegistryPurity("import { x } from '../../backends/foo'", '').violations.length >= 2,
  'icon registry check must reject forbidden imports and small sets'
)
assert.ok(
  checkTailscaleRow2T(
    '<svg><path fill="#000000" d="M2.25 5a2.75 2.75 0 1 0 5.5 0ZM9.25 5a2.75 2.75 0 1 0 5.5 0ZM16.25 5a2.75 2.75 0 1 0 5.5 0ZM9.25 12a2.75 2.75 0 1 0 5.5 0ZM9.25 19a2.75 2.75 0 1 0 5.5 0Z"/><path fill="#000000" fill-opacity="0.32" d="M2.25 12a2.75 2.75 0 1 0 5.5 0ZM16.25 12a2.75 2.75 0 1 0 5.5 0ZM2.25 19a2.75 2.75 0 1 0 5.5 0ZM16.25 19a2.75 2.75 0 1 0 5.5 0Z"/></svg>'
  ).length >= 5,
  'Tailscale check must reject legacy Row-1 T <path> dot pattern'
)
assert.ok(
  checkGlassRegistryMapping('export const ICON_ENTRIES = []').length >= 21,
  'Glass registry mapping check must reject missing resolvePodPilotGlassMedia and glassMedia entries'
)
assert.ok(
  checkAppProtocolMetaCanonical(
    "export const TAILSCALE_ICON_IMAGE = $r('app.media.protocol_tailscale')"
  ).length >= 5,
  'AppProtocolMeta check must reject legacy protocol_tailscale media and missing canonical resolvers'
)
assert.ok(
  checkIconUnificationSurface(
    'SyntheticBotCard.ets',
    'SymbolGlyph(AppIcons.BOT)',
    ['PodPilotIcon', "'bot_ext'"],
    ['AppIcons.BOT']
  ).length === 3,
  'Icon unification surface check must reject drifted AppIcons.BOT'
)
assert.ok(
  checkFourTierIconPlacement({
    feedStart: 'PodPilotIcon({ iconId })',
    protocolsSettings: 'SettingsRowItem({})',
    protocolDetailSettings: 'SettingsRowItem({})',
    pairingScreen: 'SettingsRowItem({})',
    tailscaleSettings: "iconId: 'proto_tailscale', badgeSize: 28",
    botAvatar: "PodPilotIcon({ iconId: 'bot_ext' })",
    statusViews: 'EmptyStateView',
    feedTab: 'EmptyStateView',
    devicesTab: 'EmptyStateView',
    herdrHost: 'EmptyStateView',
    homeScreen: 'PodPilotGlassIcon({})',
    homeTabConfig: 'ic_glass_agent',
    settingsMenu: 'leadingPreferGlass: true',
    podPilotGlassIcon: 'Image(x).fillColor(c)'
  }).length >= 12,
  '4-tier icon placement check must reject mono/Glass tier violations'
)

// Live checks
const homeSrc = readFileSync(path.join(ETS_ROOT, 'features/home/HomeScreen.ets'), 'utf8')
const tabOrderSrc = readFileSync(path.join(ETS_ROOT, 'features/home/TabOrderSheet.ets'), 'utf8')
const appearanceSrc = readFileSync(
  path.join(ETS_ROOT, 'features/settings/AppearanceSettings.ets'),
  'utf8'
)
const formRowsSrc = readFileSync(path.join(ETS_ROOT, 'ui/AppFormRows.ets'), 'utf8')
const registrySrc = readFileSync(path.join(ETS_ROOT, 'ui/icons/AppIconRegistry.ets'), 'utf8')
const podPilotIconSrc = readFileSync(path.join(ETS_ROOT, 'ui/icons/PodPilotIcon.ets'), 'utf8')
const settingsShellSrc = readFileSync(path.join(ETS_ROOT, 'ui/AppSettingsShell.ets'), 'utf8')
const swipeRowsSrc = readFileSync(path.join(ETS_ROOT, 'ui/SwipeRows.ets'), 'utf8')
const codeWorkbenchSrc = readFileSync(
  path.join(ETS_ROOT, 'features/code-host/CodeWorkbenchTab.ets'),
  'utf8'
)

const buildProfileSrc = readFileSync(path.resolve('harmony/build-profile.json5'), 'utf8')
assert.ok(
  /compatibleSdkVersion\s*:\s*'6\.1\.0\(23\)'/.test(buildProfileSrc),
  'harmony/build-profile.json5 must target minimum HarmonyOS 6.1 (6.1.0(23))'
)

const glassViolations = checkGlassTabBar(homeSrc)
assert.deepEqual(glassViolations, [], `Glass tab violations: ${glassViolations.join('; ')}`)

const tabOrderViolations = checkTabOrderSheetIcons(tabOrderSrc)
assert.deepEqual(
  tabOrderViolations,
  [],
  `TabOrderSheet icon violations: ${tabOrderViolations.join('; ')}`
)

const appearanceViolations = checkAppearanceCompactFoldersIcon(appearanceSrc)
assert.deepEqual(
  appearanceViolations,
  [],
  `AppearanceSettings alignment violations: ${appearanceViolations.join('; ')}`
)

const alignViolations = checkFormRowsAlignment(formRowsSrc)
assert.deepEqual(
  alignViolations,
  [],
  `Form row alignment violations: ${alignViolations.join('; ')}`
)

const settingsRowViolations = checkSettingsRowAlignment(swipeRowsSrc)
assert.deepEqual(
  settingsRowViolations,
  [],
  `SettingsRowItem violations: ${settingsRowViolations.join('; ')}`
)

const workbenchViolations = checkCodeWorkbenchCraft(codeWorkbenchSrc)
assert.deepEqual(
  workbenchViolations,
  [],
  `CodeWorkbenchTab violations: ${workbenchViolations.join('; ')}`
)

const templateViolations = checkPodPilotIconTemplateMode(podPilotIconSrc)
assert.deepEqual(
  templateViolations,
  [],
  `PodPilotIcon violations: ${templateViolations.join('; ')}`
)

assert.ok(
  settingsShellSrc.includes('translucent: true'),
  'AppSettingsShell.ets must keep translucent: true on PageHeaderBar'
)

const { violations: iconViolations, mediaMatches } = checkIconRegistryPurity(
  registrySrc,
  podPilotIconSrc
)
assert.deepEqual(iconViolations, [], `Icon registry violations: ${iconViolations.join('; ')}`)

for (const name of mediaMatches) {
  const full = path.join(MEDIA_ROOT, name)
  assert.ok(existsSync(full), `Missing PodPilot icon SVG asset: ${name}`)
  const svg = readFileSync(full, 'utf8')
  assert.ok(
    svg.includes('<svg') && svg.includes('viewBox="0 0 24 24"'),
    `Invalid SVG format: ${name}`
  )
  // ArkUI Image.fillColor() only rewrites SVG fill (leaving stroke black and turning fill="none" into blobs).
  assert.ok(
    svg.includes('fill="#000000"'),
    `Icon SVG must use pure fill="#000000" geometry for HarmonyOS tinting: ${name}`
  )
  assert.ok(
    !svg.includes('stroke=') &&
      !svg.includes('currentColor') &&
      !svg.includes('fill="none"') &&
      !svg.includes('Gradient'),
    `Icon SVG must not contain stroke, currentColor, fill="none", or gradients: ${name}`
  )
}

const tailscaleSvg = readFileSync(path.join(MEDIA_ROOT, 'ic_pp_proto_tailscale.svg'), 'utf8')
const tailscaleViolations = checkTailscaleRow2T(tailscaleSvg)
assert.deepEqual(
  tailscaleViolations,
  [],
  `Tailscale icon geometry violations: ${tailscaleViolations.join('; ')}`
)

// Run the actual registry, with only the ArkUI resource lookup stubbed.
async function loadIconModule(source) {
  const js = stripTypeScriptTypes(source)
  const body = `const $r = name => name\n${js}`
  return import(`data:text/javascript;base64,${Buffer.from(body).toString('base64')}`)
}
const registry = await loadIconModule(registrySrc)
for (const { id, mediaStem } of EXPECTED_GLASS_ASSETS) {
  if (id.startsWith('proto_')) {
    assert.equal(registry.resolveProtocolIconId(id.slice(6)), id)
    assert.equal(registry.resolvePodPilotIcon(id).media, `app.media.ic_pp_${id}`)
    assert.equal(registry.resolvePodPilotGlassMedia(id), null, `${id} must follow the UI theme`)
  } else {
    assert.equal(registry.resolvePodPilotGlassMedia(id), `app.media.${mediaStem}`)
  }
}

// A rebuilt adapter must not restore an opaque PNG over the themeable marks.
const agentIcons = await loadIconModule(
  readFileSync(path.join(ETS_ROOT, 'mobile/agent-icons.ets'), 'utf8')
)
for (const name of ['codex', 'opencode', 'zcode']) {
  assert.equal(agentIcons.resolveAgentNotificationIcon(name), `app.media.agent_${name}`)
  assert.equal(agentIcons.resolveAgentIcon(name), `app.media.agent_mark_${name}`)
  const inks = new Set()
  for (const dir of [MEDIA_ROOT, DARK_MEDIA_ROOT]) {
    assert.ok(!existsSync(path.join(dir, `agent_${name}.png`)), `${name} must be plate-free`)
    const svg = readFileSync(path.join(dir, `agent_${name}.svg`), 'utf8')
    assert.match(svg, /<path\b/)
    assert.doesNotMatch(svg, /<(?:image|rect|filter|mask)\b|stroke=/i)
    const ink = svg.match(/fill="(#[\da-f]{6})"/i)?.[1]
    assert.ok(ink, `${name} needs a fallback ink for notifications`)
    inks.add(ink)
  }
  assert.equal(inks.size, 2, `${name} must adapt to light and dark notifications`)
}
assert.equal(agentIcons.resolveAgentIcon('antigravity'), 'app.media.agent_mark_antigravity')
assert.equal(agentIcons.resolveAgentIcon('unknown-provider'), undefined)

const glassRegistryViolations = checkGlassRegistryMapping(registrySrc)
assert.deepEqual(
  glassRegistryViolations,
  [],
  `Glass icon registry violations: ${glassRegistryViolations.join('; ')}`
)

const { violations: glassFileViolations, totalBytes: glassTotalBytes } = checkGlassWebpFiles(
  MEDIA_ROOT,
  DARK_MEDIA_ROOT
)
assert.deepEqual(
  glassFileViolations,
  [],
  `Glass WebP asset integrity violations: ${glassFileViolations.join('; ')}`
)

// Static icon-unification drift guard across shared plumbing and primary feature surfaces
const protocolMetaSrc = readFileSync(path.join(ETS_ROOT, 'ui/AppProtocolMeta.ets'), 'utf8')
const protocolMetaViolations = checkAppProtocolMetaCanonical(protocolMetaSrc)
assert.deepEqual(
  protocolMetaViolations,
  [],
  `AppProtocolMeta canonical violations: ${protocolMetaViolations.join('; ')}`
)

const glassIconSrc = readFileSync(path.join(ETS_ROOT, 'ui/PodPilotGlassIcon.ets'), 'utf8')
assert.ok(
  glassIconSrc.includes('.renderMode(ImageRenderMode.Template)'),
  'PodPilotGlassIcon.ets must set .renderMode(ImageRenderMode.Template) on fallback Image'
)
assert.ok(
  glassIconSrc.includes('@Param preferGlassArt: boolean = true') &&
    glassIconSrc.includes('.renderMode(ImageRenderMode.Original)'),
  'PodPilotGlassIcon.ets must support preferGlassArt and render Glass WebP in ImageRenderMode.Original'
)
assert.ok(
  glassIconSrc.indexOf('if (this.iconId !== null)') <
    glassIconSrc.indexOf('else if (this.symbol !== null)'),
  'PodPilotGlassIcon.ets must prefer iconId over symbol when both are supplied'
)

for (const rowToken of ['badgeSize: 30,', 'glyphSize: AppIconSize.MD', 'preferGlassArt: false']) {
  assert.ok(swipeRowsSrc.includes(rowToken), `Settings row icon drift: ${rowToken}`)
}

const statusAvatarSrc = readFileSync(path.join(ETS_ROOT, 'ui/AgentStatusAvatar.ets'), 'utf8')
assert.ok(
  statusAvatarSrc.includes("fallbackIconId: PodPilotIconId | null = 'agent_working'") &&
    statusAvatarSrc.includes('.renderMode(ImageRenderMode.Template)') &&
    statusAvatarSrc.includes('resolvePodPilotGlassMedia') &&
    statusAvatarSrc.includes('.renderMode(ImageRenderMode.Original)'),
  'AgentStatusAvatar.ets must default fallbackIconId to agent_working, tint fallbackImage in Template mode, and render Glass fallback in Original mode'
)

const surfaceChecks = [
  {
    relPath: 'features/bots/BotGroupRowCard.ets',
    required: ['PodPilotIcon', "'bot_ext'"],
    forbidden: ['AppIcons.BOT']
  },
  {
    relPath: 'features/hosts/HostDeviceCard.ets',
    required: ["iconId: 'proto_orca'"],
    forbidden: ['computer_host_fill']
  },
  {
    relPath: 'features/home/UnifiedInboxRows.ets',
    required: ['resolveProtocolIconId('],
    forbidden: [
      'fallbackImage: resolveProtocolVisualMeta',
      'fallbackSymbol: resolveProtocolVisualMeta'
    ]
  },
  {
    relPath: 'features/settings/TailscaleSettings.ets',
    required: ["iconId: 'proto_tailscale'"],
    forbidden: ['TAILSCALE_ICON_IMAGE']
  },
  {
    relPath: 'features/settings/ProtocolsSettings.ets',
    required: ['resolveProtocolIconId(', "'proto_ssh'"],
    forbidden: ['resolveProtocolVisualMeta']
  },
  {
    relPath: 'features/herdr/HerdrHostScreen.ets',
    required: ["iconId: 'proto_herdr'"],
    forbidden: ['resolveProtocolVisualMeta']
  },
  {
    relPath: 'features/rex/RexHostScreen.ets',
    required: ["iconId: 'proto_rex'"],
    forbidden: ['resolveProtocolVisualMeta']
  },
  {
    relPath: 'features/tmux/TmuxHostScreen.ets',
    required: ["iconId: 'proto_tmux'"],
    forbidden: ['resolveProtocolVisualMeta']
  },
  {
    relPath: 'features/onboarding/OnboardingScreen.ets',
    required: ['leadingIconId: resolveProtocolIconId('],
    forbidden: ['leadingSymbol: resolveProtocolVisualMeta']
  },
  {
    relPath: 'features/pairing/PairingScreen.ets',
    required: ['resolveProtocolIconId(', "'proto_tailscale'"],
    forbidden: ['TAILSCALE_ICON_IMAGE', 'resolveProtocolVisualMeta']
  },
  {
    relPath: 'features/settings/SettingsMenuSections.ets',
    required: ["leadingIconId: 'proto_tailscale'"],
    forbidden: ['TAILSCALE_ICON_IMAGE']
  },
  {
    relPath: 'notifications/notification-avatar-composer.ets',
    required: ['app.media.ic_pp_bot_ext', 'app.media.ic_pp_agent_working'],
    forbidden: ['app.media.orca_bot', 'app.media.orca_chat']
  }
]
for (const entry of surfaceChecks) {
  const src = readFileSync(path.join(ETS_ROOT, entry.relPath), 'utf8')
  const violations = checkIconUnificationSurface(
    entry.relPath,
    src,
    entry.required,
    entry.forbidden
  )
  assert.deepEqual(
    violations,
    [],
    `Icon unification drift in ${entry.relPath}: ${violations.join('; ')}`
  )
}

if (existsSync(DARK_MEDIA_ROOT)) {
  const darkDuplicates = readdirSync(DARK_MEDIA_ROOT).filter((f) => f.startsWith('ic_pp_'))
  assert.deepEqual(
    darkDuplicates,
    [],
    `dark/media must not duplicate tintable ic_pp_*.svg icons: ${darkDuplicates.join(', ')}`
  )
}

const fourTierViolations = checkFourTierIconPlacement(loadFourTierSources(ETS_ROOT, homeSrc))
assert.deepEqual(
  fourTierViolations,
  [],
  `4-tier icon placement violations: ${fourTierViolations.join('; ')}`
)

console.log(
  `UI native craft & PodPilot icon set checks passed (${mediaMatches.length} vector icons, ${EXPECTED_GLASS_ASSETS.length} Glass WebPs = ${(glassTotalBytes / 1024).toFixed(1)}KB)`
)
