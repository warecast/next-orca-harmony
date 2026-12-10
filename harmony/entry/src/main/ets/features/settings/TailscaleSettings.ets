import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { AppStore } from '../../state/AppStore';
import { isDemoModeEffective } from '../../state/demo-mode-mask';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { OrcaGroupedCard } from '../../ui/OrcaPrimitives';
import {
  OrcaIconSize,
  OrcaSpacing,
  contentMaxWidth,
  horizontalInset,
  orcaScrollBarState,
  orcaScrollBarWidth,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { PageHeaderBar } from '../../ui/StatusViews';
import { TailscaleSection } from '../hosts/TailscaleSection';

@ComponentV2
export struct TailscaleSettings {
  @Param store: AppStore = new AppStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  build() {
    Column({ space: 0 }) {
      PageHeaderBar({
        title: 'Tailscale',
        subtitle: t('settings.harmony.tailscale.subtitle'),
        onBack: () => this.onBack()
      })

      Scroll() {
        Column() {
          Column({ space: OrcaSpacing.LG }) {
            Column() {
              Text(t('settings.harmony.tailscale.embeddedTitle'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              TailscaleSection({ language: this.store.language, demoMode: isDemoModeEffective(this.store.demoModeEnabled) })
            }
            .width('100%')

            Column() {
              Text(t('settings.harmony.tailscale.multiDeviceTitle'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard({ cardPadding: OrcaSpacing.LG }) {
                Column({ space: OrcaSpacing.SM }) {
                  Row({ space: OrcaSpacing.SM }) {
                    SymbolGlyph($r('sys.symbol.link'))
                      .fontSize(OrcaIconSize.LG)
                      .fontColor([$r('app.color.orca_blue')])
                    Text(t('settings.harmony.tailscale.multiDeviceHeadline'))
                      .fontSize($r('app.float.orca_rowtitle_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.orca_foreground'))
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Text(t('settings.harmony.tailscale.multiDeviceBody'))
                    .fontSize($r('app.float.orca_rowsubtitle_size'))
                    .lineHeight(19)
                    .fontColor($r('app.color.orca_muted'))
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
          .padding({
            left: horizontalInset(this.effectiveBreakpoint()),
            right: horizontalInset(this.effectiveBreakpoint()),
            top: OrcaSpacing.SM,
            bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, OrcaSpacing.XL)
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
      .scrollBar(orcaScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .scrollBarWidth(orcaScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
  }
}
