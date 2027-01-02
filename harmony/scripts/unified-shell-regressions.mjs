import assert from 'node:assert/strict'
import { existsSync, readFileSync } from 'node:fs'
import path from 'node:path'
import { mergeMultiBackendWidgetSummary } from '../entry/src/main/ets/application/multi-backend-widget-summary.ts'
import {
  countUnifiedAttention,
  filterUnifiedByQuery,
  filterUnifiedInbox,
  formatUnifiedAge,
  isVisibleInAgentsTab,
  isVisibleInWorkspacesTab,
  normalizeOrcaAttentionBucket,
  sortUnifiedInbox,
  splitHerdrFeedBuckets
} from '../entry/src/main/ets/application/unified-inbox.ts'
import {
  parseHerdrTerminal,
  projectHerdrTerminalToUnified
} from '../entry/src/main/ets/backends/herdr/herdr-state.ts'
import {
  resolveTerminalThemeSelection,
  TERMINAL_COLOR_THEMES
} from '../entry/src/main/ets/features/terminal/terminal-color-themes.ts'
import {
  accentThemeIdForAppIcon,
  APP_ACCENT_THEMES,
  normalizeAppAccentThemeId,
  resolveAppAccentTokens
} from '../entry/src/main/ets/ui/app-accent-themes.ts'

// 1. Single high-craft shell invariant + static isolation gate.
{
  assert.equal(
    existsSync(path.resolve('harmony/entry/src/main/ets/features/unified/UnifiedConsoleShell.ets')),
    false
  )
  const src = readFileSync(
    path.resolve('harmony/entry/src/main/ets/application/unified-inbox.ts'),
    'utf8'
  )
  assert.equal(src.includes('mobile/orca-mobile'), false)
  assert.equal(src.includes('transport/direct-transport'), false)
}

// 2. Orca attention normalization.
assert.equal(normalizeOrcaAttentionBucket('idle', 2, false), 'needs_you')
assert.equal(normalizeOrcaAttentionBucket('waiting_approval', 0, false), 'needs_you')
assert.equal(normalizeOrcaAttentionBucket('blocked', 0, false), 'needs_you')
assert.equal(normalizeOrcaAttentionBucket('streaming', 0, false), 'working')
assert.equal(normalizeOrcaAttentionBucket('failed', 0, false), 'error')
assert.equal(normalizeOrcaAttentionBucket('done', 0, false), 'done')
assert.equal(normalizeOrcaAttentionBucket('done', 0, true), 'idle')

