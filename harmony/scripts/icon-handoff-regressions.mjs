import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import path from 'node:path'
import { computeHomeTabBarBudget } from '../entry/src/main/ets/features/home/home-tab-bar-budget.ts'
import {
  AGENT_DARK_PLATE_HEX,
  AGENT_LIGHT_PLATE_HEX,
  buildNotificationAvatarCacheKey,
  canTintAgentCompactOnPrimary,
  normalizeNotificationMascotKey,
  resolveAgentCardPlateBg,
  resolveAgentIconPolicy,
  resolveAgentMarkStyle,
  resolveCanonicalAgentKey,
  resolveNotificationAgentSurface,
  shouldHideAgentCompactMark
} from '../entry/src/main/ets/mobile/agent-icon-surface.ts'
import {
  resolveAgentMailIconKind,
  resolveAssistantSenderIconKind
} from '../entry/src/main/ets/features/session/chat-sender-identity.ts'

const read = (rel) => readFileSync(path.resolve(rel), 'utf8')

// 1. Narrow split-pane & floating-window bottom tab bar budget.
{
  const widths = [260, 280, 304, 320, 360, 400, 440, 720, 960]
  const tabCounts = [3, 4, 5, 6]
  for (const width of widths) {
    for (const tabCount of tabCounts) {
      const budget = computeHomeTabBarBudget(width, tabCount)
      assert.equal(budget.iconSizeVp, 20)
      assert.equal(budget.pillHeightVp, 28)
      assert.equal(budget.badgeHeightVp, 30)
      assert.equal(budget.selectedScale, 1.08)
      assert.equal(budget.tabItemHeightVp, 52)
      assert.ok(
        budget.pillWidthVp >= 34 && budget.pillWidthVp <= 46,
        `pillWidth out of range for ${width}vp/${tabCount} tabs: ${budget.pillWidthVp}`
      )
      assert.ok(
        budget.badgeWidthVp >= budget.pillWidthVp && budget.badgeWidthVp <= 56,
        `badgeWidth out of range for ${width}vp/${tabCount} tabs: ${budget.badgeWidthVp}`
      )
      assert.ok(
        budget.badgeWidthVp <= Math.floor(budget.estimatedSlotWidthVp),
        `badgeWidth (${budget.badgeWidthVp}) overflows slot (${budget.estimatedSlotWidthVp}) at ${width}vp/${tabCount} tabs`
      )
    }
  }

  // Regular phone & tablet widths keep exact 46vp pill and 56vp badge.
  for (const [w, n] of [
    [360, 5],
    [400, 5],
    [440, 6],
    [720, 5],
    [960, 6]
  ]) {
    const budget = computeHomeTabBarBudget(w, n)
    assert.equal(budget.pillWidthVp, 46, `expected regular pill at ${w}vp/${n} tabs`)
    assert.equal(budget.badgeWidthVp, 56, `expected regular badge at ${w}vp/${n} tabs`)
  }

  // Narrow split view clamps below fixed 56/46 while fitting icon * 1.08.
  const narrow280x6 = computeHomeTabBarBudget(280, 6)
  assert.ok(narrow280x6.pillWidthVp < 46)
  assert.ok(narrow280x6.badgeWidthVp < 56)
  assert.ok(narrow280x6.pillWidthVp >= Math.ceil(20 * 1.08))

  // Prove-It-Fails: fixed 56vp badge / 46vp pill overflows 280vp with 6 tabs.
  const fixedOverflowsSlot = (barWidth, tabs, badgeWidth, pillWidth) =>
    badgeWidth > Math.floor(barWidth / tabs) || pillWidth > Math.floor(barWidth / tabs)
  assert.equal(fixedOverflowsSlot(256, 6, 56, 46), true)
  assert.equal(
    fixedOverflowsSlot(
      narrow280x6.effectiveBarWidthVp,
      6,
      narrow280x6.badgeWidthVp,
      narrow280x6.pillWidthVp
    ),
    false
  )

  // Static check: HomeScreen preserves literals for external navigation audit + applies maxWidth clamp.
  const homeScreen = read('harmony/entry/src/main/ets/features/home/HomeScreen.ets')
  assert.ok(homeScreen.includes('computeHomeTabBarBudget('))
  assert.ok(homeScreen.includes('.width(46)'))
  assert.ok(homeScreen.includes('.height(28)'))
  assert.ok(homeScreen.includes('.width(56)'))
  assert.ok(homeScreen.includes('.height(30)'))
  assert.ok(homeScreen.includes('.constraintSize({ maxWidth: this.tabBarBudget().pillWidthVp })'))
  assert.ok(homeScreen.includes('.constraintSize({ maxWidth: this.tabBarBudget().badgeWidthVp })'))
}

