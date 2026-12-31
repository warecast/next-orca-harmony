import { LengthMetrics } from '@kit.ArkUI';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import {
  AppGroupedCard,
  AppPrimaryButton,
  AppSecondaryButton
} from '../../ui/AppPrimitives';
import {
  AppFeedback,
  AppIconSize,
  AppRadius,
  AppShadow,
  AppSpacing,
  AppTouch,
  appScrollBarState,
  appScrollBarWidth
} from '../../ui/AppTheme';
import {
  getPrivacyConsentCopy,
  LegalDocumentKind,
  PrivacyConsentCopy
} from './legal-content';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct PrivacyConsentDialog {
  @Param language: string = '';
  @Param breakpoint: BreakpointType = 'sm';
  @Param accepting: boolean = false;
  @Event onAccept: () => void = () => {};
  @Event onDecline: () => void = () => {};
  @Event onOpenDocument: (kind: LegalDocumentKind) => void = () => {};

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  private copy(): PrivacyConsentCopy {
    return getPrivacyConsentCopy(this.language || undefined);
  }

  private scrollMaxHeight(): number {
    const windowHeight = this.windowMetrics.windowHeightVp;
    if (windowHeight <= 0) {
      return 340;
    }
    const usableHeight = Math.max(
      240,
      windowHeight - this.windowMetrics.statusBarHeightVp - this.windowMetrics.navIndicatorHeightVp - AppSpacing.LG * 2
    );
    // Reserve height for header, dividers, and the two footer buttons so they never clip on short/landscape screens.
    return Math.max(120, Math.floor(usableHeight * 0.88 - 260));
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.orca_scrim'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .hitTestBehavior(HitTestMode.Block)

      Column({ space: 0 }) {
        Column({ space: AppSpacing.SM }) {
          Row({ space: AppSpacing.MD }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.checkmark_shield_fill'))
                .fontSize(AppIconSize.XXL)
                .fontColor([appAccent.accent])
            }
            .width(44)
            .height(44)
            .borderRadius(AppRadius.CONTROL)
            .backgroundColor(appAccent.selectedBg)

            Column({ space: AppSpacing.XXS }) {
              Text(this.copy().title)
                .fontSize($r('app.float.orca_navtitle_size'))
                .lineHeight($r('app.float.orca_navtitle_line'))
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.orca_foreground'))
                .width('100%')
              Text(this.copy().subtitle)
                .fontSize($r('app.float.orca_meta_size'))
                .lineHeight($r('app.float.orca_meta_line'))
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .flexShrink(0)
        .padding({
          left: AppSpacing.LGX,
          right: AppSpacing.LGX,
          top: AppSpacing.LGX,
          bottom: AppSpacing.MD
        })

        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)

        Scroll() {
          Column({ space: AppSpacing.MD }) {
            Text(this.copy().summaryLead)
              .fontSize($r('app.float.orca_body_size'))
              .lineHeight($r('app.float.orca_body_line'))
              .fontColor($r('app.color.orca_foreground'))
              .width('100%')

            AppGroupedCard({
              cardRadius: AppRadius.SURFACE,
              cardColor: $r('app.color.orca_grouped'),
              cardPadding: AppSpacing.MD
            }) {
              Column({ space: AppSpacing.SM }) {
                ForEach(this.copy().highlights, (item: string, idx: number) => {
                  Row({ space: AppSpacing.SM }) {
                    Text('•')
                      .fontSize($r('app.float.orca_rowsubtitle_size'))
                      .fontWeight(FontWeight.Bold)
                      .fontColor(appAccent.accent)
                    Text(item)
                      .fontSize($r('app.float.orca_rowsubtitle_size'))
                      .lineHeight(19)
                      .fontColor($r('app.color.orca_foreground'))
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Top)
                }, (item: string, idx: number) => `consent-point-${idx}`)
              }
              .width('100%')
            }

            Column({ space: AppSpacing.XS }) {
              Text() {
                Span(this.copy().promptPrefix)
                  .fontColor($r('app.color.orca_muted'))
                Span(this.copy().privacyLinkLabel)
                  .fontColor(appAccent.accent)
                  .fontWeight(FontWeight.Medium)
                  .decoration({ type: TextDecorationType.Underline, color: appAccent.accent })
                  .onClick(() => {
                    systemKits.haptics.impact('selection');
                    this.onOpenDocument('privacy');
                  })
                Span(this.copy().andLabel)
                  .fontColor($r('app.color.orca_muted'))
                Span(this.copy().termsLinkLabel)
                  .fontColor(appAccent.accent)
                  .fontWeight(FontWeight.Medium)
                  .decoration({ type: TextDecorationType.Underline, color: appAccent.accent })
                  .onClick(() => {
                    systemKits.haptics.impact('selection');
                    this.onOpenDocument('terms');
                  })
                Span(this.copy().promptSuffix)
                  .fontColor($r('app.color.orca_muted'))
              }
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .lineHeight(20)
              .width('100%')

              Flex({
                wrap: FlexWrap.Wrap,
                space: { main: LengthMetrics.vp(AppSpacing.SM), cross: LengthMetrics.vp(AppSpacing.SM) }
              }) {
                Button({ type: ButtonType.Capsule }) {
                  Row({ space: AppSpacing.XS }) {
                    SymbolGlyph($r('sys.symbol.checkmark_shield_fill'))
                      .fontSize(AppIconSize.SM)
                      .fontColor([appAccent.accent])
                    Text(this.copy().privacyLinkLabel)
                      .fontSize($r('app.float.orca_buttoncompact_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor(appAccent.accent)
                      .maxLines(1)
                  }
                  .alignItems(VerticalAlign.Center)
                }
                .height(AppTouch.COMPACT_CHIP)
                .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
                .backgroundColor(appAccent.selectedBg)
                .stateEffect(false)
                .stateStyles({
                  normal: { .opacity(1) },
                  pressed: { .opacity(AppFeedback.PRESSED_OPACITY) }
                })
                .onClick(() => {
                  systemKits.haptics.impact('selection');
                  this.onOpenDocument('privacy');
                })

                Button({ type: ButtonType.Capsule }) {
                  Row({ space: AppSpacing.XS }) {
                    SymbolGlyph($r('sys.symbol.doc_text'))
                      .fontSize(AppIconSize.SM)
                      .fontColor([appAccent.accent])
                    Text(this.copy().termsLinkLabel)
                      .fontSize($r('app.float.orca_buttoncompact_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor(appAccent.accent)
                      .maxLines(1)
                  }
                  .alignItems(VerticalAlign.Center)
                }
                .height(AppTouch.COMPACT_CHIP)
                .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
                .backgroundColor(appAccent.selectedBg)
                .stateEffect(false)
                .stateStyles({
                  normal: { .opacity(1) },
                  pressed: { .opacity(AppFeedback.PRESSED_OPACITY) }
                })
                .onClick(() => {
                  systemKits.haptics.impact('selection');
                  this.onOpenDocument('terms');
                })
              }
              .width('100%')
              .margin({ top: AppSpacing.XS })
            }
            .width('100%')
          }
          .width('100%')
          .padding({
            left: AppSpacing.LGX,
            right: AppSpacing.LGX,
            top: AppSpacing.MD,
            bottom: AppSpacing.MD
          })
        }
        .constraintSize({ maxHeight: this.scrollMaxHeight() })
        .flexShrink(1)
        .width('100%')
        .scrollable(ScrollDirection.Vertical)
        .scrollBar(appScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
        .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })

        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)

        Column({ space: AppSpacing.SM }) {
          AppPrimaryButton({
            label: this.copy().agreeLabel,
            loading: this.accepting,
            isEnabled: !this.accepting,
            onTap: () => this.onAccept()
          })

          AppSecondaryButton({
            label: this.copy().declineLabel,
            isEnabled: !this.accepting,
            onTap: () => this.onDecline()
          })
        }
        .width('100%')
        .flexShrink(0)
        .padding({
          left: AppSpacing.LGX,
          right: AppSpacing.LGX,
          top: AppSpacing.MD,
          bottom: AppSpacing.LGX
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: 460, maxHeight: '88%' })
      .backgroundColor($r('app.color.orca_card'))
      .borderRadius(AppRadius.FLOATING)
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .shadow(AppShadow.FLOATING)
      .clip(true)
    }
    .width('100%')
    .height('100%')
    .padding({
      left: AppSpacing.LG,
      right: AppSpacing.LG,
      top: this.windowMetrics.statusBarHeightVp + AppSpacing.LG,
      bottom: this.windowMetrics.navIndicatorHeightVp + AppSpacing.LG
    })
  }
}
