import assert from 'node:assert/strict'
import {
  ALL_COMPOSER_TOOLBAR_ACTIONS,
  applyComposerToolbarToAllHosts,
  clearComposerToolbarHostOverride,
  DEFAULT_COMPOSER_TOOLBAR_CONFIG,
  defaultComposerToolbarConfig,
  defaultComposerToolbarHostMap,
  getComposerToolbarActionZone,
  moveComposerToolbarAction,
  normalizeComposerToolbarConfig,
  reorderComposerToolbarAction,
  resolveComposerToolbarForHost,
  resolveVisibleComposerToolbar,
  setComposerToolbarForHost
} from '../entry/src/main/ets/application/composer-toolbar-config.ts'

// 1. Default composer toolbar config and normalization (legacy command_mode safely ignored).
assert.equal(ALL_COMPOSER_TOOLBAR_ACTIONS.length, 5)
assert.deepEqual(DEFAULT_COMPOSER_TOOLBAR_CONFIG.textLeft, [
  'add',
  'terminal_link',
  'model',
  'effort'
])
assert.deepEqual(DEFAULT_COMPOSER_TOOLBAR_CONFIG.besideSend, ['voice'])
assert.deepEqual(DEFAULT_COMPOSER_TOOLBAR_CONFIG.hidden, [])

const normalized = normalizeComposerToolbarConfig({
  textLeft: ['add', 'command_mode', 'add', 'bogus'],
  besideSend: ['voice', 'add'],
  hidden: []
})
assert.deepEqual(normalized.textLeft, ['add'])
assert.deepEqual(normalized.besideSend, ['voice'])
assert.equal(normalized.hidden.includes('model'), true)
assert.equal(normalized.hidden.includes('effort'), true)
assert.equal(normalized.textLeft.includes('command_mode'), false)

// 2. Move, reorder, and zone lookup.
let cfg = defaultComposerToolbarConfig()
cfg = moveComposerToolbarAction(cfg, 'effort', 'hidden')
assert.equal(getComposerToolbarActionZone(cfg, 'effort'), 'hidden')
cfg = moveComposerToolbarAction(cfg, 'model', 'beside_send')
assert.equal(getComposerToolbarActionZone(cfg, 'model'), 'beside_send')
cfg = reorderComposerToolbarAction(cfg, 'model', -1)
assert.deepEqual(cfg.besideSend, ['model', 'voice'])

// 3. Per-host overrides and apply-to-all.
let map = defaultComposerToolbarHostMap()
map = setComposerToolbarForHost(map, cfg, 'herdr:h1')
assert.equal(
  getComposerToolbarActionZone(resolveComposerToolbarForHost(map, 'herdr:h1'), 'effort'),
  'hidden'
)
assert.equal(
  getComposerToolbarActionZone(resolveComposerToolbarForHost(map, 'orca:o1'), 'effort'),
  'text_left'
)
map = clearComposerToolbarHostOverride(map, 'herdr:h1')
assert.equal(
  getComposerToolbarActionZone(resolveComposerToolbarForHost(map, 'herdr:h1'), 'effort'),
  'text_left'
)
map = applyComposerToolbarToAllHosts(map, cfg)
assert.deepEqual(map.byHost, {})
assert.equal(
  getComposerToolbarActionZone(resolveComposerToolbarForHost(map, 'orca:o1'), 'effort'),
  'hidden'
)

// 4. Capability auto-hiding and collapsed priority.
const ptyVisible = resolveVisibleComposerToolbar(
  DEFAULT_COMPOSER_TOOLBAR_CONFIG,
  {
    canAdd: true,
    canTerminalLink: false,
    canModel: false,
    canEffort: false,
    canVoice: false
  },
  false
)
assert.deepEqual(ptyVisible.textLeft, ['add'])
assert.deepEqual(ptyVisible.besideSend, [])

const collapsedVisible = resolveVisibleComposerToolbar(
  DEFAULT_COMPOSER_TOOLBAR_CONFIG,
  {
    canAdd: true,
    canTerminalLink: true,
    canModel: true,
    canEffort: true,
    canVoice: true
  },
  true
)
assert.deepEqual(collapsedVisible.textLeft, ['add'])
assert.deepEqual(collapsedVisible.besideSend, ['voice'])

console.log('Composer toolbar customization and capability gating invariants passed')
