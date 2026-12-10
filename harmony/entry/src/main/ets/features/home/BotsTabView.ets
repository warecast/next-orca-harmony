import { SymbolGlyphModifier } from '@kit.ArkUI';
import { KeyCode } from '@kit.InputKit';
import { compareActivityRows } from '../../application/activity-ranking';
import { t } from '../../i18n/harmony-i18n';
import { HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { AppStore, BotComputerGroup } from '../../state/AppStore';
import { homeRowMatchesDemoFilter } from '../../state/demo-mode-mask';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { OrcaIcons } from '../../ui/OrcaIcons';
import { orcaContextMenuOptions } from '../../ui/OrcaMotion';
import { OrcaGroupedCard, OrcaSkeletonCard } from '../../ui/OrcaPrimitives';
import {
  OrcaIconSize,
  OrcaSpacing,
  contentMaxWidth,
  floatingTabBottomClearance,
  horizontalInset,
  orcaScrollBarState,
  orcaScrollBarWidth
} from '../../ui/OrcaTheme';
import { EmptyStateView, SectionHeaderView } from '../../ui/StatusViews';
import { BotRowCard } from '../bots/BotRowCard';
import { HOME_TAB_BOTS } from './HomeTabConfig';
import {
  HomeTabControlStrip,
  resolveSelectedHostName
} from './HomeTabControlStrip';

@ComponentV2
export struct BotsTabView {
  @Param store: AppStore = new AppStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onOpenSession: () => void = () => {};

  @Local private refreshing: boolean = false;
  @Local private focusedIndex: number = -1;

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  private readonly listScroller: Scroller = new Scroller();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  private async handleRefresh(): Promise<void> {
    this.refreshing = true;
    try {
      await this.store.refreshAllHosts();
    } finally {
      this.refreshing = false;
    }
  }

  @Computed
  get botsFilterCount(): number {
    return this.store.activeBotsFilterCount();
  }

  @Computed
  get botGroups(): BotComputerGroup[] {
    const words = this.store.botQuery.trim().toLowerCase();
    const filter = this.store.botsFilter;
    const targetHosts = this.store.catalogHost
      ? this.store.hosts.filter((h: PairedHost) => h.id === this.store.catalogHost)
      : this.store.hosts;
    const groups: BotComputerGroup[] = [];
    for (const host of targetHosts) {
      const rawBots = this.store.hostBotsByHost.get(host.id) ?? [];
      const displayHost = this.store.displayHostName(host.id, host.name);
      const filtered = rawBots.filter((row: HomeRow) => {
        if (!homeRowMatchesDemoFilter(row, this.store.demoModeEnabled, this.store.demoSessionFilter)) {
          return false;
        }
        if (filter === 'needs-you' && (row.needsYou ?? 0) <= 0) {
          return false;
        }
        if (filter === 'active' && row.paused) {
          return false;
        }
        if (filter === 'paused' && !row.paused) {
          return false;
        }
        if (!words) {
          return true;
        }
        return row.title.toLowerCase().includes(words) ||
          displayHost.toLowerCase().includes(words) ||
          row.detail.toLowerCase().includes(words) ||
          (row.botAgent ?? '').toLowerCase().includes(words);
      });
      if (filtered.length > 0) {
        filtered.sort((a: HomeRow, b: HomeRow) => compareActivityRows(a, b, true));
        groups.push({
          hostId: host.id,
          hostName: displayHost,
          connected: this.store.connectedIds.includes(host.id),
          offlineSince: this.store.hostOfflineSince.get(host.id) ?? 0,
          bots: filtered
        });
      }
    }
    return groups;
  }

  @Computed
  get duplicateBotTitleSet(): Set<string> {
    const rows = this.store.botsCatalog();
    const counts: Map<string, number> = new Map();
    for (const row of rows) {
      const key = row.title.trim().toLowerCase();
      if (!key) {
        continue;
      }
      counts.set(key, (counts.get(key) ?? 0) + 1);
    }
    const dupes: Set<string> = new Set();
    counts.forEach((count: number, key: string) => {
      if (count > 1) {
        dupes.add(key);
      }
    });
    return dupes;
  }

  @Computed
  get flatBotRows(): HomeRow[] {
    const flat: HomeRow[] = [];
    for (const group of this.botGroups) {
      for (const row of group.bots) {
        flat.push(row);
      }
    }
    return flat;
  }

  private activeBotId(): string {
    return this.store.activeBotRow?.botId ?? this.store.activeBotId ?? '';
  }

  private activeBotHostId(): string {
    return this.store.activeBotRow?.hostId ?? this.store.activeBotHostId ?? '';
  }

  private isBotRowSelected(row: HomeRow): boolean {
    const curBotId = this.activeBotId();
    if (!curBotId || !row.botId || row.botId !== curBotId) {
      return false;
    }
    const curHostId = this.activeBotHostId();
    if (curHostId && row.hostId && row.hostId !== curHostId) {
      return false;
    }
    return true;
  }

  private isBotRowFocused(row: HomeRow): boolean {
    const flat = this.flatBotRows;
    if (this.focusedIndex < 0 || this.focusedIndex >= flat.length) {
      return false;
    }
    const target = flat[this.focusedIndex];
    return target === row || (!!row.botId && target.botId === row.botId && target.hostId === row.hostId);
  }

  private handleListKeyEvent(event: KeyEvent): void {
    if (event.type !== KeyType.Down) {
      return;
    }
    const flat = this.flatBotRows;
    if (flat.length === 0) {
      return;
    }
    if (event.keyCode === KeyCode.KEYCODE_DPAD_DOWN) {
      const next = this.focusedIndex < 0 ? 0 : Math.min(flat.length - 1, this.focusedIndex + 1);
      this.focusedIndex = next;
      const groupIdx = this.groupIndexForFlatIndex(next);
      if (groupIdx >= 0) {
        this.listScroller.scrollToIndex(groupIdx, true, ScrollAlign.AUTO);
      }
    } else if (event.keyCode === KeyCode.KEYCODE_DPAD_UP) {
      const next = this.focusedIndex <= 0 ? 0 : this.focusedIndex - 1;
      this.focusedIndex = next;
      const groupIdx = this.groupIndexForFlatIndex(next);
      if (groupIdx >= 0) {
        this.listScroller.scrollToIndex(groupIdx, true, ScrollAlign.AUTO);
      }
    } else if (event.keyCode === KeyCode.KEYCODE_ENTER || event.keyCode === KeyCode.KEYCODE_NUMPAD_ENTER) {
      const targetIdx = this.focusedIndex >= 0 && this.focusedIndex < flat.length ? this.focusedIndex : 0;
      this.openBotRow(flat[targetIdx]);
    }
  }

  private groupIndexForFlatIndex(flatIdx: number): number {
    let offset = 0;
    const groups = this.botGroups;
    for (let i = 0; i < groups.length; i++) {
      const nextOffset = offset + groups[i].bots.length;
      if (flatIdx < nextOffset) {
        return i;
      }
      offset = nextOffset;
    }
    return -1;
  }

  private botRowStableKey(groupHostId: string, row: HomeRow, idx: number): string {
    if (row.botId) {
      return `bot:${groupHostId}:${row.botId}`;
    }
    return `bot:${groupHostId}:${row.workspace}:${row.pane}:${idx}`;
  }

  private openBotRow(row: HomeRow): void {
    const hostId = row.hostId || this.store.catalogHost || this.store.connectedIds[0] || this.store.hosts[0]?.id || '';
    this.store.kits?.haptics.impact('selection');
    if (hostId && row.botId) {
      this.store.activeBotHostId = hostId;
      this.store.activeBotId = row.botId;
      this.store.activeBotRow = row;
      void this.store.loadBotDetail(hostId, row.botId);
    }
    void this.store.openCatalogRow(row);
    this.onOpenSession();
  }

  @Builder
  private botGroupHeader(group: BotComputerGroup) {
    Column() {
      Column() {
        SectionHeaderView({
          title: group.connected
            ? group.hostName
            : `${group.hostName} · ${t('home.harmony.offline')}`,
          countText: String(group.bots.length)
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private botRowContextMenu(row: HomeRow) {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier(OrcaIcons.CHAT)
          .fontSize(OrcaIconSize.LG)
          .fontColor([$r('app.color.orca_foreground')]),
        content: t('home.harmony.openChat')
      })
        .onClick(() => this.openBotRow(row))

      if (row.hostId && row.botId) {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier(OrcaIcons.ITEMS)
            .fontSize(OrcaIconSize.LG)
            .fontColor([$r('app.color.orca_foreground')]),
          content: t('home.harmony.viewBotDetails')
        })
          .onClick(() => {
            this.store.kits?.haptics.impact('selection');
            void this.store.openBotDetail(row.hostId!, row.botId!);
            this.store.openRoute({ kind: 'bot-detail', hostId: row.hostId!, botId: row.botId! });
          })
      }
    }
  }

  build() {
    Column() {
      HomeTabControlStrip({
        store: this.store,
        hostCount: this.store.hosts.length,
        connectedCount: this.store.connectedIds.length,
        catalogHost: this.store.catalogHost,
        selectedHostName: resolveSelectedHostName(this.store.hosts, this.store.catalogHost),
        onRetry: () => void this.handleRefresh()
      })

      if (this.store.hosts.length === 0) {
        Column() {
          EmptyStateView({
            icon: $r('app.media.orca_laptop'),
            title: this.store.emptyTitle(HOME_TAB_BOTS),
            subtitle: t('home.emptyState.openSettingsMobile')
          })
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, bottom: 84 })
      } else {
        Refresh({ refreshing: this.refreshing!! }) {
          List({ scroller: this.listScroller }) {
            if (this.store.catalogLoading && this.botGroups.length === 0) {
              ListItem() {
                Column({ space: OrcaSpacing.MD }) {
                  OrcaSkeletonCard({ rowCount: 4 })
                }
                .width('100%')
                .padding({
                  left: horizontalInset(this.effectiveBreakpoint()),
                  right: horizontalInset(this.effectiveBreakpoint()),
                  top: OrcaSpacing.MD
                })
              }
            } else if (this.botGroups.length === 0) {
              ListItem() {
                EmptyStateView({
                  title: this.store.emptyTitle(HOME_TAB_BOTS),
                  subtitle: t('home.harmony.pullToRefreshBot'),
                  actionLabel: (!!this.store.botQuery.trim() || this.botsFilterCount > 0)
                    ? t('home.bots.clearSearchAndFilters')
                    : '',
                  onAction: () => {
                    this.store.setBotQuery('');
                    this.store.setBotsFilter('all');
                    if (this.store.catalogHost) {
                      this.store.selectDevice('');
                    }
                  }
                })
              }
              .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
            } else {
              Repeat(this.botGroups)
                .each((groupItem: RepeatItem<BotComputerGroup>) => {
                  ListItemGroup({
                    header: (this.store.catalogHost === '' || !groupItem.item.connected) ? this.botGroupHeader(groupItem.item) : undefined
                  }) {
                    ListItem() {
                      Column() {
                        OrcaGroupedCard() {
                          Repeat(groupItem.item.bots)
                            .each((rowItem: RepeatItem<HomeRow>) => {
                              Column() {
                                if (rowItem.index > 0) {
                                  Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 56 })
                                }
                                BotRowCard({
                                  row: rowItem.item,
                                  showComputerSubtitle: !this.store.catalogHost && this.duplicateBotTitleSet.has(rowItem.item.title.trim().toLowerCase()),
                                  computerSubtitleOverride: groupItem.item.hostName,
                                  first: rowItem.index === 0,
                                  last: rowItem.index === groupItem.item.bots.length - 1,
                                  embedded: true,
                                  dimmed: !groupItem.item.connected,
                                  isSelected: this.isBotRowSelected(rowItem.item) || this.isBotRowFocused(rowItem.item),
                                  breakpoint: this.effectiveBreakpoint(),
                                  onSelect: () => this.openBotRow(rowItem.item)
                                })
                                  .bindContextMenu(this.botRowContextMenu(rowItem.item), ResponseType.LongPress, orcaContextMenuOptions())
                              }
                              .width('100%')
                            })
                            .key((row: HomeRow, idx: number) => this.botRowStableKey(groupItem.item.hostId, row, idx))
                        }
                      }
                      .width('100%')
                      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                    }
                    .width('100%')
                  }
                })
                .key((group: BotComputerGroup) => `bot-group:${group.hostId}`)
            }
          }
          .cachedCount(6)
          .contentEndOffset(floatingTabBottomClearance(this.windowMetrics.navIndicatorHeightVp) + 48)
          .alignListItem(ListItemAlign.Center)
          .chainAnimation(true)
          .width('100%')
          .height('100%')
          .padding({ left: horizontalInset(this.effectiveBreakpoint()), right: horizontalInset(this.effectiveBreakpoint()) })
          .scrollBar(orcaScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
          .scrollBarWidth(orcaScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
          .fadingEdge(true)
          .edgeEffect(EdgeEffect.Spring)
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
          .focusable(true)
          .onKeyEvent((event: KeyEvent) => this.handleListKeyEvent(event))
        }
        .layoutWeight(1)
        .width('100%')
        .onRefreshing(() => void this.handleRefresh())
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
