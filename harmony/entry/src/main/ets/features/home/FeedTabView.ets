import { FeedItemModel } from '../../application/feed-action-service';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { FeedQuickActionOption } from '../../platform/contracts';
import { systemKits } from '../../platform/system-kits-facade';
import { AppStore } from '../../state/AppStore';
import { showHarmonySnackBar, showToastMessage } from '../../ui/Feedback';
import { OrcaInlineBanner } from '../../ui/OrcaFormRows';
import { OrcaGroupedCard, OrcaSkeletonCard, OrcaTextArea } from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader, orcaSheetOptions } from '../../ui/OrcaSheet';
import {
  OrcaRadius,
  OrcaSpacing,
  contentMaxWidth,
  floatingTabBottomClearance,
  horizontalInset,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { EmptyStateView, OfflineBanner, SectionHeaderView } from '../../ui/StatusViews';
import { FeedActionCard, FEED_SUBMIT_MULTI_OPTION_ID } from './FeedActionCard';

@Component
export struct FeedTabView {
  store: AppStore = new AppStore();
  @Prop @Watch('syncFromStore') rev: number = 0;
  @Prop breakpoint: BreakpointType = 'sm';
  @Prop inSplitPane: boolean = false;

  @State private needsYouItems: FeedItemModel[] = [];
  @State private runningItems: FeedItemModel[] = [];
  @State private unreadItems: FeedItemModel[] = [];
  @State private hostCount: number = 0;
  @State private connectedCount: number = 0;
  @State private feedLoading: boolean = false;
  @State private hasActiveFilterOrSearch: boolean = false;
  @State private refreshing: boolean = false;

  @State private customReplyOpen: boolean = false;
  @State private customReplyItem: FeedItemModel | null = null;
  @State private customReplyText: string = '';
  @State private customReplyBusy: boolean = false;
  @State private customReplyError: string = '';
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;

  aboutToAppear(): void {
    this.syncFromStore();
  }

  private syncFromStore(): void {
    const all = this.store.feedItems;
    this.needsYouItems = all.filter((item: FeedItemModel) => item.category === 'needs-you');
    this.runningItems = all.filter((item: FeedItemModel) => item.category === 'running');
    this.unreadItems = all.filter((item: FeedItemModel) => item.category === 'unread');
    this.hostCount = this.store.hosts.length;
    this.connectedCount = this.store.connectedIds.length;
    this.feedLoading = this.store.feedLoading;
    this.hasActiveFilterOrSearch = this.store.activeFeedFilterCount() > 0
      || this.store.feedFilterState.searchQuery.trim().length > 0;
  }

  private horizontalPadding(): number {
    return horizontalInset(this.breakpoint);
  }

  private feedItemKey(item: FeedItemModel): string {
    const strip = item.actionStrip;
    const optState = strip
      ? strip.options.map((o: FeedQuickActionOption) => `${o.id}:${o.selected ? '1' : '0'}`).join(',')
      : '';
    const stripPart = strip
      ? `${strip.kind}:${strip.busy ? '1' : '0'}:${strip.errorText}:${strip.promptText}:${optState}`
      : 'none';
    const avatarUri = item.avatarUri || item.row.avatarUri || '';
    const mascot = item.mascot || item.row.mascot || '';
    const avatarColor = item.avatarColor || item.row.avatarColor || '';
    const avatarText = item.avatarText || item.row.avatarText || '';
    const avatarSig = `${avatarUri.length > 0 ? `${avatarUri.length}:${avatarUri.slice(-16)}` : ''}:${mascot}:${avatarColor}:${avatarText}`;
    return `${item.id}|${item.category}|${item.state}|${item.activityAt}|${item.unread ? '1' : '0'}|${item.needsYou}|${item.questionMultiSelect ? '1' : '0'}|${avatarSig}|${stripPart}`;
  }

  private async handleRefresh(): Promise<void> {
    this.refreshing = true;
    try {
      await this.store.refreshFeed(true);
    } finally {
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
            Text(this.customReplyItem?.title ?? '')
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')

            if (((this.customReplyItem?.actionStrip?.promptText || this.customReplyItem?.detail) ?? '').trim().length > 0) {
              Text(this.store.maskText((this.customReplyItem?.actionStrip?.promptText || this.customReplyItem?.detail) ?? ''))
                .fontSize($r('app.float.orca_meta_size'))
                .lineHeight($r('app.float.orca_meta_line'))
                .fontColor($r('app.color.orca_muted'))
                .maxLines(3)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }
          }
          .width('100%')
          .padding(14)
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
        bottom: safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.XL)
      })
    }
    .width('100%')
  }

  @Builder
  private needsYouSectionHeader() {
    Column() {
      Column() {
        SectionHeaderView({
          title: t('home.feed.needsYourAction'),
          countText: String(this.needsYouItems.length)
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private runningSectionHeader() {
    Column() {
      Column() {
        SectionHeaderView({
          title: t('home.feed.running'),
          countText: String(this.runningItems.length)
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private unreadSectionHeader() {
    Column() {
      Column() {
        SectionHeaderView({
          title: t('home.feed.completedUnread'),
          countText: String(this.unreadItems.length)
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private feedSectionCard(items: FeedItemModel[]) {
    ListItem() {
      Column() {
        OrcaGroupedCard() {
          ForEach(items, (item: FeedItemModel, idx: number) => {
            if (idx > 0) {
              Divider()
                .color($r('app.color.orca_separator'))
                .strokeWidth(0.5)
                .margin({ left: 66 })
            }
            FeedActionCard({
              item: item,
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
          }, (item: FeedItemModel) => this.feedItemKey(item))
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
    }
    .width('100%')
  }

  build() {
    Column() {
      OfflineBanner({
        visible: !this.store.demoModeEnabled && this.hostCount > 0 && this.connectedCount === 0,
        message: t('home.feed.allDevicesOffline'),
        retryLabel: t('home.harmony.retry'),
        inset: true,
        onRetry: () => {
          void this.store.refreshAllHosts();
        }
      })

      if (this.hostCount === 0) {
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
          bottom: floatingTabBottomClearance(this.navIndicatorHeightVp)
        })
      } else {
        Refresh({ refreshing: $$this.refreshing }) {
          List({ space: 10 }) {
            if (this.needsYouItems.length === 0 && this.runningItems.length === 0 && this.unreadItems.length === 0) {
              ListItem() {
                if (this.feedLoading) {
                  Column({ space: OrcaSpacing.MD }) {
                    OrcaSkeletonCard({ rowCount: 3 })
                    OrcaSkeletonCard({ rowCount: 2 })
                  }
                  .width('100%')
                  .padding({
                    left: this.horizontalPadding(),
                    right: this.horizontalPadding(),
                    top: OrcaSpacing.LG
                  })
                } else if (this.hasActiveFilterOrSearch) {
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
            } else {
              if (this.needsYouItems.length > 0) {
                ListItemGroup({
                  header: this.needsYouSectionHeader()
                }) {
                  this.feedSectionCard(this.needsYouItems)
                }
              }

              if (this.runningItems.length > 0) {
                ListItemGroup({
                  header: this.runningSectionHeader()
                }) {
                  this.feedSectionCard(this.runningItems)
                }
              }

              if (this.unreadItems.length > 0) {
                ListItemGroup({
                  header: this.unreadSectionHeader()
                }) {
                  this.feedSectionCard(this.unreadItems)
                }
              }
            }
          }
          .cachedCount(6)
          .contentEndOffset(floatingTabBottomClearance(this.navIndicatorHeightVp))
          .alignListItem(ListItemAlign.Center)
          .chainAnimation(true)
          .width('100%')
          .height('100%')
          .padding({ left: this.horizontalPadding(), right: this.horizontalPadding() })
          .scrollBar(BarState.Auto)
          .scrollBarWidth(3)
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
      $$this.customReplyOpen,
      this.customReplySheetBuilder(),
      orcaSheetOptions(this.breakpoint, SheetSize.FIT_CONTENT)
    )
  }
}
