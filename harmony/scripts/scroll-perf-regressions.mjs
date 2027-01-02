import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { applyHerdrEvent } from '../entry/src/main/ets/backends/herdr/herdr-events.ts'
import { isOpaqueTerminalTitle } from '../entry/src/main/ets/notifications/notification-content-builder.ts'

const ETS = resolve(import.meta.dirname, '../entry/src/main/ets')
const read = (rel) => readFileSync(resolve(ETS, rel), 'utf8')

// 1. applyHerdrEvent deduplicates unchanged terminal fields and returns changedAddress.
{
  const map = new Map()
  const created = applyHerdrEvent(
    map,
    {
      method: 'event',
      params: {
        type: 'created',
        seq: 1,
        data: {
          address: 't1',
          name: 'agent-1',
          title: 'initial',
          cwd: '/work/repo',
          state: 'running',
          cols: 120,
          rows: 40,
          labels: { env: 'dev' },
          status: { state: 'working', kind: '', title: 'Run', msg: 'step 1', app: 'claude' }
        }
      }
    },
    0
  )
  assert.equal(created.changed, true)
  assert.equal(created.changedAddress, 't1')

  const dupTitle = applyHerdrEvent(
    map,
    {
      method: 'event',
      params: { type: 'title', seq: 2, address: 't1', data: { title: 'initial' } }
    },
    created.lastSeq
  )
  assert.equal(dupTitle.changed, false)

  const dupFg = applyHerdrEvent(
    map,
    { method: 'event', params: { type: 'foreground', seq: 3, address: 't1', data: { cwd: '' } } },
    dupTitle.lastSeq
  )
  assert.equal(dupFg.changed, false)

  const dupSize = applyHerdrEvent(
    map,
    {
      method: 'event',
      params: { type: 'size', seq: 4, address: 't1', data: { cols: 120, rows: 40 } }
    },
    dupFg.lastSeq
  )
  assert.equal(dupSize.changed, false)

  const dupStatus = applyHerdrEvent(
    map,
    {
      method: 'event',
      params: {
        type: 'status',
        seq: 5,
        address: 't1',
        data: { status: { state: 'working', kind: '', title: 'Run', msg: 'step 1', app: 'claude' } }
      }
    },
    dupSize.lastSeq
  )
  assert.equal(dupStatus.changed, false)

  const dupLabels = applyHerdrEvent(
    map,
    {
      method: 'event',
      params: { type: 'labels', seq: 6, address: 't1', data: { labels: { env: 'dev' } } }
    },
    dupStatus.lastSeq
  )
  assert.equal(dupLabels.changed, false)

  const changedTitle = applyHerdrEvent(
    map,
    {
      method: 'event',
      params: { type: 'title', seq: 7, address: 't1', data: { title: 'updated' } }
    },
    dupLabels.lastSeq
  )
  assert.equal(changedTitle.changed, true)
  assert.equal(changedTitle.changedAddress, 't1')

  const changedStatus = applyHerdrEvent(
    map,
    {
      method: 'event',
      params: {
        type: 'status',
        seq: 8,
        address: 't1',
        data: { status: { state: 'done', kind: '', title: 'Done', msg: 'ok', app: 'claude' } }
      }
    },
    changedTitle.lastSeq
  )
  assert.equal(changedStatus.changed, true)
  assert.equal(changedStatus.changedAddress, 't1')
}

// 2. isOpaqueTerminalTitle fast-path preserves semantics for short opaque & long titles.
{
  assert.equal(isOpaqueTerminalTitle(''), true)
  assert.equal(isOpaqueTerminalTitle('   '), true)
  assert.equal(isOpaqueTerminalTitle('T18 N'), true)
  assert.equal(isOpaqueTerminalTitle('t18   n'), true)
  assert.equal(isOpaqueTerminalTitle('zsh'), true)
  assert.equal(isOpaqueTerminalTitle('%42'), true)
  assert.equal(isOpaqueTerminalTitle('pane-3'), true)
  assert.equal(isOpaqueTerminalTitle('podpilot-core'), false)
  assert.equal(isOpaqueTerminalTitle('Implement scroll performance optimization pipeline'), false)
}

// 3. ShellStore caches unified views and coalesces bump()/notify.
{
  const shellSrc = read('state/ShellStore.ets')
  for (const snippet of [
    'SHELL_BUMP_COALESCE_MS',
    'bumpImmediate(): void',
    'peekListAllHosts(): UnifiedHostSummary[]',
    'peekAggregateHostStats(): AggregatedBackendStats',
    'peekNonBackendHostCount(excludeBackend: BackendKind): number',
    'peekCollectUnifiedInbox(excludeBackend?: BackendKind): UnifiedInboxItem[]',
    'invalidateCaches(): void'
  ]) {
    assert.ok(shellSrc.includes(snippet), `ShellStore.ets missing ${snippet}`)
  }
}

