import assert from 'node:assert/strict'
import { existsSync, readFileSync } from 'node:fs'
import path from 'node:path'
import { maskSshFingerprint } from '../entry/src/main/ets/backends/core/ssh-host-config.ts'
import {
  HERDR_BACKEND_DESCRIPTOR,
  ORCA_BACKEND_DESCRIPTOR,
  REX_BACKEND_DESCRIPTOR,
  SSH_BACKEND_DESCRIPTOR,
  TMUX_BACKEND_DESCRIPTOR
} from '../entry/src/main/ets/backends/core/backend-types.ts'
import {
  resolveProtocolCapabilityLabels,
  resolveProtocolWireSummary
} from '../entry/src/main/ets/backends/core/protocol-compatibility-summary.ts'
import {
  ALL_CARD_META_FIELDS,
  applyCardMetaSlotsToAllHosts,
  assignCardMetaFieldSlot,
  assignCardMetaRowField,
  DEFAULT_CARD_META_ROWS,
  DEFAULT_CARD_META_SLOTS,
  defaultCardMetaHostSlots,
  defaultCardMetaSlotsV2,
  findCardMetaFieldLocation,
  getCardMetaFieldSlot,
  getCardMetaRows,
  migrateCardMetaSlotsToRows,
  moveCardMetaRowField,
  normalizeCardMetaHostSlots,
  normalizeCardMetaSlots,
  removeCardMetaRowField,
  resolveCardMetaRows,
  resolveCardMetaSlotsForHost,
  resolveCardMetaSlotTokens,
  setCardMetaSlotsForHost,
  stripAgentPrefixFromTitle
} from '../entry/src/main/ets/application/card-meta-slots.ts'
import {
  parseHerdrTerminal,
  projectHerdrTerminalToUnified
} from '../entry/src/main/ets/backends/herdr/herdr-state.ts'

const read = (rel) => readFileSync(path.resolve(rel), 'utf8')

// 1. Tablet split-pane single-tap back navigation invariants.
{
  const routesSrc = read('harmony/entry/src/main/ets/navigation/Routes.ets')
  const navSrc = read('harmony/entry/src/main/ets/navigation/AppNavigator.ets')
  const meTabSrc = read('harmony/entry/src/main/ets/features/hosts/MeTabView.ets')
  assert.equal(routesSrc.includes('replaceRoot?: boolean'), true)
  assert.equal(navSrc.includes('replaceRoot('), true)
  assert.equal(navSrc.includes('command.replaceRoot === true'), true)
  assert.equal(meTabSrc.includes('replaceRoot:'), true)
}