// 2. Notification backing surface, cache separation, mascot normalization, and card plates.
{
  // Theme-adaptive monochrome Codex pairs dark resource with dark surface, light resource with light surface.
  assert.equal(resolveNotificationAgentSurface('codex', true, true).bgHex, AGENT_DARK_PLATE_HEX)
  assert.equal(resolveNotificationAgentSurface('codex', true, false).bgHex, AGENT_LIGHT_PLATE_HEX)
  assert.equal(resolveNotificationAgentSurface('openai', true, true).bgHex, AGENT_DARK_PLATE_HEX)
  assert.equal(resolveNotificationAgentSurface('openai', true, false).bgHex, AGENT_LIGHT_PLATE_HEX)

  // Light-ink Reasonix always uses dark surface; dark-ink Kilo always uses light surface.
  assert.equal(resolveNotificationAgentSurface('reasonix', true, true).bgHex, AGENT_DARK_PLATE_HEX)
  assert.equal(resolveNotificationAgentSurface('reasonix', true, false).bgHex, AGENT_DARK_PLATE_HEX)
  assert.equal(resolveNotificationAgentSurface('kilo', true, true).bgHex, AGENT_LIGHT_PLATE_HEX)
  assert.equal(resolveNotificationAgentSurface('kilo', true, false).bgHex, AGENT_LIGHT_PLATE_HEX)

  // Fallback ic_pp_agent_working.svg is pure black -> always light surface even in Dark mode.
  assert.equal(
    resolveNotificationAgentSurface('unknown-agent', false, true).bgHex,
    AGENT_LIGHT_PLATE_HEX
  )
  assert.equal(
    resolveNotificationAgentSurface('reasonix', false, true).bgHex,
    AGENT_LIGHT_PLATE_HEX
  )
  assert.equal(resolveNotificationAgentSurface('codex', false, true).bgHex, AGENT_LIGHT_PLATE_HEX)

  // Cache keys separate Dark vs Light for cold start, hit, and bidirectional toggle.
  const codexLight = buildNotificationAvatarCacheKey({ kind: 'agent', agentType: 'Codex' }, false)
  const codexDark = buildNotificationAvatarCacheKey({ kind: 'agent', agentType: 'codex' }, true)
  const codexLightAgain = buildNotificationAvatarCacheKey(
    { kind: 'agent', agentType: 'codex' },
    false
  )
  assert.notEqual(codexLight, codexDark)
  assert.equal(codexLight, codexLightAgain)

  // Mascot normalization accepts A1, a1, mascot:A1, mascot:a1 identically.
  assert.equal(normalizeNotificationMascotKey('A1'), 'A1')
  assert.equal(normalizeNotificationMascotKey('a1'), 'A1')
  assert.equal(normalizeNotificationMascotKey('mascot:A1'), 'A1')
  assert.equal(normalizeNotificationMascotKey('mascot:a1'), 'A1')
  assert.equal(normalizeNotificationMascotKey(''), '')
  assert.equal(
    buildNotificationAvatarCacheKey({ kind: 'bot', mascot: 'a1', avatarColor: '#2563EB' }, false),
    buildNotificationAvatarCacheKey(
      { kind: 'bot', mascot: 'mascot:A1', avatarColor: '#2563eb' },
      true
    )
  )

  // R1 Tablet Icons: trial brands never add extra plates, tinting, or rounded clipping.
  const trialKeys = [
    'amp',
    'antigravity',
    'claude',
    'claude-agent-teams',
    'claude-code',
    'claudecode',
    'cline',
    'codebuddy',
    'codex',
    'codex-cli',
    'command-code',
    'copilot',
    'cursor',
    'cursor-agent',
    'deepseek',
    'devin',
    'gemini',
    'gemini-cli',
    'github-copilot',
    'goose',
    'grok',
    'hermes',
    'kilo',
    'kimi',
    'kiro',
    'minimax',
    'muse',
    'openai',
    'openclaw',
    'opencode',
    'opencode-cli',
    'opencode-go',
    'opencode2',
    'pi',
    'qoder',
    'qoder-cn',
    'trae',
    'windsurf',
    'zcode'
  ]
  assert.equal(trialKeys.length, 39)
  for (const agent of trialKeys) {
    assert.equal(resolveAgentIconPolicy(agent), 'trial', `${agent} policy`)
    assert.equal(resolveAgentMarkStyle(agent), 'unframed', `${agent} markStyle`)
    for (const dark of [false, true]) {
      assert.equal(resolveAgentCardPlateBg(agent, dark), '', `${agent} must not add a plate`)
    }
  }
  assert.equal(resolveCanonicalAgentKey('agy'), 'antigravity')
  assert.equal(resolveCanonicalAgentKey('opencode-2'), 'opencode2')
  assert.equal(resolveCanonicalAgentKey('OpenCode CLI'), 'opencode-cli')
  assert.equal(resolveCanonicalAgentKey('qoder-cn'), 'qoder-cn')
  assert.equal(resolveCanonicalAgentKey('codex-cli'), 'codex-cli')
  assert.equal(resolveCanonicalAgentKey('openai'), 'openai')

  // Keep keys preserve original backing plate policy; generic keys stay unmapped.
  assert.equal(resolveAgentIconPolicy('reasonix'), 'keep')
  assert.equal(resolveAgentCardPlateBg('reasonix', false), AGENT_DARK_PLATE_HEX)
  assert.equal(resolveAgentCardPlateBg('reasonix', true), '')
  assert.equal(resolveAgentIconPolicy('codebuff'), 'keep')
  assert.equal(resolveAgentCardPlateBg('codebuff', true), AGENT_LIGHT_PLATE_HEX)
  assert.equal(resolveAgentCardPlateBg('codebuff', false), '')
  for (const keepUnchanged of ['dsh', 'dsb', 'droid', 'openclaude', 'mimo-code', 'qwen-code']) {
    assert.equal(resolveAgentIconPolicy(keepUnchanged), 'keep', keepUnchanged)
    assert.equal(resolveAgentMarkStyle(keepUnchanged), 'default', keepUnchanged)
  }
  for (const genericKey of ['aider', 'omp', 'qwen', 'unknown-tool', '']) {
    assert.equal(resolveAgentIconPolicy(genericKey), 'generic', genericKey)
    assert.equal(resolveAgentMarkStyle(genericKey), 'default', genericKey)
  }

  // On-primary tinting and OpenCode 4:5 hiding guardrails.
  assert.equal(canTintAgentCompactOnPrimary('codex'), true)
  assert.equal(canTintAgentCompactOnPrimary('openai'), true)
  assert.equal(canTintAgentCompactOnPrimary('claude-code'), true)
  assert.equal(canTintAgentCompactOnPrimary('opencode'), false)
  assert.equal(canTintAgentCompactOnPrimary('qoder'), false)
  assert.equal(canTintAgentCompactOnPrimary('hermes'), false)
  assert.equal(canTintAgentCompactOnPrimary('openclaw'), false)
  assert.equal(canTintAgentCompactOnPrimary('reasonix'), false)
  assert.equal(shouldHideAgentCompactMark('opencode', 16, true), true)
  assert.equal(shouldHideAgentCompactMark('opencode', 12, false), true)
  assert.equal(shouldHideAgentCompactMark('opencode', 16, false), false)
  assert.equal(shouldHideAgentCompactMark('opencode-2', 20, true), true)
  assert.equal(shouldHideAgentCompactMark('codex', 16, true), false)

  // Legacy theme-adaptive notification marks still pair surface with Dark/Light mode.
  for (const agent of [
    'opencode',
    'opencode2',
    'opencode-go',
    'OpenCode CLI',
    'zcode',
    'codex',
    'openai',
    'codex-cli',
    'antigravity'
  ]) {
    for (const dark of [false, true]) {
      assert.equal(
        resolveNotificationAgentSurface(agent, true, dark).tone,
        dark ? 'dark' : 'light',
        `${agent} notification surface`
      )
    }
  }

  // Static check: generated agent-icons.ets keeps compact, avatar, and notification maps distinct.
  const agentIconsSrc = read('harmony/entry/src/main/ets/mobile/agent-icons.ets')
  assert.ok(agentIconsSrc.includes("'codex': $r('app.media.agent_mark_codex')"))
  assert.ok(agentIconsSrc.includes("'codex': $r('app.media.agent_avatar_codex')"))
  assert.ok(agentIconsSrc.includes("'openai': $r('app.media.agent_mark_openai')"))
  assert.ok(agentIconsSrc.includes("'antigravity': $r('app.media.agent_mark_antigravity')"))
  assert.ok(agentIconsSrc.includes("'antigravity': $r('app.media.agent_avatar_antigravity')"))
  assert.ok(agentIconsSrc.includes('export function resolveAgentNotificationIcon('))
  assert.ok(
    agentIconsSrc.includes("agy: 'antigravity'") || agentIconsSrc.includes("'agy': 'antigravity'")
  )
  assert.ok(agentIconsSrc.includes("'opencode-2': 'opencode2'"))

  // Unknown protocol never silently maps to proto_ssh.
  const registrySrc = read('harmony/entry/src/main/ets/ui/icons/AppIconRegistry.ets')
  assert.ok(registrySrc.includes('export function resolveKnownProtocolIconId('))
  const protocolMetaSrc = read('harmony/entry/src/main/ets/ui/AppProtocolMeta.ets')
  assert.ok(protocolMetaSrc.includes("$r('sys.symbol.connection')"))
  const inboxSrc = read('harmony/entry/src/main/ets/features/home/UnifiedInboxRows.ets')
  assert.ok(inboxSrc.includes('resolveKnownProtocolIconId('))
  assert.ok(inboxSrc.includes('allowFallbackGlass: false'))

  // Pure UI layer boundary check on AgentStatusAvatar.ets.
  const avatarSrc = read('harmony/entry/src/main/ets/ui/AgentStatusAvatar.ets')
  assert.equal(
    /(?:import|export)[\s\S]*?from\s+['"][^'"]*(?:backends|mobile)\//.test(avatarSrc),
    false,
    'AgentStatusAvatar.ets must not import mobile/ or backends/'
  )
  assert.ok(avatarSrc.includes('agentSurfaceBg'))

  // Composer uses resourceManager colorMode + normalized mascot + dark-aware cache key.
  const composerSrc = read(
    'harmony/entry/src/main/ets/notifications/notification-avatar-composer.ets'
  )
  assert.ok(composerSrc.includes('buildNotificationAvatarCacheKey'))
  assert.ok(composerSrc.includes('normalizeNotificationMascotKey'))
  assert.ok(composerSrc.includes('resolveNotificationAgentSurface'))
  assert.ok(composerSrc.includes('ColorMode.DARK'))
}

// 3. Chat sender identity resolution (unknown non-Bot Agent vs Bot).
{
  // History / streaming / tool-run assistant header.
  assert.equal(resolveAssistantSenderIconKind(true, false, false, false), 'bot_avatar')
  assert.equal(resolveAssistantSenderIconKind(false, true, false, false), 'bot_fallback')
  assert.equal(resolveAssistantSenderIconKind(false, false, true, false), 'agent_brand')
  assert.equal(resolveAssistantSenderIconKind(false, false, false, true), 'subagent')
  assert.equal(resolveAssistantSenderIconKind(false, false, false, false), 'agent_working')

  // Agent mail / handoff row.
  assert.equal(resolveAgentMailIconKind(true, false, true, false), 'bot_avatar')
  assert.equal(resolveAgentMailIconKind(false, true, false, false), 'handoff')
  assert.equal(resolveAgentMailIconKind(false, false, false, true), 'agent_brand')
  assert.equal(resolveAgentMailIconKind(false, false, true, false), 'bot_fallback')
  assert.equal(resolveAgentMailIconKind(false, false, false, false), 'agent_working')

  // Static checks on ChatTimelineRows.ets and chat-transcript.ets.
  const timelineSrc = read('harmony/entry/src/main/ets/features/session/ChatTimelineRows.ets')
  assert.ok(timelineSrc.includes('resolveAssistantSenderIconKind('))
  assert.ok(timelineSrc.includes('resolveAgentMailIconKind('))
  assert.ok(timelineSrc.includes("iconId: 'agent_working'"))
  assert.ok(timelineSrc.includes('AgentBrandIcon('))

  const transcriptSrc = read(
    'harmony/entry/src/main/ets/backends/orca/services/chat-transcript.ets'
  )
  assert.ok(
    transcriptSrc.includes(
      "isBot: from['bot'] === true || botIdVal.length > 0 || field === 'botName'"
    ),
    'extractAgentSender single-object fallback must preserve isBot'
  )
}

// 4. Demo showcase datasets cover R1 icon categories and stay compliant.
{
  const demoDataSrc = read('harmony/entry/src/main/ets/state/demo-showcase-data.ets')
  const herdrDemoSrc = read('harmony/entry/src/main/ets/backends/herdr/herdr-demo-showcase.ets')

  for (const requiredId of ['DEMO_HOST_MAC_ID', 'DEMO_HOST_LINUX_ID', 'podpilot-core']) {
    assert.ok(demoDataSrc.includes(requiredId), `demo-showcase-data.ets must keep ${requiredId}`)
  }
  assert.ok(
    demoDataSrc.includes('claude: {') && demoDataSrc.includes('codex: {'),
    'demo-showcase-data.ets must keep claude and codex usage snapshot sections'
  )
  for (const brand of ['claude-code', 'codex', 'antigravity', 'opencode']) {
    assert.ok(demoDataSrc.includes(`'${brand}'`), `demo-showcase-data.ets must showcase ${brand}`)
    assert.equal(resolveAgentIconPolicy(brand), 'trial', `${brand} must resolve to R1 trial policy`)
  }
  for (const model of ['antigravity-pro', 'opencode-zen']) {
    assert.ok(
      demoDataSrc.includes(`'${model}'`),
      `demo-showcase-data.ets session options must include ${model}`
    )
  }

  assert.ok(herdrDemoSrc.includes('Herdr Dev Box'))
  for (const agent of ['gemini-cli', 'zcode', 'aider', 'shell']) {
    assert.ok(
      herdrDemoSrc.includes(`template: '${agent}'`) && herdrDemoSrc.includes(`app: '${agent}'`),
      `herdr-demo-showcase.ets must showcase ${agent}`
    )
  }
  assert.ok(herdrDemoSrc.includes('dev-box/aider-refactor'))
  assert.equal(resolveAgentIconPolicy('gemini-cli'), 'trial')
  assert.equal(resolveAgentIconPolicy('zcode'), 'trial')
  assert.equal(resolveAgentIconPolicy('aider'), 'generic')

  for (const [label, src] of [
    ['demo-showcase-data.ets', demoDataSrc],
    ['herdr-demo-showcase.ets', herdrDemoSrc]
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
}

console.log(
  'Icon handoff regressions (narrow tab bar budget, notification/brand surfaces & cache, chat sender identity, demo showcase R1 coverage) passed'
)