// 3. Cross-backend projection, priority sorting, filtering & counts.
{
  const herdrBlocked = parseHerdrTerminal({
    address: 't1',
    name: 'fix-bug',
    cwd: '/Volumes/Data/Projects/app',
    state: 'running',
    status: { state: 'blocked', kind: 'permission', msg: 'Run tests?' },
    status_ms: 100
  })
  const herdrDone = parseHerdrTerminal({
    address: 't2',
    state: 'finished',
    finished_ms: 200
  })
  assert.ok(herdrBlocked && herdrDone)
  const h1 = projectHerdrTerminalToUnified('h1', 'Mac Studio', herdrBlocked)
  const h2 = projectHerdrTerminalToUnified('h1', 'Mac Studio', herdrDone)
  assert.equal(h1.backend, 'herdr')
  assert.equal(h1.attention, 'needs_you')
  assert.equal(h1.blockedKind, 'permission')
  assert.ok(h1.subtitle.includes('…/Projects/app'))
  assert.equal(h2.isFinished, true)

  const oNeeds = {
    key: 'orca:f1',
    backend: 'orca',
    hostId: 'o1',
    hostName: 'DevBox',
    title: 'PR review',
    subtitle: 'repo',
    preview: 'Approve command?',
    attention: 'needs_you',
    blockedKind: '',
    activityAt: 500,
    isFinished: false,
    workspace: 'ws1',
    pane: 'p1',
    terminalAddress: '',
    orcaFeedId: 'f1'
  }
  const oWork = {
    ...oNeeds,
    key: 'orca:f2',
    title: 'Refactor',
    preview: 'Running…',
    attention: 'working',
    activityAt: 400,
    pane: 'p2',
    orcaFeedId: 'f2'
  }

  const sorted = sortUnifiedInbox([h2, oWork, h1, oNeeds])
  assert.deepEqual(
    sorted.map((item) => item.key),
    ['orca:f1', 'herdr:h1:t1', 'orca:f2', 'herdr:h1:t2']
  )

  assert.equal(filterUnifiedInbox(sorted, 'active', 'all').length, 3)
  assert.equal(filterUnifiedInbox(sorted, 'needs_you', 'all').length, 2)
  assert.equal(filterUnifiedInbox(sorted, 'working', 'all').length, 1)
  assert.equal(filterUnifiedInbox(sorted, 'all', 'herdr').length, 2)
  assert.equal(filterUnifiedInbox(sorted, 'all', 'orca').length, 2)

  assert.deepEqual(countUnifiedAttention(sorted), {
    needsYou: 2,
    working: 1,
    error: 0,
    totalActive: 3
  })

  // 4. Native Feed bucketing, fresh vs. stale done, seen tracking & query filtering.
  const nowMs = 1_700_000_000_000
  const mkDone = (addr, ageMs) =>
    projectHerdrTerminalToUnified(
      'h1',
      'Mac Studio',
      parseHerdrTerminal({
        address: addr,
        state: 'live',
        status: { state: 'done', msg: 'Summary ready' },
        status_ms: nowMs - ageMs
      })
    )
  const hFresh = mkDone('t3', 5 * 60 * 1000)
  const hStale = mkDone('t4', 2 * 60 * 60 * 1000)
  const buckets = splitHerdrFeedBuckets(sortUnifiedInbox([...sorted, hFresh, hStale]), nowMs)
  assert.deepEqual(
    buckets.needsYou.map((i) => i.key),
    ['orca:f1', 'herdr:h1:t1']
  )
  assert.deepEqual(
    buckets.completed.map((i) => i.key),
    ['herdr:h1:t3']
  )
  assert.deepEqual(
    buckets.running.map((i) => i.key),
    ['orca:f2']
  )
  const seen = new Map([[hFresh.key, hFresh.activityAt]])
  assert.equal(splitHerdrFeedBuckets([hFresh], nowMs, seen).completed.length, 0)
  assert.equal(splitHerdrFeedBuckets([mkDone('t3', 60 * 1000)], nowMs, seen).completed.length, 1)
  const bgItem = { ...h1, key: 'herdr:h1:bg', isBackgroundCli: true }
  assert.deepEqual(splitHerdrFeedBuckets([bgItem], nowMs), {
    needsYou: [],
    completed: [],
    running: []
  })
  assert.equal(formatUnifiedAge(0, nowMs), '')
  assert.equal(formatUnifiedAge(nowMs - 20_000, nowMs), '<1m')
  assert.equal(formatUnifiedAge(nowMs - 6 * 60_000, nowMs), '6m')
  assert.equal(formatUnifiedAge(nowMs - 3 * 3_600_000, nowMs), '3h')
  assert.equal(formatUnifiedAge(nowMs - 2 * 86_400_000, nowMs), '2d')
  assert.equal(filterUnifiedByQuery(sorted, '').length, 4)
  assert.deepEqual(
    filterUnifiedByQuery(sorted, 'fix-bug').map((item) => item.key),
    ['herdr:h1:t1']
  )
  assert.deepEqual(
    filterUnifiedByQuery(sorted, 'mac studio').map((item) => item.key),
    ['herdr:h1:t1', 'herdr:h1:t2']
  )
  assert.equal(filterUnifiedByQuery(sorted, 'nonexistent').length, 0)

  // 4b. Herdr blank idle shells stay hidden in both Agents and Workspaces tabs.
  const hIdle = projectHerdrTerminalToUnified(
    'h1',
    'Mac',
    parseHerdrTerminal({ address: 't-idle', cwd: '/repo/empty', state: 'live' })
  )
  const hBg = { ...h1, key: 'herdr:h1:bg', isBackgroundCli: true }
  assert.equal(
    isVisibleInAgentsTab(hIdle) ||
      isVisibleInAgentsTab(hBg) ||
      isVisibleInWorkspacesTab(hIdle, true) ||
      isVisibleInWorkspacesTab(hIdle, false) ||
      isVisibleInWorkspacesTab(hBg, false) ||
      isVisibleInWorkspacesTab(h2, true),
    false
  )
  assert.equal(isVisibleInWorkspacesTab(h1, true) && isVisibleInWorkspacesTab(h2, false), true)

  // 5. Multi-backend widget summary merges counts and sorts focus items by urgency.
  const mergedWidget = mergeMultiBackendWidgetSummary(
    {
      hostCount: 1,
      onlineHostCount: 1,
      activeAgents: 1,
      pendingApprovals: 0,
      items: [
        {
          title: 'Orca chat',
          subtitle: 'Mac',
          tone: 'running',
          badge: 'Run',
          hostId: 'o1',
          worktreeId: 'w1',
          paneKey: 'p1',
          targetTab: 'feed',
          canCancel: true
        }
      ]
    },
    [
      { hostCount: 2, onlineHostCount: 1, activeCount: 1, pendingCount: 1 },
      { hostCount: 1, onlineHostCount: 1, activeCount: 0, pendingCount: 1 }
    ],
    [
      {
        title: 'Herdr approval',
        subtitle: 'DevBox',
        tone: 'attention',
        badge: 'Needs you',
        hostId: 'h1',
        worktreeId: '__herdr__',
        paneKey: 't1',
        targetTab: 'feed',
        canCancel: false
      }
    ],
    4
  )
  assert.equal(mergedWidget.hostCount, 4)
  assert.equal(mergedWidget.onlineHostCount, 3)
  assert.equal(mergedWidget.activeAgents, 2)
  assert.equal(mergedWidget.pendingApprovals, 2)
  assert.equal(mergedWidget.items[0].worktreeId, '__herdr__')
}

