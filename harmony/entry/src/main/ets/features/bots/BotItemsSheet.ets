import { util } from '@kit.ArkTS';
import {
  BotItemActivityEvent,
  BotItemDetailResult,
  botItemGroupOf,
  botItemQuestionSummary,
  filterOpenBotItems,
  formatBotCountBadge,
  isClosedBotItemStatus,
  readBotItemDetail,
  readBotItemOpenAsk,
  respondToBotItem
} from '../../backends/orca/services/bot-management-service';
import { I18nParams, t } from '../../i18n/harmony-i18n';
import {
  BotItemDecision,
  BotItemEntry,
  BotItemOpenAsk,
  BOTS_ITEM_COMMENT_SKIPPED_RUNTIME_CAPABILITY,
  HomeRow
} from '../../mobile/orca-mobile';
import { systemKits } from '../../platform/system-kits-facade';
import { RpcRefusal } from '../../protocol/reply-readers';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { AppIcons } from '../../ui/AppIcons';
import { AppMotion } from '../../ui/AppMotion';
import {
  AppGroupedCard,
  AppIconButton,
  AppSkeletonCard,
  AppStatusPill
} from '../../ui/AppPrimitives';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTypography,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { EmptyStateView } from '../../ui/StatusViews';
import { BotAvatarView } from './BotAvatarView';
import { BotItemDetailPane } from './BotItemDetailPane';
import { appAccent } from '../../ui/AppAccentTheme';

function isSameOpenAsk(a: BotItemOpenAsk | undefined, b: BotItemOpenAsk | null): boolean {
  if (!a && !b) {
    return true;
  }
  if (!a || !b) {
    return false;
  }
  if (a.itemUid !== b.itemUid || a.status !== b.status || a.askId !== b.askId || a.body !== b.body ||
    a.openIndices.length !== b.openIndices.length || a.decisions.length !== b.decisions.length) {
    return false;
  }
  for (let i = 0; i < a.openIndices.length; i++) {
    if (a.openIndices[i] !== b.openIndices[i]) {
      return false;
    }
  }
  for (let i = 0; i < a.decisions.length; i++) {
    const da = a.decisions[i];
    const db = b.decisions[i];
    if (da.question !== db.question || da.multi !== db.multi || da.replies.length !== db.replies.length) {
      return false;
    }
    for (let j = 0; j < da.replies.length; j++) {
      if (da.replies[j].label !== db.replies[j].label ||
        da.replies[j].detail !== db.replies[j].detail ||
        da.replies[j].recommended !== db.replies[j].recommended) {
        return false;
      }
    }
  }
  return true;
}

const EMPTY_BOT_ITEM: BotItemEntry = {
  uid: '',
  number: 0,
  title: '',
  description: '',
  status: 'planned',
  updatedAt: 0,
  age: '',
  needsYou: false,
  chatId: '',
  othersLastEventId: ''
};

@ComponentV2
struct BotItemsSheetRow {
  @Param sectionKey: string = '';
  @Param item: BotItemEntry = EMPTY_BOT_ITEM;
  @Param subtitle: string = '';
  @Param showDivider: boolean = false;
  @Event onOpen: (item: BotItemEntry) => void = () => {};

  @Builder
  private leadingStatusGlyph() {
    if (this.item.status === 'done') {
      SymbolGlyph($r('sys.symbol.checkmark_circle'))
        .fontSize(AppIconSize.MD)
        .fontColor([$r('app.color.orca_merge_green')])
    } else if (isClosedBotItemStatus(this.item.status)) {
      SymbolGlyph($r('sys.symbol.nosign'))
        .fontSize(AppIconSize.MD)
        .fontColor([$r('app.color.orca_muted')])
    } else if (botItemGroupOf(this.item) === 'snoozed') {
      SymbolGlyph($r('sys.symbol.moon'))
        .fontSize(AppIconSize.SM)
        .fontColor([$r('app.color.orca_muted')])
    } else if (botItemGroupOf(this.item) === 'needs_you') {
      Row()
        .width(10)
        .height(10)
        .borderRadius(99)
        .backgroundColor($r('app.color.orca_question'))
    } else if (botItemGroupOf(this.item) === 'working') {
      SymbolGlyph($r('sys.symbol.circle_righthalf_inset_filled'))
        .fontSize(AppIconSize.MD)
        .fontColor([$r('app.color.orca_working')])
    } else if (botItemGroupOf(this.item) === 'waiting') {
      SymbolGlyph($r('sys.symbol.minus_circle_fill'))
        .fontSize(AppIconSize.MD)
        .fontColor([$r('app.color.orca_muted')])
    } else {
      SymbolGlyph($r('sys.symbol.circle_dashed'))
        .fontSize(AppIconSize.MD)
        .fontColor([$r('app.color.orca_muted')])
    }
  }

