import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import {
  ALL_PROTOCOL_KINDS,
  isKnownProtocolKind,
  isProtocolVisible,
  normalizeHiddenProtocols,
  toggleProtocolHidden
} from '../entry/src/main/ets/application/protocol-filter.ts'

const ROOT = resolve(import.meta.dirname, '..')
const ETS = resolve(ROOT, 'entry/src/main/ets')

function extractMethodBody(source, methodSignature) {
  const start = source.indexOf(methodSignature)
  assert.notEqual(start, -1, `Missing method signature: ${methodSignature}`)
  const braceStart = source.indexOf('{', start)
  assert.notEqual(braceStart, -1, `Missing opening brace for: ${methodSignature}`)
  let depth = 0
  for (let i = braceStart; i < source.length; i++) {
    if (source[i] === '{') {
      depth++
    } else if (source[i] === '}') {
      depth--
      if (depth === 0) {
        return source.slice(braceStart, i + 1)
      }
    }
  }
  throw new Error(`Unterminated method body for: ${methodSignature}`)
}

function assertSectionHeaderCollapsibleContract(statusViewsSrc) {
  const offlineIdx = statusViewsSrc.indexOf('export struct OfflineBanner')
  const sectionIdx = statusViewsSrc.indexOf('export struct SectionHeaderView')
  assert.ok(offlineIdx !== -1, 'StatusViews.ets: missing OfflineBanner')
  assert.ok(sectionIdx !== -1, 'StatusViews.ets: missing SectionHeaderView')
  assert.ok(
    sectionIdx > offlineIdx,
    'StatusViews.ets: SectionHeaderView must stay positioned after OfflineBanner'
  )

  const nextStructIdx = statusViewsSrc.indexOf('\n@ComponentV2', sectionIdx + 1)
  const sectionBody =
    nextStructIdx === -1
      ? statusViewsSrc.slice(sectionIdx)
      : statusViewsSrc.slice(sectionIdx, nextStructIdx)

  assert.ok(
    sectionBody.includes('@Param collapsible: boolean = false;'),
    'SectionHeaderView: missing @Param collapsible'
  )
  assert.ok(
    sectionBody.includes('@Param collapsed: boolean = false;'),
    'SectionHeaderView: missing @Param collapsed'
  )
  assert.ok(
    sectionBody.includes('@Event onToggle: () => void = () => {};'),
    'SectionHeaderView: missing @Event onToggle'
  )
  assert.ok(
    sectionBody.includes("SymbolGlyph($r('sys.symbol.chevron_down'))"),
    'SectionHeaderView: missing chevron_down SymbolGlyph'
  )
  assert.ok(
    sectionBody.includes('.rotate({ angle: this.collapsed ? -90 : 0 })'),
    'SectionHeaderView: chevron must rotate -90 deg when collapsed'
  )
  assert.ok(
    sectionBody.includes(
      '.animation({ duration: AppMotion.DURATION_FAST, curve: AppMotion.FLUID_CURVE })'
    ),
    'SectionHeaderView: chevron must animate with AppMotion.DURATION_FAST and AppMotion.FLUID_CURVE'
  )
  assert.ok(
    sectionBody.includes('.onClick(() => this.onToggle())'),
    'SectionHeaderView: collapsible header must invoke this.onToggle()'
  )
  assert.ok(
    sectionBody.includes('.onClick(() => this.onAction())'),
    'SectionHeaderView: right actionLabel button must independently invoke this.onAction()'
  )
  assert.ok(
    sectionBody.includes("t('home.groups.collapse')") &&
      sectionBody.includes("t('home.groups.expand')"),
    'SectionHeaderView: collapsible header must expose collapse/expand accessibility labels'
  )
  const toggleIdx = sectionBody.indexOf('.onClick(() => this.onToggle())')
  const actionBlockIdx = sectionBody.indexOf('if (this.actionLabel)')
  assert.ok(
    toggleIdx !== -1 && actionBlockIdx !== -1 && toggleIdx < actionBlockIdx,
    'SectionHeaderView: right actionLabel button must be a sibling outside the collapsible toggle Row'
  )
}

function assertCatalogProtocolFilterWiring(catalogSrc) {
  const activeAgentBody = extractMethodBody(catalogSrc, 'activeAgentFilterCount(): number')
  assert.ok(
    activeAgentBody.includes('this.settingsState.hiddenAgentProtocols.length > 0'),
    'CatalogStore.activeAgentFilterCount() must count hiddenAgentProtocols.length > 0'
  )
  const resetAgentBody = extractMethodBody(catalogSrc, 'resetAgentFilters(): void')
  assert.ok(
    resetAgentBody.includes('this.settingsState.resetHiddenAgentProtocols()'),
    'CatalogStore.resetAgentFilters() must clear hiddenAgentProtocols'
  )
  const activeWsBody = extractMethodBody(catalogSrc, 'activeWorkspacesFilterCount(): number')
  assert.ok(
    activeWsBody.includes('this.settingsState.hiddenWorkspaceProtocols.length > 0'),
    'CatalogStore.activeWorkspacesFilterCount() must count hiddenWorkspaceProtocols.length > 0'
  )
  const resetWsBody = extractMethodBody(catalogSrc, 'resetWorkspacesFilters(): void')
  assert.ok(
    resetWsBody.includes('this.settingsState.resetHiddenWorkspaceProtocols()'),
    'CatalogStore.resetWorkspacesFilters() must clear hiddenWorkspaceProtocols'
  )
}

