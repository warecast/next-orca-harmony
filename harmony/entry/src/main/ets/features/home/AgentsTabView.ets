import { SymbolGlyphModifier } from '@kit.ArkUI';
import {
  activityRowPriority,
  isWorkingActivityRow,
  sanitizeActivityDetail
} from '../../application/activity-ranking';
import { t } from '../../i18n/harmony-i18n';
import { resolveAgentIcon } from '../../mobile/agent-icons';
import { HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { AppStore } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { OrcaIcons } from '../../ui/OrcaIcons';
import { OrcaMotion, orcaContextMenuOptions } from '../../ui/OrcaMotion';
import { OrcaGroupedCard, OrcaSkeletonCard } from '../../ui/OrcaPrimitives';
import { OrcaActivityPill, normalizeOrcaLiveState } from '../../ui/OrcaStatusIndicator';
import {
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTypography,
  contentMaxWidth,
  floatingTabBottomClearance,
  horizontalInset
} from '../../ui/OrcaTheme';
import {
  BotAvatarView,
  EmptyStateView,
  SectionHeaderView,
  StatusDot
} from '../../ui/StatusViews';
import { OrcaSwipeActionButton } from '../../ui/SwipeRows';
import { HOME_TAB_AGENTS } from './HomeTabConfig';
import {
  HomeTabControlStrip,
  resolveSelectedHostName
} from './HomeTabControlStrip';

export interface AgentGroupBucket {
  key: string;
  title: string;
  rows: HomeRow[];
}

@Component
export struct AgentsTabView {
  store: AppStore = new AppStore();
  @Prop @Watch('syncFromStore') rev: number = 0;
  @Prop breakpoint: BreakpointType = 'sm';
  onOpenSession: () => void = () => {};

  @State private hosts: PairedHost[] = [];
  @State private hostCount: number = 0;
  @State private connectedCount: number = 0;
  @State private catalogHost: string = '';
  @State private catalogLoading: boolean = false;
  @State private agentQuery: string = '';
  @State private agentsFilterCount: number = 0;
  @State private agentBuckets: AgentGroupBucket[] = [];
  @State private idleAgents: HomeRow[] = [];
  @State private idleOpen: boolean = false;
  @State private expandedCoordinators: string[] = [];
  @State private activeBotId: string = '';
  @State private activeHostId: string = '';
  @State private activeWorkspaceId: string = '';
  @State private activeSessionPane: string = '';
  @State private activeSessionId: string = '';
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
    this.agentQuery = this.store.agentQuery;
    this.agentsFilterCount = this.store.activeAgentFilterCount();
    this.idleOpen = this.store.idleOpen;
    this.expandedCoordinators = this.store.expandedCoordinators.slice();
    this.activeBotId = this.store.activeBotRow?.botId ?? this.store.activeBotId ?? '';
    this.activeHostId = this.store.currentHost?.id ?? '';
    this.activeWorkspaceId = this.store.selectedWorkspace ?? '';
    this.activeSessionPane = this.store.currentSession?.paneKey ?? '';
    this.activeSessionId = this.store.currentSession?.id ?? '';
    this.agentBuckets = this.groupedAgentBuckets();
    this.idleAgents = this.idleAgentRows();
  }

  private async handleRefresh(): Promise<void> {
    this.refreshing = true;
    try {
      await this.store.refreshAllHosts();
    } finally {
      this.refreshing = false;
    }
  }

  private rowIdentifier(row: HomeRow): string {
    if (row.key && row.key.length > 0) {
      return row.key;
    }
    const hostPart = row.hostId ? `${row.hostId}:` : '';
    return `${hostPart}${row.pane || row.workspace || row.title}`;
  }

  private isAgentRowSelected(row: HomeRow): boolean {
    if (this.activeBotId) {
      return false;
    }
    if (this.activeHostId && row.hostId && row.hostId !== this.activeHostId) {
      return false;
    }
    if (row.pane) {
      return row.pane === this.activeSessionPane || row.pane === this.activeSessionId;
    }
    if (row.workspace) {
      return row.workspace === this.activeWorkspaceId;
    }
    return false;
  }

  private activeAgentSelectionKey(): string {
    if (this.activeBotId) {
      return '';
    }
    return `${this.activeHostId}:${this.activeSessionPane || this.activeSessionId || this.activeWorkspaceId}`;
  }

  private agentRowAvatarSig(row: HomeRow): string {
    const uri = row.avatarUri ?? '';
    const uriSig = uri.length > 0 ? `${uri.length}:${uri.slice(-16)}` : '';
    return `${uriSig}:${row.mascot ?? ''}:${row.avatarColor ?? ''}:${row.avatarText ?? ''}`;
  }

  private agentRowSummarySig(row: HomeRow): string {
    const id = this.rowIdentifier(row);
    const expanded = this.expandedCoordinators.includes(id) ? 1 : 0;
    let workerSig = '';
    if (expanded === 1 && row.workers && row.workers.length > 0) {
      const parts: string[] = [];
      for (let i = 0; i < row.workers.length; i++) {
        const w = row.workers[i];
        parts.push(`${this.rowIdentifier(w)}:${w.offline ? 1 : 0}:${w.state ?? ''}:${w.unread ? 1 : 0}:${w.needsYou ?? 0}:${w.detail}`);
      }
      workerSig = parts.join(',');
    }
    return `${id}:${row.offline ? 1 : 0}:${row.stale ? 1 : 0}:${row.state ?? ''}:${row.stateWord ?? ''}:${row.unread ? 1 : 0}:${row.needsYou ?? 0}:${row.detail}:${row.age ?? ''}:${this.agentRowAvatarSig(row)}:${expanded}:${row.workerCount ?? row.workers?.length ?? 0}:${workerSig}`;
  }

  private agentBucketKey(bucket: AgentGroupBucket): string {
    const rowSigs: string[] = [];
    for (let i = 0; i < bucket.rows.length; i++) {
      rowSigs.push(this.agentRowSummarySig(bucket.rows[i]));
    }
    return `agent-bucket:${bucket.key}:${bucket.title}:${bucket.rows.length}:${this.catalogHost}:${this.activeAgentSelectionKey()}:${rowSigs.join('|')}`;
  }

  private openAgentRow(row: HomeRow): void {
    this.store.kits?.haptics.impact('selection');
    this.activeBotId = '';
    this.activeHostId = row.hostId || this.store.currentHost?.id || '';
    this.activeWorkspaceId = row.workspace ?? '';
    this.activeSessionPane = row.pane ?? '';
    this.activeSessionId = row.pane ?? '';
    this.store.activeBotRow = null;
    this.store.activeBotId = '';
    this.store.activeBotHostId = '';
    void this.store.openCatalogRow(row);
    this.onOpenSession();
  }

  private currentAgentRows(): HomeRow[] {
    return this.store.agentCatalog(this.store.catalogHost);
  }

  private visibleAgentRows(): HomeRow[] {
    const all = this.currentAgentRows();
    if (this.store.agentQuery.trim().length > 0) {
      return all;
    }
    return all.filter((row: HomeRow) => row.group !== 'idle');
  }

  private idleAgentRows(): HomeRow[] {
    return this.currentAgentRows().filter((row: HomeRow) => row.group === 'idle');
  }

  private agentRowPriority(row: HomeRow): number {
    return activityRowPriority(row, false);
  }

  private visibleAgentStateWord(row: HomeRow): string {
    const word = (row.stateWord ?? '').trim();
    if (!word) {
      return '';
    }
    if (!row.offline && isWorkingActivityRow(row, false)) {
      return sanitizeActivityDetail(word, '', true);
    }
    return word;
  }

  private visibleAgentDetail(row: HomeRow): string {
    const isRunningPillVisible = !row.offline &&
      (row.needsYou ?? 0) <= 0 &&
      isWorkingActivityRow(row, false);
    const pillLabel = isRunningPillVisible ? (row.stateWord || t('common.status.working')) : '';
    return sanitizeActivityDetail(row.detail, pillLabel, isRunningPillVisible);
  }

  private groupedAgentBuckets(): AgentGroupBucket[] {
    const rows = this.visibleAgentRows();
    const buckets: AgentGroupBucket[] = [];
    const indexByKey: Map<string, number> = new Map();
    const hostNameById: Map<string, string> = new Map();
    for (const host of this.store.hosts) {
      hostNameById.set(host.id, this.store.displayHostName(host.id, host.name));
    }
    for (const row of rows) {
      const hostId = row.hostId || '';
      const key = hostId || (row.desktopName || 'default');
      const baseName = hostNameById.get(hostId) || this.store.displayHostName(hostId, row.desktopName || '') || t('home.harmony.computer');
      const connected = hostId ? this.store.connectedIds.includes(hostId) : !row.offline;
      const title = connected ? baseName : `${baseName} · ${t('home.harmony.offline')}`;
      const existingIdx = indexByKey.get(key);
      if (existingIdx !== undefined) {
        buckets[existingIdx].rows.push(row);
      } else {
        indexByKey.set(key, buckets.length);
        buckets.push({ key: key, title: title, rows: [row] });
      }
    }
    for (const bucket of buckets) {
      bucket.rows.sort((a: HomeRow, b: HomeRow) => {
        const pDiff = this.agentRowPriority(a) - this.agentRowPriority(b);
        if (pDiff !== 0) {
          return pDiff;
        }
        return (b.activityAt ?? 0) - (a.activityAt ?? 0);
      });
    }
    return buckets;
  }

  private stateWordColor(row: HomeRow): Resource {
    if (row.state === 'failed' || row.state === 'error' || row.group === 'failed') {
      return $r('app.color.orca_destructive');
    }
    if (row.state === 'needs-you' || row.state === 'blocked' || row.state === 'permission' || row.group === 'needs-you') {
      return $r('app.color.orca_question');
    }
    return $r('app.color.orca_muted');
  }

  private agentPlaceLine(row: HomeRow): string {
    const parts: string[] = [];
    if (row.place) {
      parts.push(row.place);
    }
    if (row.executionHost && !row.place?.includes(row.executionHost)) {
      parts.push(this.store.maskText(row.executionHost));
    }
    const desktopLabel = row.desktopName ? this.store.displayHostName(row.hostId ?? '', row.desktopName) : '';
    if (desktopLabel && !row.place?.includes(desktopLabel)) {
      parts.push(desktopLabel);
    }
    return parts.join(' · ');
  }

  @Builder
  private agentSwipeStart(row: HomeRow) {
    Row() {
      OrcaSwipeActionButton({
        symbol: row.unread ? $r('sys.symbol.envelope_open') : $r('sys.symbol.bell_fill'),
        label: row.unread ? t('home.harmony.read') : t('home.harmony.unread'),
        bgColor: $r('app.color.orca_blue'),
        fgColor: $r('app.color.orca_button_primary_fg'),
        onTap: () => {
          if (row.hostId && !row.offline) {
            void this.store.markAgentRead(row.hostId, this.rowIdentifier(row), !row.unread);
          }
        }
      })
    }
    .height('92%')
    .padding({ left: OrcaSpacing.XS, right: OrcaSpacing.XS })
  }

  @Builder
  private agentSwipeEnd(row: HomeRow) {
    if (row.clearable && row.hostId && !row.offline) {
      Row() {
        OrcaSwipeActionButton({
          symbol: $r('sys.symbol.trash'),
          label: t('home.harmony.clear'),
          destructive: true,
          onTap: () => {
            void this.store.clearFinishedAgent(row.hostId!, this.rowIdentifier(row));
          }
        })
      }
      .height('92%')
      .padding({ left: OrcaSpacing.XS, right: OrcaSpacing.XS })
    }
  }

  @Builder
  private agentRowContextMenu(row: HomeRow) {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier(OrcaIcons.CHAT)
          .fontSize(OrcaIconSize.LG)
          .fontColor([$r('app.color.orca_foreground')]),
        content: t('home.harmony.openSession')
      })
        .onClick(() => this.openAgentRow(row))

      if (row.hostId && !row.offline) {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier(
            row.unread ? $r('sys.symbol.envelope_open') : $r('sys.symbol.bell_fill')
          )
            .fontSize(OrcaIconSize.LG)
            .fontColor([$r('app.color.orca_foreground')]),
          content: row.unread ? t('home.harmony.markRead') : t('home.harmony.markUnread')
        })
          .onClick(() => {
            this.store.kits?.haptics.impact('light');
            void this.store.markAgentRead(row.hostId!, this.rowIdentifier(row), !row.unread);
          })
      }

      if (row.clearable && row.hostId && !row.offline) {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.trash'))
            .fontSize(OrcaIconSize.LG)
            .fontColor([$r('app.color.orca_destructive')]),
          content: t('home.harmony.clearSession')
        })
          .contentFontColor($r('app.color.orca_destructive'))
          .onClick(() => {
            this.store.kits?.haptics.impact('medium');
            void this.store.clearFinishedAgent(row.hostId!, this.rowIdentifier(row));
          })
      }
    }
  }

  @Builder
  private agentRowContent(row: HomeRow, isChild: boolean = false, isSelected: boolean = false) {
    Column() {
      Row({ space: 10 }) {
        if (isChild) {
          Column()
            .width(2)
            .height(34)
            .borderRadius(1)
            .backgroundColor($r('app.color.orca_border'))
            .margin({ left: 10, right: 2 })
        }

        Stack() {
          StatusDot({ state: row.state || 'working', dotSize: isChild ? 7 : 8 })
        }
        .width(20)
        .height((row.unread && row.hostId && !row.offline) ? 32 : 22)
        .alignContent(Alignment.Center)

        Column({ space: 3 }) {
          Row({ space: OrcaSpacing.XSM }) {
            if (row.unread) {
              SymbolGlyph($r('sys.symbol.bell_fill'))
                .fontSize(OrcaIconSize.SM)
                .fontColor([$r('app.color.orca_question')])
            }
            Text(row.title)
              .layoutWeight(1)
              .fontSize(isChild ? $r('app.float.orca_code_size') : $r('app.float.orca_rowtitle_size'))
              .fontWeight(row.unread ? FontWeight.Bold : FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (row.forked) {
              Text(t('home.harmony.fork'))
                .fontSize($r('app.float.orca_badge_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .backgroundColor($r('app.color.orca_accent'))
                .borderRadius(OrcaRadius.PILL)
                .padding({ left: OrcaSpacing.XSM, right: OrcaSpacing.XSM, top: OrcaSpacing.XXS, bottom: OrcaSpacing.XXS })
            }
            if (row.age) {
              Text(row.age)
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
            }
            if ((row.needsYou ?? 0) > 0 && !row.offline) {
              OrcaActivityPill({
                state: 'needs_you',
                label: String(row.needsYou),
                solid: true,
                compact: true
              })
            } else if (!row.offline && (row.state === 'working' || row.state === 'monitoring' || row.state === 'running')) {
              OrcaActivityPill({
                state: normalizeOrcaLiveState(row.state),
                label: row.stateWord || '',
                compact: true
              })
            }
            if (row.unread && row.hostId && !row.offline) {
              Button(t('home.harmony.markRead'), { type: ButtonType.Capsule })
                .height(32)
                .padding({ left: 10, right: 10 })
                .fontSize($r('app.float.orca_badge_size'))
                .fontWeight(FontWeight.Medium)
                .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
                .fontColor($r('app.color.orca_blue'))
                .stateEffect(false)
                .backgroundColor($r('app.color.orca_button_secondary_bg'))
                .responseRegion({ x: -4, y: -6, width: '100%', height: 44 })
                .hoverEffect(HoverEffect.Highlight)
                .stateStyles({
                  normal: { .backgroundColor($r('app.color.orca_button_secondary_bg')) },
                  pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  this.store.kits?.haptics.impact('light');
                  void this.store.markAgentRead(row.hostId!, this.rowIdentifier(row), false);
                })
            }
          }
          .width('100%')
          .constraintSize({ minHeight: (row.unread && row.hostId && !row.offline) ? 32 : 22 })
          .alignItems(VerticalAlign.Center)

          if (this.visibleAgentStateWord(row) || this.visibleAgentDetail(row)) {
            Text() {
              if (this.visibleAgentStateWord(row)) {
                Span(this.visibleAgentStateWord(row))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.stateWordColor(row))
                if (this.visibleAgentDetail(row)) {
                  Span(' · ')
                    .fontColor($r('app.color.orca_muted'))
                }
              }
              if (this.visibleAgentDetail(row)) {
                Span(this.store.maskText(this.visibleAgentDetail(row)))
                  .fontColor($r('app.color.orca_muted'))
              }
            }
            .fontSize($r('app.float.orca_rowsubtitle_size'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          }

          if (row.agentType || row.botAgent || this.agentPlaceLine(row)) {
            Row({ space: OrcaSpacing.XSM }) {
              if (row.botAgent) {
                BotAvatarView({
                  avatarUri: row.avatarUri ?? '',
                  mascot: row.mascot ?? '',
                  avatarColor: row.avatarColor ?? '',
                  avatarText: row.avatarText ?? '',
                  avatarSize: 15
                })
              } else if (row.agentType && resolveAgentIcon(row.agentType) !== undefined) {
                Image(resolveAgentIcon(row.agentType) as Resource)
                  .width(OrcaIconSize.SM)
                  .height(OrcaIconSize.SM)
              }
              Text(this.agentPlaceLine(row) || row.agentType || '')
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }

          if (!isChild && ((row.workerCount ?? 0) > 0 || (row.workers && row.workers.length > 0))) {
            Row() {
              Text(
                `${t('home.harmony.workersCount', buildI18nParams('count', row.workerCount ?? row.workers?.length ?? 0))} ${this.expandedCoordinators.includes(this.rowIdentifier(row)) ? '⌃' : '⌄'}`
              )
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_blue'))
                .padding({ left: 10, right: 10, top: OrcaSpacing.XS, bottom: OrcaSpacing.XS })
                .borderRadius(OrcaRadius.PILL)
                .backgroundColor($r('app.color.orca_accent'))
            }
            .constraintSize({ minHeight: 44 })
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.store.kits?.haptics.impact('selection');
              this.getUIContext().animateTo({ curve: OrcaMotion.SPRING_SMOOTH }, () => {
                this.store.toggleCoordinatorExpanded(this.rowIdentifier(row));
              });
            })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .alignItems(VerticalAlign.Top)
      .width('100%')
      .constraintSize({ minHeight: isChild ? 52 : 62 })
      .padding({ left: isSelected ? (isChild ? 13 : 11) : (isChild ? 16 : 14), right: 14, top: 10, bottom: 10 })
      .opacity(row.offline ? 0.55 : 1)
      .backgroundColor(isSelected ? $r('app.color.orca_selected') : Color.Transparent)
      .borderWidth({
        left: isSelected ? 3 : 0,
        right: 0,
        top: 0,
        bottom: 0
      })
      .borderColor(isSelected ? $r('app.color.orca_blue') : Color.Transparent)
      .stateStyles({
        normal: { .backgroundColor(isSelected ? $r('app.color.orca_selected') : Color.Transparent) },
        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
      .hoverEffect(HoverEffect.Highlight)
      .accessibilityGroup(true)
      .accessibilityText(row.title)
      .onClick(() => this.openAgentRow(row))
      .bindContextMenu(this.agentRowContextMenu(row), ResponseType.LongPress, orcaContextMenuOptions())

      if (!isChild && row.workers && row.workers.length > 0 && this.expandedCoordinators.includes(this.rowIdentifier(row))) {
        Column() {
          ForEach(row.workers, (worker: HomeRow, wIdx: number) => {
            Divider().color($r('app.color.orca_border')).strokeWidth(0.5).margin({ left: 42 })
            this.agentRowContent(worker, true, this.isAgentRowSelected(worker))
          }, (worker: HomeRow, wIdx: number) => `worker:${wIdx}:${this.isAgentRowSelected(worker) ? 1 : 0}:${this.agentRowSummarySig(worker)}`)
        }
        .width('100%')
      }
    }
    .width('100%')
    .backgroundColor(Color.Transparent)
  }

  @Builder
  private agentBucketHeader(bucket: AgentGroupBucket) {
    Column() {
      Column() {
        SectionHeaderView({
          title: bucket.title,
          countText: String(bucket.rows.length),
          actionLabel: bucket.rows.some((r: HomeRow) => r.clearable === true)
            ? t('home.harmony.clear')
            : '',
          onAction: () => {
            this.store.kits?.haptics.impact('light');
            void this.store.clearAllFinishedAgents();
          }
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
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
            title: this.store.emptyTitle(HOME_TAB_AGENTS),
            subtitle: t('home.emptyState.openSettingsMobile')
          })
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, bottom: 84 })
      } else {
        Refresh({ refreshing: $$this.refreshing }) {
          List() {
            if (this.catalogLoading && this.agentBuckets.length === 0 && this.idleAgents.length === 0) {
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
            } else if (this.agentBuckets.length === 0 && this.idleAgents.length === 0) {
              ListItem() {
                EmptyStateView({
                  title: this.store.emptyTitle(HOME_TAB_AGENTS),
                  subtitle: t('home.harmony.pullToRefreshSession'),
                  actionLabel: (!!this.agentQuery.trim() || this.agentsFilterCount > 0)
                    ? t('home.bots.clearSearchAndFilters')
                    : '',
                  onAction: () => {
                    this.store.setAgentQuery('');
                    this.store.resetAgentFilters();
                  }
                })
              }
              .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
            } else {
              ForEach(this.agentBuckets, (bucket: AgentGroupBucket) => {
                ListItemGroup({
                  header: this.agentBucketHeader(bucket)
                }) {
                  ListItem() {
                    Column() {
                      OrcaGroupedCard() {
                        ForEach(bucket.rows, (row: HomeRow, idx: number) => {
                          if (idx > 0) {
                            Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 44 })
                          }
                          this.agentRowContent(row, false, this.isAgentRowSelected(row))
                        }, (row: HomeRow, idx: number) => `agent:${bucket.key}:${idx}:${this.isAgentRowSelected(row) ? 1 : 0}:${this.catalogHost}:${this.agentRowSummarySig(row)}`)
                      }
                    }
                    .width('100%')
                    .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
                  }
                  .width('100%')
                }
              }, (bucket: AgentGroupBucket) => this.agentBucketKey(bucket))

              if (this.idleAgents.length > 0 && !this.agentQuery.trim()) {
                ListItem() {
                  Column() {
                    OrcaGroupedCard() {
                      Row({ space: OrcaSpacing.SM }) {
                        Text(t('agents.list.idleCount', buildI18nParams('count', this.idleAgents.length)))
                          .fontSize($r('app.float.orca_code_size'))
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('app.color.orca_muted'))
                          .layoutWeight(1)
                        Text(this.idleOpen ? '⌃' : '⌄')
                          .fontSize($r('app.float.orca_code_size'))
                          .fontColor($r('app.color.orca_muted'))
                      }
                      .width('100%')
                      .constraintSize({ minHeight: 48 })
                      .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
                      .stateStyles({
                        normal: { .backgroundColor(Color.Transparent) },
                        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                      })
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                      .hoverEffect(HoverEffect.Highlight)
                      .onClick(() => {
                        this.store.kits?.haptics.impact('selection');
                        this.getUIContext().animateTo({ curve: OrcaMotion.SPRING_SMOOTH }, () => {
                          this.store.idleOpen = !this.store.idleOpen;
                          this.idleOpen = this.store.idleOpen;
                          this.store.notify();
                        });
                      })

                      if (this.idleOpen) {
                        ForEach(this.idleAgents, (row: HomeRow, idx: number) => {
                          Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 44 })
                          this.agentRowContent(row, false, this.isAgentRowSelected(row))
                        }, (row: HomeRow, idx: number) => `idle:${idx}:${this.isAgentRowSelected(row) ? 1 : 0}:${this.agentRowSummarySig(row)}`)
                      }
                    }
                  }
                  .width('100%')
                  .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
                  .margin({ top: 14 })
                }
                .width('100%')
              }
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
