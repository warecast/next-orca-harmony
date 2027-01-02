import { LengthMetrics, SymbolGlyphModifier } from '@kit.ArkUI';
import { KeyCode } from '@kit.InputKit';
import {
  activityRowPriority,
  isWorkingActivityRow,
  sanitizeActivityDetail
} from '../../backends/orca/services/activity-ranking';
import { RelayedServerTooLargeEntry } from '../../backends/orca/services/host-relay-servers-service';
import { UnavailableRelayedHostNotice } from '../../application/relayed-host-notice';
import {
  CardMetaSlotsConfig,
  CardMetaValues,
  DEFAULT_CARD_META_SLOTS
} from '../../application/card-meta-slots';
import { isProtocolVisible } from '../../application/protocol-filter';
import { abbreviateWorkspacePath } from '../../application/workspace-path-format';
import { t } from '../../i18n/harmony-i18n';
import { resolveAgentAvatarIcon } from '../../mobile/agent-icons';
import { resolveAgentCardPlateBg, resolveAgentIconPolicy } from '../../mobile/agent-icon-surface';
import { ComputerCard, HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { AgentStatusAvatar, AgentStatusRingWrapper } from '../../ui/AgentStatusAvatar';
import { AppIcons } from '../../ui/AppIcons';
import { AppInlineBanner } from '../../ui/AppFormRows';
import { AppMotion, appContextMenuOptions } from '../../ui/AppMotion';
import { AppFilterChip, AppSkeletonCard } from '../../ui/AppPrimitives';
import { CardMetaSlotRow } from '../../ui/CardMetaSlotRow';
import { PodPilotIconId, resolveProtocolIconId } from '../../ui/icons/AppIconRegistry';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography,
  contentMaxWidth,
  floatingTabBottomClearance,
  horizontalInset,
  appScrollBarState,
  appScrollBarWidth
} from '../../ui/AppTheme';
import {
  EmptyStateView,
  SectionHeaderView,
  StatusDot
} from '../../ui/StatusViews';
import { BotAvatarView } from '../bots/BotAvatarView';
import {
  filterUnifiedByQuery,
  isVisibleInAgentsTab,
  sortUnifiedInbox,
  UnifiedInboxItem
} from '../../application/unified-inbox';
import { UnifiedHostSummary } from '../../backends/core/backend-plugin';
import { BackendKind } from '../../backends/core/backend-types';
import { ShellStore } from '../../state/ShellStore';
import { notifyListScrollStart, notifyListScrollStop } from '../../ui/AppStatusIndicator';
import { stripMarkdownPreview } from './FeedActionCard';
import { UnifiedAgentRow } from './UnifiedInboxRows';
import { HOME_TAB_AGENTS } from './HomeTabConfig';
import {
  HomeTabControlStrip,
  resolveSelectedHostName
} from './HomeTabControlStrip';
import { appAccent } from '../../ui/AppAccentTheme';

export interface AgentGroupBucket {
  key: string;
  title: string;
  baseName?: string;
  connected: boolean;
  rows: HomeRow[];
}

function visibleAgentBucketRows(store: OrcaBackendStore): HomeRow[] {
  const all = store.catalogStore.agentCatalog(store.catalogStore.catalogHost);
  return store.catalogStore.agentQuery.trim().length > 0
    ? all
    : all.filter((row: HomeRow) => row.group !== 'idle');
}

function agentBucketKeyForRow(row: HomeRow): string {
  return row.hostId || (row.desktopName || 'default');
}

function isAgentRowOffline(store: OrcaBackendStore, row: HomeRow): boolean {
  if (row.offline === true) {
    return true;
  }
  if (row.hostId) {
    return !store.catalogStore.connectedIds.includes(row.hostId);
  }
  return false;
}

function sortAgentBucketRows(rows: HomeRow[]): HomeRow[] {
  return rows.slice().sort((a: HomeRow, b: HomeRow) => {
    const pDiff = activityRowPriority(a, false) - activityRowPriority(b, false);
    if (pDiff !== 0) {
      return pDiff;
    }
    return (b.activityAt ?? 0) - (a.activityAt ?? 0);
  });
}

@ComponentV2
struct AgentBucketSectionHeader {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param bucketKey: string = '';
  @Param baseName: string = '';
  @Param fallbackBreakpoint: BreakpointType = 'sm';
  @Param collapsed: boolean = false;
  @Event onToggle: () => void = () => {};
  @Event onClear: () => void = () => {};

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.fallbackBreakpoint;
  }

  @Computed
  get bucketRows(): HomeRow[] {
    return visibleAgentBucketRows(this.store).filter(
      (row: HomeRow) => agentBucketKeyForRow(row) === this.bucketKey
    );
  }

  @Computed
  get resolvedTitle(): string {
    const host = this.store.catalogStore.hosts.find((h: PairedHost) => h.id === this.bucketKey);
    if (host) {
      const name = this.store.displayHostName(host.id, host.name);
      return this.store.catalogStore.connectedIds.includes(host.id)
        ? name
        : `${name} · ${t('home.harmony.offline')}`;
    }
    if (this.bucketKey === 'idle') {
      return this.baseName || t('common.status.idle');
    }
    const firstHostId = this.bucketRows.find((r: HomeRow) => !!r.hostId)?.hostId ?? '';
    const resolvedBase = this.baseName ||
      this.store.displayHostName(firstHostId, this.bucketRows[0]?.desktopName || '') ||
      t('home.harmony.computer');
    const connected = firstHostId
      ? this.store.catalogStore.connectedIds.includes(firstHostId)
      : (this.bucketRows.length === 0 || !this.bucketRows.every((r: HomeRow) => r.offline === true));
    return connected ? resolvedBase : `${resolvedBase} · ${t('home.harmony.offline')}`;
  }

  @Computed
  get hasClearable(): boolean {
    return this.bucketRows.some((r: HomeRow) => r.clearable === true);
  }

  build() {
    Column() {
      Column() {
        SectionHeaderView({
          title: this.resolvedTitle,
          countText: String(this.bucketRows.length),
          leadingIconId: resolveProtocolIconId('orca'),
          actionLabel: this.hasClearable ? t('home.harmony.clear') : '',
          collapsible: true,
          collapsed: this.collapsed,
          onToggle: () => this.onToggle(),
          onAction: () => this.onClear()
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }
}

@ComponentV2
struct AgentBucketCardList {
  @Param compact: boolean = false;
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param bucketKey: string = '';
  @Param fallbackBreakpoint: BreakpointType = 'sm';
  @Param focusedRowId: string = '';
  @Param cardMetaSlots: CardMetaSlotsConfig = DEFAULT_CARD_META_SLOTS;
  @Event onOpenRow: (row: HomeRow) => void = () => {};

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.fallbackBreakpoint;
  }

  @Computed
  get bucketRows(): HomeRow[] {
    return sortAgentBucketRows(
      visibleAgentBucketRows(this.store).filter(
        (row: HomeRow) => agentBucketKeyForRow(row) === this.bucketKey
      )
    );
  }

  build() {
    Column() {
      Column() {
        Repeat(this.bucketRows)
          .each((ri: RepeatItem<HomeRow>) => {
            Column() {
              if (ri.index > 0) {
                Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 44 })
              }
              AgentRowItem({
                compact: this.compact,
                store: this.store,
                row: ri.item,
                isChild: false,
                isFocused: !!this.focusedRowId && agentRowId(ri.item) === this.focusedRowId,
                cardMetaSlots: this.store.settingsState
                  ? this.store.settingsState.getCardMetaSlotsForHost(`orca:${ri.item.hostId || this.bucketKey}`)
                  : this.cardMetaSlots,
                onOpenRow: (r: HomeRow) => this.onOpenRow(r)
              })
            }
            .width('100%')
          })
          .key((row: HomeRow) => `agent:${this.bucketKey}:${agentRowId(row)}:${row.offline ? 1 : 0}`)
      }
      .width('100%')
      .backgroundColor(appAccent.cardBg)
      .borderRadius(AppRadius.CARD)
      .border({ width: 0.5, color: appAccent.cardBorder })
      .clip(true)
    }
    .width('100%')
    .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
  }
}

