import { FeedItemModel } from '../../application/feed-action-service';
import { FeedSearchEntry, filterFeedCrossHostSearch } from '../../application/feed-quick-search';
import { BotGroupRecord } from '../../application/bot-group-service';
import { t } from '../../i18n/harmony-i18n';
import { HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { FeedCardActionStrip, FeedQuickActionOption } from '../../platform/contracts';
import { systemKits } from '../../platform/system-kits-facade';
import { AppStore } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { isDemoModeEffective, maskDemoHostName, maskDemoText } from '../../state/demo-mode-mask';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { showHarmonySnackBar, showToastMessage } from '../../ui/Feedback';
import { OrcaIcons } from '../../ui/OrcaIcons';
import { OrcaInlineBanner } from '../../ui/OrcaFormRows';
import { OrcaGroupedCard, OrcaSkeletonCard, OrcaTextArea } from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader, orcaSheetOptions } from '../../ui/OrcaSheet';
import {
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTypography,
  contentMaxWidth,
  floatingTabBottomClearance,
  horizontalInset,
  orcaScrollBarState,
  orcaScrollBarWidth,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { BotAvatarView, EmptyStateView, OfflineBanner, SectionHeaderView } from '../../ui/StatusViews';
import { FeedActionCard, FEED_SUBMIT_MULTI_OPTION_ID, stripMarkdownPreview } from './FeedActionCard';

let lastNeedsYouSkeletonRows: number = 2;
let lastRunningSkeletonRows: number = 2;

function clampSkeletonRows(count: number, fallback: number): number {
  if (count <= 0) {
    return fallback;
  }
  return Math.max(1, Math.min(4, count));
}

interface QuickStripEntry {
  kind: 'bot' | 'group';
  key: string;
  hostId: string;
  title: string;
  botRow?: HomeRow;
  group?: BotGroupRecord;
  needsYou: boolean;
  active: boolean;
  paused: boolean;
  offline: boolean;
}

function feedItemRenderKey(item: FeedItemModel, idx: number): string {
  const stripBusy = item.actionStrip?.busy ? 1 : 0;
  const stripOpts = item.actionStrip?.options.length ?? 0;
  const stripKind = item.actionStrip?.kind ?? '';
  const promptLen = (item.actionStrip?.promptText ?? '').length;
  const contextLen = (item.actionStrip?.contextText ?? '').length;
  return `${item.id}:${idx}:${item.offline ? 1 : 0}:${item.paused ? 1 : 0}:${item.state}:${item.needsYou}:${item.unread ? 1 : 0}:${item.mascot}:${item.avatarUri ? 1 : 0}:${item.row.avatarVersion ?? ''}:${stripKind}:${stripBusy}:${stripOpts}:${promptLen}:${contextLen}:${item.title}`;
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
  @Param store: AppStore = new AppStore();
  @Param section: string = 'needs-you';
  @Param fallbackBreakpoint: BreakpointType = 'sm';

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.fallbackBreakpoint;
  }

  @Computed
  get itemCount(): number {
    return this.store.feedItems.filter((item: FeedItemModel) => item.category === this.section).length;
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
  @Param store: AppStore = new AppStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Param inSplitPane: boolean = false;

  @Local private refreshing: boolean = false;
  private refreshInFlight: boolean = false;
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

  @Computed
  get hasFeedItems(): boolean {
    return this.needsYouItems.length > 0 || this.runningItems.length > 0 || this.unreadItems.length > 0;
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

  private crossHostSearchResults(): FeedSearchEntry[] {
    const query = this.store.feedFilterState.searchQuery.trim();
    if (!query) {
      return [];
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

  private searchEntryIcon(kind: 'workspace' | 'bot' | 'agent'): Resource {
    if (kind === 'bot') {
      return OrcaIcons.BOT;
    }
    if (kind === 'workspace') {
      return OrcaIcons.WORKSPACE;
    }
    return OrcaIcons.AGENT;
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
        OrcaSkeletonCard({ rowCount: rowCount })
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

  private async handleRefresh(): Promise<void> {
    if (this.refreshInFlight) {
      return;
    }
    this.refreshInFlight = true;
    this.refreshing = true;
    try {
      await this.store.refreshFeed(true);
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
      OrcaSheetHeader({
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

      Column({ space: OrcaSpacing.MD }) {
        if (this.customReplyItem !== null) {
          Column({ space: OrcaSpacing.XS }) {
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
          .padding(OrcaSpacing.MD)
          .backgroundColor($r('app.color.orca_sheet_group'))
          .borderRadius(OrcaRadius.SURFACE)
          .border({ width: 0.5, color: $r('app.color.orca_border') })
        }

        if (this.customReplyError.length > 0) {
          OrcaInlineBanner({
            message: this.customReplyError,
            tone: 'error',
            cardRadius: OrcaRadius.SURFACE
          })
        }

        OrcaTextArea({
          value: this.customReplyText,
          placeholder: t('home.feed.customReplyPlaceholder'),
          areaHeight: 112,
          fieldRadius: OrcaRadius.SURFACE,
          fieldBg: $r('app.color.orca_sheet_group'),
          onChange: (val: string) => {
            this.customReplyText = val;
          }
        })
      }
      .width('100%')
      .padding({
        left: OrcaSpacing.LGX,
        right: OrcaSpacing.LGX,
        top: OrcaSpacing.MD,
        bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, OrcaSpacing.XL)
      })
    }
    .width('100%')
  }

  private offlineHostNames(): string[] {
    if (this.store.demoModeEnabled || this.store.connectedIds.length === 0) {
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

  private quickStripEntries(): QuickStripEntry[] {
    const entries: QuickStripEntry[] = [];
    const seen = new Set<string>();
    const hosts = this.store.hosts;
    for (let h = 0; h < hosts.length; h++) {
      const host = hosts[h];
      const hostOffline = !this.store.connectedIds.includes(host.id);
      const groups = this.store.botGroupStore.groupsForHost(host.id);
      for (let g = 0; g < groups.length; g++) {
        const group = groups[g];
        const key = `group:${host.id}:${group.executionHostId}:${group.id}`;
        if (seen.has(key)) {
          continue;
        }
        seen.add(key);
        entries.push({
          kind: 'group',
          key: key,
          hostId: host.id,
          title: group.name,
          group: group,
          needsYou: false,
          active: false,
          paused: false,
          offline: hostOffline
        });
      }
    }
    const bots = this.store.botsCatalog();
    for (let i = 0; i < bots.length; i++) {
      const row = bots[i];
      const hostId = row.hostId ?? '';
      const key = `bot:${hostId}:${row.botId || row.pane || row.title}`;
      if (seen.has(key)) {
        continue;
      }
      seen.add(key);
      entries.push({
        kind: 'bot',
        key: key,
        hostId: hostId,
        title: row.title,
        botRow: row,
        needsYou: (row.needsYou ?? 0) > 0,
        active: row.state === 'working' || row.state === 'running',
        paused: row.paused === true,
        offline: row.offline === true
      });
    }
    entries.sort((a: QuickStripEntry, b: QuickStripEntry) => {
      const rank = (e: QuickStripEntry): number => {
        if (e.needsYou) {
          return 0;
        }
        if (e.active) {
          return 1;
        }
        if (e.kind === 'group' && !e.offline) {
          return 2;
        }
        if (!e.paused && !e.offline) {
          return 3;
        }
        if (e.paused) {
          return 4;
        }
        return 5;
      };
      return rank(a) - rank(b);
    });
    return entries.slice(0, 16);
  }

  private async openQuickStripEntry(entry: QuickStripEntry): Promise<void> {
    systemKits.haptics.impact('selection');
    if (entry.kind === 'group' && entry.group) {
      this.store.openRoute({
        kind: 'bot-group',
        hostId: entry.group.hostId,
        groupId: entry.group.id,
        executionHostId: entry.group.executionHostId
      });
      return;
    }
    if (entry.botRow) {
      const row = entry.botRow;
      if (await this.store.openCatalogRow(row)) {
        this.store.openRoute({
          kind: 'session',
          hostId: this.store.currentHost?.id ?? (row.hostId ?? ''),
          worktreeId: this.store.selectedWorkspace,
          sessionKey: this.store.currentSession?.id ?? ''
        });
      }
    }
  }

  @Builder
  private quickBotAvatarStrip() {
    ListItem() {
      Scroll() {
        Row({ space: OrcaSpacing.MD }) {
          ForEach(this.quickStripEntries(), (entry: QuickStripEntry) => {
            Column({ space: 5 }) {
              Stack({ alignContent: Alignment.BottomEnd }) {
                if (entry.kind === 'group') {
                  Stack({ alignContent: Alignment.Center }) {
                    Row() {
                      SymbolGlyph(OrcaIcons.BOT)
                        .fontSize(15)
                        .fontColor([$r('app.color.orca_foreground')])
                    }
                    .width(30)
                    .height(30)
                    .justifyContent(FlexAlign.Center)
                    .borderRadius(15)
                    .backgroundColor($r('app.color.orca_accent'))
                    .border({ width: 1.5, color: $r('app.color.orca_grouped') })
                    .translate({ x: -7, y: -3 })

                    Row() {
                      SymbolGlyph(OrcaIcons.BOT)
                        .fontSize(15)
                        .fontColor([$r('app.color.orca_blue')])
                    }
                    .width(30)
                    .height(30)
                    .justifyContent(FlexAlign.Center)
                    .borderRadius(15)
                    .backgroundColor($r('app.color.orca_card'))
                    .border({ width: 1.5, color: $r('app.color.orca_grouped') })
                    .translate({ x: 7, y: 3 })
                  }
                  .width(52)
                  .height(52)
                  .borderRadius(26)
                  .backgroundColor($r('app.color.orca_panel'))
                  .border({ width: 1.5, color: $r('app.color.orca_border') })
                } else {
                  Stack({ alignContent: Alignment.Center }) {
                    BotAvatarView({
                      avatarUri: entry.botRow?.avatarUri ?? '',
                      mascot: entry.botRow?.mascot ?? '',
                      avatarColor: entry.botRow?.avatarColor ?? '',
                      avatarText: entry.botRow?.avatarText ?? '',
                      avatarSize: 44
                    })
                  }
                  .width(52)
                  .height(52)
                  .borderRadius(26)
                  .border({
                    width: entry.needsYou || entry.active ? 2 : 1,
                    color: entry.needsYou
                      ? $r('app.color.orca_question')
                      : (entry.active ? $r('app.color.orca_done') : $r('app.color.orca_border'))
                  })
                }

                if (entry.paused || entry.offline) {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph(entry.paused ? $r('sys.symbol.moon_fill') : $r('sys.symbol.wifi_slash'))
                      .fontSize(9)
                      .fontColor([$r('app.color.orca_muted')])
                  }
                  .width(16)
                  .height(16)
                  .borderRadius(8)
                  .backgroundColor($r('app.color.orca_card'))
                  .border({ width: 1, color: $r('app.color.orca_grouped') })
                }
              }
              .width(52)
              .height(52)
              .opacity(entry.paused || entry.offline ? 0.58 : 1)

              Text(this.store.maskText(entry.title))
                .fontSize($r('app.float.orca_badge_size'))
                .fontWeight(entry.needsYou ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(entry.paused || entry.offline ? $r('app.color.orca_muted') : $r('app.color.orca_foreground'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .textAlign(TextAlign.Center)
                .constraintSize({ maxWidth: 64 })
            }
            .alignItems(HorizontalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              void this.openQuickStripEntry(entry);
            })
          }, (entry: QuickStripEntry) => `${entry.key}:${entry.needsYou ? 1 : 0}:${entry.active ? 1 : 0}:${entry.paused ? 1 : 0}:${entry.offline ? 1 : 0}`)
        }
        .padding({ top: OrcaSpacing.XS, bottom: OrcaSpacing.XS })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .fadingEdge(true)
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
    }
    .width('100%')
  }

  @Builder
  private offlineHostsFooter() {
    ListItem() {
      Row({ space: OrcaSpacing.SM }) {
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
            systemKits.haptics.impact('selection');
            void this.store.refreshAllHosts();
          })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .padding({ top: OrcaSpacing.MD, bottom: OrcaSpacing.MD, left: OrcaSpacing.MD, right: OrcaSpacing.MD })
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

  @Builder
  private feedSectionHeader(section: string) {
    FeedSectionHeader({
      store: this.store,
      section: section,
      fallbackBreakpoint: this.breakpoint
    })
  }

  @Builder
  private feedSectionCard(section: string) {
    ListItem() {
      Column() {
        OrcaGroupedCard() {
          ForEach(
            this.sectionItems(section),
            (item: FeedItemModel, idx: number) => {
              Column() {
                if (idx > 0) {
                  Divider()
                    .color($r('app.color.orca_separator'))
                    .strokeWidth(0.5)
                    .margin({ left: 66 })
                }
                FeedActionCard({
                  item: this.maskedFeedItem(item),
                  embedded: true,
                  onOpenBody: () => {
                    void this.store.openFeedItem(item);
                  },
                  onSelectOption: (option: FeedQuickActionOption) => {
                    void this.runQuickAction(item, option);
                  },
                  onToggleOption: (optionId: string) => {
                    this.store.toggleFeedQuestionOption(item, optionId);
                  },
                  onOpenCustomReply: (_option: FeedQuickActionOption) => {
                    this.openCustomReplyForItem(item);
                  }
                })
              }
              .width('100%')
            },
            (item: FeedItemModel, idx: number) => feedItemRenderKey(item, idx)
          )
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
        visible: !this.store.demoModeEnabled && this.store.hosts.length > 0 && this.store.connectedIds.length === 0,
        message: t('home.feed.allDevicesOffline'),
        retryLabel: t('home.harmony.retry'),
        inset: true,
        onRetry: () => {
          void this.store.refreshAllHosts();
        }
      })

      if (this.store.hosts.length === 0) {
        Column() {
          EmptyStateView({
            icon: $r('app.media.orca_laptop'),
            title: t('home.emptyState.connectComputer'),
            subtitle: t('home.emptyState.openSettingsMobile'),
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
          List({ space: OrcaSpacing.MD, scroller: this.listScroller }) {
            if (!this.hasActiveFilterOrSearch && this.quickStripEntries().length > 0) {
              this.quickBotAvatarStrip()
            }

            if (!this.hasFeedItems && this.crossHostSearchResults().length === 0) {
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
                  Column({ space: OrcaSpacing.MD }) {
                    OrcaSkeletonCard({ rowCount: 3 })
                    OrcaSkeletonCard({ rowCount: 2 })
                  }
                  .width('100%')
                  .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                  .padding({ top: OrcaSpacing.LG })
                }
                .width('100%')
              } else {
                ListItem() {
                  Column() {
                    if (this.hasActiveFilterOrSearch) {
                      EmptyStateView({
                        icon: $r('app.media.orca_bell'),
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
                        icon: $r('app.media.orca_bell'),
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
              if (this.needsYouItems.length > 0) {
                ListItemGroup({
                  header: this.feedSectionHeader('needs-you')
                }) {
                  this.feedSectionCard('needs-you')
                }
              }

              if (this.unreadItems.length > 0) {
                ListItemGroup({
                  header: this.feedSectionHeader('unread')
                }) {
                  this.feedSectionCard('unread')
                }
              }

              if (this.runningItems.length > 0) {
                ListItemGroup({
                  header: this.feedSectionHeader('running')
                }) {
                  this.feedSectionCard('running')
                }
              }

              if (this.crossHostSearchResults().length > 0) {
                ListItemGroup({
                  header: this.crossHostSearchHeader(this.crossHostSearchResults().length)
                }) {
                  ListItem() {
                    Column() {
                      OrcaGroupedCard() {
                        ForEach(
                          this.crossHostSearchResults(),
                          (entry: FeedSearchEntry, idx: number) => {
                            Column() {
                              if (idx > 0) {
                                Divider()
                                  .color($r('app.color.orca_separator'))
                                  .strokeWidth(0.5)
                                  .margin({ left: 48 })
                              }
                              Row({ space: OrcaSpacing.MD }) {
                                SymbolGlyph(this.searchEntryIcon(entry.kind))
                                  .fontSize(OrcaIconSize.LG)
                                  .fontColor([entry.offline ? $r('app.color.orca_muted') : $r('app.color.orca_blue')])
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

                                SymbolGlyph(OrcaIcons.CHEVRON_RIGHT)
                                  .fontSize(OrcaIconSize.SM)
                                  .fontColor([$r('app.color.orca_muted')])
                              }
                              .width('100%')
                              .constraintSize({ minHeight: 50 })
                              .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.SM, bottom: OrcaSpacing.SM })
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
            (this.hasFeedItems || this.crossHostSearchResults().length > 0)
              ? floatingTabBottomClearance(this.windowMetrics.navIndicatorHeightVp) + (this.effectiveBreakpoint() === 'sm' ? 62 : 0)
              : 0
          )
          .alignListItem(ListItemAlign.Center)
          .chainAnimation(true)
          .width('100%')
          .height('100%')
          .padding({ left: this.horizontalPadding(), right: this.horizontalPadding() })
          .scrollBar(orcaScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
          .scrollBarWidth(orcaScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
          .fadingEdge(true)
          .edgeEffect(EdgeEffect.Spring)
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
      orcaSheetOptions(this.effectiveBreakpoint(), SheetSize.FIT_CONTENT)
    )
  }
}