  build() {
    Column() {
      if (this.showDivider) {
        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)
          .margin({ left: 44 })
      }
      Row({ space: 10 }) {
        Stack({ alignContent: Alignment.Center }) {
          this.leadingStatusGlyph()
        }
        .width(20)
        .height(20)
        .margin({ top: this.subtitle.length > 0 ? 2 : 0 })

        Column({ space: AppSpacing.XXS }) {
          Row({ space: AppSpacing.XSM }) {
            if (this.item.number > 0) {
              Text(`#${this.item.number}`)
                .fontFamily(AppTypography.MONO_FAMILY)
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            }

            Text(this.item.title || t('bots.harmony.itemsSheet.defaultItemTitle'))
              .layoutWeight(1)
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(this.item.needsYou ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(isClosedBotItemStatus(this.item.status) ? $r('app.color.orca_muted') : $r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.subtitle.length > 0) {
            Text(this.subtitle)
              .width('100%')
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .lineHeight($r('app.float.orca_rowsubtitle_line'))
              .fontColor(this.sectionKey === 'need' ? $r('app.color.orca_question_text') : $r('app.color.orca_muted'))
              .maxLines(this.sectionKey === 'need' ? 2 : 1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.item.age) {
          Text(this.item.age)
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
        }

        SymbolGlyph(AppIcons.CHEVRON_RIGHT)
          .fontSize(AppIconSize.SM)
          .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
          .fontColor([$r('app.color.orca_muted')])
      }
      .width('100%')
      .constraintSize({ minHeight: 52 })
      .padding({ left: AppSpacing.LG, right: AppSpacing.MD, top: 10, bottom: 10 })
      .alignItems(this.subtitle.length > 0 ? VerticalAlign.Top : VerticalAlign.Center)
      .stateStyles({
        normal: { .backgroundColor(Color.Transparent) },
        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
      .hoverEffect(HoverEffect.Highlight)
      .accessibilityGroup(true)
      .accessibilityText(`${this.item.number > 0 ? `#${this.item.number} ` : ''}${this.item.title}${this.subtitle ? `, ${this.subtitle}` : ''}`)
      .onClick(() => this.onOpen(this.item))
    }
    .width('100%')
  }
}

@ComponentV2
export struct BotItemsSheet {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param hostId: string = '';
  @Param botId: string = '';
  @Param botName: string = '';
  @Param activeBot: HomeRow | null = null;
  @Param embedded: boolean = false;

  @Event onOpenChat: (chatId: string) => void = () => {};
  @Event onClose: () => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();
  @Local private selectedItemUid: string = '';
  @Local private selectedItemDetail: BotItemEntry | null = null;
  @Local private detailEvents: BotItemActivityEvent[] = [];
  @Local private detailLoading: boolean = false;
  private detailLoadSeq: number = 0;
  @Local private replyDraft: string = '';
  @Local private hydratedAsks: Record<string, BotItemOpenAsk> = {};
  @Local private hydratingUids: string[] = [];
  @Local private busyItemUid: string = '';
  private lastSelectedUpdatedAt: number = 0;
  private lastSelectedStatus: string = '';
  private lastSelectedEventId: string = '';
  private lastItemsRefreshSeq: number = 0;
  private pendingRequestKey: string = '';
  private pendingRequestId: string = '';

  @Computed
  private get trackedBotItems(): BotItemEntry[] {
    return this.store.botDetailItems;
  }

  @Computed
  private get trackedItemsRefreshSeq(): number {
    return this.store.botDetailStore.itemsRefreshSeq;
  }

  aboutToAppear(): void {
    this.lastItemsRefreshSeq = this.trackedItemsRefreshSeq;
    this.hydrateOpenNeedsYouAsks();
  }

  private setHydratedAsk(uid: string, ask: BotItemOpenAsk | null): void {
    const existing = this.hydratedAsks[uid];
    if (isSameOpenAsk(existing, ask)) {
      return;
    }
    const nextMap: Record<string, BotItemOpenAsk> = {};
    for (const key of Object.keys(this.hydratedAsks)) {
      if (key !== uid) {
        nextMap[key] = this.hydratedAsks[key];
      }
    }
    if (ask) {
      nextMap[uid] = ask;
    }
    this.hydratedAsks = nextMap;
  }

  private pruneStaleHydratedAsks(): void {
    const keys = Object.keys(this.hydratedAsks);
    if (keys.length === 0) {
      return;
    }
    const byUid: Map<string, BotItemEntry> = new Map();
    for (const item of this.store.botDetailItems) {
      byUid.set(item.uid, item);
    }
    let changed = false;
    const nextMap: Record<string, BotItemOpenAsk> = {};
    for (const uid of keys) {
      const item = byUid.get(uid);
      const cached = this.hydratedAsks[uid];
      const stillNeedsYou = item !== undefined && botItemGroupOf(item) === 'needs_you';
      const askStillMatches = !item?.question?.eventId || item.question.eventId === cached.askId;
      if (stillNeedsYou && askStillMatches) {
        nextMap[uid] = cached;
      } else {
        changed = true;
      }
    }
    if (changed) {
      this.hydratedAsks = nextMap;
    }
  }

  private stableRequestIdFor(itemUid: string, questionId: string, replyText: string): string {
    const key = `${itemUid}|${questionId}|${replyText}`;
    if (this.pendingRequestKey !== key || !this.pendingRequestId) {
      this.pendingRequestKey = key;
      this.pendingRequestId = util.generateRandomUUID();
    }
    return this.pendingRequestId;
  }

  private clearPendingRequestId(): void {
    this.pendingRequestKey = '';
    this.pendingRequestId = '';
  }

  // Watch only item state changes so unrelated global ticks never refetch open asks.
  @Monitor('trackedBotItems', 'trackedItemsRefreshSeq')
  private onItemsChanged(): void {
    this.pruneStaleHydratedAsks();
    const seqChanged = this.trackedItemsRefreshSeq !== this.lastItemsRefreshSeq;
    this.lastItemsRefreshSeq = this.trackedItemsRefreshSeq;
    if (this.selectedItemUid) {
      const refreshed = this.allOrderedItems.find((it: BotItemEntry) => it.uid === this.selectedItemUid) ?? null;
      this.selectedItemDetail = refreshed;
      if (!refreshed) {
        this.selectedItemUid = '';
        this.lastSelectedUpdatedAt = 0;
        this.lastSelectedStatus = '';
        this.lastSelectedEventId = '';
      } else {
        const itemChanged = refreshed.updatedAt !== this.lastSelectedUpdatedAt ||
          refreshed.status !== this.lastSelectedStatus ||
          refreshed.othersLastEventId !== this.lastSelectedEventId;
        if (itemChanged || seqChanged) {
          this.lastSelectedUpdatedAt = refreshed.updatedAt;
          this.lastSelectedStatus = refreshed.status;
          this.lastSelectedEventId = refreshed.othersLastEventId;
          void this.loadSelectedItemDetail(this.selectedItemUid);
        }
      }
    }
    this.hydrateOpenNeedsYouAsks();
  }

  @Computed
  private get activeItems(): BotItemEntry[] {
    const open = filterOpenBotItems(this.store.botDetailItems);
    open.sort((a: BotItemEntry, b: BotItemEntry) => {
      const aNeed = botItemGroupOf(a) === 'needs_you' ? 1 : 0;
      const bNeed = botItemGroupOf(b) === 'needs_you' ? 1 : 0;
      if (bNeed !== aNeed) {
        return bNeed - aNeed;
      }
      const aWorking = botItemGroupOf(a) === 'working' ? 1 : 0;
      const bWorking = botItemGroupOf(b) === 'working' ? 1 : 0;
      if (bWorking !== aWorking) {
        return bWorking - aWorking;
      }
      return b.updatedAt - a.updatedAt;
    });
    return open;
  }

  @Computed
  private get needsYouItems(): BotItemEntry[] {
    return this.activeItems.filter((item: BotItemEntry) => botItemGroupOf(item) === 'needs_you');
  }

  @Computed
  private get inProgressItems(): BotItemEntry[] {
    return this.activeItems.filter((item: BotItemEntry) => botItemGroupOf(item) === 'working');
  }

  @Computed
  private get waitingItems(): BotItemEntry[] {
    return this.activeItems.filter((item: BotItemEntry) => botItemGroupOf(item) === 'waiting');
  }

  @Computed
  private get plannedItems(): BotItemEntry[] {
    return this.activeItems.filter((item: BotItemEntry) => botItemGroupOf(item) === 'planned');
  }

  @Computed
  private get snoozedItems(): BotItemEntry[] {
    return this.activeItems.filter((item: BotItemEntry) => botItemGroupOf(item) === 'snoozed');
  }

  @Computed
  private get closedItems(): BotItemEntry[] {
    const closed = this.store.botDetailItems.filter((item: BotItemEntry) => botItemGroupOf(item) === 'closed');
    closed.sort((a: BotItemEntry, b: BotItemEntry) => b.updatedAt - a.updatedAt);
    return closed;
  }

  @Computed
  private get allOrderedItems(): BotItemEntry[] {
    return this.needsYouItems
      .concat(this.inProgressItems)
      .concat(this.waitingItems)
      .concat(this.plannedItems)
      .concat(this.snoozedItems)
      .concat(this.closedItems);
  }

  private selectedItemIndex(): number {
    if (!this.selectedItemUid) {
      return -1;
    }
    return this.allOrderedItems.findIndex((it: BotItemEntry) => it.uid === this.selectedItemUid);
  }

  private async loadSelectedItemDetail(uid: string): Promise<void> {
    if (!uid || !this.store.service || !this.hostId) {
      return;
    }
    const client = this.store.service.tryClient(this.hostId);
    if (!client) {
      return;
    }
    const seq = ++this.detailLoadSeq;
    this.detailLoading = true;
    try {
      const detail: BotItemDetailResult | null = await readBotItemDetail(client, uid);
      if (seq !== this.detailLoadSeq || this.selectedItemUid !== uid) {
        return;
      }
      if (detail) {
        this.selectedItemDetail = detail.item;
        this.detailEvents = detail.events;
        this.lastSelectedUpdatedAt = detail.item.updatedAt;
        this.lastSelectedStatus = detail.item.status;
        this.lastSelectedEventId = detail.item.othersLastEventId;
        this.setHydratedAsk(uid, detail.openAsk);
      }
    } catch {
      // Non-fatal detail refresh failure when host disconnects mid-flight
    } finally {
      if (seq === this.detailLoadSeq) {
        this.detailLoading = false;
      }
    }
  }

  private openItemDetail(item: BotItemEntry): void {
    systemKits.haptics.impact('selection');
    this.getUIContext().animateTo({ curve: AppMotion.SPRING_SMOOTH }, () => {
      this.selectedItemUid = item.uid;
      this.selectedItemDetail = item;
      this.lastSelectedUpdatedAt = item.updatedAt;
      this.lastSelectedStatus = item.status;
      this.lastSelectedEventId = item.othersLastEventId;
      this.detailEvents = [];
      this.replyDraft = '';
      this.clearPendingRequestId();
    });
    void this.loadSelectedItemDetail(item.uid);
    if (item.needsYou || item.status === 'needs_you') {
      this.hydrateOpenNeedsYouAsks();
    }
  }

  private stepSelectedItem(delta: number): void {
    const ordered = this.allOrderedItems;
    const idx = this.selectedItemIndex();
    if (idx < 0 || ordered.length <= 1) {
      return;
    }
    const nextIdx = idx + delta;
    if (nextIdx < 0 || nextIdx >= ordered.length) {
      return;
    }
    const nextItem = ordered[nextIdx];
    systemKits.haptics.impact('selection');
    this.selectedItemUid = nextItem.uid;
    this.selectedItemDetail = nextItem;
    this.lastSelectedUpdatedAt = nextItem.updatedAt;
    this.lastSelectedStatus = nextItem.status;
    this.lastSelectedEventId = nextItem.othersLastEventId;
    this.detailEvents = [];
    this.replyDraft = '';
    this.clearPendingRequestId();
    void this.loadSelectedItemDetail(nextItem.uid);
    if (nextItem.needsYou || nextItem.status === 'needs_you') {
      this.hydrateOpenNeedsYouAsks();
    }
  }

  private hydrateOpenNeedsYouAsks(force: boolean = false): void {
    this.pruneStaleHydratedAsks();
    if (!this.store.service || !this.hostId) {
      return;
    }
    const client = this.store.service.tryClient(this.hostId);
    if (!client) {
      return;
    }
    for (const item of this.needsYouItems) {
      if (item.question && item.question.decisions.length > 0 && !force) {
        continue;
      }
      if ((!force && this.hydratedAsks[item.uid]) || this.hydratingUids.includes(item.uid)) {
        continue;
      }
      this.hydratingUids = this.hydratingUids.concat(item.uid);
      void readBotItemOpenAsk(client, item.uid, this.botId || undefined)
        .then((ask: BotItemOpenAsk | null) => {
          this.setHydratedAsk(item.uid, ask);
        })
        .catch(() => {
          // Non-fatal ask hydration failure
        })
        .finally(() => {
          this.hydratingUids = this.hydratingUids.filter((u: string) => u !== item.uid);
        });
    }
  }

  private itemDecision(item: BotItemEntry): BotItemDecision | null {
    const hydrated = this.hydratedAsks[item.uid];
    if (hydrated && hydrated.decisions.length > 0) {
      return hydrated.decisions[0];
    }
    if (item.question && item.question.decisions.length > 0) {
      return item.question.decisions[0];
    }
    return null;
  }

  private itemAskQuestionId(item: BotItemEntry): string {
    const hydrated = this.hydratedAsks[item.uid];
    if (hydrated?.askId) {
      return hydrated.askId;
    }
    return item.question?.eventId ?? '';
  }

  private openItemsCountText(): string {
    const p: I18nParams = {};
    p['count'] = this.activeItems.length;
    const countLabel = t('bots.harmony.itemsSheet.openCount', p);
    return this.botName ? `${this.botName} · ${countLabel}` : countLabel;
  }

  private itemOpenAsk(item: BotItemEntry): BotItemOpenAsk | null {
    return this.hydratedAsks[item.uid] ?? null;
  }

  private hostCanSkipAsk(): boolean {
    if (!this.hostId || !this.store.service) {
      return false;
    }
    const caps = this.store.service.capabilities.get(this.hostId) ?? [];
    return caps.includes(BOTS_ITEM_COMMENT_SKIPPED_RUNTIME_CAPABILITY);
  }

  private async reconcileStaleItem(
    item: BotItemEntry,
    message: string,
    preserveText?: string,
    prefetchedDetail?: BotItemDetailResult | null
  ): Promise<void> {
    this.clearPendingRequestId();
    if (preserveText && preserveText.trim().length > 0 && this.replyDraft.trim().length === 0) {
      this.replyDraft = preserveText;
    }
    this.store.setBanner(message, true);
    let detail: BotItemDetailResult | null = prefetchedDetail ?? null;
    if (!detail && this.store.service && this.hostId) {
      try {
        const client = this.store.service.tryClient(this.hostId);
        if (client) {
          detail = await readBotItemDetail(client, item.uid);
        }
      } catch {
        detail = null;
      }
    }
    if (detail) {
      if (this.selectedItemUid === item.uid) {
        this.selectedItemDetail = detail.item;
        this.detailEvents = detail.events;
        this.lastSelectedUpdatedAt = detail.item.updatedAt;
        this.lastSelectedStatus = detail.item.status;
        this.lastSelectedEventId = detail.item.othersLastEventId;
      }
      this.setHydratedAsk(item.uid, detail.openAsk);
    }
    this.store.feedStore.invalidateBotFeedStrips(this.hostId, this.botId ? [this.botId] : undefined);
    await this.store.loadBotDetail(this.hostId, this.botId, true);
    void this.store.loadFeedBots(this.hostId, true).then(() => this.store.refreshFeed(false, true));
    this.hydrateOpenNeedsYouAsks(true);
  }

  private async runItemAction(
    item: BotItemEntry,
    action: string,
    replyText?: string,
    questionId?: string,
    skipped?: number[]
  ): Promise<void> {
    if (this.busyItemUid || this.store.botActionBusy || !this.hostId) {
      return;
    }
    if (action === 'waiting' && !(replyText ?? '').trim()) {
      this.store.setBanner(t('bots.harmony.itemsSheet.waitingNoteRequired'), true);
      return;
    }
    systemKits.haptics.impact('medium');
    this.busyItemUid = item.uid;
    try {
      if (action === 'reply' && this.store.service) {
        const client = this.store.service.client(this.hostId);
        if (questionId) {
          const detail = await readBotItemDetail(client, item.uid).catch(() => null);
          if (detail) {
            if (isClosedBotItemStatus(detail.item.status)) {
              await this.reconcileStaleItem(item, t('bots.harmony.itemsSheet.itemClosed'), replyText, detail);
              return;
            }
            if (!detail.openAsk) {
              await this.reconcileStaleItem(item, t('bots.harmony.itemsSheet.noLongerWaiting'), replyText, detail);
              return;
            }
            if (detail.openAsk.askId && detail.openAsk.askId !== questionId) {
              await this.reconcileStaleItem(item, t('bots.harmony.itemsSheet.questionUpdated'), replyText, detail);
              return;
            }
          }
        }
        const requestId = this.stableRequestIdFor(item.uid, questionId ?? '', (replyText ?? '').trim());
        await respondToBotItem(client, item.uid, 'reply', replyText, {
          questionId: questionId || undefined,
          requestId: requestId,
          othersLastEventId: item.othersLastEventId || undefined,
          skipped: skipped && skipped.length > 0 && this.hostCanSkipAsk() ? skipped : undefined
        });
        this.clearPendingRequestId();
        this.replyDraft = '';
        this.setHydratedAsk(item.uid, null);
        this.store.optimisticallyMarkItemAnswered(
          this.hostId,
          this.botId,
          item.uid,
          item.updatedAt,
          item.othersLastEventId
        );
        systemKits.haptics.notify('success');
        this.store.feedStore.invalidateBotFeedStrips(this.hostId, this.botId ? [this.botId] : undefined);
        await this.store.loadBotDetail(this.hostId, this.botId, true);
        void this.store.loadFeedBots(this.hostId, true).then(() => this.store.refreshFeed(false, true));
        this.hydrateOpenNeedsYouAsks(true);
        if (this.selectedItemUid === item.uid) {
          void this.loadSelectedItemDetail(item.uid);
        }
      } else {
        const ok = await this.store.respondBotItem(
          this.hostId,
          this.botId,
          item.uid,
          action,
          replyText,
          action === 'snooze' ? { othersLastEventId: item.othersLastEventId || undefined } : undefined
        );
        if (ok) {
          this.clearPendingRequestId();
          if (action === 'waiting' && (replyText ?? '').trim().length > 0) {
            this.replyDraft = '';
          }
          this.hydrateOpenNeedsYouAsks(true);
        }
        if (this.selectedItemUid === item.uid) {
          void this.loadSelectedItemDetail(item.uid);
        }
      }
    } catch (error) {
      if (error instanceof RpcRefusal && (error.code === 'item_changed' || error.code === 'item_closed')) {
        await this.reconcileStaleItem(item, error.message, replyText);
      } else {
        this.store.setBanner((error as Error).message, true);
      }
    } finally {
      this.busyItemUid = '';
    }
  }

  private sectionTitleForKey(sectionKey: string): string {
    if (sectionKey === 'need') {
      return t('bots.harmony.itemsSheet.sectionNeedsYou');
    }
    if (sectionKey === 'progress') {
      return t('bots.harmony.itemsSheet.sectionInProgress');
    }
    if (sectionKey === 'waiting') {
      return t('bots.harmony.itemsSheet.sectionWaiting');
    }
    if (sectionKey === 'planned') {
      return t('bots.harmony.itemsSheet.sectionPlanned');
    }
    if (sectionKey === 'snoozed') {
      return t('bots.harmony.itemsSheet.sectionSnoozed');
    }
    return t('bots.harmony.itemsSheet.sectionClosed');
  }

  private sectionItemsForKey(sectionKey: string): BotItemEntry[] {
    if (sectionKey === 'need') {
      return this.needsYouItems;
    }
    if (sectionKey === 'progress') {
      return this.inProgressItems;
    }
    if (sectionKey === 'waiting') {
      return this.waitingItems;
    }
    if (sectionKey === 'planned') {
      return this.plannedItems;
    }
    if (sectionKey === 'snoozed') {
      return this.snoozedItems;
    }
    return this.closedItems;
  }

  private isSectionHighlighted(sectionKey: string): boolean {
    return sectionKey === 'need' && this.needsYouItems.length > 0;
  }

  @Builder
  private sectionHeader(sectionKey: string) {
    Row({ space: AppSpacing.XSM }) {
      Text(this.sectionTitleForKey(sectionKey))
        .fontSize($r('app.float.orca_sectionheader_size'))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.isSectionHighlighted(sectionKey) ? $r('app.color.orca_question_text') : $r('app.color.orca_muted'))
        .maxFontScale(AppTypography.MAX_CHROME_SCALE)
        .layoutWeight(1)
      AppStatusPill({
        label: formatBotCountBadge(this.sectionItemsForKey(sectionKey).length),
        tone: this.isSectionHighlighted(sectionKey) ? 'question' : 'muted',
        solid: this.isSectionHighlighted(sectionKey)
      })
    }
    .width('100%')
    .padding({ left: AppSpacing.XS, right: AppSpacing.XS, top: AppSpacing.XSM, bottom: AppSpacing.XXS })
  }

  private rowSubtitleText(sectionKey: string, item: BotItemEntry): string {
    if (sectionKey === 'need') {
      return botItemQuestionSummary(item, this.itemOpenAsk(item));
    }
    if (sectionKey === 'waiting') {
      return (item.wait ?? '').trim();
    }
    return '';
  }

  @Builder
  private titleOnlySectionCard(sectionKey: string) {
    AppGroupedCard() {
      Repeat<BotItemEntry>(this.sectionItemsForKey(sectionKey))
        .each((itemWrap: RepeatItem<BotItemEntry>) => {
          BotItemsSheetRow({
            sectionKey: sectionKey,
            item: itemWrap.item,
            subtitle: this.rowSubtitleText(sectionKey, itemWrap.item),
            showDivider: itemWrap.index > 0,
            onOpen: (target: BotItemEntry) => this.openItemDetail(target)
          })
        })
        .key((item: BotItemEntry) => `${sectionKey}:${item.uid}`)
    }
  }

  build() {
    Column() {
      if (this.selectedItemDetail !== null) {
        BotItemDetailPane({
          item: this.selectedItemDetail,
          itemIndex: this.selectedItemIndex(),
          totalItems: this.allOrderedItems.length,
          botName: this.botName,
          activeBot: this.activeBot,
          detailEvents: this.detailEvents,
          detailLoading: this.detailLoading,
          decision: this.itemDecision(this.selectedItemDetail),
          openAsk: this.itemOpenAsk(this.selectedItemDetail),
          askQuestionId: this.itemAskQuestionId(this.selectedItemDetail),
          canSkipAsk: this.hostCanSkipAsk(),
          busy: !!this.busyItemUid || this.store.botActionBusy,
          replyDraft: this.replyDraft,
          kits: this.store.kits,
          keepScreenOn: this.store.keepScreenOn,
          onBack: () => {
            this.getUIContext().animateTo({ curve: AppMotion.SPRING_SMOOTH }, () => {
              this.selectedItemUid = '';
              this.selectedItemDetail = null;
              this.replyDraft = '';
            });
          },
          onStepItem: (delta: number) => this.stepSelectedItem(delta),
          onClose: () => this.onClose(),
          onOpenChat: (chatId: string) => this.onOpenChat(chatId),
          onRunAction: (action: string, replyText?: string, questionId?: string, skipped?: number[]) => {
            if (this.selectedItemDetail !== null) {
              void this.runItemAction(this.selectedItemDetail, action, replyText, questionId, skipped);
            }
          },
          onReplyDraftChange: (value: string) => {
            this.replyDraft = value;
          },
          onDictationError: (message: string) => {
            this.store.setBanner(message, true);
          }
        })
      } else {
        Row({ space: 10 }) {
          if (this.activeBot) {
            BotAvatarView({
              avatarUri: this.activeBot.avatarUri ?? '',
              mascot: this.activeBot.mascot ?? '',
              avatarColor: this.activeBot.avatarColor ?? '',
              avatarText: this.activeBot.avatarText ?? '',
              avatarSize: 34
            })
          } else {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph(AppIcons.ITEMS)
                .fontSize(AppIconSize.LG)
                .fontColor([appAccent.accent])
            }
            .width(34)
            .height(34)
            .borderRadius(AppRadius.PILL)
            .backgroundColor($r('app.color.orca_button_secondary_bg'))
          }

          Column({ space: AppSpacing.XXS }) {
            Row({ space: AppSpacing.XSM }) {
              Text(t('bots.harmony.itemsSheet.title'))
                .fontSize($r('app.float.orca_detailtitle_size'))
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.orca_foreground'))
              if (this.needsYouItems.length > 0) {
                AppStatusPill({
                  label: formatBotCountBadge(this.needsYouItems.length),
                  tone: 'question',
                  solid: true
                })
              }
            }
            .alignItems(VerticalAlign.Center)

            Text(this.openItemsCountText())
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          AppIconButton({
            symbol: $r('sys.symbol.arrow_clockwise'),
            iconSize: AppIconSize.LG,
            a11yLabel: t('common.refresh'),
            onTap: () => {
              if (this.hostId && this.botId) {
                void this.store.loadBotDetail(this.hostId, this.botId).then(() => {
                  this.hydrateOpenNeedsYouAsks(true);
                });
              }
            }
          })

          if (!this.embedded) {
            AppIconButton({
              symbol: AppIcons.CLOSE,
              iconSize: AppIconSize.MD,
              a11yLabel: t('common.close'),
              onTap: () => this.onClose()
            })
          }
        }
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.MD, top: 14, bottom: 10 })

        Scroll() {
          Column({ space: AppSpacing.MD }) {
            if (!this.store.botDetailItemsSupported) {
              EmptyStateView({
                iconId: 'bot_ext',
                title: t('bots.harmony.itemsSheet.unsupportedTitle'),
                subtitle: t('bots.harmony.itemsSheet.unsupportedSubtitle')
              })
            } else if (this.store.botDetailLoading && this.store.botDetailItems.length === 0) {
              AppSkeletonCard({ rowCount: 3 })
            } else {
              this.sectionHeader('need')
              if (this.needsYouItems.length === 0) {
                AppGroupedCard() {
                  Row({ space: 10 }) {
                    SymbolGlyph($r('sys.symbol.checkmark_circle'))
                      .fontSize(AppIconSize.LG)
                      .fontColor([$r('app.color.orca_green')])
                    Text(t('bots.harmony.itemsSheet.nothingNeedsYou'))
                      .layoutWeight(1)
                      .fontSize($r('app.float.orca_rowsubtitle_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.orca_muted'))
                  }
                  .width('100%')
                  .constraintSize({ minHeight: 52 })
                  .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })
                  .alignItems(VerticalAlign.Center)
                }
              } else {
                this.titleOnlySectionCard('need')
              }

              if (this.inProgressItems.length > 0) {
                this.sectionHeader('progress')
                this.titleOnlySectionCard('progress')
              }

              if (this.waitingItems.length > 0) {
                this.sectionHeader('waiting')
                this.titleOnlySectionCard('waiting')
              }

              if (this.plannedItems.length > 0) {
                this.sectionHeader('planned')
                this.titleOnlySectionCard('planned')
              }

              if (this.snoozedItems.length > 0) {
                this.sectionHeader('snoozed')
                this.titleOnlySectionCard('snoozed')
              }

              this.sectionHeader('closed')
              if (this.closedItems.length === 0) {
                AppGroupedCard() {
                  Row() {
                    Text(t('bots.harmony.itemsSheet.noClosed'))
                      .fontSize($r('app.float.orca_footnote_size'))
                      .fontColor($r('app.color.orca_muted'))
                  }
                  .width('100%')
                  .constraintSize({ minHeight: 48 })
                  .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 10, bottom: 10 })
                  .alignItems(VerticalAlign.Center)
                }
              } else {
                this.titleOnlySectionCard('closed')
              }
            }
          }
          .width('100%')
          .padding({
            left: AppSpacing.LG,
            right: AppSpacing.LG,
            top: AppSpacing.XS,
            bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, AppSpacing.XL)
          })
          .alignItems(HorizontalAlign.Start)
        }
        .align(Alignment.TopStart)
        .layoutWeight(1)
        .width('100%')
        .scrollBar(appScrollBarState(this.metrics.windowBreakpoint, this.metrics.is2in1))
        .scrollBarWidth(appScrollBarWidth(this.metrics.windowBreakpoint, this.metrics.is2in1))
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
    }
    .width('100%')
    .height('100%')
  }
}