const EMPTY_AGENT_ROW: HomeRow = {
  title: '',
  detail: '',
  workspace: '',
  pane: ''
};

function agentRowId(row: HomeRow): string {
  if (row.key && row.key.length > 0) {
    return row.key;
  }
  const hostPart = row.hostId ? `${row.hostId}:` : '';
  return `${hostPart}${row.pane || row.workspace || row.title}`;
}

@ComponentV2
struct AgentRowItem {
  @Param compact: boolean = false;
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param row: HomeRow = EMPTY_AGENT_ROW;
  @Param isChild: boolean = false;
  @Param isFocused: boolean = false;
  @Param cardMetaSlots: CardMetaSlotsConfig = DEFAULT_CARD_META_SLOTS;
  @Event onOpenRow: (row: HomeRow) => void = () => {};

  @Local private hovered: boolean = false;

  private rowOffline(row: HomeRow = this.row): boolean {
    return isAgentRowOffline(this.store, row);
  }

  private isRowSelected(): boolean {
    const activeBotId = this.store.activeBotRow?.botId ?? this.store.activeBotId ?? '';
    if (activeBotId) {
      return false;
    }
    const activeHostId = this.store.catalogStore.currentHost?.id ?? '';
    if (activeHostId && this.row.hostId && this.row.hostId !== activeHostId) {
      return false;
    }
    if (this.row.pane) {
      const paneKey = this.store.currentSession?.paneKey ?? '';
      const sessionId = this.store.currentSession?.id ?? '';
      return this.row.pane === paneKey || this.row.pane === sessionId;
    }
    if (this.row.workspace) {
      return this.row.workspace === (this.store.catalogStore.selectedWorkspace ?? '');
    }
    return false;
  }

  private visibleAgentStateWord(row: HomeRow): string {
    const word = (row.stateWord ?? '').trim();
    if (!word) {
      return '';
    }
    const lower = word.toLowerCase();
    if (!this.rowOffline(row) && (lower === 'waiting' || lower === 'waiting...' || lower === '等待' || lower === '等待中')) {
      return '';
    }
    if (!this.rowOffline(row) && isWorkingActivityRow(row, false)) {
      return sanitizeActivityDetail(word, '', true);
    }
    return word;
  }

  private visibleAgentDetail(row: HomeRow): string {
    const isRunningPillVisible = !this.rowOffline(row) &&
      (row.needsYou ?? 0) <= 0 &&
      isWorkingActivityRow(row, false);
    const pillLabel = isRunningPillVisible ? (row.stateWord || t('common.status.working')) : '';
    return stripMarkdownPreview(sanitizeActivityDetail(row.detail, pillLabel, isRunningPillVisible));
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
  private agentRowContextMenu(row: HomeRow) {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier(AppIcons.CHAT)
          .fontSize(AppIconSize.LG)
          .fontColor([$r('app.color.orca_foreground')]),
        content: t('home.harmony.openSession')
      })
        .onClick(() => this.onOpenRow(row))