// 5. Settings IA hierarchy invariants (multi-protocol promoted, Orca-only demoted).
{
  const menuSrc = readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/settings/SettingsMenuSections.ets'),
    'utf8'
  )
  const orcaSrc = readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/settings/OrcaSettings.ets'),
    'utf8'
  )
  const meTabSrc = readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/hosts/MeTabView.ets'),
    'utf8'
  )
  const terminalSrc = readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/settings/TerminalSettings.ets'),
    'utf8'
  )

  const menuBuild = menuSrc.slice(menuSrc.lastIndexOf('build() {'))
  const idxDevices = menuBuild.indexOf('ROUTE_SETTINGS_DEVICES')
  const idxTerminal = menuBuild.indexOf('ROUTE_SETTINGS_TERMINAL')
  const idxProtocols = menuBuild.indexOf('ROUTE_SETTINGS_PROTOCOLS')
  const idxTailscale = menuBuild.indexOf('ROUTE_SETTINGS_TAILSCALE')
  const idxAppearance = menuBuild.indexOf('ROUTE_SETTINGS_APPEARANCE')
  const protocolsSrc = readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/settings/ProtocolsSettings.ets'),
    'utf8'
  )

  assert.ok(idxDevices !== -1, 'SettingsMenuSections must include ROUTE_SETTINGS_DEVICES')
  assert.ok(idxTerminal !== -1, 'SettingsMenuSections must include ROUTE_SETTINGS_TERMINAL')
  assert.ok(idxProtocols !== -1, 'SettingsMenuSections must include ROUTE_SETTINGS_PROTOCOLS')
  assert.ok(idxTailscale !== -1, 'SettingsMenuSections must include ROUTE_SETTINGS_TAILSCALE')
  assert.ok(idxAppearance !== -1, 'SettingsMenuSections must include ROUTE_SETTINGS_APPEARANCE')
  assert.equal(menuBuild.includes('ROUTE_SETTINGS_ORCA'), false)
  assert.equal(protocolsSrc.includes('ROUTE_SETTINGS_ORCA'), true)
  assert.equal(protocolsSrc.includes('onOpenProtocolDetail'), true)
  assert.ok(idxTerminal < idxAppearance && idxProtocols < idxAppearance)

  assert.equal(menuSrc.includes('ROUTE_SETTINGS_CHAT'), false)
  assert.equal(menuSrc.includes('ROUTE_SETTINGS_WORKSPACES'), false)
  assert.equal(menuSrc.includes('ROUTE_SETTINGS_USAGE'), false)
  assert.equal(menuBuild.includes('defaultAgentView'), false)

  assert.equal(orcaSrc.includes('defaultAgentView'), true)
  assert.equal(orcaSrc.includes('ROUTE_SETTINGS_CHAT'), true)
  assert.equal(orcaSrc.includes('ROUTE_SETTINGS_WORKSPACES'), true)
  assert.equal(orcaSrc.includes('ROUTE_SETTINGS_USAGE'), true)

  assert.equal(meTabSrc.includes('this.shell.peekAggregateHostStats().hostCount'), true)
  assert.equal(meTabSrc.includes('herdrStore'), false)
  assert.equal(meTabSrc.includes('tmuxStore'), false)
  assert.equal(terminalSrc.includes('this.store.hosts'), false)
  assert.equal(terminalSrc.includes('shell: ShellStore'), true)
  assert.equal(orcaSrc.includes('OrcaTerminalAutoRestoreSection'), true)
  assert.equal(orcaSrc.includes('if (this.store.hosts.length > 0)'), true)

  const zhSettings = readFileSync(path.resolve('harmony/i18n/locales/zh/settings.json'), 'utf8')
  const enSettings = readFileSync(path.resolve('harmony/i18n/locales/en/settings.json'), 'utf8')
  const zhHerdr = readFileSync(path.resolve('harmony/i18n/locales/zh/herdr.json'), 'utf8')
  const enHerdr = readFileSync(path.resolve('harmony/i18n/locales/en/herdr.json'), 'utf8')
  for (const term of ['后端专属', 'Backend-Specific', 'liborca_tsnet.so']) {
    assert.equal(zhSettings.includes(term), false, `zh/settings.json must not contain "${term}"`)
    assert.equal(enSettings.includes(term), false, `en/settings.json must not contain "${term}"`)
  }
  for (const term of ['钉扎记录', 'hangup/terminate/kill', '零账号终端运行时']) {
    assert.equal(zhHerdr.includes(term), false, `zh/herdr.json must not contain "${term}"`)
    assert.equal(enHerdr.includes(term), false, `en/herdr.json must not contain "${term}"`)
  }
}

