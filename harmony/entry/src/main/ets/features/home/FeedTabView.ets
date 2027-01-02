import { FeedItemModel } from '../../backends/orca/services/feed-action-service';
import { CardMetaValues } from '../../application/card-meta-slots';
import { FeedSearchEntry, filterFeedCrossHostSearch } from '../../application/feed-quick-search';
import { abbreviateWorkspacePath } from '../../application/workspace-path-format';
import {
  filterUnifiedByQuery,
  HerdrFeedBuckets,
  splitHerdrFeedBuckets,
  UnifiedInboxItem
} from '../../application/unified-inbox';
import { BackendKind } from '../../backends/core/backend-types';
import { AggregatedBackendStats, ShellStore } from '../../state/ShellStore';
import { notifyListScrollStart, notifyListScrollStop } from '../../ui/AppStatusIndicator';
import { t } from '../../i18n/harmony-i18n';
import { ComputerCard, HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { FeedCardActionStrip, FeedQuickActionOption } from '../../platform/contracts';
import { systemKits } from '../../platform/system-kits-facade';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { buildI18nParams } from '../../state/SettingsState';
import { isDemoModeEffective, maskDemoHostName, maskDemoText } from '../../state/demo-mode-mask';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { showHarmonySnackBar, showToastMessage } from '../../ui/Feedback';
import { AppIcons } from '../../ui/AppIcons';
import { AppInlineBanner } from '../../ui/AppFormRows';
import { AppGroupedCard, AppSkeletonCard, AppTextArea } from '../../ui/AppPrimitives';
import { PodPilotIconId } from '../../ui/icons/AppIconRegistry';
import { PodPilotIcon } from '../../ui/icons/PodPilotIcon';
import { AppSheetHeader, appSheetOptions } from '../../ui/AppSheet';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTypography,
  contentMaxWidth,
  floatingTabBottomClearance,
  horizontalInset,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { EmptyStateView, OfflineBanner, SectionHeaderView } from '../../ui/StatusViews';
import { FeedActionCard, FEED_SUBMIT_MULTI_OPTION_ID, stripMarkdownPreview } from './FeedActionCard';
import { UnifiedFeedRow } from './UnifiedInboxRows';
import { appAccent } from '../../ui/AppAccentTheme';

let lastNeedsYouSkeletonRows: number = 2;
let lastRunningSkeletonRows: number = 2;
const EMPTY_HERDR_FEED_BUCKETS: HerdrFeedBuckets = { needsYou: [], completed: [], running: [] };

function clampSkeletonRows(count: number, fallback: number): number {
  if (count <= 0) {
    return fallback;
  }
  return Math.max(1, Math.min(4, count));
}

function feedSectionTitle(section: string): string {
  if (section === 'needs-you') {
    return t('home.feed.needsYourAction');
  }
  if (section === 'running') {
    return t('home.feed.running');
  }
  return t('home.feed.completedUnread');
}

@ComponentV2
struct FeedSectionHeader {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param section: string = 'needs-you';
  @Param fallbackBreakpoint: BreakpointType = 'sm';
  @Param extraCount: number = 0;

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.fallbackBreakpoint;
  }

  @Computed
  get itemCount(): number {
    return this.store.feedItems.filter((item: FeedItemModel) => item.category === this.section).length + this.extraCount;
  }

  build() {
    Column() {
      Column() {
        SectionHeaderView({
          title: feedSectionTitle(this.section),
          countText: this.itemCount > 0 ? String(this.itemCount) : ''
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
export struct FeedTabView {
  @Param shell: ShellStore = new ShellStore();
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Param inSplitPane: boolean = false;
  @Param scrollToTopTrigger: number = 0;
  @Event onOpenProtocolTerminal: (backend: BackendKind, hostId: string, targetId: string) => void = () => {};

  @Local private refreshing: boolean = false;
  private refreshInFlight: boolean = false;
  private reconnectInFlight: boolean = false;
  @Local private customReplyOpen: boolean = false;
  @Local private customReplyItem: FeedItemModel | null = null;
  @Local private customReplyText: string = '';
  @Local private customReplyBusy: boolean = false;
  @Local private customReplyError: string = '';

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  private readonly listScroller: Scroller = new Scroller();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  @Computed
  get needsYouItems(): FeedItemModel[] {
    return this.store.feedItems.filter((item: FeedItemModel) => item.category === 'needs-you');
  }

  @Computed
  get runningItems(): FeedItemModel[] {
    return this.store.feedItems.filter((item: FeedItemModel) => item.category === 'running');
  }

  @Computed
  get unreadItems(): FeedItemModel[] {
    return this.store.feedItems.filter((item: FeedItemModel) => item.category === 'unread');
  }

  private herdrHostsCount(): number {
    const _rev = this.rev;
    void _rev;
    return this.shell.peekNonBackendHostCount('orca');
  }

  @Computed
  private get cachedHerdrFeedBuckets(): HerdrFeedBuckets {
    const _rev = this.rev;
    void _rev;
    if (this.store.catalogStore.catalogHost.length > 0) {
      return EMPTY_HERDR_FEED_BUCKETS;
    }
    const items = this.shell.peekCollectUnifiedInbox('orca');
    const filtered = filterUnifiedByQuery(items, this.store.feedFilterState.searchQuery);
    if (filtered.length === 0) {
      return EMPTY_HERDR_FEED_BUCKETS;
    }
    return splitHerdrFeedBuckets(filtered, Date.now(), this.shell.getSeenInboxItemMap());
  }

  private herdrFeedBuckets(): HerdrFeedBuckets {
    return this.cachedHerdrFeedBuckets;
  }

  @Computed
  get hasFeedItems(): boolean {
    return this.needsYouItems.length > 0 ||
      this.runningItems.length > 0 ||
      this.unreadItems.length > 0 ||
      this.herdrSectionItems('needs-you').length > 0 ||
      this.herdrSectionItems('unread').length > 0 ||
      this.herdrSectionItems('running').length > 0;
  }

  @Computed
  get hasActiveFilterOrSearch(): boolean {
    return this.store.activeFeedFilterCount() > 0
      || this.store.feedFilterState.searchQuery.trim().length > 0;
  }

  aboutToAppear(): void {
    this.rememberSkeletonLayout();
  }

  @Monitor('rev')
  onFeedRevisionChanged(): void {
    this.rememberSkeletonLayout();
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

  private horizontalPadding(): number {
    return horizontalInset(this.effectiveBreakpoint(), this.inSplitPane);
  }

  private rememberSkeletonLayout(): void {
    if (this.store.feedLoading || !this.hasFeedItems) {
      return;
    }
    lastNeedsYouSkeletonRows = clampSkeletonRows(this.needsYouItems.length, lastNeedsYouSkeletonRows);
    lastRunningSkeletonRows = clampSkeletonRows(
      this.runningItems.length + this.unreadItems.length,
      lastRunningSkeletonRows
    );
  }

  private readonly emptySearchResults: FeedSearchEntry[] = [];

  @Computed
  private get cachedCrossHostSearchResults(): FeedSearchEntry[] {
    const query = this.store.feedFilterState.searchQuery.trim();
    if (!query) {
      return this.emptySearchResults;
    }
    const entries: FeedSearchEntry[] = [];
    const seen = new Set<string>();
    const bots = this.store.botsCatalog();
    for (let i = 0; i < bots.length; i++) {
      const row = bots[i];
      const entryId = row.botId || row.pane || row.title;
      const dedupeKey = `bot:${row.hostId ?? ''}:${entryId}`;
      if (seen.has(dedupeKey)) {
        continue;
      }
      seen.add(dedupeKey);
      const botParts: string[] = [];
      if (row.place) {
        botParts.push(row.place);
      }
      if (row.botAgent) {
        botParts.push(row.botAgent);
      }
      if (row.detail && row.detail !== row.place) {
        botParts.push(row.detail);
      }
      const item: FeedSearchEntry = {
        kind: 'bot',
        id: entryId,
        hostId: row.hostId ?? '',
        hostName: this.store.displayHostName(row.hostId ?? '', row.desktopName ?? ''),
        title: row.title,
        subtitle: botParts.join(' · '),
        active: row.state === 'working' || row.state === 'running' || (row.needsYou ?? 0) > 0,
        offline: row.offline === true
      };
      entries.push(item);
    }
    const agents = this.store.agentCatalog();
    for (let i = 0; i < agents.length; i++) {
      const row = agents[i];
      const entryId = row.pane || row.workspace || row.title;
      const dedupeKey = `agent:${row.hostId ?? ''}:${entryId}`;
      if (seen.has(dedupeKey)) {
        continue;
      }
      seen.add(dedupeKey);
      const agentParts: string[] = [];
      if (row.place) {
        agentParts.push(row.place);
      }
      if (row.workspace && row.workspace !== row.place) {
        agentParts.push(row.workspace);
      }
      if (row.detail) {
        agentParts.push(row.detail);
      }
      const item: FeedSearchEntry = {
        kind: 'agent',
        id: entryId,
        hostId: row.hostId ?? '',
        hostName: this.store.displayHostName(row.hostId ?? '', row.desktopName ?? ''),
        title: row.title,
        subtitle: agentParts.join(' · '),
        active: row.state === 'working' || row.state === 'running' || (row.needsYou ?? 0) > 0,
        offline: row.offline === true
      };
      entries.push(item);
    }
    const groups = this.store.catalogStore.workspaceGroups;
    for (let gIdx = 0; gIdx < groups.length; gIdx++) {
      const group = groups[gIdx];
      for (let cIdx = 0; cIdx < group.flatCards.length; cIdx++) {
        const card = group.flatCards[cIdx];
        const dedupeKey = `workspace:${group.hostId}:${card.id}`;
        if (seen.has(dedupeKey)) {
          continue;
        }
        seen.add(dedupeKey);
        const item: FeedSearchEntry = {
          kind: 'workspace',
          id: card.id,
          hostId: group.hostId,
          hostName: group.hostName,
          title: card.title,
          subtitle: card.repo || card.meta || card.host || '',
          active: card.active,
          offline: !group.connected
        };
        entries.push(item);
      }
    }
    return filterFeedCrossHostSearch(query, entries, 15);
  }

  private searchEntryIconId(kind: 'workspace' | 'bot' | 'agent'): PodPilotIconId {
    if (kind === 'bot') {
      return 'bot_ext';
    }
    if (kind === 'workspace') {
      return 'workspace';
    }
    return 'agent_working';
  }

  private async openCrossHostSearchResult(entry: FeedSearchEntry): Promise<void> {
    if (entry.kind === 'bot') {
      const match = this.store.botsCatalog().find(
        (r: HomeRow) => (r.hostId ?? '') === entry.hostId && (r.botId || r.pane || r.title) === entry.id
      );
      if (match && match.botId) {
        await this.store.openBotDetail(entry.hostId, match.botId);
        this.store.openRoute({ kind: 'bot-detail', hostId: entry.hostId, botId: match.botId });
        return;
      }
    }
    if (entry.kind === 'agent') {
      const match = this.store.agentCatalog().find(
        (r: HomeRow) => (r.hostId ?? '') === entry.hostId && (r.pane || r.workspace || r.title) === entry.id
      );
      if (match && await this.store.openCatalogRow(match)) {
        this.store.openRoute({
          kind: 'session',
          hostId: this.store.currentHost?.id ?? entry.hostId,
          worktreeId: this.store.selectedWorkspace,
          sessionKey: this.store.currentSession?.id ?? ''
        });
        return;
      }
    }
    if (entry.kind === 'workspace' && await this.store.openWorkspaceCard(entry.hostId, entry.id)) {
      this.store.openRoute({
        kind: 'session',
        hostId: entry.hostId,
        worktreeId: entry.id,
        sessionKey: this.store.currentSession?.id ?? ''
      });
    }
  }

  @Builder
  private crossHostSearchHeader(count: number) {
    Column() {
      Column() {
        SectionHeaderView({
          title: t('home.feed.crossHostResults'),
          countText: String(count)
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private skeletonSectionCard(rowCount: number) {
    ListItem() {
      Column() {
        AppSkeletonCard({ rowCount: rowCount })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
    }
    .width('100%')
  }

  private maskFeedTextField(text: string, rawHostName: string, maskedHostName: string): string {
    if (!text) {
      return text;
    }
    let out = text;
    if (rawHostName && maskedHostName && rawHostName !== maskedHostName && out.includes(rawHostName)) {
      out = out.split(rawHostName).join(maskedHostName);
    }
    return maskDemoText(out, this.store.hosts, this.store.demoModeEnabled);
  }

  private maskedActionStrip(
    strip: FeedCardActionStrip | null,
    rawHostName: string,
    maskedHostName: string
  ): FeedCardActionStrip | null {
    if (!strip) {
      return null;
    }
    const maskedPrompt = this.maskFeedTextField(strip.promptText, rawHostName, maskedHostName);
    const maskedContext = this.maskFeedTextField(strip.contextText ?? '', rawHostName, maskedHostName);
    if (maskedPrompt === strip.promptText && maskedContext === (strip.contextText ?? '')) {
      return strip;
    }
    return {
      kind: strip.kind,
      hostId: strip.hostId,
      sessionId: strip.sessionId,
      fence: strip.fence,
      itemId: strip.itemId,
      revision: strip.revision,
      questionId: strip.questionId,
      botId: strip.botId,
      botItemUid: strip.botItemUid,
      askEventId: strip.askEventId,
      othersLastEventId: strip.othersLastEventId,
      decisionIndex: strip.decisionIndex,
      accessRequestId: strip.accessRequestId,
      promptText: maskedPrompt,
      contextText: maskedContext,
      options: strip.options,
      supportsOtherInput: strip.supportsOtherInput,
      supportsFeedback: strip.supportsFeedback,
      supportsOpenChat: strip.supportsOpenChat,
      busy: strip.busy,
      errorText: strip.errorText
    };
  }

  private maskedFeedItem(item: FeedItemModel): FeedItemModel {
    if (!isDemoModeEffective(this.store.demoModeEnabled)) {
      return item;
    }
    const maskedHost = maskDemoHostName(item.hostId, item.hostName, this.store.hosts, this.store.demoModeEnabled);
    const maskedTitle = this.maskFeedTextField(item.title, item.hostName, maskedHost);
    const maskedSubtitle = this.maskFeedTextField(item.subtitle, item.hostName, maskedHost);
    const maskedDetail = this.maskFeedTextField(item.detail, item.hostName, maskedHost);
    const maskedStrip = this.maskedActionStrip(item.actionStrip, item.hostName, maskedHost);
    if (
      maskedHost === item.hostName &&
      maskedTitle === item.title &&
      maskedSubtitle === item.subtitle &&
      maskedDetail === item.detail &&
      maskedStrip === item.actionStrip
    ) {
      return item;
    }
    return {
      id: item.id,
      sourceKind: item.sourceKind,
      category: item.category,
      hostId: item.hostId,
      hostName: maskedHost,
      title: maskedTitle,
      subtitle: maskedSubtitle,
      detail: maskedDetail,
      state: item.state,
      stateWord: item.stateWord,
      age: item.age,
      activityAt: item.activityAt,
      needsYou: item.needsYou,
      unread: item.unread,
      offline: item.offline,
      paused: item.paused,
      workspace: item.workspace,
      pane: item.pane,
      botId: item.botId,
      botSession: item.botSession,
      botAgent: item.botAgent,
      agentType: item.agentType,
      avatarUri: item.avatarUri,
      mascot: item.mascot,
      avatarColor: item.avatarColor,
      avatarText: item.avatarText,
      questionMultiSelect: item.questionMultiSelect,
      row: item.row,
      accessRequest: item.accessRequest,
      actionStrip: maskedStrip
    };
  }

  @Computed
  private get aggregateHostStats(): AggregatedBackendStats {
    const _rev = this.rev;
    void _rev;
    return this.shell.peekAggregateHostStats();
  }

  private handleReconnectAll(): void {
    if (this.reconnectInFlight) {
      return;
    }
    this.reconnectInFlight = true;
    this.store.kits?.haptics.impact('light');
    showToastMessage(t('hosts.tab.reconnecting'), 1800, this.getUIContext());
    this.shell.reconnectAll('orca');
    void Promise.all([
      this.store.refreshAllHosts(),
      this.shell.refreshAllExternalHosts('orca')
    ]).finally(() => {
      this.reconnectInFlight = false;
    });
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
        this.store.refreshFeed(true),
        this.shell.refreshAllExternalHosts('orca')
      ]);
    } finally {
      this.refreshInFlight = false;
      this.refreshing = false;
    }
  }

  private openCustomReplyForItem(item: FeedItemModel): void {
    this.customReplyItem = item;
    this.customReplyText = '';
    this.customReplyError = '';
    this.customReplyBusy = false;
    this.customReplyOpen = true;
  }

  private async runQuickAction(item: FeedItemModel, option: FeedQuickActionOption): Promise<void> {
    let ok = false;
    if (option.id === FEED_SUBMIT_MULTI_OPTION_ID && item.actionStrip?.kind === 'bot-item-options') {
      const selectedLabels = item.actionStrip.options
        .filter((opt: FeedQuickActionOption) => opt.selected)
        .map((opt: FeedQuickActionOption) => opt.label);
      if (selectedLabels.length === 0) {
        return;
      }
      ok = await this.store.replyFeedCustomText(item, selectedLabels.join(', '));
    } else {
      ok = await this.store.executeFeedQuickAction(item, option);
    }
    if (!ok) {
      const errMsg = this.store.bannerMessage
        || item.actionStrip?.errorText
        || t('home.feed.actionFailed');
      showHarmonySnackBar(this.getUIContext(), errMsg, true);
    }
  }

  private async submitCustomReply(): Promise<void> {
    const target = this.customReplyItem;
    const trimmed = this.customReplyText.trim();
    if (!target || !trimmed || this.customReplyBusy) {
      return;
    }
    this.customReplyBusy = true;
    this.customReplyError = '';
    systemKits.haptics.impact('medium');
    try {
      const ok = await this.store.replyFeedCustomText(target, trimmed);
      if (ok) {
        this.customReplyOpen = false;
        this.customReplyItem = null;
        this.customReplyText = '';
        showToastMessage(t('home.feed.replySent'), 1800, this.getUIContext());
      } else {
        const errMsg = this.store.bannerMessage || t('home.feed.replyFailed');
        this.customReplyError = errMsg;
        showHarmonySnackBar(this.getUIContext(), errMsg, true);
      }
    } finally {
      this.customReplyBusy = false;
    }
  }

  @Builder
  private customReplySheetBuilder() {
    Column() {
      AppSheetHeader({
        title: t('home.feed.customReply'),
        cancelLabel: t('common.cancel'),
        actionLabel: this.customReplyBusy ? t('home.feed.sending') : t('home.feed.send'),
        actionEnabled: !this.customReplyBusy && this.customReplyText.trim().length > 0,
        onCancel: () => {
          this.customReplyOpen = false;
        },
        onAction: () => {
          void this.submitCustomReply();
        }
      })

      Column({ space: AppSpacing.MD }) {
        if (this.customReplyItem !== null) {
          Column({ space: AppSpacing.XS }) {
            Text(this.store.maskText(this.customReplyItem?.title ?? ''))
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')

            if (((this.customReplyItem?.actionStrip?.promptText || this.customReplyItem?.detail) ?? '').trim().length > 0) {
              Text(stripMarkdownPreview(this.store.maskText((this.customReplyItem?.actionStrip?.promptText || this.customReplyItem?.detail) ?? '')))
                .fontSize($r('app.float.orca_meta_size'))
                .lineHeight($r('app.float.orca_meta_line'))
                .fontColor($r('app.color.orca_muted'))
                .maxLines(3)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }

            if ((this.customReplyItem?.actionStrip?.contextText ?? '').trim().length > 0) {
              Text(this.store.maskText((this.customReplyItem?.actionStrip?.contextText ?? '').trim()))
                .fontSize($r('app.float.orca_meta_size'))
                .lineHeight($r('app.float.orca_meta_line'))
                .fontColor($r('app.color.orca_muted'))
                .maxLines(8)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }
          }
          .width('100%')
          .padding(AppSpacing.MD)
          .backgroundColor(appAccent.cardBg)
          .borderRadius(AppRadius.SURFACE)
          .border({ width: 0.5, color: appAccent.cardBorder })
        }

        if (this.customReplyError.length > 0) {
          AppInlineBanner({
            message: this.customReplyError,
            tone: 'error',
            cardRadius: AppRadius.SURFACE
          })
        }

        AppTextArea({
          value: this.customReplyText,
          placeholder: t('home.feed.customReplyPlaceholder'),
          areaHeight: 112,
          fieldRadius: AppRadius.SURFACE,
          fieldBg: $r('app.color.orca_sheet_group'),
          onChange: (val: string) => {
            this.customReplyText = val;
          }
        })
      }
      .width('100%')
      .padding({
        left: AppSpacing.LGX,
        right: AppSpacing.LGX,
        top: AppSpacing.MD,
        bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, AppSpacing.XL)
      })
    }
    .width('100%')
  }

  private offlineHostNames(): string[] {
    if (this.store.demoModeEnabled || this.aggregateHostStats.onlineHostCount === 0) {
      return [];
    }
    const names: string[] = [];
    for (let i = 0; i < this.store.hosts.length; i++) {
      const host = this.store.hosts[i];
      if (!this.store.connectedIds.includes(host.id)) {
        names.push(this.store.displayHostName(host.id, host.name));
      }
    }
    return names;
  }

  @Builder
  private offlineHostsFooter() {
    ListItem() {
      Row({ space: AppSpacing.SM }) {
        Text(t('home.feed.offlineHostsFooter', buildI18nParams('hosts', this.offlineHostNames().join(' · '))))
          .fontSize($r('app.float.orca_meta_size'))
          .fontColor($r('app.color.orca_text_tertiary'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(1)
        Text(t('home.harmony.retry'))
          .fontSize($r('app.float.orca_meta_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_muted'))
          .onClick(() => {
            this.handleReconnectAll();
          })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .padding({ top: AppSpacing.MD, bottom: AppSpacing.MD, left: AppSpacing.MD, right: AppSpacing.MD })
    }
    .width('100%')
  }

  private sectionItems(section: string): FeedItemModel[] {
    if (section === 'needs-you') {
      return this.needsYouItems;
    }
    if (section === 'running') {
      return this.runningItems;
    }
    return this.unreadItems;
  }

  private herdrSectionItems(section: string): UnifiedInboxItem[] {
    const activeFilter = this.store.feedFilterState.filter;
    if (activeFilter !== 'all' && activeFilter !== section) {
      return [];
    }
    const buckets = this.cachedHerdrFeedBuckets;
    if (section === 'needs-you') {
      return buckets.needsYou;
    }
    if (section === 'running') {
      return buckets.running;
    }
    return buckets.completed;
  }

  @Builder
  private feedSectionHeader(section: string) {
    FeedSectionHeader({
      store: this.store,
      section: section,
      fallbackBreakpoint: this.breakpoint,
      extraCount: this.herdrSectionItems(section).length
    })
  }

  @Computed
  private get workspaceCardIndex(): Map<string, ComputerCard> {
    const index = new Map<string, ComputerCard>();
    const groups = this.store.catalogStore.workspaceGroups;
    for (let i = 0; i < groups.length; i++) {
      const grp = groups[i];
      for (let j = 0; j < grp.flatCards.length; j++) {
        const card = grp.flatCards[j];
        index.set(`${grp.hostId}:${card.id}`, card);
        if (!index.has(`:${card.id}`)) {
          index.set(`:${card.id}`, card);
        }
      }
    }
    return index;
  }

  private lookupWorkspaceCard(hostId: string, workspaceId: string): ComputerCard | null {
    if (!workspaceId) {
      return null;
    }
    const index = this.workspaceCardIndex;
    if (hostId) {
      return index.get(`${hostId}:${workspaceId}`) ?? null;
    }
    return index.get(`:${workspaceId}`) ?? null;
  }

  private lookupCachedDiffCount(hostId: string, workspaceId: string): number | undefined {
    if (!hostId || !workspaceId) {
      return undefined;
    }
    const list = this.store.catalogStore.hostCatalogs.get(hostId);
    if (!list) {
      return undefined;
    }
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === workspaceId) {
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

  private metaValuesForFeedItem(item: FeedItemModel): CardMetaValues {
    const masked = this.maskedFeedItem(item);
    const card = this.lookupWorkspaceCard(item.hostId, item.workspace);
    const rawCwd = card?.path ? abbreviateWorkspacePath(this.store.maskText(card.path)) : (card?.repo || masked.subtitle);
    return {
      host: masked.hostName,
      cwd: rawCwd,
      worktree: card?.branch ?? '',
      diffCount: this.lookupCachedDiffCount(item.hostId, item.workspace),
      pr: card?.pr ?? ''
    };
  }

  @Builder
  private feedSectionCard(section: string) {
    ListItem() {
      Column() {
        AppGroupedCard() {
          Repeat(this.sectionItems(section))
            .each((ri: RepeatItem<FeedItemModel>) => {
              Column() {
                if (ri.index > 0) {
                  Divider()
                    .color($r('app.color.orca_separator'))
                    .strokeWidth(0.5)
                    .margin({ left: 66 })
                }
                FeedActionCard({
                  item: this.maskedFeedItem(ri.item),
                  embedded: true,
                  cardMetaSlots: this.shell.settingsState.cardMetaSlots,
                  metaValues: this.metaValuesForFeedItem(ri.item),
                  onOpenBody: () => {
                    void this.store.openFeedItem(ri.item);
                  },
                  onSelectOption: (option: FeedQuickActionOption) => {
                    void this.runQuickAction(ri.item, option);
                  },
                  onToggleOption: (optionId: string) => {
                    this.store.toggleFeedQuestionOption(ri.item, optionId);
                  },
                  onOpenCustomReply: (_option: FeedQuickActionOption) => {
                    this.openCustomReplyForItem(ri.item);
                  }
                })
              }
              .width('100%')
            })
            .key((item: FeedItemModel) => item.id || `${item.hostId}:${item.workspace}:${item.pane}:${item.sourceKind}`)

          Repeat(this.herdrSectionItems(section))
            .each((ri: RepeatItem<UnifiedInboxItem>) => {
              Column() {
                if (this.sectionItems(section).length > 0 || ri.index > 0) {
                  Divider()
                    .color($r('app.color.orca_separator'))
                    .strokeWidth(0.5)
                    .margin({ left: 66 })
                }
                UnifiedFeedRow({
                  item: ri.item,
                  embedded: true,
                  cardMetaSlots: this.shell.settingsState.cardMetaSlots,
                  onOpen: () => {
                    this.shell.markInboxItemSeen(ri.item.key, ri.item.activityAt);
                    this.onOpenProtocolTerminal(ri.item.backend, ri.item.hostId, ri.item.terminalAddress);
                  }
                })
              }
              .width('100%')
            })
            .key((hItem: UnifiedInboxItem) => hItem.key)
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
    }
    .width('100%')
  }

  build() {
    Column() {
      OfflineBanner({
        visible: !this.store.demoModeEnabled &&
          this.aggregateHostStats.hostCount > 0 &&
          this.aggregateHostStats.onlineHostCount === 0,
        message: t('home.feed.allDevicesOffline'),
        retryLabel: t('home.harmony.retry'),
        inset: true,
        onRetry: () => {
          this.handleReconnectAll();
        }
      })

      if (this.store.hosts.length === 0 && this.herdrHostsCount() === 0) {
        Column() {
          EmptyStateView({
            iconId: 'proto_orca',
            title: t('home.emptyState.connectComputer'),
            subtitle: t('home.emptyState.connectAnyHostSubtitle'),
            actionLabel: t('home.computers.pairComputer'),
            actionSymbol: $r('sys.symbol.qrcode'),
            dockActionsBottom: true,
            onAction: () => {
              this.store.openPairingSheet();
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .padding({
          left: this.horizontalPadding(),
          right: this.horizontalPadding(),
          bottom: floatingTabBottomClearance(this.windowMetrics.navIndicatorHeightVp)
        })
      } else {
        Refresh({ refreshing: this.refreshing!! }) {
          List({ space: AppSpacing.MD, scroller: this.listScroller }) {
            if (!this.hasFeedItems && this.cachedCrossHostSearchResults.length === 0) {
              if (this.store.feedLoading && !this.hasActiveFilterOrSearch) {
                ListItemGroup({
                  header: this.feedSectionHeader('needs-you')
                }) {
                  this.skeletonSectionCard(lastNeedsYouSkeletonRows)
                }

                ListItemGroup({
                  header: this.feedSectionHeader('running')
                }) {
                  this.skeletonSectionCard(lastRunningSkeletonRows)
                }
              } else if (this.store.feedLoading) {
                ListItem() {
                  Column({ space: AppSpacing.MD }) {
                    AppSkeletonCard({ rowCount: 3 })
                    AppSkeletonCard({ rowCount: 2 })
                  }
                  .width('100%')
                  .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                  .padding({ top: AppSpacing.LG })
                }
                .width('100%')
              } else {
                ListItem() {
                  Column() {
                    if (this.hasActiveFilterOrSearch) {
                      EmptyStateView({
                        symbolIcon: $r('sys.symbol.bell_fill'),
                        title: t('home.feed.noMatchingTitle'),
                        subtitle: t('home.feed.noMatchingSubtitle'),
                        actionLabel: t('home.feed.resetFilters'),
                        onAction: () => {
                          this.store.resetFeedFilters();
                          this.store.setFeedSearchQuery('');
                        }
                      })
                    } else {
                      EmptyStateView({
                        symbolIcon: $r('sys.symbol.bell_fill'),
                        title: t('home.feed.allCaughtUpTitle'),
                        subtitle: t('home.feed.allCaughtUpSubtitle')
                      })
                    }
                  }
                  .width('100%')
                  .height('100%')
                  .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                  .justifyContent(FlexAlign.Center)
                  .alignItems(HorizontalAlign.Center)
                  .padding({ bottom: floatingTabBottomClearance(this.windowMetrics.navIndicatorHeightVp) })
                }
                .width('100%')
                .height('100%')
              }
            } else {
              if (this.needsYouItems.length > 0 || this.herdrSectionItems('needs-you').length > 0) {
                ListItemGroup({
                  header: this.feedSectionHeader('needs-you')
                }) {
                  this.feedSectionCard('needs-you')
                }
              }

              if (this.unreadItems.length > 0 || this.herdrSectionItems('unread').length > 0) {
                ListItemGroup({
                  header: this.feedSectionHeader('unread')
                }) {
                  this.feedSectionCard('unread')
                }
              }

              if (this.runningItems.length > 0 || this.herdrSectionItems('running').length > 0) {
                ListItemGroup({
                  header: this.feedSectionHeader('running')
                }) {
                  this.feedSectionCard('running')
                }
              }

              if (this.cachedCrossHostSearchResults.length > 0) {
                ListItemGroup({
                  header: this.crossHostSearchHeader(this.cachedCrossHostSearchResults.length)
                }) {
                  ListItem() {
                    Column() {
                      AppGroupedCard() {
                        ForEach(
                          this.cachedCrossHostSearchResults,
                          (entry: FeedSearchEntry, idx: number) => {
                            Column() {
                              if (idx > 0) {
                                Divider()
                                  .color($r('app.color.orca_separator'))
                                  .strokeWidth(0.5)
                                  .margin({ left: 48 })
                              }
                              Row({ space: AppSpacing.MD }) {
                                PodPilotIcon({
                                  iconId: this.searchEntryIconId(entry.kind),
                                  iconSize: AppIconSize.LG,
                                  iconColor: entry.offline ? $r('app.color.orca_muted') : appAccent.accent
                                })
                                Column({ space: 2 }) {
                                  Text(this.store.maskText(entry.title))
                                    .fontSize($r('app.float.orca_rowtitle_size'))
                                    .fontWeight(FontWeight.Medium)
                                    .fontColor($r('app.color.orca_foreground'))
                                    .maxLines(1)
                                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                                    .width('100%')
                                  Text(
                                    entry.subtitle
                                      ? `${this.store.maskText(entry.hostName)} · ${this.store.maskText(entry.subtitle)}`
                                      : this.store.maskText(entry.hostName)
                                  )
                                    .fontSize($r('app.float.orca_meta_size'))
                                    .fontColor($r('app.color.orca_muted'))
                                    .maxLines(1)
                                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                                    .width('100%')
                                }
                                .layoutWeight(1)
                                .alignItems(HorizontalAlign.Start)

                                SymbolGlyph(AppIcons.CHEVRON_RIGHT)
                                  .fontSize(AppIconSize.SM)
                                  .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                                  .fontColor([$r('app.color.orca_muted')])
                              }
                              .width('100%')
                              .constraintSize({ minHeight: 50 })
                              .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
                              .opacity(entry.offline ? 0.68 : 1)
                              .alignItems(VerticalAlign.Center)
                              .stateStyles({
                                normal: { .backgroundColor(Color.Transparent) },
                                pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                              })
                              .onClick(() => {
                                systemKits.haptics.impact('selection');
                                void this.openCrossHostSearchResult(entry);
                              })
                            }
                            .width('100%')
                          },
                          (entry: FeedSearchEntry, idx: number) => `feed-search:${entry.kind}:${entry.hostId}:${entry.id}:${idx}`
                        )
                      }
                    }
                    .width('100%')
                    .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                  }
                  .width('100%')
                }
              }
              if (this.offlineHostNames().length > 0) {
                this.offlineHostsFooter()
              }
            }
          }
          .cachedCount(6)
          .contentEndOffset(
            (this.hasFeedItems || this.cachedCrossHostSearchResults.length > 0)
              ? floatingTabBottomClearance(this.windowMetrics.navIndicatorHeightVp)
              : 0
          )
          .alignListItem(ListItemAlign.Center)
          .width('100%')
          .height('100%')
          .padding({ left: this.horizontalPadding(), right: this.horizontalPadding() })
          .scrollBar(appScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
          .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
          .fadingEdge(false)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .onScrollStart(() => notifyListScrollStart())
          .onScrollStop(() => notifyListScrollStop())
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        }
        .layoutWeight(1)
        .width('100%')
        .onRefreshing(() => {
          void this.handleRefresh();
        })
      }
    }
    .width('100%')
    .height('100%')
    .bindSheet(
      this.customReplyOpen!!,
      this.customReplySheetBuilder(),
      appSheetOptions(this.effectiveBreakpoint(), SheetSize.FIT_CONTENT)
    )
  }
}
