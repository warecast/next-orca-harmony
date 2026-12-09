import { SymbolGlyphModifier } from '@kit.ArkUI';
import { compareActivityRows } from '../../application/activity-ranking';
import { t } from '../../i18n/harmony-i18n';
import { HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { BotsFilterPreference } from '../../platform/contracts';
import { AppStore, BotComputerGroup } from '../../state/AppStore';
import { homeRowMatchesDemoFilter } from '../../state/demo-mode-mask';
import { OrcaIcons } from '../../ui/OrcaIcons';
import { orcaContextMenuOptions } from '../../ui/OrcaMotion';
import { OrcaGroupedCard, OrcaSkeletonCard } from '../../ui/OrcaPrimitives';
import {
  OrcaIconSize,
  OrcaSpacing,
  contentMaxWidth,
  floatingTabBottomClearance,
  horizontalInset
} from '../../ui/OrcaTheme';
import { EmptyStateView, SectionHeaderView } from '../../ui/StatusViews';
import { BotRowCard } from '../bots/BotRowCard';
import { HOME_TAB_BOTS } from './HomeTabConfig';
import {
  HomeTabControlStrip,
  resolveSelectedHostName
} from './HomeTabControlStrip';

@Component
export struct BotsTabView {
  store: AppStore = new AppStore();
  @Prop @Watch('syncFromStore') rev: number = 0;
  @Prop breakpoint: BreakpointType = 'sm';
  onOpenSession: () => void = () => {};

  @State private hosts: PairedHost[] = [];
  @State private hostCount: number = 0;
  @State private connectedCount: number = 0;
  @State private catalogHost: string = '';
  @State private catalogLoading: boolean = false;
  @State private botQuery: string = '';
  @State private botsFilter: BotsFilterPreference = 'all';
  @State private botsFilterCount: number = 0;
  @State private botGroups: BotComputerGroup[] = [];
  @State private activeBotId: string = '';
  @State private activeBotHostId: string = '';
  @State private refreshing: boolean = false;
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;

  aboutToAppear(): void {
    this.syncFromStore();
  }

  private syncFromStore(): void {
    this.hosts = this.store.hosts.slice();
    this.hostCount = this.hosts.length;
    this.connectedCount = this.store.connectedIds.length;
    this.catalogHost = this.store.catalogHost;
    this.catalogLoading = this.store.catalogLoading;
    this.botQuery = this.store.botQuery;
    this.botsFilter = this.store.botsFilter;
    this.botsFilterCount = this.store.activeBotsFilterCount();
    this.activeBotId = this.store.activeBotRow?.botId ?? this.store.activeBotId ?? '';
    this.activeBotHostId = this.store.activeBotRow?.hostId ?? this.store.activeBotHostId ?? '';
    this.botGroups = this.visibleBotsGrouped();
  }

  private async handleRefresh(): Promise<void> {
    this.refreshing = true;
    try {
      await this.store.refreshAllHosts();
    } finally {
      this.refreshing = false;
    }
  }

  private visibleBotsGrouped(): BotComputerGroup[] {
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

  private duplicateBotTitles(rows: HomeRow[]): Set<string> {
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

  private isBotRowSelected(row: HomeRow): boolean {
    if (!this.activeBotId || !row.botId || row.botId !== this.activeBotId) {
      return false;
    }
    if (this.activeBotHostId && row.hostId && row.hostId !== this.activeBotHostId) {
      return false;
    }
    return true;
  }

  private botRowAvatarSig(row: HomeRow): string {
    const uri = row.avatarUri ?? '';
    const uriSig = uri.length > 0 ? `${uri.length}:${uri.slice(-16)}` : '';
    return `${uriSig}:${row.avatarVersion ?? ''}:${row.mascot ?? ''}:${row.avatarColor ?? ''}:${row.avatarText ?? ''}`;
  }

  private botRowKey(groupHostId: string, row: HomeRow, idx: number): string {
    return `bot:${groupHostId}:${idx}:${row.botId ?? row.title}:${this.isBotRowSelected(row) ? 1 : 0}:${row.unread ? 1 : 0}:${row.needsYou ?? 0}:${row.paused ? 1 : 0}:${row.offline ? 1 : 0}:${row.state ?? ''}:${row.detail}:${row.age ?? ''}:${row.botAgent ?? ''}:${this.botRowAvatarSig(row)}`;
  }

  private botGroupKey(group: BotComputerGroup): string {
    const rowSigs: string[] = [];
    for (let i = 0; i < group.bots.length; i++) {
      const row = group.bots[i];
      rowSigs.push(`${row.botId ?? row.title}:${row.offline ? 1 : 0}:${row.paused ? 1 : 0}:${row.unread ? 1 : 0}:${row.needsYou ?? 0}:${row.state ?? ''}:${row.detail}:${row.age ?? ''}:${this.botRowAvatarSig(row)}`);
    }
    return `bot-group:${group.hostId}:${group.bots.length}:${group.connected ? 1 : 0}:${this.catalogHost}:${this.activeBotHostId === group.hostId ? this.activeBotId : ''}:${this.botsFilter}:${rowSigs.join('|')}`;
  }

  private openBotRow(row: HomeRow): void {
    const hostId = row.hostId || this.store.catalogHost || this.store.connectedIds[0] || this.store.hosts[0]?.id || '';
    this.store.kits?.haptics.impact('selection');
    if (hostId && row.botId) {
      this.activeBotHostId = hostId;
      this.activeBotId = row.botId;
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
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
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
        hostCount: this.hostCount,
        connectedCount: this.connectedCount,
        catalogHost: this.catalogHost,
        selectedHostName: resolveSelectedHostName(this.hosts, this.catalogHost),
        onRetry: () => void this.handleRefresh()
      })

      if (this.hostCount === 0) {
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
        Refresh({ refreshing: $$this.refreshing }) {
          List() {
            if (this.catalogLoading && this.botGroups.length === 0) {
              ListItem() {
                Column({ space: OrcaSpacing.MD }) {
                  OrcaSkeletonCard({ rowCount: 4 })
                }
                .width('100%')
                .padding({
                  left: horizontalInset(this.breakpoint),
                  right: horizontalInset(this.breakpoint),
                  top: OrcaSpacing.MD
                })
              }
            } else if (this.botGroups.length === 0) {
              ListItem() {
                EmptyStateView({
                  title: this.store.emptyTitle(HOME_TAB_BOTS),
                  subtitle: t('home.harmony.pullToRefreshBot'),
                  actionLabel: (!!this.botQuery.trim() || this.botsFilterCount > 0)
                    ? t('home.bots.clearSearchAndFilters')
                    : '',
                  onAction: () => {
                    this.store.setBotQuery('');
                    this.store.setBotsFilter('all');
                    if (this.catalogHost) {
                      this.store.selectDevice('');
                    }
                  }
                })
              }
              .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
            } else {
              ForEach(this.botGroups, (group: BotComputerGroup) => {
                ListItemGroup({
                  header: (this.catalogHost === '' || !group.connected) ? this.botGroupHeader(group) : undefined
                }) {
                  ListItem() {
                    Column() {
                      OrcaGroupedCard() {
                        ForEach(group.bots, (row: HomeRow, idx: number) => {
                          if (idx > 0) {
                            Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 56 })
                          }
                          BotRowCard({
                            row: row,
                            showComputerSubtitle: !this.catalogHost && this.duplicateBotTitles(this.store.botsCatalog()).has(row.title.trim().toLowerCase()),
                            computerSubtitleOverride: group.hostName,
                            first: idx === 0,
                            last: idx === group.bots.length - 1,
                            embedded: true,
                            dimmed: !group.connected,
                            isSelected: this.isBotRowSelected(row),
                            breakpoint: this.breakpoint,
                            onSelect: () => this.openBotRow(row)
                          })
                            .bindContextMenu(this.botRowContextMenu(row), ResponseType.LongPress, orcaContextMenuOptions())
                        }, (row: HomeRow, idx: number) => this.botRowKey(group.hostId, row, idx))
                      }
                    }
                    .width('100%')
                    .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
                  }
                  .width('100%')
                }
              }, (group: BotComputerGroup) => this.botGroupKey(group))
            }
          }
          .cachedCount(6)
          .contentEndOffset(floatingTabBottomClearance(this.navIndicatorHeightVp) + 48)
          .alignListItem(ListItemAlign.Center)
          .chainAnimation(true)
          .width('100%')
          .height('100%')
          .padding({ left: horizontalInset(this.breakpoint), right: horizontalInset(this.breakpoint) })
          .scrollBar(BarState.Auto)
          .scrollBarWidth(3)
          .fadingEdge(true)
          .edgeEffect(EdgeEffect.Spring)
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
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
