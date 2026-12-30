import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import {
  fillsLiveModelsFromCatalog,
  mergeCatalogIntoSessionModels,
  mergeEffortLists,
  needsCatalogEnrichment,
  orderEffortLevelStrings,
  resolveActiveModelEfforts,
  scoreCatalogRichness
} from '../entry/src/main/ets/application/model-effort-options.ts'
import {
  computeEffortMeterState,
  formatComposerModelDisplay
} from '../entry/src/main/ets/features/composer/model-pill-display.ts'

// 1. Display ordering matches upstream effort-level-order.ts (weakest first, default last).
assert.deepEqual(orderEffortLevelStrings(['default', 'max', 'high', 'low', 'medium', 'minimal']), [
  'minimal',
  'low',
  'medium',
  'high',
  'max',
  'default'
])
assert.deepEqual(orderEffortLevelStrings(['high', 'custom', 'low', 'DEFAULT', 'HIGH']), [
  'low',
  'custom',
  'high',
  'DEFAULT'
])

// 2. Empty primary efforts array must NOT swallow chatEfforts / reasoningEfforts.
assert.deepEqual(mergeEffortLists([], ['max', 'low'], ['medium']), ['low', 'medium', 'max'])
assert.deepEqual(mergeEffortLists([], [], []), [])

// 3. OpenCode/ACP agents trigger catalog enrichment even with >1 models when efforts are missing.
assert.equal(fillsLiveModelsFromCatalog('opencode'), true)
assert.equal(fillsLiveModelsFromCatalog('opencode2'), true)
assert.equal(fillsLiveModelsFromCatalog('codex'), false)
assert.equal(
  needsCatalogEnrichment(
    'opencode',
    [
      { id: 'a/thinking', label: 'A', efforts: ['high', 'max'], effortsKnown: true },
      { id: 'b/unknown', label: 'B', efforts: [], effortsKnown: false }
    ],
    true,
    2
  ),
  true
)
assert.equal(
  needsCatalogEnrichment(
    'opencode',
    [
      { id: 'a/thinking', label: 'A', efforts: ['high', 'max'], effortsKnown: true },
      { id: 'b/plain', label: 'B', efforts: [], effortsKnown: true }
    ],
    true,
    2
  ),
  true
)
assert.equal(
  needsCatalogEnrichment(
    'codex',
    [
      { id: 'm1', label: 'M1', efforts: ['low', 'high'], effortsKnown: true },
      { id: 'm2', label: 'M2', efforts: [], effortsKnown: true }
    ],
    true,
    2
  ),
  false
)

// 4. Richness prefers catalogs that carry per-model efforts over bare ID-only lists.
assert.ok(
  scoreCatalogRichness([
    { id: 'm1', label: 'M1', efforts: ['high', 'max'] },
    { id: 'm2', label: 'M2', efforts: [] }
  ]) >
    scoreCatalogRichness([
      { id: 'm1', label: 'M1', efforts: [] },
      { id: 'm2', label: 'M2', efforts: [] },
      { id: 'm3', label: 'M3', efforts: [] }
    ])
)

// 5. Catalog merge enriches unknown/empty models while preserving confirmed live efforts and [] for non-thinking models.
const cloneWith = (base, patch) => ({
  id: base.id,
  label: patch.label,
  efforts: patch.efforts,
  effortsKnown: patch.effortsKnown,
  defaultEffort: patch.defaultEffort
})
const merged = mergeCatalogIntoSessionModels(
  [
    { id: 'a/active', label: 'Active', efforts: ['medium', 'high'], effortsKnown: true },
    { id: 'b/reasoning', label: 'Reasoning', efforts: [], effortsKnown: false },
    { id: 'c/plain', label: 'Plain', efforts: [], effortsKnown: false }
  ],
  [
    { id: 'a/active', label: 'Active', efforts: ['low'], effortsKnown: true },
    {
      id: 'b/reasoning',
      label: 'Reasoning',
      efforts: ['high', 'max', 'default'],
      effortsKnown: true,
      defaultEffort: 'default'
    },
    { id: 'c/plain', label: 'Plain', efforts: [], effortsKnown: true }
  ],
  cloneWith
)
assert.deepEqual(resolveActiveModelEfforts(merged, 'a/active'), ['medium', 'high'])
assert.deepEqual(resolveActiveModelEfforts(merged, 'b/reasoning'), ['high', 'max', 'default'])
assert.deepEqual(resolveActiveModelEfforts(merged, 'c/plain'), [])
assert.deepEqual(resolveActiveModelEfforts(merged, 'missing/model'), [])