// 1. Pure protocol-filter.ts invariants
assert.deepEqual(ALL_PROTOCOL_KINDS, ['orca', 'herdr', 'rex', 'tmux', 'ssh'])
for (const kind of ALL_PROTOCOL_KINDS) {
  assert.equal(isKnownProtocolKind(kind), true, `${kind} must be recognized`)
  assert.equal(isProtocolVisible(kind, []), true, `empty hidden list must show ${kind}`)
}
assert.equal(isKnownProtocolKind('unknown'), false)
assert.equal(isKnownProtocolKind(''), false)
assert.equal(isKnownProtocolKind('ORCA'), false)

assert.deepEqual(normalizeHiddenProtocols(null), [])
assert.deepEqual(normalizeHiddenProtocols(undefined), [])
assert.deepEqual(normalizeHiddenProtocols('orca'), [])
assert.deepEqual(normalizeHiddenProtocols({ orca: true }), [])
assert.deepEqual(normalizeHiddenProtocols(42), [])
assert.deepEqual(
  normalizeHiddenProtocols(['SSH', ' orca ', 'ssh', 'unknown', 123, null, '', 'Herdr']),
  ['orca', 'herdr', 'ssh']
)

assert.equal(isProtocolVisible('orca', ['orca']), false)
assert.equal(isProtocolVisible(' ORCA ', ['orca']), false)
assert.equal(isProtocolVisible('orca', ['ORCA']), false)
assert.equal(isProtocolVisible('herdr', ['orca']), true)
assert.equal(isProtocolVisible('', ['orca']), true)

const initial = ['ssh']
const afterAdd = toggleProtocolHidden(initial, 'orca')
assert.deepEqual(initial, ['ssh'], 'toggleProtocolHidden must not mutate input array')
assert.deepEqual(afterAdd, ['orca', 'ssh'])
const afterRemove = toggleProtocolHidden(afterAdd, 'SSH')
assert.deepEqual(afterRemove, ['orca'])
const afterClear = toggleProtocolHidden(afterRemove, 'orca')
assert.deepEqual(afterClear, [])
assert.deepEqual(toggleProtocolHidden(['herdr'], 'invalid'), ['herdr'])

// 2. Pre-ES2022 & size guard on protocol-filter.ts
const protocolFilterSrc = readFileSync(resolve(ETS, 'application/protocol-filter.ts'), 'utf8')
assert.ok(protocolFilterSrc.split('\n').length <= 300, 'protocol-filter.ts must stay <= 300 lines')
assert.equal(
  protocolFilterSrc.includes('.at('),
  false,
  'protocol-filter.ts must not use Array.at()'
)
assert.equal(
  protocolFilterSrc.includes('Object.hasOwn('),
  false,
  'protocol-filter.ts must not use Object.hasOwn()'
)

// 3. Prove-It-Fails self-tests for static wiring guards
assert.throws(
  () =>
    assertSectionHeaderCollapsibleContract(
      'export struct OfflineBanner {}\nexport struct SectionHeaderView { build() {} }'
    ),
  /missing @Param collapsible/
)
assert.throws(
  () =>
    assertCatalogProtocolFilterWiring(
      'activeAgentFilterCount(): number { return 0; } resetAgentFilters(): void {}'
    ),
  /hiddenAgentProtocols/
)

// 4. Production source checks
const statusViewsSrc = readFileSync(resolve(ETS, 'ui/StatusViews.ets'), 'utf8')
assertSectionHeaderCollapsibleContract(statusViewsSrc)

const catalogStoreSrc = readFileSync(resolve(ETS, 'backends/orca/orca-catalog-store.ets'), 'utf8')
assertCatalogProtocolFilterWiring(catalogStoreSrc)

const settingsStoreSrc = readFileSync(resolve(ETS, 'persistence/settings-store.ets'), 'utf8')
for (const fnName of [
  'export function loadHiddenAgentProtocols(',
  'export async function saveHiddenAgentProtocols(',
  'export function loadHiddenWorkspaceProtocols(',
  'export async function saveHiddenWorkspaceProtocols('
]) {
  assert.ok(settingsStoreSrc.includes(fnName), `settings-store.ets: missing ${fnName}`)
}

const settingsStateSrc = readFileSync(resolve(ETS, 'state/SettingsState.ets'), 'utf8')
for (const snippet of [
  '@Trace hiddenAgentProtocols: string[] = [];',
  '@Trace hiddenWorkspaceProtocols: string[] = [];',
  'this.hiddenAgentProtocols = loadHiddenAgentProtocols(context);',
  'this.hiddenWorkspaceProtocols = loadHiddenWorkspaceProtocols(context);',
  'toggleAgentProtocol(kind: string): void',
  'resetHiddenAgentProtocols(): void',
  'toggleWorkspaceProtocol(kind: string): void',
  'resetHiddenWorkspaceProtocols(): void'
]) {
  assert.ok(settingsStateSrc.includes(snippet), `SettingsState.ets: missing ${snippet}`)
}

console.log(
  'Protocol filter, persistence, catalog count/reset, and collapsible SectionHeaderView invariants passed'
)