// 6. PodPilot theme palette alignment & terminal color theme presets.
{
  const hexRe = /^#[0-9a-fA-F]{6}$/
  assert.equal(TERMINAL_COLOR_THEMES.length, 10)
  for (const theme of TERMINAL_COLOR_THEMES) {
    assert.match(theme.swatchBg, hexRe)
    assert.match(theme.swatchFg, hexRe)
    assert.equal(theme.swatchAccents.length, 3)
    for (const c of theme.swatchAccents) {
      assert.match(c, hexRe)
    }
    if (theme.palette) {
      for (const value of Object.values(theme.palette)) {
        assert.match(value, hexRe)
      }
    }
  }
  const autoDark = resolveTerminalThemeSelection('auto', true)
  const autoLight = resolveTerminalThemeSelection('auto', false)
  assert.equal(autoDark.mode, 'dark')
  assert.equal(autoDark.theme.background, '#0d1120')
  assert.equal(autoLight.mode, 'light')
  assert.equal(autoLight.theme.background, '#f7f9fe')

  const hostTheme = { mode: 'dark', theme: { background: '#112233' } }
  assert.equal(resolveTerminalThemeSelection('auto', true, hostTheme), hostTheme)
  const dracula = resolveTerminalThemeSelection('dracula', false, hostTheme)
  assert.equal(dracula.mode, 'dark')
  assert.equal(dracula.theme.background, '#282a36')
  const solarized = resolveTerminalThemeSelection('solarized-light', true, hostTheme)
  assert.equal(solarized.mode, 'light')
  assert.equal(solarized.theme.background, '#fdf6e3')

  const lightColors = JSON.parse(
    readFileSync(path.resolve('harmony/entry/src/main/resources/base/element/color.json'), 'utf8')
  ).color
  const darkColors = JSON.parse(
    readFileSync(path.resolve('harmony/entry/src/main/resources/dark/element/color.json'), 'utf8')
  ).color
  const pick = (list, name) => list.find((c) => c.name === name)?.value
  assert.equal(pick(lightColors, 'start_window_background'), '#05091A')
  assert.equal(pick(darkColors, 'start_window_background'), '#05091A')
  assert.equal(pick(lightColors, 'orca_blue'), '#3B52E6')
  assert.equal(pick(darkColors, 'orca_blue'), '#5B73FF')
}

