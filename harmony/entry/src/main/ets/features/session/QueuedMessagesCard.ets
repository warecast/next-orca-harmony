import { I18nParams, tDynamic } from '../../i18n/harmony-i18n';
import { systemKits } from '../../platform/system-kits-facade';
import { CARD_APPEAR_TRANSITION } from '../../ui/AppMotion';
import {
  AppFeedback,
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography
} from '../../ui/AppTheme';
import { appAccent } from '../../ui/AppAccentTheme';

export type QueuedMessageState = 'queued' | 'verifying' | 'sending' | 'paused' | 'failed' | 'returned';

export interface QueuedMessageItem {
  id: string;
  text: string;
  state: QueuedMessageState;
  senderLabel?: string;
  attachmentCount?: number;
  caption?: string;
  needsAttention?: boolean;
  canEdit?: boolean;
  canRemove?: boolean;
  canRetry?: boolean;
  isOffline?: boolean;
  onRetry?: () => void;
}

@ComponentV2
export struct QueuedMessagesCard {
  @Param items: QueuedMessageItem[] = [];
  @Param paused: boolean = false;
  @Param agentWorking: boolean = false;
  @Param canSendAllLive: boolean = false;
  @Param sendAllBusy: boolean = false;
  @Param sendAllBlockedReason: string = '';
  @Param busyItemId: string = '';
  @Param busyAction: string = '';
  @Param editingItemId: string = '';
  @Param showResume: boolean = false;
  @Param clearAllBusy: boolean = false;

  @Event onSendAll: () => void = () => {};
  @Event onEditItem: (item: QueuedMessageItem) => void = () => {};
  @Event onRemoveItem: (item: QueuedMessageItem) => void = () => {};
  @Event onRetryItem: (item: QueuedMessageItem) => void = () => {};
  @Event onResumeQueue: () => void = () => {};
  @Event onClearAll: () => void = () => {};

  @Local private isOpen: boolean = true;
  @Local private expandedItemIds: string[] = [];

