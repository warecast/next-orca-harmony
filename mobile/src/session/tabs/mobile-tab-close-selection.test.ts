import { describe, expect, it } from 'vitest'
import { selectBulkCloseTabs } from './mobile-tab-close-selection'

describe('selectBulkCloseTabs', () => {
  it('keeps every pane of the anchor desktop tab when closing other tabs', () => {
    const tabs = [
      { type: 'terminal', id: 'a1', parentTabId: 'A' },
      { type: 'terminal', id: 'a2', parentTabId: 'A' },
      { type: 'terminal', id: 'b1', parentTabId: 'B' },
      { type: 'terminal', id: 'b2', parentTabId: 'B' },
      { type: 'markdown', id: 'doc' }
    ]

    expect(selectBulkCloseTabs(tabs, 'a1').map((tab) => tab.id)).toEqual(['b1', 'b2', 'doc'])
    expect(selectBulkCloseTabs(tabs.slice(0, 2), 'a1')).toEqual([])
  })
})
