import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import path from 'node:path'
import {
  ALL_CARD_META_FIELDS,
  assignCardMetaFieldSlot,
  DEFAULT_CARD_META_SLOTS,
  getCardMetaFieldSlot,
  normalizeCardMetaSlots,
  resolveCardMetaSlotTokens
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
    assert.equal(src.includes('CardMetaSlotRow'), true, `${rel} must adopt CardMetaSlotRow`)
  }
}

console.log('Card meta slots and tablet split-pane single-tap back invariants passed')
