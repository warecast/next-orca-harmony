import assert from 'node:assert/strict'
import { existsSync, readFileSync } from 'node:fs'
import path from 'node:path'
import { mergeMultiBackendWidgetSummary } from '../entry/src/main/ets/application/multi-backend-widget-summary.ts'
import {
  countUnifiedAttention,
  filterUnifiedByQuery,
  filterUnifiedInbox,
  normalizeOrcaAttentionBucket,
  projectHerdrTerminalToUnified,
  sortUnifiedInbox,
  splitHerdrFeedBuckets
} from '../entry/src/main/ets/application/unified-inbox.ts'
import { parseHerdrTerminal } from '../entry/src/main/ets/backends/herdr/herdr-state.ts'
import {
  resolveTerminalThemeSelection,
  TERMINAL_COLOR_THEMES
} from '../entry/src/main/ets/features/terminal/terminal-color-themes.ts'
import {
  accentThemeIdForAppIcon,
  APP_ACCENT_THEMES,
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
    key: 'orca:f2',
    backend: 'orca',
    hostId: 'o1',
    hostName: 'DevBox',
    title: 'Refactor',
    subtitle: 'repo',
    preview: 'Running…',
    attention: 'working',
    blockedKind: '',
    activityAt: 400,
    isFinished: false,
    workspace: 'ws1',
    pane: 'p2',
    terminalAddress: '',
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

  // 4. Native Feed bucketing & query filtering.
  const buckets = splitHerdrFeedBuckets(sorted)
  assert.deepEqual(
    buckets.needsYou.map((item) => item.key),
    ['orca:f1', 'herdr:h1:t1']
  )
  assert.deepEqual(
    buckets.running.map((item) => item.key),
    ['orca:f2']
  )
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
  const idxOrca = menuBuild.indexOf('ROUTE_SETTINGS_ORCA')

  assert.ok(idxDevices !== -1, 'SettingsMenuSections must include ROUTE_SETTINGS_DEVICES')
  assert.ok(idxTerminal !== -1, 'SettingsMenuSections must include ROUTE_SETTINGS_TERMINAL')
  assert.ok(idxProtocols !== -1, 'SettingsMenuSections must include ROUTE_SETTINGS_PROTOCOLS')
  assert.ok(idxTailscale !== -1, 'SettingsMenuSections must include ROUTE_SETTINGS_TAILSCALE')
  assert.ok(idxAppearance !== -1, 'SettingsMenuSections must include ROUTE_SETTINGS_APPEARANCE')
  assert.ok(idxOrca !== -1, 'SettingsMenuSections must include ROUTE_SETTINGS_ORCA')

  assert.ok(
    idxTerminal < idxAppearance && idxProtocols < idxAppearance,
    'Terminal and Protocols must appear before Appearance'
  )
  assert.ok(
    idxTerminal < idxOrca && idxProtocols < idxOrca,
    'Terminal and Protocols must appear before Orca Desktop'
  )

  assert.equal(menuSrc.includes('ROUTE_SETTINGS_CHAT'), false)
  assert.equal(menuSrc.includes('ROUTE_SETTINGS_WORKSPACES'), false)
  assert.equal(menuSrc.includes('ROUTE_SETTINGS_USAGE'), false)
  assert.equal(menuBuild.includes('defaultAgentView'), false)

  assert.equal(orcaSrc.includes('defaultAgentView'), true)
  assert.equal(orcaSrc.includes('ROUTE_SETTINGS_CHAT'), true)
  assert.equal(orcaSrc.includes('ROUTE_SETTINGS_WORKSPACES'), true)
  assert.equal(orcaSrc.includes('ROUTE_SETTINGS_USAGE'), true)

  assert.equal(meTabSrc.includes('herdrStore'), true)
  assert.equal(meTabSrc.includes('tmuxStore'), true)
  assert.equal(terminalSrc.includes('if (this.store.hosts.length > 0)'), true)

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
  assert.equal(devicesSrc.includes('herdrStore.refreshAllHosts()'), true)
  assert.equal(devicesSrc.includes('tmuxStore.onNetworkAvailable()'), true)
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
  assert.equal(accentThemeIdForAppIcon('lagoon'), 'lagoon')
  assert.equal(accentThemeIdForAppIcon('aurora'), 'aurora')
  assert.equal(accentThemeIdForAppIcon('sunrise'), 'sunrise')
  assert.equal(accentThemeIdForAppIcon('graphite'), 'graphite')
  assert.equal(accentThemeIdForAppIcon('midnight'), 'midnight')
  assert.equal(accentThemeIdForAppIcon('daylight'), 'midnight')

  assert.equal(resolveAppAccentTokens('follow-icon', true, 'lagoon').accent, '#28E0B9')
  assert.equal(resolveAppAccentTokens('follow-icon', true, 'lagoon').gradientStart, '#00C6E0')
  assert.equal(resolveAppAccentTokens('follow-icon', false, 'sunrise').accent, '#DF3D52')
  assert.equal(resolveAppAccentTokens('midnight', false, 'lagoon').accent, '#3452E6')
  assert.equal(resolveAppAccentTokens('midnight', true, 'lagoon').accent, '#6E85FF')
  assert.equal(resolveAppAccentTokens('aurora', true, 'midnight').pageBg, '#130422')
  assert.equal(resolveAppAccentTokens('sunrise', true, 'midnight').pageBg, '#1A090D')

  const { readdirSync } = await import('node:fs')
  const banned = [
    "$r('app.color.orca_blue')",
    '$r("app.color.orca_blue")',
    "$r('app.color.orca_button_primary_bg')",
    '$r("app.color.orca_button_primary_bg")',
    "$r('app.color.orca_selected')",
    '$r("app.color.orca_selected")',
    "$r('app.color.orca_skill_token')",
    '$r("app.color.orca_skill_token")',
    "$r('app.color.orca_skill_token_bg')",
    '$r("app.color.orca_skill_token_bg")'
  ]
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

console.log(
  'Unified shell removal, cross-backend projection, Feed bucketing, query filter, counts, and Settings IA invariants passed'
)