// 4. Tab views isolate inactive renders via @Param rev + peek* and O(1) lookup.
for (const rel of [
  'features/home/AgentsTabView.ets',
  'features/home/FeedTabView.ets',
  'features/home/WorkspacesTabView.ets',
  'features/hosts/MeTabView.ets',
  'features/settings/SettingsMenuSections.ets'
]) {
  const src = read(rel)
  assert.ok(!src.includes('this.shell.rev'), `${rel} must not read this.shell.rev directly`)
}
{
  const agentsSrc = read('features/home/AgentsTabView.ets')
  assert.ok(
    agentsSrc.includes('this.cachedExternalProjectGroupMap.get(groupKey)'),
    'AgentsTabView.findExternalProjectGroup must use O(1) map lookup'
  )
  const feedSrc = read('features/home/FeedTabView.ets')
  assert.ok(
    feedSrc.includes('private get cachedHerdrFeedBuckets()'),
    'FeedTabView must memoize Herdr feed buckets with @Computed'
  )
}

// 5. Main vertical scrolling lists avoid chainAnimation and fadingEdge offscreen mask.
for (const rel of [
  'features/home/FeedTabView.ets',
  'features/home/AgentsTabView.ets',
  'features/home/WorkspacesTabView.ets',
  'features/home/BotsTabView.ets',
  'features/hosts/DevicesTabView.ets',
  'features/session/SessionScreen.ets'
]) {
  const src = read(rel)
  assert.ok(!src.includes('.chainAnimation(true)'), `${rel} must not enable .chainAnimation(true)`)
  assert.ok(!src.includes('.fadingEdge(true)'), `${rel} must not enable .fadingEdge(true)`)
}

// 6. Widget sync must not treat unchanged pendingApprovals > 0 as urgent bypass.
{
  const feedStoreSrc = read('backends/orca/orca-feed-store.ets')
  assert.ok(
    !feedStoreSrc.includes('merged.pendingApprovals > 0 ||'),
    'orca-feed-store.ets must not bypass widget coalescing when pendingApprovals is unchanged'
  )
  assert.ok(
    feedStoreSrc.includes('merged.pendingApprovals > this.lastWidgetPendingApprovals'),
    'orca-feed-store.ets must only bypass coalescing when pendingApprovals increases'
  )
}

// 7. Avatar ring animations pause off-screen, in background, and during scroll at capped FPS.
{
  const avatarSrc = read('ui/AgentStatusAvatar.ets')
  for (const snippet of ['onVisibleAreaChange', 'expectedFrameRateRange', 'subscribeListScroll']) {
    assert.ok(avatarSrc.includes(snippet), `AgentStatusAvatar.ets missing ${snippet}`)
  }
}

// 8. HomeScreen must lazily mount tabs instead of preloading off-screen trees.
{
  const homeSrc = read('features/home/HomeScreen.ets')
  assert.ok(
    !homeSrc.includes('preloadItems('),
    'HomeScreen.ets must not eagerly call preloadItems('
  )
}

// 9. CatalogStore memoizes agentCatalog, BackendStore defers live sync during scroll, and FeedTabView indexes cards.
{
  const catalogSrc = read('backends/orca/orca-catalog-store.ets')
  assert.ok(
    catalogSrc.includes('agentCatalogCache'),
    'orca-catalog-store.ets must memoize agentCatalog via agentCatalogCache'
  )
  const backendSrc = read('backends/orca/orca-backend-store.ets')
  assert.ok(
    backendSrc.includes('isListScrolling()'),
    'orca-backend-store.ets must defer runLiveSyncTick when isListScrolling()'
  )
  const feedSrc = read('features/home/FeedTabView.ets')
  assert.ok(
    feedSrc.includes('workspaceCardIndex'),
    'FeedTabView.ets must index workspace cards via workspaceCardIndex'
  )
}

// 10. HerdrBackendPlugin avoids @Trace store.rev leak; ShellStore supports scroll bump deferral.
{
  const herdrPluginSrc = read('backends/herdr/herdr-backend-plugin.ets')
  assert.ok(
    herdrPluginSrc.includes('const rev = this.store.dataRev;'),
    'herdr-backend-plugin.ets must read non-@Trace store.dataRev inside collectInboxItems()'
  )
  assert.ok(
    !herdrPluginSrc.includes('this.store.rev'),
    'herdr-backend-plugin.ets must not read @Trace this.store.rev'
  )
  const shellSrc = read('state/ShellStore.ets')
  assert.ok(shellSrc.includes('shouldDeferBump'), 'ShellStore.ets must support shouldDeferBump')
}

