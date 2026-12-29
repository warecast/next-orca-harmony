import { strict as assert } from 'node:assert'
import {
  DEFAULT_REORDERABLE_TAB_IDS,
  LOCKED_HOME_TAB_ID,
  canonicalTabForSlotIndex,
  isDefaultHomeTabOrder,
  moveHomeTab,
  normalizeHomeTabOrder,
  orderedHomeTabIds,
  slotIndexForCanonicalTab
} from '../entry/src/main/ets/features/home/home-tab-order.ts'

{
  assert.deepEqual(normalizeHomeTabOrder(undefined), [...DEFAULT_REORDERABLE_TAB_IDS])
  assert.deepEqual(normalizeHomeTabOrder(['usage', 'feed', 'bogus', 'usage', 'me']), [
    'usage',
    'me',
    'bots',
    'agents'
  ])
  assert.equal(orderedHomeTabIds(['me', 'usage'])[0], LOCKED_HOME_TAB_ID)
  assert.deepEqual(orderedHomeTabIds(['me', 'usage']), ['feed', 'me', 'usage', 'bots', 'agents'])
  assert.equal(isDefaultHomeTabOrder([]), true)
  assert.equal(isDefaultHomeTabOrder(['bots', 'agents', 'usage', 'me']), true)
  assert.equal(isDefaultHomeTabOrder(['agents', 'bots', 'usage', 'me']), false)

  const moved = moveHomeTab(['bots', 'agents', 'usage', 'me'], 'usage', -1)
  assert.deepEqual(moved, ['bots', 'usage', 'agents', 'me'])
  assert.deepEqual(moveHomeTab(moved, 'bots', -1), moved)
  assert.deepEqual(moveHomeTab(moved, 'me', 1), moved)

  for (let canonical = 0; canonical < 5; canonical++) {
    const slot = slotIndexForCanonicalTab(moved, canonical)
    assert.equal(canonicalTabForSlotIndex(moved, slot), canonical)
  }
  assert.equal(slotIndexForCanonicalTab(moved, 0), 0)
  assert.equal(slotIndexForCanonicalTab(moved, 3), 2)
  assert.equal(slotIndexForCanonicalTab(moved, 2), 3)
}

console.log('Wave 2A home tab order invariants passed')
