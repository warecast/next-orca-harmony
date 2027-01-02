import { t } from '../../i18n/harmony-i18n';
import { BotChatEntry, HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { AppGroupedCard, AppStatusPill } from '../../ui/AppPrimitives';
import {
  horizontalInset,
  AppIconSize,
  AppRadius,
  AppSpacing,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { EmptyStateView } from '../../ui/StatusViews';
import { BotAvatarView } from './BotAvatarView';

@ComponentV2
export struct BotDetailChatsTab {
  @Param chats: BotChatEntry[] = [];
  @Param chatsSupported: boolean = true;
  @Param activeBot: HomeRow | null = null;
  @Param botMascot: string = '';
  @Param botAvatarColor: string = '';
  @Param windowBreakpoint: BreakpointType = 'sm';

  @Event onOpenHomeChat: () => void = () => {};
  @Event onOpenChatThread: (chat: BotChatEntry) => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();

  build() {
    Scroll() {
      Column({ space: AppSpacing.MD }) {
        if (!this.chatsSupported) {
          EmptyStateView({
            iconId: 'bot_ext',
            title: t('bots.harmony.detailScreen.chatsUnsupportedTitle'),
            subtitle: t('bots.harmony.detailScreen.chatsUnsupportedSub'),
            actionLabel: t('bots.harmony.detailScreen.openBotChat'),
            onAction: () => this.onOpenHomeChat()
          })
        } else if (this.chats.length === 0) {
          EmptyStateView({
            iconId: 'bot_ext',
            title: t('bots.harmony.chatsSheet.emptyTitle'),
            subtitle: t('bots.harmony.detailScreen.noChatsSub'),
            actionLabel: t('bots.harmony.detailScreen.openBotChat'),
            onAction: () => this.onOpenHomeChat()
          })
        } else {
          AppGroupedCard({ cardRadius: AppRadius.CARD }) {
            ForEach(this.chats, (chat: BotChatEntry, index: number) => {
              if (index > 0) {
                Divider().color($r('app.color.orca_border')).strokeWidth(0.5).margin({ left: AppSpacing.LG })
              }
              Row({ space: AppSpacing.MD }) {
                if (chat.home && (this.activeBot || this.botMascot)) {
                  BotAvatarView({
                    avatarUri: this.activeBot?.avatarUri ?? '',
                    mascot: this.botMascot || this.activeBot?.mascot || '',
                    avatarColor: this.botAvatarColor || this.activeBot?.avatarColor || '',
                    avatarText: this.activeBot?.avatarText ?? '',
                    avatarSize: 32
                  })
                }
                Column({ space: AppSpacing.XS }) {
                  Row({ space: AppSpacing.SM }) {
                    Text(
                      chat.title || (chat.home
                        ? t('bots.chat.home')
                        : t('bots.harmony.chatsSheet.chat'))
                    )
                      .layoutWeight(1)
                      .fontSize($r('app.float.orca_rowtitle_size'))
                      .fontWeight(chat.lastAsked ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(chat.closed ? $r('app.color.orca_muted') : $r('app.color.orca_foreground'))
                      .opacity(chat.closed ? 0.72 : 1)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })

                    if (chat.home) {
                      AppStatusPill({
                        label: t('bots.harmony.chatsSheet.home'),
                        tone: 'accent'
                      })
                    }

                    if (chat.age) {
                      Text(chat.age)
                        .fontSize($r('app.float.orca_meta_size'))
                        .fontColor($r('app.color.orca_muted'))
                    }
                  }
                  .width('100%')

                  if (chat.lastAsked || chat.lastSaid) {
                    Text(chat.lastAsked || chat.lastSaid)
                      .width('100%')
                      .fontSize($r('app.float.orca_rowsubtitle_size'))
                      .fontColor(chat.lastAsked ? $r('app.color.orca_question_text') : $r('app.color.orca_muted'))
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(AppIconSize.MD)
                  .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                  .fontColor([$r('app.color.orca_muted')])
              }
              .width('100%')
              .constraintSize({ minHeight: 62 })
              .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })
              .stateStyles({
                normal: { .backgroundColor(Color.Transparent) },
                pressed: { .backgroundColor($r('app.color.orca_pressed')) }
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .hoverEffect(HoverEffect.Highlight)
              .accessibilityGroup(true)
              .accessibilityText(
                `${chat.title || t('bots.harmony.chatsSheet.chat')}, ${chat.lastAsked || chat.lastSaid || ''}, ${chat.age || ''}`
              )
              .onClick(() => {
                this.onOpenChatThread(chat);
              })
            }, (chat: BotChatEntry) => `${chat.id}:${chat.lastActivityAt}:${chat.closed ? 1 : 0}:${chat.title}`)
          }
        }
      }
      .width('100%')
      .padding({
        left: horizontalInset(this.metrics.windowBreakpoint),
        right: horizontalInset(this.metrics.windowBreakpoint),
        top: AppSpacing.MD,
        bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, AppSpacing.XL)
      })
    }
    .align(Alignment.TopStart)
    .layoutWeight(1)
    .width('100%')
    .scrollBar(appScrollBarState(this.metrics.windowBreakpoint, this.metrics.is2in1))
    .scrollBarWidth(appScrollBarWidth(this.metrics.windowBreakpoint, this.metrics.is2in1))
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }
}