// 2. Configurable Left/Right card metadata slots behavior.
{
  assert.deepEqual(DEFAULT_CARD_META_SLOTS, {
    left: ['cwd', 'host'],
    right: ['status', 'pr']
  })
  assert.equal(ALL_CARD_META_FIELDS.length, 6)
  assert.deepEqual(normalizeCardMetaSlots(null), DEFAULT_CARD_META_SLOTS)
  assert.deepEqual(
    normalizeCardMetaSlots({ left: ['host', 'host', 'bogus'], right: ['pr', 'host'] }),
    { left: ['host'], right: ['pr'] }
  )
  const moved = assignCardMetaFieldSlot(DEFAULT_CARD_META_SLOTS, 'status', 'left')
  assert.equal(getCardMetaFieldSlot(moved, 'status'), 'left')
  const hidden = assignCardMetaFieldSlot(moved, 'host', 'hidden')
  assert.equal(getCardMetaFieldSlot(hidden, 'host'), 'hidden')
  const tokens = resolveCardMetaSlotTokens(DEFAULT_CARD_META_SLOTS, {
    host: 'Demo Box',
    cwd: '…/app',
    statusLabel: 'Working',
    statusState: 'working',
    worktree: 'main',
    diffCount: 0,
    pr: '142'
  })
  assert.deepEqual(
    tokens.left.map((item) => `${item.field}:${item.text}`),
    ['cwd:…/app', 'host:Demo Box']
  )
  assert.deepEqual(
    tokens.right.map((item) => `${item.field}:${item.text}`),
    ['status:Working', 'pr:#142']
  )

  // 2b. M1 3-row migration, row editing, per-host overrides, prefix strip, icon dedup, status styles, changes.
  assert.equal(DEFAULT_CARD_META_ROWS.length, 3)
  const migratedV1 = migrateCardMetaSlotsToRows({ left: ['cwd', 'host'], right: ['status', 'pr'] })
  assert.deepEqual(migratedV1.rows[0], { left: ['clean_title'], right: [] })
  assert.deepEqual(migratedV1.rows[1], { left: ['cwd', 'host'], right: ['status', 'pr'] })
  assert.deepEqual(migratedV1.rows[2], { left: [], right: [] })
  const migratedFromRaw = normalizeCardMetaHostSlots({ left: ['cwd'], right: ['pr'] })
  assert.deepEqual(migratedFromRaw.defaultConfig.rows[1], { left: ['cwd'], right: ['pr'] })
  assert.deepEqual(migratedFromRaw.byHost, {})

  let cfg3 = defaultCardMetaSlotsV2()
  cfg3 = assignCardMetaRowField(cfg3, 2, 'left', 'preset')
  assert.deepEqual(findCardMetaFieldLocation(cfg3, 'preset'), {
    rowIndex: 2,
    side: 'left',
    index: 0
  })
  cfg3 = assignCardMetaRowField(cfg3, 2, 'left', 'tag')
  cfg3 = moveCardMetaRowField(cfg3, 2, 'left', 'tag', -1)
  assert.deepEqual(getCardMetaRows(cfg3)[2].left, ['tag', 'preset'])
  cfg3 = removeCardMetaRowField(cfg3, 'preset')
  assert.equal(findCardMetaFieldLocation(cfg3, 'preset'), null)

  let hostMap = defaultCardMetaHostSlots()
  const hostCustom = assignCardMetaRowField(defaultCardMetaSlotsV2(), 2, 'right', 'backend')
  hostMap = setCardMetaSlotsForHost(hostMap, hostCustom, 'herdr:h1')
  assert.equal(
    findCardMetaFieldLocation(resolveCardMetaSlotsForHost(hostMap, 'herdr:h1'), 'backend')
      ?.rowIndex,
    2
  )
  assert.equal(
    findCardMetaFieldLocation(resolveCardMetaSlotsForHost(hostMap, 'orca:o1'), 'backend'),
    null
  )
  hostMap = applyCardMetaSlotsToAllHosts(hostMap, hostCustom)
  assert.deepEqual(hostMap.byHost, {})
  assert.equal(
    findCardMetaFieldLocation(resolveCardMetaSlotsForHost(hostMap, 'orca:o1'), 'backend')?.rowIndex,
    2
  )

  assert.equal(
    stripAgentPrefixFromTitle('Claude · Fix login redirect', 'claude'),
    'Fix login redirect'
  )
  assert.equal(stripAgentPrefixFromTitle('[Antigravity] Audit icons'), 'Audit icons')
  assert.equal(stripAgentPrefixFromTitle('Plain title'), 'Plain title')

  const dedupRows = resolveCardMetaRows(
    {
      left: [],
      right: [],
      rows: [
        { left: ['clean_title', 'agent'], right: ['host'] },
        { left: ['agent'], right: [] },
        { left: ['changes'], right: ['status', 'status_badge'] }
      ]
    },
    {
      terminalTitle: 'Claude · Refactor sync',
      agent: 'Claude',
      host: 'Dev Box',
      statusLabel: 'Done',
      statusState: 'completed',
      additions: 12,
      deletions: 4,
      avatarShowsAgentIcon: true
    }
  )
  assert.deepEqual(
    dedupRows[0].left.map((t) => t.field),
    ['clean_title'],
    'agent omitted when row has other fields and avatar identifies it'
  )
  assert.deepEqual(
    dedupRows[1].left.map((t) => t.field),
    ['agent'],
    'agent kept when alone in row'
  )
  assert.equal(dedupRows[2].left[0].kind, 'changes')
  assert.equal(dedupRows[2].left[0].text, '+12 -4')
  assert.equal(
    dedupRows[2].right[0].kind,
    'status_text',
    'status renders as status_text in 3-row mode'
  )
  assert.equal(dedupRows[2].right[1].kind, 'status', 'status_badge renders as capsule pill')
}

// 3. Backend projection populates agentType and cwd for icon & slot rendering.
{
  const herdrWithApp = parseHerdrTerminal({
    address: 't9',
    name: 'agent-run',
    cwd: '/work/podpilot',
    state: 'running',
    template: 'codex',
    status: { state: 'working', app: 'claude', msg: 'Checking diff' },
    status_ms: 999
  })
  assert.ok(herdrWithApp)
  const projectedWithApp = projectHerdrTerminalToUnified('h1', 'Dev Box', herdrWithApp)
  assert.equal(projectedWithApp.agentType, 'claude')
  assert.ok(projectedWithApp.cwd.includes('podpilot'))
}