// 7. DevicesTabView multi-protocol host card parity.
{
  const sshCardSrc = readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/hosts/SshHostCard.ets'),
    'utf8'
  )
  const devicesSrc = readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/hosts/DevicesTabView.ets'),
    'utf8'
  )
  const orcaCardSrc = readFileSync(
    path.resolve('harmony/entry/src/main/ets/features/hosts/HostDeviceCard.ets'),
    'utf8'
  )
  assert.equal(sshCardSrc.includes('export struct SshHostCardUpper'), true)
  assert.equal(sshCardSrc.includes('export struct SshHostCardActions'), true)
  assert.equal(sshCardSrc.includes('export struct SshHostCard'), true)
  assert.equal(devicesSrc.includes('SshHostCard('), true)
  assert.equal(devicesSrc.includes('totalHostCount()'), true)
  assert.equal(devicesSrc.includes("this.shell.onNetworkAvailable('orca')"), true)
  assert.equal(devicesSrc.includes('herdrStore'), false)
  assert.equal(devicesSrc.includes('tmuxStore'), false)
  assert.equal(orcaCardSrc.includes("label: 'Orca'"), true)
}

// 8. Dynamic app accent themes & static zero-hardcoded-accent gate.
{
  const hexRe = /^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/
  assert.equal(APP_ACCENT_THEMES.length, 7)
  for (const spec of APP_ACCENT_THEMES) {
    assert.match(spec.swatchLight, hexRe)
    assert.match(spec.swatchDark, hexRe)
    if (spec.light) {
      for (const v of Object.values(spec.light)) {
        assert.match(v, hexRe)
      }
    }
    if (spec.dark) {
      for (const v of Object.values(spec.dark)) {
        assert.match(v, hexRe)
      }
    }
  }
  for (const id of ['lagoon', 'aurora', 'sunrise', 'graphite', 'midnight', 'daylight']) {
    assert.equal(accentThemeIdForAppIcon(id), id)
  }
  assert.equal(normalizeAppAccentThemeId('ocean'), 'daylight')

  assert.equal(resolveAppAccentTokens('follow-icon', true, 'lagoon').accent, '#32DFBE')
  assert.equal(resolveAppAccentTokens('follow-icon', true, 'lagoon').gradientStart, '#04768A')
  assert.equal(resolveAppAccentTokens('follow-icon', false, 'sunrise').accent, '#DC4558')
  assert.equal(resolveAppAccentTokens('midnight', false, 'lagoon').accent, '#2C52E8')
  assert.equal(resolveAppAccentTokens('midnight', true, 'lagoon').accent, '#6E8BFF')
  assert.equal(resolveAppAccentTokens('aurora', true, 'midnight').pageBg, '#110421')
  assert.equal(resolveAppAccentTokens('sunrise', true, 'midnight').pageBg, '#170A0D')
  assert.equal(resolveAppAccentTokens('follow-icon', false, 'daylight').accent, '#1261E8')

  const { readdirSync } = await import('node:fs')
  const banned = [
    'orca_blue',
    'orca_button_primary_bg',
    'orca_selected',
    'orca_skill_token',
    'orca_skill_token_bg'
  ].flatMap((k) => [`$r('app.color.${k}')`, `$r("app.color.${k}")`])
  const scanDir = (dir) => {
    for (const ent of readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, ent.name)
      if (ent.isDirectory()) {
        if (ent.name === 'formability') {
          continue
        }
        scanDir(full)
      } else if (ent.name.endsWith('.ets')) {
        const text = readFileSync(full, 'utf8')
        for (const token of banned) {
          assert.equal(text.includes(token), false, `${full} still contains ${token}`)
        }
      }
    }
  }
  scanDir(path.resolve('harmony/entry/src/main/ets'))
}

