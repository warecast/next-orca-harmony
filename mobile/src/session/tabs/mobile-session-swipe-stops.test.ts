import { expect, it } from 'vitest'
import {
  mobileSessionSplitDefaultPane,
  mobileSessionSwipeStops,
  type MobileSessionTabSummary
} from './mobile-session-tab-rows'

const row = (
  id: string,
  parentTabId?: string,
  extra?: { leafId?: string; activeLeafId?: string | null; isActive?: boolean }
): MobileSessionTabSummary => ({
  tab: {
    type: 'terminal',
    id,
    title: id,
    isActive: extra?.isActive ?? false,
    terminal: null,
    parentTabId,
    ...(extra?.leafId ? { leafId: extra.leafId } : {}),
    ...(extra?.activeLeafId !== undefined
      ? { parentLayout: { activeLeafId: extra.activeLeafId } }
      : {})
  },
  title: id,
  agentId: null,
  dotState: undefined,
  group: 'other',
  unread: false
})

it('wraps at both ends, steps a split once, and remembers only live splits', () => {
  const tabs = [row('a'), row('s1', 'split'), row('s2', 'split'), row('c')]
  const lastPane = new Map<string, string>()
  const stops = (rows: MobileSessionTabSummary[], activeId: string) => {
    const { previous, next } = mobileSessionSwipeStops(rows, activeId, lastPane)
    return [previous?.tab.id, next?.tab.id]
  }
  expect(stops(tabs, 'a')).toEqual(['c', 's1'])
  expect(stops(tabs, 'c')).toEqual(['s1', 'a'])
  expect(stops(tabs, 's2')).toEqual(['a', 'c'])
  expect(stops(tabs, 'a')).toEqual(['c', 's2'])
  expect(stops([row('a'), row('c')], 'a')).toEqual(['c', 'c'])
  expect(lastPane.size).toBe(0)
  expect(stops([row('a')], 'a')).toEqual([undefined, undefined])
})

it('opens the desktop focused pane when entering an unvisited split tab', () => {
  const split = [
    row('s1', 'split', { leafId: 'l1', activeLeafId: 'l2' }),
    row('s2', 'split', { leafId: 'l2', activeLeafId: 'l2' })
  ]
  expect(mobileSessionSplitDefaultPane(split).tab.id).toBe('s2')
  expect(mobileSessionSwipeStops([row('a'), ...split], 'a', new Map()).next?.tab.id).toBe('s2')
  const withActive = [
    row('s1', 'split', { leafId: 'l1', activeLeafId: 'l2', isActive: true }),
    row('s2', 'split', { leafId: 'l2', activeLeafId: 'l2' })
  ]
  expect(mobileSessionSplitDefaultPane(withActive).tab.id).toBe('s1')
  const noFocus = [
    row('s1', 'split', { leafId: 'l1', activeLeafId: null }),
    row('s2', 'split', { leafId: 'l2', activeLeafId: null })
  ]
  expect(mobileSessionSplitDefaultPane(noFocus).tab.id).toBe('s1')
})
