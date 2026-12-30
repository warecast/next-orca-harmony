import { strict as assert } from 'node:assert'
import {
  DEFAULT_REORDERABLE_TAB_IDS,
  LOCKED_HOME_TAB_ID,
  canonicalTabForSlotIndex,
  isDefaultHomeTabOrder,
  isHideableHomeTab,
  moveHomeTab,
  normalizeHomeTabOrder,
  orderedHomeTabIds,
  resolveEffectiveHiddenHomeTabs,
  resolveVisibleHomeTabIds,
  slotIndexForCanonicalTab
} from '../entry/src/main/ets/features/home/home-tab-order.ts'

{
  assert.deepEqual(normalizeHomeTabOrder(undefined), [...DEFAULT_REORDERABLE_TAB_IDS])
  assert.deepEqual(DEFAULT_REORDERABLE_TAB_IDS, ['agents', 'workspaces', 'bots', 'usage', 'me'])
  assert.deepEqual(normalizeHomeTabOrder(['usage', 'feed', 'bogus', 'usage', 'me']), [
    'usage',
    'me',
    'agents',
    'workspaces',
    'bots'
  ])
  assert.equal(orderedHomeTabIds(['me', 'usage'])[0], LOCKED_HOME_TAB_ID)
  assert.deepEqual(orderedHomeTabIds(['me', 'usage']), [
    'feed',
    'me',
    'usage',
    'agents',
    'workspaces',
    'bots'
  ])
  assert.equal(isDefaultHomeTabOrder([]), true)
  assert.equal(isDefaultHomeTabOrder(['agents', 'workspaces', 'bots', 'usage', 'me']), true)
  assert.equal(isDefaultHomeTabOrder(['bots', 'agents', 'workspaces', 'usage', 'me']), false)

  const moved = moveHomeTab(['agents', 'workspaces', 'bots', 'usage', 'me'], 'usage', -1)
  assert.deepEqual(moved, ['agents', 'workspaces', 'usage', 'bots', 'me'])
  assert.deepEqual(moveHomeTab(moved, 'agents', -1), moved)
  assert.deepEqual(moveHomeTab(moved, 'me', 1), moved)

  for (let canonical = 0; canonical < 6; canonical++) {
    const slot = slotIndexForCanonicalTab(moved, canonical)
    assert.equal(canonicalTabForSlotIndex(moved, slot), canonical)
  }
  assert.equal(slotIndexForCanonicalTab(moved, 0), 0)
  assert.equal(slotIndexForCanonicalTab(moved, 3), 3)
  assert.equal(slotIndexForCanonicalTab(moved, 1), 4)
  assert.equal(slotIndexForCanonicalTab(moved, 5), 2)

  // Adaptive visibility & explicit overrides
  assert.equal(isHideableHomeTab('feed'), false)
  assert.equal(isHideableHomeTab('me'), false)
  assert.equal(isHideableHomeTab('bots'), true)
  assert.equal(isHideableHomeTab('workspaces'), true)
  assert.equal(isHideableHomeTab('usage'), true)

  assert.deepEqual(resolveEffectiveHiddenHomeTabs(null, 1, 1), ['usage'])
  assert.deepEqual(resolveEffectiveHiddenHomeTabs(null, 0, 1), ['bots', 'usage'])
  assert.deepEqual(resolveEffectiveHiddenHomeTabs(['bots'], 1, 1), ['bots'])

  const dualVisible = resolveVisibleHomeTabIds(undefined, null, 1, 1)
  assert.deepEqual(dualVisible, ['feed', 'agents', 'workspaces', 'bots', 'me'])
  assert.equal(slotIndexForCanonicalTab(undefined, 2, dualVisible), 1)
  assert.equal(slotIndexForCanonicalTab(undefined, 5, dualVisible), 2)
  assert.equal(slotIndexForCanonicalTab(undefined, 1, dualVisible), 3)
  assert.equal(slotIndexForCanonicalTab(undefined, 4, dualVisible), 4)
  assert.equal(canonicalTabForSlotIndex(undefined, 2, dualVisible), 5)

  const herdrOnlyVisible = resolveVisibleHomeTabIds(undefined, null, 0, 2)
  assert.deepEqual(herdrOnlyVisible, ['feed', 'agents', 'workspaces', 'me'])
  assert.equal(canonicalTabForSlotIndex(undefined, 3, herdrOnlyVisible), 4)
}

console.log('Wave 2A home tab order invariants passed')