// 4. Pure UI layer boundary and adoption across Feed, Agent, Bot, and Settings.
{
  const avatarSrc = read('harmony/entry/src/main/ets/ui/AgentStatusAvatar.ets')
  const slotRowSrc = read('harmony/entry/src/main/ets/ui/CardMetaSlotRow.ets')
  for (const [label, src] of [
    ['AgentStatusAvatar.ets', avatarSrc],
    ['CardMetaSlotRow.ets', slotRowSrc]
  ]) {
    assert.equal(
      /(?:import|export)[\s\S]*?from\s+['"][^'"]*(?:backends|mobile)\//.test(src),
      false,
      `${label} must stay pure in ui/`
    )
  }

  for (const rel of [
    'harmony/entry/src/main/ets/features/home/FeedActionCard.ets',
    'harmony/entry/src/main/ets/features/home/UnifiedInboxRows.ets',
    'harmony/entry/src/main/ets/features/home/AgentsTabView.ets',
    'harmony/entry/src/main/ets/features/bots/BotRowCard.ets',
    'harmony/entry/src/main/ets/features/settings/AppearanceSettings.ets'
  ]) {
    const src = read(rel)
    assert.equal(
      src.includes('AgentStatusAvatar') || src.includes('AgentStatusRingWrapper'),
      true,
      `${rel} must adopt AgentStatusAvatar or AgentStatusRingWrapper`
    )
    assert.equal(
      src.includes('CardMetaSlotRow') || src.includes('CardMetaRowsBlock'),
      true,
      `${rel} must adopt CardMetaSlotRow or CardMetaRowsBlock`
    )
  }

  // ArkUI V2 reactivity guard: CardMetaSlotRow must not pass reactive data to parameterized @Builder.
  assert.equal(
    /@Builder[\s\S]{0,80}\([^)\s][^)]*\)/.test(slotRowSrc),
    false,
    'CardMetaSlotRow.ets must not use parameterized @Builder (ArkUI V2 captures args by value)'
  )
  assert.equal(
    slotRowSrc.includes('@Computed'),
    true,
    'CardMetaSlotRow.ets must derive left/right tokens via @Computed'
  )

  // Status ring balance: crisp spinning ring (>= 2.0), subtle alert ring (>= 1.5), calm hairline idle/completed (>= 1.2).
  const ringWidthMatch = avatarSrc.match(/@Param\s+ringWidth:\s*number\s*=\s*([0-9.]+)/)
  assert.ok(ringWidthMatch && Number(ringWidthMatch[1]) >= 2, 'ringWidth default must be >= 2.0')
  const staticBorderMatch = avatarSrc.match(
    /width:\s*this\.liveState\(\)\s*===\s*'needs_you'\s*\|\|\s*this\.liveState\(\)\s*===\s*'error'\s*\?\s*([0-9.]+)\s*:\s*([0-9.]+)/
  )
  assert.ok(
    staticBorderMatch && Number(staticBorderMatch[1]) >= 1.5 && Number(staticBorderMatch[2]) >= 1.2,
    'non-spinning status rings must be >= 1.5 (alert) and >= 1.2 (calm hairline)'
  )
  assert.equal(
    avatarSrc.includes('this.avatarSize + 8'),
    true,
    'AgentStatusRingWrapper outerSize must reserve avatarSize + 8 spacing'
  )

  // 5. SSH fingerprint privacy masking
  assert.equal(maskSshFingerprint(''), '')
  assert.equal(
    maskSshFingerprint('SHA256:abcdefghijklmnopqrstuvwxyz1234567890'),
    'SHA256:abcd••••••••7890'
  )
  assert.equal(maskSshFingerprint('SHA256:abcd'), 'SHA256:••••')
  assert.equal(maskSshFingerprint('SHA256:abcdefgh'), 'SHA256:ab••••gh')

  // 6. Protocol & Tailscale canonical monochrome fill-only SVGs
  const mediaRoot = 'harmony/entry/src/main/resources/base/media'
  for (const svgName of [
    'ic_pp_proto_orca.svg',
    'ic_pp_proto_herdr.svg',
    'ic_pp_proto_rex.svg',
    'ic_pp_proto_tmux.svg',
    'ic_pp_proto_ssh.svg',
    'ic_pp_proto_tailscale.svg'
  ]) {
    const svgPath = path.resolve(`${mediaRoot}/${svgName}`)
    assert.equal(existsSync(svgPath), true, `${svgName} must exist`)
    const svgText = readFileSync(svgPath, 'utf8')
    assert.equal(svgText.includes('fill="#000000"'), true, `${svgName} must use fill="#000000"`)
    assert.equal(svgText.includes('stroke='), false, `${svgName} must avoid stroke-only paths`)
  }
  const tsSvg = read(`${mediaRoot}/ic_pp_proto_tailscale.svg`)
  const tsDots = tsSvg.match(/M\s*[0-9.]+\s+[0-9.]+\s*a\s*[0-9.]+\s+[0-9.]+/g) || []
  assert.equal(tsDots.length, 9, 'Tailscale SVG must contain 9 dots')

  // 7. ProtocolsSettings routes consistently; ProtocolDetailSettings & level-3 cards mask fingerprints
  const protocolsSrc = read('harmony/entry/src/main/ets/features/settings/ProtocolsSettings.ets')
  assert.equal(protocolsSrc.includes('onOpenProtocolDetail'), true)
  assert.equal(protocolsSrc.includes('ProtocolSshKeyRow'), false)
  const protocolDetailSrc = read(
    'harmony/entry/src/main/ets/features/settings/ProtocolDetailSettings.ets'
  )
  assert.equal(protocolDetailSrc.includes('maskSshFingerprint'), true)
  assert.equal(protocolDetailSrc.includes('ProtocolSshKeyRow'), true)
  assert.equal(protocolDetailSrc.includes('ProtocolCompatibilityRow'), true)
  assert.equal(protocolDetailSrc.includes('resolveProtocolWireSummary'), true)
  assert.equal(protocolDetailSrc.includes('aboutToDisappear'), true)
  for (const rel of [
    'harmony/entry/src/main/ets/features/ssh/SshPairScreen.ets',
    'harmony/entry/src/main/ets/features/hosts/SshHostCard.ets',
    'harmony/entry/src/main/ets/features/hosts/HostDeviceCard.ets'
  ]) {
    const src = read(rel)
    assert.equal(src.includes('maskSshFingerprint'), true, `${rel} must mask fingerprints`)
    assert.equal(
      src.includes('fingerprintRevealed'),
      true,
      `${rel} must support reveal toggle for fingerprints`
    )
  }

  // 8. Protocol compatibility summary mapping accuracy
  assert.equal(resolveProtocolWireSummary('orca'), 'E2EE WS · Orca RPC')
  assert.equal(resolveProtocolWireSummary('herdr'), 'SSH · OpenRPC (hc framed)')
  assert.equal(resolveProtocolWireSummary('rex'), 'SSH · rex.control.v1 + terminal.v1')
  assert.equal(resolveProtocolWireSummary('tmux'), 'SSH · tmux -C control mode')
  assert.equal(resolveProtocolWireSummary('ssh'), 'SSH · interactive PTY')
  assert.equal(resolveProtocolWireSummary('unknown'), 'Custom protocol')
  const orcaZhCaps = resolveProtocolCapabilityLabels(ORCA_BACKEND_DESCRIPTOR.capabilities, true)
  assert.equal(orcaZhCaps.includes('结构化对话'), true)
  assert.equal(orcaZhCaps.includes('快捷审批'), true)
  assert.equal(orcaZhCaps.includes('离线推送'), true)
  const herdrZhCaps = resolveProtocolCapabilityLabels(HERDR_BACKEND_DESCRIPTOR.capabilities, true)
  assert.equal(herdrZhCaps.includes('终端'), true)
  assert.equal(herdrZhCaps.includes('Agent 状态'), true)
  assert.equal(herdrZhCaps.includes('OSC 7501'), true)
  const rexZhCaps = resolveProtocolCapabilityLabels(REX_BACKEND_DESCRIPTOR.capabilities, true)
  assert.equal(rexZhCaps.includes('窗格拓扑'), true)
  assert.equal(rexZhCaps.includes('OSC 7501'), true)
  const tmuxEnCaps = resolveProtocolCapabilityLabels(TMUX_BACKEND_DESCRIPTOR.capabilities, false)
  assert.equal(tmuxEnCaps.includes('Panes'), true)
  assert.equal(tmuxEnCaps.includes('Terminal'), true)
  const sshEnCaps = resolveProtocolCapabilityLabels(SSH_BACKEND_DESCRIPTOR.capabilities, false)
  assert.equal(sshEnCaps.includes('Terminal'), true)
  assert.equal(sshEnCaps.includes('OSC 7501'), true)

  const appearanceIa = read('harmony/entry/src/main/ets/features/settings/AppearanceSettings.ets')
  for (const sym of [
    'ROUTE_SETTINGS_APPEARANCE_THEME',
    'ROUTE_SETTINGS_APPEARANCE_TEXT',
    'ROUTE_SETTINGS_APPEARANCE_CARD_META',
    'ROUTE_SETTINGS_APPEARANCE_LANGUAGE',
    'export struct AppearanceThemeSettings',
    'export struct AppearanceTextSettings',
    'export struct AppearanceCardMetaSettings',
    'export struct AppearanceLanguageSettings'
  ]) {
    assert.equal(appearanceIa.includes(sym), true, `AppearanceSettings.ets must contain ${sym}`)
  }
  const terminalIa = read('harmony/entry/src/main/ets/features/settings/TerminalSettings.ets')
  for (const sym of [
    'ROUTE_SETTINGS_TERMINAL_THEME',
    'ROUTE_SETTINGS_TERMINAL_KEYS',
    'export struct TerminalThemeSettings',
    'export struct TerminalKeysSettings'
  ]) {
    assert.equal(terminalIa.includes(sym), true, `TerminalSettings.ets must contain ${sym}`)
  }
}

console.log('Card meta slots and tablet split-pane single-tap back invariants passed')