// 11. AppStatusIndicator uses GPU scale transforms, off-screen gate, and capped FPS; HomeScreen uses IMMERSIVE+ADAPTIVE optical glass (HarmonyOS 6.1+).
{
  const indicatorSrc = read('ui/AppStatusIndicator.ets')
  for (const snippet of ['onVisibleAreaChange', 'expectedFrameRateRange', '.scale(']) {
    assert.ok(indicatorSrc.includes(snippet), `AppStatusIndicator.ets missing ${snippet}`)
  }
  assert.ok(
    !indicatorSrc.includes('.height(this.barHeight('),
    'AppStatusIndicator.ets must not animate layout-thrashing .height(this.barHeight(...))'
  )
  const homeSrc = read('features/home/HomeScreen.ets')
  assert.ok(
    homeSrc.includes('MaterialType.IMMERSIVE') && homeSrc.includes('MaterialLevel.ADAPTIVE'),
    'HomeScreen.ets must use MaterialType.IMMERSIVE + MaterialLevel.ADAPTIVE on floating tabs'
  )
  assert.ok(
    !/\.barBackgroundColor\s*\(\s*Color\.Transparent\s*\)/.test(homeSrc),
    'HomeScreen.ets must not set .barBackgroundColor(Color.Transparent) on HdsTabs'
  )
}

// 12. Shell rev must be wired into root views and Orca must invalidate ShellStore caches on changes.
{
  const indexSrc = read('pages/Index.ets')
  const homeIdx = indexSrc.indexOf('HomeScreen({')
  assert.ok(homeIdx !== -1, 'Index.ets must instantiate HomeScreen')
  assert.ok(
    indexSrc.slice(homeIdx, homeIdx + 220).includes('rev: this.shell.rev'),
    'Index.ets must pass rev: this.shell.rev to HomeScreen'
  )
  const dispatcherSrc = read('app/OrcaRouteDispatcher.ets')
  for (const viewName of ['DevicesTabView({', 'WorkspacesScreen({']) {
    const idx = dispatcherSrc.indexOf(viewName)
    assert.ok(idx !== -1, `OrcaRouteDispatcher.ets must instantiate ${viewName}`)
    assert.ok(
      dispatcherSrc.slice(idx, idx + 200).includes('rev: this.shell.rev'),
      `OrcaRouteDispatcher.ets must pass rev: this.shell.rev to ${viewName}`
    )
  }
  const bootstrapSrc = read('app/bootstrap-backends.ets')
  assert.ok(bootstrapSrc.includes('orca.setShellStateChangeHook('))
  assert.ok(bootstrapSrc.includes('orcaPlugin.notifyStateChanged()'))
  const backendSrc = read('backends/orca/orca-backend-store.ets')
  assert.ok(backendSrc.includes('emitShellStateIfChanged()'))
  const catalogSrc = read('backends/orca/orca-catalog-store.ets')
  const agentCatIdx = catalogSrc.indexOf('agentCatalog(id?: string): HomeRow[]')
  assert.ok(agentCatIdx !== -1, 'CatalogStore must define agentCatalog')
  assert.ok(
    catalogSrc.slice(agentCatIdx, agentCatIdx + 1200).includes('this.visibleCatalogs'),
    'agentCatalog must read this.visibleCatalogs before returning cached rows'
  )
  const agentsSrc = read('features/home/AgentsTabView.ets')
  assert.ok(
    agentsSrc.includes('agent:${this.bucketKey}:${agentRowId(row)}:${row.offline ? 1 : 0}'),
    'AgentsTabView Repeat keys must include offline connectivity bit'
  )
}

// 13. Direct List -> Repeat -> ListItem source-control lists must opt into virtualScroll().
{
  for (const rel of [
    'features/source-control/SourceControlHistoryView.ets',
    'features/source-control/SourceControlScreen.ets',
    'features/source-control/SourceControlCompareView.ets',
    'features/files/FilesScreen.ets'
  ]) {
    const src = read(rel)
    assert.ok(src.includes('.virtualScroll()'), `${rel} must call .virtualScroll() on its Repeat`)
  }
  assert.ok(
    read('features/tasks/TaskRowCard.ets').includes('@ReusableV2'),
    'TaskRowCard.ets must use @ReusableV2'
  )
  assert.ok(
    read('features/session/ChatTimelineRows.ets').includes('@ReusableV2'),
    'ChatTimelineRows.ets must use @ReusableV2'
  )
}

console.log(
  'Scroll perf, event dedup, ShellStore caching, and active-tab isolation invariants passed'
)