      if (row.hostId && !this.rowOffline(row)) {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier(
            row.unread ? $r('sys.symbol.envelope_open') : $r('sys.symbol.bell_fill')
          )
            .fontSize(AppIconSize.LG)
            .fontColor([$r('app.color.orca_foreground')]),
          content: row.unread ? t('home.harmony.markRead') : t('home.harmony.markUnread')
        })
          .onClick(() => {
            this.store.kits?.haptics.impact('light');
            void this.store.markAgentRead(row.hostId!, agentRowId(row), !row.unread);
          })
      }

      if (row.clearable && row.hostId && !this.rowOffline(row)) {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.trash'))
            .fontSize(AppIconSize.LG)
            .fontColor([$r('app.color.orca_destructive')]),
          content: t('home.harmony.clearSession')
        })
          .contentFontColor($r('app.color.orca_destructive'))
          .onClick(() => {
            this.store.kits?.haptics.impact('medium');
            void this.store.clearFinishedAgent(row.hostId!, agentRowId(row));
          })
      }
    }
  }

  @Builder
  private rowActions() {
    if (this.row.forked) {
      Text(t('home.harmony.fork'))
        .fontSize($r('app.float.orca_badge_size'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.orca_muted'))
        .backgroundColor($r('app.color.orca_accent'))
        .borderRadius(AppRadius.PILL)
        .padding({ left: AppSpacing.XSM, right: AppSpacing.XSM, top: AppSpacing.XXS, bottom: AppSpacing.XXS })
    }
    if (this.row.unread && this.row.hostId && !this.rowOffline()) {
      Button({ type: ButtonType.Capsule, buttonStyle: ButtonStyleMode.NORMAL }) {
        Text(t('home.harmony.markRead'))
          .fontSize($r('app.float.orca_badge_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor(appAccent.accent)
          .maxLines(1)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
      }
        .height(26)
        .padding({ left: 9, right: 9 })
        .flexShrink(0)
        .stateEffect(false)
        .backgroundColor($r('app.color.orca_button_secondary_bg'))
        .border({ width: 0.5, color: appAccent.cardBorder })
        .responseRegion({ x: -4, y: -9, width: '108%', height: AppTouch.ICON_BUTTON })
        .hoverEffect(HoverEffect.Highlight)
        .stateStyles({
          normal: { .backgroundColor($r('app.color.orca_button_secondary_bg')) },
          pressed: { .backgroundColor($r('app.color.orca_pressed')) }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
        .onClick(() => {
          this.store.kits?.haptics.impact('light');
          void this.store.markAgentRead(this.row.hostId!, agentRowId(this.row), false);
        })
    }
  }

  private resolvedAvatarState(): string {
    if (this.rowOffline()) {
      return 'offline';
    }
    if ((this.row.needsYou ?? 0) > 0) {
      return 'needs_you';
    }
    if (this.row.state === 'failed' || this.row.state === 'error' || this.row.group === 'failed') {
      return 'error';
    }
    return this.row.state || 'idle';
  }

  private resolvedStatusLabel(): string {
    if (this.rowOffline()) {
      return t('home.harmony.offline');
    }
    if ((this.row.needsYou ?? 0) > 0) {
      return `${t('common.status.needsYou')} ${this.row.needsYou}`;
    }
    const word = this.visibleAgentStateWord(this.row);
    if (word.length > 0) {
      return word;
    }
    const state = this.resolvedAvatarState();
    if (state === 'working' || state === 'running') {
      return t('common.status.working');
    }
    if (state === 'done' || state === 'completed') {
      return t('common.status.done');
    }
    if (state === 'error') {
      return t('common.status.error');
    }
    return '';
  }

  private lookupWorkspaceCard(row: HomeRow): ComputerCard | null {
    if (!row.workspace) {
      return null;
    }
    const groups = this.store.catalogStore.workspaceGroups;
    for (let i = 0; i < groups.length; i++) {
      const grp = groups[i];
      if (row.hostId && grp.hostId !== row.hostId) {
        continue;
      }
      for (let j = 0; j < grp.flatCards.length; j++) {
        if (grp.flatCards[j].id === row.workspace) {
          return grp.flatCards[j];
        }
      }
    }
    return null;
  }

  private lookupCachedDiffCount(row: HomeRow): number | undefined {
    if (!row.hostId || !row.workspace) {
      return undefined;
    }
    const list = this.store.catalogStore.hostCatalogs.get(row.hostId);
    if (!list) {
      return undefined;
    }
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === row.workspace) {
        const raw = list[i].raw as Record<string, Object>;
        if (typeof raw['changedFiles'] === 'number' && Number.isFinite(raw['changedFiles'] as number)) {
          return raw['changedFiles'] as number;
        }
        if (typeof raw['diffCount'] === 'number' && Number.isFinite(raw['diffCount'] as number)) {
          return raw['diffCount'] as number;
        }
        return undefined;
      }
    }
    return undefined;
  }

  private agentMetaValues(): CardMetaValues {
    const card = this.lookupWorkspaceCard(this.row);
    const hostLabel = this.row.desktopName
      ? this.store.displayHostName(this.row.hostId ?? '', this.row.desktopName)
      : (this.row.executionHost ? this.store.maskText(this.row.executionHost) : '');
    const rawPath = card?.path ? this.store.maskText(card.path) : '';
    const cwdLabel = rawPath.length > 0
      ? abbreviateWorkspacePath(rawPath)
      : (this.row.place || card?.repo || '');
    const hasAgentIcon = !this.row.botAgent && !!this.row.agentType && resolveAgentAvatarIcon(this.row.agentType) !== undefined;
    return {
      host: hostLabel,
      cwd: cwdLabel,
      statusLabel: this.resolvedStatusLabel(),
      statusState: this.resolvedAvatarState(),
      statusSolid: (this.row.needsYou ?? 0) > 0 || this.resolvedAvatarState() === 'error',
      worktree: card?.branch ?? '',
      diffCount: this.lookupCachedDiffCount(this.row),
      pr: card?.pr ?? '',
      workspace: card?.title || this.row.place || '',
      repo: card?.repo ?? '',
      path: rawPath || cwdLabel,
      agent: this.row.agentType ?? '',
      terminalTitle: this.row.title,
      backend: 'Orca',
      pane: this.row.pane || '',
      avatarShowsAgentIcon: hasAgentIcon
    };
  }

  @Builder
  private agentBotAvatarInner() {
    BotAvatarView({
      avatarUri: this.row.avatarUri ?? '',
      mascot: this.row.mascot ?? '',
      avatarColor: this.row.avatarColor ?? '',
      avatarText: this.row.avatarText ?? '',
      avatarSize: this.isChild ? 26 : 32
    })
  }

  build() {
    Column() {
      Column({ space: AppSpacing.XS }) {
        Row({ space: 10 }) {
          if (this.isChild) {
            Column()
              .width(2)
              .height(34)
              .borderRadius(1)
              .backgroundColor(appAccent.cardBorder)
              .margin({ left: 10, right: 2 })
          }

          if (this.row.botAgent) {
            AgentStatusRingWrapper({
              state: this.resolvedAvatarState(),
              avatarSize: this.isChild ? 26 : 32,
              cutoutColor: appAccent.cardBg,
              dimmed: this.rowOffline()
            }) {
              this.agentBotAvatarInner()
            }
          } else {
            AgentStatusAvatar({
              state: this.resolvedAvatarState(),
              agentIcon: this.row.agentType ? resolveAgentAvatarIcon(this.row.agentType) : undefined,
              tintAgentIcon: false,
              agentSurfaceBg: this.row.agentType
                ? (resolveAgentIconPolicy(this.row.agentType) === 'trial'
                  ? appAccent.cardBg
                  : (resolveAgentCardPlateBg(this.row.agentType, appAccent.isDark) || null))
                : null,
              fallbackIconId: 'agent_working',
              allowFallbackGlass: !(this.row.agentType && this.row.agentType.trim().length > 0),
              avatarSize: this.isChild ? 26 : 32,
              cutoutColor: appAccent.cardBg,
              dimmed: this.rowOffline()
            })
          }

          Column({ space: 3 }) {
            Row({ space: AppSpacing.XSM }) {
              if (this.row.unread && !this.rowOffline()) {
                Row()
                  .width(7)
                  .height(7)
                  .borderRadius(99)
                  .backgroundColor(appAccent.accent)
                  .flexShrink(0)
              }
              Text(this.row.title)
                .layoutWeight(1)
                .constraintSize({ minWidth: 0 })
                .fontSize(this.isChild ? $r('app.float.orca_code_size') : $r('app.float.orca_rowtitle_size'))
                .fontWeight((this.row.unread && !this.rowOffline()) ? FontWeight.Bold : FontWeight.Medium)
                .fontColor($r('app.color.orca_foreground'))
                .maxLines(this.compact ? 2 : 1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (this.row.age) {
                Text(this.row.age)
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontColor($r('app.color.orca_muted'))
              }
              if (!this.compact) {
                this.rowActions()
              }
            }
            .width('100%')
            .constraintSize({ minHeight: (this.row.unread && this.row.hostId && !this.rowOffline() && !this.compact) ? 32 : 22 })
            .alignItems(VerticalAlign.Center)

            if (
              this.compact &&
              (this.row.forked || (this.row.unread && this.row.hostId && !this.rowOffline()))
            ) {
              Flex({
                wrap: FlexWrap.Wrap,
                alignItems: ItemAlign.Center,
                space: { main: LengthMetrics.vp(AppSpacing.XSM), cross: LengthMetrics.vp(AppSpacing.XS) }
              }) {
                this.rowActions()
              }
              .width('100%')
            }

            CardMetaSlotRow({
              config: this.cardMetaSlots,
              values: this.agentMetaValues(),
              compact: true
            })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .alignItems(VerticalAlign.Center)
        .width('100%')

        if (this.visibleAgentDetail(this.row)) {
          Text(this.store.maskText(this.visibleAgentDetail(this.row)))
            .fontSize($r('app.float.orca_rowsubtitle_size'))
            .lineHeight($r('app.float.orca_rowsubtitle_line'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }

        if (!this.isChild && ((this.row.workerCount ?? 0) > 0 || (this.row.workers && this.row.workers.length > 0))) {
          Row() {
            Text(
              `${t('home.harmony.workersCount', buildI18nParams('count', this.row.workerCount ?? this.row.workers?.length ?? 0))} ${this.store.catalogStore.expandedCoordinators.includes(agentRowId(this.row)) ? '⌃' : '⌄'}`
            )
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor(appAccent.accent)
              .padding({ left: 10, right: 10, top: AppSpacing.XS, bottom: AppSpacing.XS })
              .borderRadius(AppRadius.PILL)
              .backgroundColor($r('app.color.orca_accent'))
          }
          .constraintSize({ minHeight: 44 })
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.store.kits?.haptics.impact('selection');
            this.getUIContext().animateTo({ curve: AppMotion.SPRING_SMOOTH }, () => {
              this.store.toggleCoordinatorExpanded(agentRowId(this.row));
            });
          })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .constraintSize({ minHeight: this.isChild ? 52 : 62 })
      .padding({
        left: this.isChild ? 16 : 14,
        right: 14,
        top: 10,
        bottom: 10
      })
      .opacity(this.rowOffline() ? 0.55 : 1)
      .backgroundColor(
        (this.isRowSelected() || this.isFocused)
          ? appAccent.selectedBg
          : (this.hovered ? $r('app.color.orca_accent') : Color.Transparent)
      )
      .stateStyles({
        normal: {
          .backgroundColor(
            (this.isRowSelected() || this.isFocused)
              ? appAccent.selectedBg
              : (this.hovered ? $r('app.color.orca_accent') : Color.Transparent)
          )
        },
        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
      .hoverEffect(HoverEffect.Highlight)
      .onHover((isHover: boolean) => {
        this.hovered = isHover;
      })
      .accessibilityGroup(true)
      .accessibilityText(this.row.title)
      .onClick(() => this.onOpenRow(this.row))
      .bindContextMenu(this.agentRowContextMenu(this.row), ResponseType.LongPress, appContextMenuOptions())

      if (!this.isChild && this.row.workers && this.row.workers.length > 0 && this.store.catalogStore.expandedCoordinators.includes(agentRowId(this.row))) {
        Column() {
          Repeat(this.row.workers)
            .each((ri: RepeatItem<HomeRow>) => {
              Column() {
                Divider().color(appAccent.cardBorder).strokeWidth(0.5).margin({ left: 42 })
                AgentRowItem({
                  compact: this.compact,
                  store: this.store,
                  row: ri.item,
                  isChild: true,
                  isFocused: false,
                  cardMetaSlots: this.cardMetaSlots,
                  onOpenRow: (r: HomeRow) => this.onOpenRow(r)
                })
              }
              .width('100%')
            })
            .key((worker: HomeRow) => `worker:${agentRowId(this.row)}:${agentRowId(worker)}`)
        }
        .width('100%')
      }
    }
    .width('100%')
    .backgroundColor(Color.Transparent)
  }
}

interface ExternalProjectGroup {
  key: string;
  backend: BackendKind;
  hostId: string;
  hostName: string;
  name: string;
  path: string;
  items: UnifiedInboxItem[];
  needsYouCount: number;
  workingCount: number;
}

@ComponentV2
export struct AgentsTabView {
  @Param shell: ShellStore = new ShellStore();
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Param inSplitPane: boolean = false;
  @Param scrollToTopTrigger: number = 0;
  @Event onOpenSession: () => void = () => {};
  @Event onOpenProtocolHost: (backend: BackendKind, hostId: string, initialNewCwd?: string) => void = () => {};
  @Event onOpenProtocolTerminal: (backend: BackendKind, hostId: string, targetId: string) => void = () => {};

  @Local private refreshing: boolean = false;
  private refreshInFlight: boolean = false;
  @Local private focusedIndex: number = -1;
  @Local private idleToggleHovered: boolean = false;
  @Local private externalGroupMode: 'project' | 'host' = 'project';
  @Local private collapsedAgentBuckets: string[] = [];
  @Local private collapsedExternalProjects: string[] = [];
  @Local private collapsedExternalHosts: string[] = [];

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  private readonly listScroller: Scroller = new Scroller();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  @Monitor('scrollToTopTrigger')
  onScrollToTopTrigger(): void {
    if (this.scrollToTopTrigger > 0) {
      try {
        this.listScroller.scrollTo({ xOffset: 0, yOffset: 0, animation: { duration: 220, curve: Curve.EaseOut } });
      } catch {
        // Ignore if scroller is not attached
      }
    }
  }

  private async handleRefresh(): Promise<void> {
    if (this.refreshInFlight) {
      return;
    }
    this.refreshInFlight = true;
    this.refreshing = true;
    try {
      this.shell.onNetworkAvailable('orca');
      await Promise.all([
        this.store.refreshAllHosts(),
        this.shell.refreshAllExternalHosts('orca')
      ]);
    } finally {
      this.refreshInFlight = false;
      this.refreshing = false;
    }
  }

  private isOrcaProtocolVisible(): boolean {
    return isProtocolVisible('orca', this.store.settingsState.hiddenAgentProtocols);
  }

  @Computed
  get agentsFilterCount(): number {
    return this.store.activeAgentFilterCount();
  }

  @Computed
  get idleAgents(): HomeRow[] {
    if (!this.isOrcaProtocolVisible()) {
      return [];
    }
    return this.store.catalogStore.agentCatalog(this.store.catalogStore.catalogHost).filter((row: HomeRow) => row.group === 'idle');
  }

  @Computed
  get agentBuckets(): AgentGroupBucket[] {
    if (!this.isOrcaProtocolVisible()) {
      return [];
    }
    const rows = visibleAgentBucketRows(this.store);
    const buckets: AgentGroupBucket[] = [];
    const indexByKey: Map<string, number> = new Map();
    const hostNameById: Map<string, string> = new Map();
    for (const host of this.store.catalogStore.hosts) {
      hostNameById.set(host.id, this.store.displayHostName(host.id, host.name));
    }
    for (const row of rows) {
      const hostId = row.hostId || '';
      const key = agentBucketKeyForRow(row);
      const baseName = hostNameById.get(hostId) || this.store.displayHostName(hostId, row.desktopName || '') || t('home.harmony.computer');
      const connected = hostId ? this.store.catalogStore.connectedIds.includes(hostId) : !row.offline;
      const title = connected ? baseName : `${baseName} · ${t('home.harmony.offline')}`;
      const existingIdx = indexByKey.get(key);
      if (existingIdx !== undefined) {
        buckets[existingIdx].rows.push(row);
      } else {
        indexByKey.set(key, buckets.length);
        buckets.push({ key: key, title: title, baseName: baseName, connected: connected, rows: [row] });
      }
    }
    for (const bucket of buckets) {
      bucket.rows = sortAgentBucketRows(bucket.rows);
    }
    return buckets;
  }

  private focusedAgentRowId(): string {
    const flat = this.flatNavRows;
    if (this.focusedIndex < 0 || this.focusedIndex >= flat.length) {
      return '';
    }
    return agentRowId(flat[this.focusedIndex]);
  }

  @Computed
  get flatNavRows(): HomeRow[] {
    const flat: HomeRow[] = [];
    for (const bucket of this.agentBuckets) {
      if (this.isAgentBucketCollapsed(bucket.key)) {
        continue;
      }
      for (const row of bucket.rows) {
        flat.push(row);
      }
    }
    if (this.store.catalogStore.idleOpen && !this.store.catalogStore.agentQuery.trim()) {
      for (const row of this.idleAgents) {
        flat.push(row);
      }
    }
    return flat;
  }

  private isAgentRowFocused(row: HomeRow): boolean {
    const flat = this.flatNavRows;
    if (this.focusedIndex < 0 || this.focusedIndex >= flat.length) {
      return false;
    }
    return agentRowId(flat[this.focusedIndex]) === agentRowId(row);
  }

  private bucketIndexForFlatIndex(flatIdx: number): number {
    let offset = 0;
    const buckets = this.agentBuckets;
    for (let i = 0; i < buckets.length; i++) {
      if (this.isAgentBucketCollapsed(buckets[i].key)) {
        continue;
      }
      offset += buckets[i].rows.length;
      if (flatIdx < offset) {
        return i;
      }
    }
    return buckets.length;
  }

  private handleListKeyEvent(event: KeyEvent): void {
    if (event.type !== KeyType.Down) {
      return;
    }
    const flat = this.flatNavRows;
    if (flat.length === 0) {
      return;
    }
    if (event.keyCode === KeyCode.KEYCODE_DPAD_DOWN) {
      const next = this.focusedIndex < 0 ? 0 : Math.min(flat.length - 1, this.focusedIndex + 1);
      this.focusedIndex = next;
      const groupIdx = this.bucketIndexForFlatIndex(next);
      if (groupIdx >= 0) {
        this.listScroller.scrollToIndex(groupIdx, true, ScrollAlign.AUTO);
      }
    } else if (event.keyCode === KeyCode.KEYCODE_DPAD_UP) {
      const next = this.focusedIndex <= 0 ? 0 : this.focusedIndex - 1;
      this.focusedIndex = next;
      const groupIdx = this.bucketIndexForFlatIndex(next);
      if (groupIdx >= 0) {
        this.listScroller.scrollToIndex(groupIdx, true, ScrollAlign.AUTO);
      }
    } else if (event.keyCode === KeyCode.KEYCODE_ENTER || event.keyCode === KeyCode.KEYCODE_NUMPAD_ENTER) {
      const targetIdx = this.focusedIndex >= 0 && this.focusedIndex < flat.length ? this.focusedIndex : 0;
      this.openAgentRow(flat[targetIdx]);
    }
  }

  private unavailableRelayedNotices(): UnavailableRelayedHostNotice[] {
    if (this.store.demoModeEnabled || !this.isOrcaProtocolVisible()) {
      return [];
    }
    return this.store.catalogStore.unavailableRelayedHosts(this.store.catalogStore.catalogHost);
  }

  private unavailableNoticeMessage(entry: UnavailableRelayedHostNotice): string {
    const base = this.store.catalogStore.unavailableMessageForExecutionHost(entry.desktopHostId, entry.hostId);
    return entry.hasCachedSnapshot ? `${base}\n${t('hosts.relay.offlineSnapshotHint')}` : base;
  }

  private openAgentRow(row: HomeRow): void {
    this.store.kits?.haptics.impact('selection');
    this.store.activeBotRow = null;
    this.store.activeBotId = '';
    this.store.activeBotHostId = '';
    void this.store.openCatalogRow(row);
    this.onOpenSession();
  }

  @Computed
  private get hasAnyExternalHosts(): boolean {
    const _rev = this.rev;
    void _rev;
    return this.shell.peekListAllHosts().some((h: UnifiedHostSummary) => h.backend !== 'orca');
  }

  @Computed
  private get cachedVisibleExternalHosts(): UnifiedHostSummary[] {
    const _rev = this.rev;
    void _rev;
    if (this.store.catalogStore.catalogHost.length > 0) {
      return [];
    }
    const hidden = this.store.settingsState.hiddenAgentProtocols;
    return this.shell.peekListAllHosts().filter((h: UnifiedHostSummary) => {
      if (h.backend === 'orca' || !isProtocolVisible(h.backend, hidden)) {
        return false;
      }
      if (h.backend === 'herdr') {
        return (this.cachedExternalItemsByHostKey.get(`${h.backend}:${h.hostId}`)?.length ?? 0) > 0;
      }
      return true;
    });
  }

  private visibleExternalHosts(): UnifiedHostSummary[] {
    return this.cachedVisibleExternalHosts;
  }

  @Computed
  private get cachedExternalItemsByHostKey(): Map<string, UnifiedInboxItem[]> {
    const _rev = this.rev;
    void _rev;
    const map = new Map<string, UnifiedInboxItem[]>();
    if (this.store.catalogStore.catalogHost.length > 0) {
      return map;
    }
    const hidden = this.store.settingsState.hiddenAgentProtocols;
    const query = this.store.catalogStore.agentQuery.trim();
    const filtered = filterUnifiedByQuery(this.shell.peekCollectUnifiedInbox('orca'), query)
      .filter((item: UnifiedInboxItem) => item.isBackgroundCli !== true);
    const activeOnly = query.length > 0
      ? filtered
      : filtered.filter((item: UnifiedInboxItem) => isVisibleInAgentsTab(item));
    for (let i = 0; i < activeOnly.length; i++) {
      const item = activeOnly[i];
      if (!isProtocolVisible(item.backend, hidden)) {
        continue;
      }
      const hostKey = `${item.backend}:${item.hostId}`;
      let list = map.get(hostKey);
      if (!list) {
        list = [];
        map.set(hostKey, list);
      }
      list.push(item);
    }
    map.forEach((list: UnifiedInboxItem[], key: string) => {
      map.set(key, sortUnifiedInbox(list));
    });
    return map;
  }

  private externalItemsForHost(host: UnifiedHostSummary): UnifiedInboxItem[] {
    return this.cachedExternalItemsByHostKey.get(`${host.backend}:${host.hostId}`) ?? [];
  }

  private effectiveExternalGroupMode(): 'project' | 'host' {
    if (this.store.groupBy === 'desktop') {
      return 'host';
    }
    return this.externalGroupMode;
  }

  @Computed
  private get cachedExternalProjectGroups(): ExternalProjectGroup[] {
    const _rev = this.rev;
    void _rev;
    if (this.store.catalogStore.catalogHost.length > 0) {
      return [];
    }
    const hidden = this.store.settingsState.hiddenAgentProtocols;
    const query = this.store.catalogStore.agentQuery.trim();
    const filtered = filterUnifiedByQuery(this.shell.peekCollectUnifiedInbox('orca'), query)
      .filter((item: UnifiedInboxItem) => item.isBackgroundCli !== true);
    const items = query.length > 0
      ? filtered
      : filtered.filter((item: UnifiedInboxItem) => isVisibleInAgentsTab(item));
    const map = new Map<string, ExternalProjectGroup>();
    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      if (!isProtocolVisible(item.backend, hidden)) {
        continue;
      }
      const projectPath = item.workspace || '';
      const rawName = item.groupName || (projectPath.length > 0
        ? (projectPath.split('/').pop() || projectPath)
        : (item.hostName || item.backend));
      const groupId = item.groupKey ? `space:${item.groupKey}` : (projectPath || item.hostName);
      const key = `${item.backend}:${item.hostId}:${groupId}`;
      let grp = map.get(key);
      if (!grp) {
        grp = {
          key,
          backend: item.backend,
          hostId: item.hostId,
          hostName: item.hostName,
          name: rawName,
          path: projectPath,
          items: [],
          needsYouCount: 0,
          workingCount: 0
        };
        map.set(key, grp);
      }
      grp.items.push(item);
      if (item.attention === 'needs_you') {
        grp.needsYouCount += 1;
      } else if (item.attention === 'working') {
        grp.workingCount += 1;
      }
    }
    const groups: ExternalProjectGroup[] = [];
    map.forEach((grp: ExternalProjectGroup) => {
      grp.items = sortUnifiedInbox(grp.items);
      groups.push(grp);
    });
    return groups;
  }

  @Computed
  private get cachedExternalProjectGroupMap(): Map<string, ExternalProjectGroup> {
    const map = new Map<string, ExternalProjectGroup>();
    const groups = this.cachedExternalProjectGroups;
    for (let i = 0; i < groups.length; i++) {
      map.set(groups[i].key, groups[i]);
    }
    return map;
  }

  private externalProjectGroups(): ExternalProjectGroup[] {
    return this.cachedExternalProjectGroups;
  }

  private isAgentBucketCollapsed(key: string): boolean {
    return this.collapsedAgentBuckets.indexOf(key) >= 0;
  }

  private toggleAgentBucketCollapsed(key: string): void {
    this.store.kits?.haptics.impact('selection');
    this.getUIContext().animateTo(
      { duration: AppMotion.DURATION_STANDARD, curve: AppMotion.FLUID_CURVE },
      () => {
        const idx = this.collapsedAgentBuckets.indexOf(key);
        const next = this.collapsedAgentBuckets.slice();
        if (idx >= 0) {
          next.splice(idx, 1);
        } else {
          next.push(key);
        }
        this.collapsedAgentBuckets = next;
      }
    );
  }

  private isExternalProjectCollapsed(key: string): boolean {
    return this.collapsedExternalProjects.indexOf(key) >= 0;
  }

  private toggleExternalProjectCollapsed(key: string): void {
    this.store.kits?.haptics.impact('selection');
    this.getUIContext().animateTo(
      { duration: AppMotion.DURATION_STANDARD, curve: AppMotion.FLUID_CURVE },
      () => {
        const idx = this.collapsedExternalProjects.indexOf(key);
        const next = this.collapsedExternalProjects.slice();
        if (idx >= 0) {
          next.splice(idx, 1);
        } else {
          next.push(key);
        }
        this.collapsedExternalProjects = next;
      }
    );
  }

  private externalHostCollapseKey(backend: string, hostId: string): string {
    return `${backend}:${hostId}`;
  }

  private isExternalHostCollapsed(backend: string, hostId: string): boolean {
    return this.collapsedExternalHosts.indexOf(this.externalHostCollapseKey(backend, hostId)) >= 0;
  }

  private toggleExternalHostCollapsed(backend: string, hostId: string): void {
    this.store.kits?.haptics.impact('selection');
    const key = this.externalHostCollapseKey(backend, hostId);
    this.getUIContext().animateTo(
      { duration: AppMotion.DURATION_STANDARD, curve: AppMotion.FLUID_CURVE },
      () => {
        const idx = this.collapsedExternalHosts.indexOf(key);
        const next = this.collapsedExternalHosts.slice();
        if (idx >= 0) {
          next.splice(idx, 1);
        } else {
          next.push(key);
        }
        this.collapsedExternalHosts = next;
      }
    );
  }

  private findExternalProjectGroup(groupKey: string): ExternalProjectGroup | undefined {
    return this.cachedExternalProjectGroupMap.get(groupKey);
  }

  private findExternalHost(backend: string, hostId: string): UnifiedHostSummary | undefined {
    return this.visibleExternalHosts().find((h: UnifiedHostSummary) => h.backend === backend && h.hostId === hostId);
  }

  private externalProjectHeaderTitle(groupKey: string): string {
    const group = this.findExternalProjectGroup(groupKey);
    if (!group) {
      return '';
    }
    return group.hostName ? `${group.name} · ${group.hostName}` : group.name;
  }

  private externalProjectHeaderCount(groupKey: string): string {
    const group = this.findExternalProjectGroup(groupKey);
    return String(group ? group.items.length : 0);
  }

  private externalProjectHeaderIconId(groupKey: string): PodPilotIconId | null {
    const group = this.findExternalProjectGroup(groupKey);
    return group ? resolveProtocolIconId(group.backend) : null;
  }

  private externalHostHeaderTitle(backend: string, hostId: string): string {
    const host = this.findExternalHost(backend, hostId);
    if (!host) {
      return backend.toUpperCase();
    }
    return host.connected
      ? host.name
      : `${host.name} · ${t('home.harmony.offline')}`;
  }

  private externalHostHeaderCount(backend: string, hostId: string): string {
    const host = this.findExternalHost(backend, hostId);
    return String(host ? this.externalItemsForHost(host).length : 0);
  }

  @Builder
  private externalProjectHeader(groupKey: string) {
    Column() {
      Column() {
        SectionHeaderView({
          title: this.externalProjectHeaderTitle(groupKey),
          countText: this.externalProjectHeaderCount(groupKey),
          leadingIconId: this.externalProjectHeaderIconId(groupKey),
          collapsible: true,
          collapsed: this.isExternalProjectCollapsed(groupKey),
          onToggle: () => this.toggleExternalProjectCollapsed(groupKey)
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
      .padding({ top: AppSpacing.SM })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private externalHostHeader(backend: string, hostId: string) {
    Column() {
      Column() {
        SectionHeaderView({
          title: this.externalHostHeaderTitle(backend, hostId),
          countText: this.externalHostHeaderCount(backend, hostId),
          leadingIconId: resolveProtocolIconId(backend),
          actionLabel: t('herdr.home.manageHost'),
          collapsible: true,
          collapsed: this.isExternalHostCollapsed(backend, hostId),
          onToggle: () => this.toggleExternalHostCollapsed(backend, hostId),
          onAction: () => {
            this.onOpenProtocolHost(backend, hostId);
          }
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
      .padding({ top: AppSpacing.SM })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private agentBucketHeader(bucketKey: string, baseName: string) {
    AgentBucketSectionHeader({
      store: this.store,
      bucketKey: bucketKey,
      baseName: baseName,
      fallbackBreakpoint: this.breakpoint,
      collapsed: this.isAgentBucketCollapsed(bucketKey),
      onToggle: () => this.toggleAgentBucketCollapsed(bucketKey),
      onClear: () => {
        this.store.kits?.haptics.impact('light');
        void this.store.clearAllFinishedAgents();
      }
    })
  }

  build() {
    Column() {
      HomeTabControlStrip({
        store: this.store,
        hostCount: this.store.catalogStore.hosts.length,
        connectedCount: this.store.catalogStore.connectedIds.length,
        catalogHost: this.store.catalogStore.catalogHost,
        selectedHostName: resolveSelectedHostName(this.store.catalogStore.hosts, this.store.catalogStore.catalogHost),
        onRetry: () => void this.handleRefresh()
      })

      if (this.store.catalogStore.hosts.length === 0 && !this.hasAnyExternalHosts) {
        Column() {
          EmptyStateView({
            iconId: 'agent_working',
            title: this.store.emptyTitle(HOME_TAB_AGENTS),
            subtitle: t('home.emptyState.openSettingsMobile')
          })
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, bottom: 84 })
      } else {
        Refresh({ refreshing: this.refreshing!! }) {
          List({ scroller: this.listScroller }) {
            if (this.unavailableRelayedNotices().length > 0) {
              ListItem() {
                Column({ space: AppSpacing.XS }) {
                  ForEach(
                    this.unavailableRelayedNotices(),
                    (entry: UnavailableRelayedHostNotice) => {
                      AppInlineBanner({
                        title: this.store.maskText(entry.label),
                        message: this.unavailableNoticeMessage(entry),
                        tone: entry.reason === 'update-needed' ? 'error' : 'warning',
                        actionLabel: t('common.retry'),
                        dismissible: true,
                        onAction: () => {
                          void this.handleRefresh();
                        },
                        onDismiss: () => {
                          this.store.catalogStore.dismissUnavailableRelayedHost(entry.desktopHostId, entry.hostId);
                        }
                      })
                    },
                    (entry: UnavailableRelayedHostNotice) =>
                      `unavailable-relay:${entry.desktopHostId}:${entry.hostId}:${entry.reason}`
                  )
                }
                .width('100%')
                .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                .padding({
                  left: horizontalInset(this.effectiveBreakpoint()),
                  right: horizontalInset(this.effectiveBreakpoint())
                })
                .margin({ top: AppSpacing.SM })
              }
              .width('100%')
            }

            if (this.isOrcaProtocolVisible() && this.store.catalogStore.tooLargeRelayedServers().length > 0) {
              ListItem() {
                Column({ space: AppSpacing.XS }) {
                  ForEach(
                    this.store.catalogStore.tooLargeRelayedServers(),
                    (entry: RelayedServerTooLargeEntry) => {
                      Row({ space: AppSpacing.SM }) {
                        SymbolGlyph($r('sys.symbol.info_circle'))
                          .fontSize(AppIconSize.SM)
                          .fontColor([$r('app.color.orca_muted')])
                        Text(`${this.store.maskText(entry.label)} · ${t('common.retry')}`)
                          .fontSize($r('app.float.orca_meta_size'))
                          .fontColor($r('app.color.orca_muted'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .layoutWeight(1)
                      }
                      .width('100%')
                      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
                      .backgroundColor(appAccent.cardBg)
                      .borderRadius(AppRadius.SURFACE)
                      .border({ width: 0.5, color: appAccent.cardBorder })
                      .onClick(() => {
                        void this.store.catalogStore.retryTooLargeRelayedServers(entry.desktopHostId);
                      })
                    },
                    (entry: RelayedServerTooLargeEntry) => `too-large:${entry.desktopHostId}:${entry.hostId}`
                  )
                }
                .width('100%')
                .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                .margin({ top: AppSpacing.SM })
              }
              .width('100%')
            }

            if (this.isOrcaProtocolVisible() && this.store.catalogStore.catalogLoading && this.agentBuckets.length === 0 && this.idleAgents.length === 0) {
              ListItem() {
                Column({ space: AppSpacing.MD }) {
                  AppSkeletonCard({ rowCount: 4 })
                }
                .width('100%')
                .padding({
                  left: horizontalInset(this.effectiveBreakpoint(), this.inSplitPane),
                  right: horizontalInset(this.effectiveBreakpoint(), this.inSplitPane),
                  top: AppSpacing.MD
                })
              }
            } else if (this.agentBuckets.length === 0 && this.idleAgents.length === 0 && this.visibleExternalHosts().length === 0) {
              ListItem() {
                EmptyStateView({
                  iconId: 'agent_working',
                  title: this.store.emptyTitle(HOME_TAB_AGENTS),
                  subtitle: t('home.harmony.pullToRefreshSession'),
                  actionLabel: (!!this.store.catalogStore.agentQuery.trim() || this.agentsFilterCount > 0)
                    ? t('home.bots.clearSearchAndFilters')
                    : '',
                  onAction: () => {
                    this.store.setAgentQuery('');
                    this.store.resetAgentFilters();
                  }
                })
              }
              .padding({ left: AppSpacing.LG, right: AppSpacing.LG })
            } else {
              Repeat(this.agentBuckets)
                .each((bucketItem: RepeatItem<AgentGroupBucket>) => {
                  ListItemGroup({
                    header: this.agentBucketHeader(bucketItem.item.key, bucketItem.item.baseName ?? '')
                  }) {
                    if (!this.isAgentBucketCollapsed(bucketItem.item.key)) {
                      ListItem() {
                        AgentBucketCardList({
                          compact: this.inSplitPane,
                          store: this.store,
                          bucketKey: bucketItem.item.key,
                          fallbackBreakpoint: this.breakpoint,
                          focusedRowId: this.focusedAgentRowId(),
                          cardMetaSlots: this.shell.settingsState.cardMetaSlots,
                          onOpenRow: (r: HomeRow) => this.openAgentRow(r)
                        })
                      }
                      .width('100%')
                      .transition(AppMotion.INLINE_SWAP_TRANSITION)
                    }
                  }
                })
                .key((bucket: AgentGroupBucket) => `agent-bucket:${bucket.key}:${bucket.connected ? 1 : 0}`)

              if (this.idleAgents.length > 0 && !this.store.catalogStore.agentQuery.trim()) {
                ListItem() {
                  Column() {
                    Column() {
                      Row({ space: AppSpacing.SM }) {
                        Text(t('agents.list.idleCount', buildI18nParams('count', this.idleAgents.length)))
                          .fontSize($r('app.float.orca_code_size'))
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('app.color.orca_muted'))
                          .layoutWeight(1)
                        SymbolGlyph($r('sys.symbol.chevron_down'))
                          .fontSize(AppIconSize.SM)
                          .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                          .fontColor([$r('app.color.orca_muted')])
                          .flexShrink(0)
                          .rotate({ angle: this.store.catalogStore.idleOpen ? 0 : -90 })
                          .animation({ duration: AppMotion.DURATION_FAST, curve: AppMotion.FLUID_CURVE })
                      }
                      .width('100%')
                      .constraintSize({ minHeight: 48 })
                      .padding({ left: AppSpacing.LG, right: AppSpacing.LG })
                      .alignItems(VerticalAlign.Center)
                      .accessibilityText(
                        `${t('agents.list.idleCount', buildI18nParams('count', this.idleAgents.length))}, ${this.store.catalogStore.idleOpen ? t('home.groups.collapse') : t('home.groups.expand')}`
                      )
                      .stateStyles({
                        normal: { .backgroundColor(this.idleToggleHovered ? $r('app.color.orca_accent') : Color.Transparent) },
                        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                      })
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                      .hoverEffect(HoverEffect.Highlight)
                      .onHover((isHover: boolean) => {
                        this.idleToggleHovered = isHover;
                      })
                      .onClick(() => {
                        this.store.kits?.haptics.impact('selection');
                        this.getUIContext().animateTo(
                          { duration: AppMotion.DURATION_STANDARD, curve: AppMotion.FLUID_CURVE },
                          () => {
                            this.store.catalogStore.idleOpen = !this.store.catalogStore.idleOpen;
                            this.store.notify();
                          }
                        );
                      })

                      if (this.store.catalogStore.idleOpen) {
                        Column() {
                          Repeat(this.idleAgents)
                            .each((ri: RepeatItem<HomeRow>) => {
                              Column() {
                                Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 44 })
                                AgentRowItem({
                                  compact: this.inSplitPane,
                                  store: this.store,
                                  row: ri.item,
                                  isChild: false,
                                  isFocused: this.isAgentRowFocused(ri.item),
                                  cardMetaSlots: this.shell.settingsState.cardMetaSlots,
                                  onOpenRow: (r: HomeRow) => this.openAgentRow(r)
                                })
                              }
                              .width('100%')
                            })
                            .key((row: HomeRow) => `idle:${agentRowId(row)}:${row.offline ? 1 : 0}`)
                        }
                        .width('100%')
                        .transition(AppMotion.INLINE_SWAP_TRANSITION)
                      }
                    }
                    .width('100%')
                    .backgroundColor($r('app.color.orca_card'))
                    .borderRadius(AppRadius.CARD)
                    .border({ width: 0.5, color: $r('app.color.orca_border') })
                    .clip(true)
                  }
                  .width('100%')
                  .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                  .margin({ top: 14 })
                }
                .width('100%')
              }

              if (this.visibleExternalHosts().length > 0) {
                ListItem() {
                  Row({ space: AppSpacing.XS }) {
                    Text(t('home.agents.multiProtocolSection'))
                      .fontSize($r('app.float.orca_meta_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.orca_muted'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                    Row({ space: AppSpacing.XS }) {
                      AppFilterChip({
                        label: t('herdr.group.byProject'),
                        selected: this.effectiveExternalGroupMode() === 'project',
                        onTap: () => {
                          this.externalGroupMode = 'project';
                          if (this.store.groupBy === 'desktop') {
                            this.store.setAgentGroupBy('project');
                          }
                        }
                      })
                      AppFilterChip({
                        label: t('herdr.group.byHost'),
                        selected: this.effectiveExternalGroupMode() === 'host',
                        onTap: () => {
                          this.externalGroupMode = 'host';
                        }
                      })
                    }
                    .flexShrink(0)
                  }
                  .width('100%')
                  .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                  .padding({ top: AppSpacing.SM, bottom: AppSpacing.XXS })
                  .alignItems(VerticalAlign.Center)
                }
                .width('100%')
              }

              if (this.effectiveExternalGroupMode() === 'project') {
                Repeat(this.externalProjectGroups())
                  .each((pgItem: RepeatItem<ExternalProjectGroup>) => {
                    ListItemGroup({
                      header: this.externalProjectHeader(pgItem.item.key)
                    }) {
                      if (!this.isExternalProjectCollapsed(pgItem.item.key)) {
                        ListItem() {
                          Column() {
                            Column() {
                              Repeat(pgItem.item.items)
                                .each((ri: RepeatItem<UnifiedInboxItem>) => {
                                  Column() {
                                    if (ri.index > 0) {
                                      Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 44 })
                                    }
                                    UnifiedAgentRow({
                                      item: ri.item,
                                      grouped: true,
                                      cardMetaSlots: this.shell.settingsState.getCardMetaSlotsForHost(`${ri.item.backend}:${ri.item.hostId}`),
                                      onOpen: () => {
                                        this.shell.markInboxItemSeen(ri.item.key, ri.item.activityAt);
                                        this.onOpenProtocolTerminal(
                                          ri.item.backend,
                                          ri.item.hostId,
                                          ri.item.terminalAddress || ri.item.pane
                                        );
                                      }
                                    })
                                  }
                                  .width('100%')
                                })
                                .key((hItem: UnifiedInboxItem) => hItem.key)
                            }
                            .width('100%')
                            .backgroundColor($r('app.color.orca_card'))
                            .borderRadius(AppRadius.CARD)
                            .border({ width: 0.5, color: $r('app.color.orca_border') })
                            .clip(true)
                          }
                          .width('100%')
                          .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                          .margin({ bottom: AppSpacing.MD })
                        }
                        .width('100%')
                        .transition(AppMotion.INLINE_SWAP_TRANSITION)
                      }
                    }
                  })
                  .key((pGroup: ExternalProjectGroup) => `agent-ext-proj:${pGroup.key}`)
              } else {
                Repeat(this.visibleExternalHosts())
                  .each((hhItem: RepeatItem<UnifiedHostSummary>) => {
                    ListItemGroup({
                      header: this.externalHostHeader(hhItem.item.backend, hhItem.item.hostId)
                    }) {
                      if (!this.isExternalHostCollapsed(hhItem.item.backend, hhItem.item.hostId)) {
                        ListItem() {
                          Column() {
                            Column() {
                              if (this.externalItemsForHost(hhItem.item).length > 0) {
                                Repeat(this.externalItemsForHost(hhItem.item))
                                  .each((ri: RepeatItem<UnifiedInboxItem>) => {
                                    Column() {
                                      if (ri.index > 0) {
                                        Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 44 })
                                      }
                                      UnifiedAgentRow({
                                        item: ri.item,
                                        grouped: true,
                                        cardMetaSlots: this.shell.settingsState.getCardMetaSlotsForHost(`${ri.item.backend}:${ri.item.hostId}`),
                                        onOpen: () => {
                                          this.shell.markInboxItemSeen(ri.item.key, ri.item.activityAt);
                                          this.onOpenProtocolTerminal(
                                            ri.item.backend,
                                            ri.item.hostId,
                                            ri.item.terminalAddress || ri.item.pane
                                          );
                                        }
                                      })
                                    }
                                    .width('100%')
                                  })
                                  .key((hItem: UnifiedInboxItem) => hItem.key)
                              } else {
                                Row({ space: AppSpacing.SM }) {
                                  SymbolGlyph($r('sys.symbol.desktop'))
                                    .fontSize(AppIconSize.MD)
                                    .fontColor([$r('app.color.orca_muted')])
                                  Text(t('herdr.home.openHostHint'))
                                    .fontSize($r('app.float.orca_meta_size'))
                                    .fontColor($r('app.color.orca_muted'))
                                    .layoutWeight(1)
                                    .maxLines(1)
                                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                                  SymbolGlyph(AppIcons.CHEVRON_RIGHT)
                                    .fontSize(AppIconSize.SM)
                                    .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                                    .fontColor([$r('app.color.orca_muted')])
                                }
                                .width('100%')
                                .constraintSize({ minHeight: 52 })
                                .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                                .alignItems(VerticalAlign.Center)
                                .stateStyles({
                                  normal: { .backgroundColor(Color.Transparent) },
                                  pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                                })
                                .onClick(() => {
                                  this.onOpenProtocolHost(hhItem.item.backend, hhItem.item.hostId);
                                })
                              }
                            }
                            .width('100%')
                            .backgroundColor($r('app.color.orca_card'))
                            .borderRadius(AppRadius.CARD)
                            .border({ width: 0.5, color: $r('app.color.orca_border') })
                            .clip(true)
                          }
                          .width('100%')
                          .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                        }
                        .width('100%')
                        .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                        .margin({ bottom: AppSpacing.MD })
                        .transition(AppMotion.INLINE_SWAP_TRANSITION)
                      }
                    }
                  })
                  .key((hHost: UnifiedHostSummary) => `ext-host-group:${hHost.backend}:${hHost.hostId}:${hHost.connected ? 1 : 0}`)
              }
            }
          }
          .cachedCount(6)
          .contentEndOffset(floatingTabBottomClearance(this.windowMetrics.navIndicatorHeightVp))
          .alignListItem(ListItemAlign.Center)
          .width('100%')
          .height('100%')
          .padding({
            left: horizontalInset(this.effectiveBreakpoint(), this.inSplitPane),
            right: horizontalInset(this.effectiveBreakpoint(), this.inSplitPane)
          })
          .scrollBar(appScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
          .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
          .fadingEdge(false)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .onScrollStart(() => notifyListScrollStart())
          .onScrollStop(() => notifyListScrollStop())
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