// 9. PodPilot Glass unified icon language invariants
{
  const read = (rel) => readFileSync(path.resolve(rel), 'utf8')
  const glassIconSrc = read('harmony/entry/src/main/ets/ui/PodPilotGlassIcon.ets')
  assert.equal(glassIconSrc.includes('export struct PodPilotGlassIcon'), true)
  assert.equal(glassIconSrc.includes('export struct PodPilotBrandEmblem'), true)
  assert.equal(
    glassIconSrc.includes('Circle().fill('),
    false,
    'PodPilotGlassIcon must remain API 20 compatible (no Circle().fill)'
  )
  assert.equal(
    glassIconSrc.includes('orbOffset') || glassIconSrc.includes('orbSize'),
    false,
    'PodPilotGlassIcon must not use overlapping circles in hero badge'
  )

  const appearanceSrc = read('harmony/entry/src/main/ets/features/settings/AppearanceSettings.ets')
  assert.equal(
    appearanceSrc.includes('translate({ x: -7') || appearanceSrc.includes('translate({ x: -5'),
    false,
    'AppearanceSettings must not use Mastercard-like overlapping circles'
  )
  assert.equal(appearanceSrc.includes('followIconSyncRow'), true)
  assert.equal(appearanceSrc.includes('accentThemeCard'), true)

  assert.equal(glassIconSrc.includes('SymbolRenderingStrategy.MULTIPLE_OPACITY'), true)
  assert.equal(glassIconSrc.includes('BounceSymbolEffect'), true)
  assert.equal(glassIconSrc.includes('HierarchicalSymbolEffect'), true)
  assert.equal(glassIconSrc.includes('PulseSymbolEffect'), true)

  const homeTabCfg = read('harmony/entry/src/main/ets/features/home/HomeTabConfig.ets')
  assert.equal(homeTabCfg.includes('dot_radiowaves_message_fill'), true)
  assert.equal(homeTabCfg.includes('robots_fill'), true)
  assert.equal(homeTabCfg.includes('star_hexagon_fill'), true)

  const settingsMenuSrc = read(
    'harmony/entry/src/main/ets/features/settings/SettingsMenuSections.ets'
  )
  assert.equal(
    settingsMenuSrc.includes("leadingVariant: 'vivid'"),
    false,
    'SettingsMenuSections must use uniform tinted leadingVariant across sections'
  )

  const homeScreenSrc = read('harmony/entry/src/main/ets/features/home/HomeScreen.ets')
  assert.equal(homeScreenSrc.includes('BounceSymbolEffect'), true)
  assert.equal(homeScreenSrc.includes('SymbolRenderingStrategy.MULTIPLE_OPACITY'), true)

  const swipeRowsSrc = read('harmony/entry/src/main/ets/ui/SwipeRows.ets')
  assert.equal(swipeRowsSrc.includes('@Param selected: boolean = false;'), true)
  assert.equal(swipeRowsSrc.includes('normalBgColor()'), true)

  const hostCardSrc = read('harmony/entry/src/main/ets/features/hosts/HostDeviceCard.ets')
  const sshCardSrc = read('harmony/entry/src/main/ets/features/hosts/SshHostCard.ets')
  assert.equal(hostCardSrc.includes("effect: 'hierarchical'"), true)
  assert.equal(sshCardSrc.includes("effect: 'hierarchical'"), true)

  const herdrStoreSrc = read('harmony/entry/src/main/ets/backends/herdr/herdr-session-store.ets')
  assert.equal(herdrStoreSrc.includes('setDemoShowcase('), true)
  assert.equal(herdrStoreSrc.includes('demoShowcaseEnabled'), true)

  const tmuxStoreSrc = read('harmony/entry/src/main/ets/backends/tmux/tmux-session-store.ets')
  assert.equal(tmuxStoreSrc.includes('setDemoSuppressed('), true)
  assert.equal(tmuxStoreSrc.includes('demoSuppressed'), true)

  const bootstrapSrc = read('harmony/entry/src/main/ets/app/bootstrap-backends.ets')
  assert.equal(bootstrapSrc.includes('shell.setDemoMode('), true)
  assert.equal(bootstrapSrc.includes('orca.setDemoModeHook('), true)

  const herdrDemoSrc = read('harmony/entry/src/main/ets/backends/herdr/herdr-demo-showcase.ets')
  const demoDataSrc = read('harmony/entry/src/main/ets/state/demo-showcase-data.ets')
  const tailscaleSrc = read('harmony/entry/src/main/ets/features/hosts/TailscaleSection.ets')
  const sessionStoreSrc = read('harmony/entry/src/main/ets/backends/orca/orca-session-store.ets')
  assert.equal(demoDataSrc.includes('podpilot-core'), true)
  assert.equal(herdrDemoSrc.includes('Herdr Dev Box'), true)
  for (const [label, src] of [
    ['demo-showcase-data.ets', demoDataSrc],
    ['herdr-demo-showcase.ets', herdrDemoSrc],
    ['TailscaleSection.ets', tailscaleSrc],
    ['SessionStore.ets', sessionStoreSrc]
  ]) {
    for (const forbidden of [
      'podpilot-ios',
      'SyncQueueStore.swift',
      'swift test',
      'swift build',
      '/Users/demo',
      "os: 'macOS'"
    ]) {
      assert.equal(src.includes(forbidden), false, `${label} must not contain "${forbidden}"`)
    }
  }

  const glassAdopters = [
    'harmony/entry/src/main/ets/ui/SwipeRows.ets',
    'harmony/entry/src/main/ets/ui/AppFormRows.ets',
    'harmony/entry/src/main/ets/ui/StatusViews.ets',
    'harmony/entry/src/main/ets/features/hosts/HostDeviceCard.ets',
    'harmony/entry/src/main/ets/features/hosts/SshHostCard.ets',
    'harmony/entry/src/main/ets/features/hosts/DevicesTabView.ets',
    'harmony/entry/src/main/ets/features/hosts/MeTabView.ets',
    'harmony/entry/src/main/ets/features/home/DeviceSidebar.ets',
    'harmony/entry/src/main/ets/features/onboarding/OnboardingScreen.ets',
    'harmony/entry/src/main/ets/pages/Index.ets',
    'harmony/entry/src/main/ets/features/settings/AboutSettings.ets'
  ]
  for (const rel of glassAdopters) {
    const src = read(rel)
    assert.equal(
      src.includes('PodPilotGlassIcon') || src.includes('PodPilotBrandEmblem'),
      true,
      `${rel} must adopt PodPilotGlassIcon or PodPilotBrandEmblem`
    )
  }

  const tabCfgSrc = read('harmony/entry/src/main/ets/features/home/HomeTabConfig.ets')
  assert.equal(
    tabCfgSrc.includes("$r('app.media.tab_"),
    false,
    'HomeTabConfig must use unified sys.symbol icons instead of legacy app.media.tab_*'
  )

  const legacyHeroChecks = [
    'harmony/entry/src/main/ets/pages/Index.ets',
    'harmony/entry/src/main/ets/features/onboarding/OnboardingScreen.ets',
    'harmony/entry/src/main/ets/features/hosts/DevicesTabView.ets',
    'harmony/entry/src/main/ets/features/home/FeedTabView.ets',
    'harmony/entry/src/main/ets/features/home/AgentsTabView.ets',
    'harmony/entry/src/main/ets/features/home/BotsTabView.ets',
    'harmony/entry/src/main/ets/features/home/WorkspacesTabView.ets',
    'harmony/entry/src/main/ets/features/tasks/TasksScreen.ets'
  ]
  for (const rel of legacyHeroChecks) {
    const src = read(rel)
    assert.equal(
      src.includes("icon: $r('app.media.orca_"),
      false,
      `${rel} must not pass legacy app.media.orca_* icon to EmptyStateView`
    )
    assert.equal(
      src.includes("Image($r('app.media.orca_laptop'))") ||
        src.includes("Image($r('app.media.orca_bell'))"),
      false,
      `${rel} must not render legacy orca_laptop/orca_bell hero images`
    )
  }

  // 10. Post-refactor 5-protocol UI/UX consistency invariants.
  const protoMetaSrc = read('harmony/entry/src/main/ets/ui/AppProtocolMeta.ets')
  for (const kind of ["'orca'", "'herdr'", "'rex'", "'tmux'", "'ssh'"]) {
    assert.equal(protoMetaSrc.includes(kind), true, `AppProtocolMeta must define ${kind}`)
  }
  assert.equal(
    /(?:import|export)[\s\S]*?from\s+['"][^'"]*backends\//.test(protoMetaSrc),
    false,
    'AppProtocolMeta must stay pure in ui/'
  )

  const unifiedRowsSrc = read('harmony/entry/src/main/ets/features/home/UnifiedInboxRows.ets')
  assert.equal(unifiedRowsSrc.includes('@Param embedded: boolean'), true)
  const feedTabSrc = read('harmony/entry/src/main/ets/features/home/FeedTabView.ets')
  assert.equal(feedTabSrc.includes('embedded: true'), true)

  for (const rel of [
    'harmony/entry/src/main/ets/features/home/WorkspacesTabView.ets',
    'harmony/entry/src/main/ets/features/home/AgentsTabView.ets'
  ]) {
    assert.equal(
      read(rel).includes("t('settings.harmony.protocols.title')"),
      false,
      `${rel} must not reuse settings.harmony.protocols.title as section header`
    )
  }

  const sshPtySrc = read('harmony/entry/src/main/ets/features/ssh/SshPtyHostScreen.ets')
  assert.equal(sshPtySrc.includes('hideHeader: true'), true)

  const rexHostSrc = read('harmony/entry/src/main/ets/features/rex/RexHostScreen.ets')
  assert.equal(rexHostSrc.includes('EmptyStateView('), true)
  assert.equal(rexHostSrc.includes('containerWidthVp >= 720'), true)

  const homeScreenFinal = read('harmony/entry/src/main/ets/features/home/HomeScreen.ets')
  assert.equal(homeScreenFinal.includes('showPrimaryCreateAction:'), true)

  const dispatcherSrc = read('harmony/entry/src/main/ets/app/ProtocolHostDispatcher.ets')
  assert.equal(dispatcherSrc.includes('@Param disableInnerSplit: boolean'), true)
  assert.equal(
    (dispatcherSrc.match(/disableInnerSplit: this\.disableInnerSplit/g) || []).length >= 3,
    true,
    'ProtocolHostDispatcher must forward disableInnerSplit to Herdr, Rex, and tmux'
  )
  const indexSrc = read('harmony/entry/src/main/ets/pages/Index.ets')
  assert.equal(
    indexSrc.includes(
      'disableInnerSplit: !this.splitSidebarCollapsed && (this.isXlSplit() || (this.isSplitEligible() && this.navDepth > 0))'
    ),
    true,
    'Index.ets must disable inner split whenever outer Navigation is in Split mode (lg + xl)'
  )

  const tmuxHostSrc = read('harmony/entry/src/main/ets/features/tmux/TmuxHostScreen.ets')
  assert.equal(tmuxHostSrc.includes('containerWidthVp >= 720'), true)
  assert.equal(tmuxHostSrc.includes('EmptyStateView('), true)

  const sshPairSrc = read('harmony/entry/src/main/ets/features/ssh/SshPairScreen.ets')
  assert.equal(sshPairSrc.includes('resolveProtocolIconId'), true)

  const onboardingSrc = read('harmony/entry/src/main/ets/features/onboarding/OnboardingScreen.ets')
  assert.equal(onboardingSrc.includes('resolveProtocolVisualMeta'), true)
  assert.equal(onboardingSrc.includes('resolveProtocolIconId'), true)
}

console.log(
  'Unified shell removal, cross-backend projection, Feed bucketing, query filter, counts, and Settings IA invariants passed'
)