// 6. Composer Go badge formatting strips OpenCode Go prefix while preserving other providers.
assert.deepEqual(
  formatComposerModelDisplay(
    'opencode-go/deepseek-v4.1-flash',
    'OpenCode Go / DeepSeek V4.1 Flash 1214'
  ),
  { badge: 'Go', label: 'DeepSeek V4.1 Flash 1214' }
)
assert.deepEqual(
  formatComposerModelDisplay('anthropic/claude-sonnet-4', 'Anthropic / Claude Sonnet 4'),
  { badge: '', label: 'Anthropic / Claude Sonnet 4' }
)

// 7. Stepped effort meter maps real model strengths accurately and hides when empty.
assert.deepEqual(computeEffortMeterState(['low', 'high', 'max', 'default'], 'max'), {
  activeBars: 3,
  totalBars: 3,
  shortLabel: 'Max',
  isMaxTier: true
})
assert.deepEqual(computeEffortMeterState(['low', 'high', 'max', 'default'], 'low'), {
  activeBars: 1,
  totalBars: 3,
  shortLabel: 'Low',
  isMaxTier: false
})
assert.deepEqual(computeEffortMeterState(['low', 'high', 'max', 'default'], 'default'), {
  activeBars: 0,
  totalBars: 3,
  shortLabel: 'Default',
  isMaxTier: false
})
assert.equal(computeEffortMeterState([], 'medium'), null)

// 7-tier models (e.g. Codex) distribute evenly across 4 bars so low/medium/high/max look distinct.
const sevenTiers = ['low', 'medium', 'high', 'xhigh', 'max', 'ultra', 'persistent']
assert.equal(computeEffortMeterState(sevenTiers, 'low')?.activeBars, 1)
assert.equal(computeEffortMeterState(sevenTiers, 'medium')?.activeBars, 2)
assert.equal(computeEffortMeterState(sevenTiers, 'xhigh')?.activeBars, 3)
assert.deepEqual(computeEffortMeterState(sevenTiers, 'persistent'), {
  activeBars: 4,
  totalBars: 4,
  shortLabel: 'Persistent',
  isMaxTier: true
})

// 8. Static guard: reasoning effort uses bottom sheet (not inline bindMenu) and stays accessible in minimal bar.
{
  const composerSrc = readFileSync(
    resolve(import.meta.dirname, '../entry/src/main/ets/features/composer/RichComposer.ets'),
    'utf8'
  )
  const sheetsSrc = readFileSync(
    resolve(
      import.meta.dirname,
      '../entry/src/main/ets/features/composer/ComposerOptionSheets.ets'
    ),
    'utf8'
  )
  assert.ok(
    !composerSrc.includes('.bindMenu(this.effortMenu())'),
    'effort pill must not use .bindMenu(this.effortMenu())'
  )
  const restingMatch = composerSrc.match(
    /private canUseMinimalRestingBar\(\): boolean \{[\s\S]*?\n  \}/
  )
  assert.ok(
    restingMatch && restingMatch[0].includes('!this.optionSheetOpen'),
    'canUseMinimalRestingBar must guard !this.optionSheetOpen'
  )
  assert.ok(
    composerSrc.includes('EffortPickerSheet('),
    'RichComposer must render EffortPickerSheet'
  )
  assert.ok(
    (composerSrc.match(/this\.openOptionSheet\('effort'/g) || []).length >= 2,
    'openOptionSheet("effort") must be wired in both minimal resting bar and expanded toolbar'
  )
  assert.ok(
    sheetsSrc.includes('export struct EffortPickerSheet'),
    'ComposerOptionSheets must export EffortPickerSheet'
  )
}

console.log('Per-model reasoning effort enrichment and ordering invariants passed')
