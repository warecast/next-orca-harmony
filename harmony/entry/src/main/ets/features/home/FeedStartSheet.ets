import { t } from '../../i18n/harmony-i18n';
import { HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { OrcaIcons } from '../../ui/OrcaIcons';
import { OrcaGroupedCard } from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader } from '../../ui/OrcaSheet';
import {
  OrcaIconSize,
  OrcaSpacing,
  OrcaTypography,
  orcaScrollBarState,
  orcaScrollBarWidth,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { BotAvatarView } from '../../ui/StatusViews';
import { appAccent } from '../../ui/AppAccentTheme';

export type FeedStartTarget = 'workspace' | 'agent' | 'bot';

@ComponentV2
export struct FeedStartSheet {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onClose: () => void = () => {};
  @Event onSelectAction: (target: FeedStartTarget) => void = () => {};
  @Event onOpenBot: (row: HomeRow) => void = () => {};

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  private quickBots(): HomeRow[] {
    const _rev = this.rev;
    if (_rev < 0) {
      return [];
    }
    return this.store
      .botsCatalog()
      .filter((row: HomeRow) => row.offline !== true && !!(row.botId || row.pane))
      .slice(0, 5);
  }

  @Builder
  private actionRow(icon: Resource, title: string, target: FeedStartTarget, showDivider: boolean) {
    Column() {
      if (showDivider) {
        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)
          .margin({ left: 48 })
      }
      Row({ space: OrcaSpacing.MD }) {
        SymbolGlyph(icon)
          .fontSize(OrcaIconSize.LG)
          .fontColor([appAccent.accent])
        Text(title)
          .fontSize($r('app.float.orca_rowtitle_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        SymbolGlyph(OrcaIcons.CHEVRON_RIGHT)
          .fontSize(OrcaIconSize.SM)
          .fontColor([$r('app.color.orca_muted')])
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.SM, bottom: OrcaSpacing.SM })
      .alignItems(VerticalAlign.Center)
      .stateStyles({
        normal: { .backgroundColor(Color.Transparent) },
        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
      })
      .onClick(() => {
        systemKits.haptics.impact('selection');
        this.onSelectAction(target);
      })
    }
    .width('100%')
  }

  build() {
    Column() {
      OrcaSheetHeader({
        title: t('home.feed.startTitle'),
        cancelLabel: t('common.cancel'),
        onCancel: () => this.onClose()
      })

      Scroll() {
        Column({ space: OrcaSpacing.LG }) {
          OrcaGroupedCard() {
            Column() {
              this.actionRow(OrcaIcons.WORKSPACE, t('home.feed.startNewWorkspace'), 'workspace', false)
              this.actionRow(OrcaIcons.AGENT, t('home.feed.startNewAgent'), 'agent', true)
              this.actionRow(OrcaIcons.BOT, t('home.feed.startNewBot'), 'bot', true)
            }
            .width('100%')
          }

          if (this.quickBots().length > 0) {
            Column({ space: OrcaSpacing.XS }) {
              Text(t('home.feed.startQuickBots'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .padding({ left: OrcaSpacing.XS })
                .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)

              OrcaGroupedCard() {
                Column() {
                  ForEach(
                    this.quickBots(),
                    (row: HomeRow, idx: number) => {
                      Column() {
                        if (idx > 0) {
                          Divider()
                            .color($r('app.color.orca_separator'))
                            .strokeWidth(0.5)
                            .margin({ left: 52 })
                        }
                        Row({ space: OrcaSpacing.MD }) {
                          BotAvatarView({
                            avatarUri: row.avatarUri ?? '',
                            mascot: row.mascot ?? '',
                            avatarColor: row.avatarColor ?? '',
                            avatarText: row.avatarText ?? '',
                            avatarSize: 28
                          })
                          Column({ space: 2 }) {
                            Text(this.store.maskText(row.title))
                              .fontSize($r('app.float.orca_rowtitle_size'))
                              .fontWeight(FontWeight.Medium)
                              .fontColor($r('app.color.orca_foreground'))
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                              .width('100%')
                            if (row.desktopName || row.place) {
                              Text(this.store.maskText(row.place || row.desktopName || ''))
                                .fontSize($r('app.float.orca_meta_size'))
                                .fontColor($r('app.color.orca_muted'))
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .width('100%')
                            }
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
                        .alignItems(VerticalAlign.Center)
                        .stateStyles({
                          normal: { .backgroundColor(Color.Transparent) },
                          pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                        })
                        .onClick(() => {
                          systemKits.haptics.impact('selection');
                          this.onOpenBot(row);
                        })
                      }
                      .width('100%')
                    },
                    (row: HomeRow, idx: number) => `start-bot:${row.hostId ?? ''}:${row.botId || row.pane || idx}`
                  )
                }
                .width('100%')
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
        }
        .width('100%')
        .padding({
          left: OrcaSpacing.LGX,
          right: OrcaSpacing.LGX,
          top: OrcaSpacing.SM,
          bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, OrcaSpacing.XL)
        })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
      .scrollBar(orcaScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .scrollBarWidth(orcaScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
  }
}