  private hasAttentionItem(): boolean {
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].needsAttention === true || this.items[i].state === 'failed' || this.items[i].state === 'returned') {
        return true;
      }
    }
    return false;
  }

  private itemNeedsAttention(item: QueuedMessageItem): boolean {
    return item.needsAttention === true || item.state === 'failed' || item.state === 'returned';
  }

  private isExpanded(itemId: string): boolean {
    return this.expandedItemIds.includes(itemId);
  }

  private toggleExpanded(itemId: string): void {
    systemKits.haptics.impact('selection');
    if (this.expandedItemIds.includes(itemId)) {
      this.expandedItemIds = this.expandedItemIds.filter((id: string) => id !== itemId);
    } else {
      this.expandedItemIds = this.expandedItemIds.concat(itemId);
    }
  }

  private headerStateLabel(): string {
    return this.paused
      ? tDynamic('session.queuedMessages.pausedState', undefined, 'Paused')
      : tDynamic('session.queuedMessages.queuedState', undefined, 'Queued');
  }

  private batchActionLabel(): string {
    return this.agentWorking && this.canSendAllLive
      ? tDynamic('session.queuedMessages.addToTurn', undefined, 'Add to turn')
      : tDynamic('session.queuedMessages.sendAll', undefined, 'Send all');
  }

  private isSendAllEnabled(): boolean {
    return this.items.length > 0 &&
      this.canSendAllLive &&
      !this.sendAllBusy &&
      !this.clearAllBusy &&
      this.sendAllBlockedReason.length === 0;
  }

  private isItemInFlight(item: QueuedMessageItem): boolean {
    return item.state === 'sending' || item.state === 'verifying';
  }

  private isItemEditEnabled(item: QueuedMessageItem): boolean {
    return item.canEdit !== false &&
      !this.isItemInFlight(item) &&
      this.busyItemId !== item.id &&
      !this.clearAllBusy;
  }

  private isItemRemoveEnabled(item: QueuedMessageItem): boolean {
    return item.canRemove !== false &&
      !this.isItemInFlight(item) &&
      this.busyItemId !== item.id &&
      !this.clearAllBusy;
  }

  private isItemRetryEnabled(item: QueuedMessageItem): boolean {
    return item.canRetry === true &&
      !this.isItemInFlight(item) &&
      this.busyItemId !== item.id &&
      !this.clearAllBusy;
  }

  private headerA11yLabel(): string {
    const countParams: I18nParams = {};
    countParams['count'] = this.items.length;
    const countText = this.items.length === 1
      ? tDynamic('session.queuedMessages.countOne', countParams, '1 queued message')
      : tDynamic('session.queuedMessages.countOther', countParams, '{{count}} queued messages');
    const base = this.paused ? `${this.headerStateLabel()}, ${countText}` : countText;
    if (!this.isOpen && this.hasAttentionItem()) {
      const summaryParams: I18nParams = {};
      summaryParams['summary'] = base;
      return tDynamic(
        'session.queuedMessages.needsAttentionSuffix',
        summaryParams,
        '{{summary}}, a message needs attention'
      );
    }
    return base;
  }

  @Builder
  private itemRow(item: QueuedMessageItem, idx: number) {
    Column() {
      if (idx > 0) {
        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)
      }

      Row({ space: AppSpacing.SM }) {
        Column({ space: AppSpacing.XXS }) {
          Row({ space: AppSpacing.XS }) {
            if (this.itemNeedsAttention(item)) {
              SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
                .fontSize(AppIconSize.XS)
                .fontColor([$r('app.color.orca_destructive')])
            }
            Text(item.senderLabel && item.senderLabel.length > 0
              ? item.senderLabel
              : tDynamic('session.queuedMessages.you', undefined, 'You'))
              .fontSize($r('app.float.orca_badge_size'))
              .lineHeight($r('app.float.orca_badge_line'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (item.isOffline === true) {
              if (this.isItemInFlight(item)) {
                LoadingProgress()
                  .width(12)
                  .height(12)
                  .color($r('app.color.orca_muted'))
              }
              Text(tDynamic('session.queuedMessages.offlineBadge', undefined, 'Offline'))
                .fontSize($r('app.float.orca_badge_size'))
                .lineHeight($r('app.float.orca_badge_line'))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.itemNeedsAttention(item) ? $r('app.color.orca_destructive') : $r('app.color.orca_question_text'))
                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                .backgroundColor($r('app.color.orca_question_tint'))
                .borderRadius(AppRadius.PILL)
            }
            if (item.attachmentCount !== undefined && item.attachmentCount > 0) {
              Row({ space: 2 }) {
                SymbolGlyph($r('sys.symbol.picture'))
                  .fontSize(AppIconSize.XS)
                  .fontColor([$r('app.color.orca_muted')])
                Text(String(item.attachmentCount))
                  .fontSize($r('app.float.orca_badge_size'))
                  .lineHeight($r('app.float.orca_badge_line'))
                  .fontColor($r('app.color.orca_muted'))
              }
              .alignItems(VerticalAlign.Center)
            }
          }
          .alignItems(VerticalAlign.Center)

          Text(item.text)
            .width('100%')
            .fontSize($r('app.float.orca_rowsubtitle_size'))
            .lineHeight($r('app.float.orca_rowsubtitle_line'))
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(this.isExpanded(item.id) ? undefined : 1)
            .textOverflow(this.isExpanded(item.id) ? undefined : { overflow: TextOverflow.Ellipsis })
            .onClick(() => this.toggleExpanded(item.id))

          if (item.caption && item.caption.length > 0) {
            Text(item.caption)
              .width('100%')
              .fontSize($r('app.float.orca_meta_size'))
              .lineHeight($r('app.float.orca_meta_line'))
              .fontColor(this.itemNeedsAttention(item) ? $r('app.color.orca_destructive') : $r('app.color.orca_muted'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Row({ space: AppSpacing.XXS }) {
          if (item.canRetry === true) {
            Button({ type: ButtonType.Circle }) {
              if (
                this.isItemInFlight(item) ||
                (this.busyItemId === item.id && (this.busyAction === 'retry' || this.busyAction === 'verifying'))
              ) {
                LoadingProgress()
                  .width(14)
                  .height(14)
                  .color($r('app.color.orca_muted'))
              } else {
                SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                  .fontSize(AppIconSize.SM)
                  .fontColor([$r('app.color.orca_foreground')])
              }
            }
            .width(30)
            .height(30)
            .padding(0)
            .backgroundColor(Color.Transparent)
            .responseRegion({ x: -7, y: -7, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
            .enabled(this.isItemRetryEnabled(item))
            .opacity(this.isItemRetryEnabled(item) ? 1 : AppFeedback.DISABLED_OPACITY)
            .stateEffect(false)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .accessibilityText(tDynamic('session.queuedMessages.retry', undefined, 'Retry message'))
            .onClick(() => {
              if (!this.isItemRetryEnabled(item)) {
                return;
              }
              systemKits.haptics.impact('light');
              if (item.onRetry) {
                item.onRetry();
              } else {
                this.onRetryItem(item);
              }
            })
          }

          if (item.canEdit !== false) {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.square_and_pencil'))
                .fontSize(AppIconSize.SM)
                .fontColor([
                  this.editingItemId === item.id
                    ? appAccent.accent
                    : $r('app.color.orca_muted')
                ])
            }
            .width(30)
            .height(30)
            .padding(0)
            .backgroundColor(
              this.editingItemId === item.id ? appAccent.selectedBg : Color.Transparent
            )
            .responseRegion({ x: -7, y: -7, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
            .enabled(this.isItemEditEnabled(item))
            .opacity(this.isItemEditEnabled(item) ? 1 : AppFeedback.DISABLED_OPACITY)
            .stateEffect(false)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .accessibilityText(tDynamic('session.queuedMessages.edit', undefined, 'Edit message'))
            .onClick(() => {
              if (!this.isItemEditEnabled(item)) {
                return;
              }
              systemKits.haptics.impact('selection');
              this.onEditItem(item);
            })
          }

          if (item.canRemove !== false) {
            Button({ type: ButtonType.Circle }) {
              if (this.busyItemId === item.id && this.busyAction === 'remove') {
                LoadingProgress()
                  .width(14)
                  .height(14)
                  .color($r('app.color.orca_muted'))
              } else {
                SymbolGlyph($r('sys.symbol.trash'))
                  .fontSize(AppIconSize.SM)
                  .fontColor([$r('app.color.orca_muted')])
              }
            }
            .width(30)
            .height(30)
            .padding(0)
            .backgroundColor(Color.Transparent)
            .responseRegion({ x: -7, y: -7, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
            .enabled(this.isItemRemoveEnabled(item))
            .opacity(this.isItemRemoveEnabled(item) ? 1 : AppFeedback.DISABLED_OPACITY)
            .stateEffect(false)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .accessibilityText(tDynamic('session.queuedMessages.remove', undefined, 'Remove message'))
            .onClick(() => {
              if (!this.isItemRemoveEnabled(item)) {
                return;
              }
              systemKits.haptics.impact('light');
              this.onRemoveItem(item);
            })
          }
        }
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
      }
      .width('100%')
      .padding({ left: AppSpacing.MD, right: AppSpacing.SM, top: AppSpacing.SM, bottom: AppSpacing.SM })
      .backgroundColor(this.editingItemId === item.id ? appAccent.selectedBg : Color.Transparent)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
  }

  build() {
    if (this.items.length > 0 || this.paused) {
      Column() {
        Row({ space: AppSpacing.SM }) {
          Row({ space: AppSpacing.XS }) {
            Text(this.headerStateLabel())
              .fontSize($r('app.float.orca_meta_size'))
              .lineHeight($r('app.float.orca_meta_line'))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.paused ? $r('app.color.orca_question_text') : $r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            if (this.items.length > 0) {
              Text('·')
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
              Text(String(this.items.length))
                .fontSize($r('app.float.orca_meta_size'))
                .lineHeight($r('app.float.orca_meta_line'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
            }

            if (this.hasAttentionItem() && !this.isOpen) {
              SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
                .fontSize(AppIconSize.XS)
                .fontColor([$r('app.color.orca_destructive')])
            }
          }
          .layoutWeight(1)
          .alignItems(VerticalAlign.Center)
          .constraintSize({ minHeight: 32 })
          .accessibilityGroup(true)
          .accessibilityText(this.headerA11yLabel())
          .onClick(() => {
            if (this.items.length === 0) {
              return;
            }
            systemKits.haptics.impact('selection');
            this.isOpen = !this.isOpen;
          })

          if (this.paused && this.showResume) {
            Button({ type: ButtonType.Capsule }) {
              Row({ space: AppSpacing.XXS }) {
                SymbolGlyph($r('sys.symbol.play_circle'))
                  .fontSize(AppIconSize.XS)
                  .fontColor([$r('app.color.orca_foreground')])
                Text(tDynamic('session.queuedMessages.resume', undefined, 'Resume'))
                  .fontSize($r('app.float.orca_badge_size'))
                  .lineHeight($r('app.float.orca_badge_line'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_foreground'))
                  .maxLines(1)
                  .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              }
              .alignItems(VerticalAlign.Center)
            }
            .height(28)
            .padding({ left: AppSpacing.SM, right: AppSpacing.SM })
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_border') })
            .responseRegion({ x: 0, y: -8, width: '100%', height: AppTouch.ICON_BUTTON })
            .enabled(!this.sendAllBusy && !this.clearAllBusy)
            .onClick(() => {
              systemKits.haptics.impact('light');
              this.onResumeQueue();
            })
          }

          if (this.items.length > 0) {
            Button({ type: ButtonType.Capsule }) {
              Row({ space: AppSpacing.XXS }) {
                if (this.sendAllBusy) {
                  LoadingProgress()
                    .width(12)
                    .height(12)
                    .color(
                      this.isSendAllEnabled()
                        ? $r('app.color.orca_button_primary_fg')
                        : $r('app.color.orca_muted')
                    )
                } else {
                  SymbolGlyph($r('sys.symbol.arrow_up'))
                    .fontSize(AppIconSize.XS)
                    .fontColor([
                      this.isSendAllEnabled()
                        ? $r('app.color.orca_button_primary_fg')
                        : $r('app.color.orca_muted')
                    ])
                }
                Text(this.batchActionLabel())
                  .fontSize($r('app.float.orca_badge_size'))
                  .lineHeight($r('app.float.orca_badge_line'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(
                    this.isSendAllEnabled()
                      ? $r('app.color.orca_button_primary_fg')
                      : $r('app.color.orca_muted')
                  )
                  .maxLines(1)
                  .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              }
              .alignItems(VerticalAlign.Center)
            }
            .height(28)
            .padding({ left: AppSpacing.SM, right: AppSpacing.SM })
            .backgroundColor(
              this.isSendAllEnabled()
                ? appAccent.primaryBg
                : $r('app.color.orca_composer_control')
            )
            .border(this.isSendAllEnabled() ? { width: 0 } : { width: 0.5, color: $r('app.color.orca_border') })
            .responseRegion({ x: 0, y: -8, width: '100%', height: AppTouch.ICON_BUTTON })
            .enabled(this.isSendAllEnabled())
            .opacity(this.isSendAllEnabled() || this.sendAllBusy ? 1 : AppFeedback.DISABLED_OPACITY)
            .stateEffect(false)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .accessibilityText(
              this.sendAllBlockedReason.length > 0
                ? this.sendAllBlockedReason
                : this.batchActionLabel()
            )
            .onClick(() => {
              if (!this.isSendAllEnabled()) {
                return;
              }
              systemKits.haptics.impact('medium');
              this.onSendAll();
            })
          }

          if (this.paused && this.items.length > 0) {
            Button({ type: ButtonType.Circle }) {
              if (this.clearAllBusy) {
                LoadingProgress()
                  .width(12)
                  .height(12)
                  .color($r('app.color.orca_muted'))
              } else {
                SymbolGlyph($r('sys.symbol.trash'))
                  .fontSize(AppIconSize.SM)
                  .fontColor([$r('app.color.orca_muted')])
              }
            }
            .width(28)
            .height(28)
            .padding(0)
            .backgroundColor(Color.Transparent)
            .responseRegion({ x: -8, y: -8, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
            .enabled(!this.clearAllBusy && !this.sendAllBusy)
            .accessibilityText(tDynamic('session.queuedMessages.deleteAll', undefined, 'Delete all'))
            .onClick(() => {
              if (this.clearAllBusy || this.sendAllBusy) {
                return;
              }
              systemKits.haptics.impact('light');
              this.onClearAll();
            })
          }

          if (this.items.length > 0) {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph(this.isOpen ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_up'))
                .fontSize(AppIconSize.SM)
                .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                .fontColor([$r('app.color.orca_muted')])
            }
            .width(28)
            .height(28)
            .padding(0)
            .backgroundColor(Color.Transparent)
            .responseRegion({ x: -8, y: -8, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
            .accessibilityText(
              this.isOpen
                ? tDynamic('session.queuedMessages.collapse', undefined, 'Collapse queued messages')
                : tDynamic('session.queuedMessages.expand', undefined, 'Expand queued messages')
            )
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.isOpen = !this.isOpen;
            })
          }
        }
        .width('100%')
        .constraintSize({ minHeight: 38 })
        .padding({ left: AppSpacing.MD, right: AppSpacing.SM, top: AppSpacing.XS, bottom: AppSpacing.XS })
        .backgroundColor(this.paused ? $r('app.color.orca_question_tint') : Color.Transparent)
        .alignItems(VerticalAlign.Center)

        if (this.sendAllBlockedReason.length > 0) {
          Text(this.sendAllBlockedReason)
            .width('100%')
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_muted'))
            .padding({ left: AppSpacing.MD, right: AppSpacing.MD, bottom: AppSpacing.XS })
        }

        if (this.isOpen && this.items.length > 0) {
          Divider()
            .color($r('app.color.orca_separator'))
            .strokeWidth(0.5)

          Scroll() {
            Column() {
              ForEach(this.items, (item: QueuedMessageItem, idx: number) => {
                this.itemRow(item, idx)
              }, (item: QueuedMessageItem) => `${item.id}:${item.state}:${item.caption ?? ''}:${item.text}`)
            }
            .width('100%')
          }
          .align(Alignment.Top)
          .constraintSize({ maxHeight: 200 })
          .width('100%')
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
      }
      .width('100%')
      .backgroundColor($r('app.color.orca_chat_panel'))
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .borderRadius(AppRadius.SURFACE)
      .clip(true)
      .transition(CARD_APPEAR_TRANSITION)
    }
  }
}
