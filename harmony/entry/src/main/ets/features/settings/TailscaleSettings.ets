import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { AppStore } from '../../state/AppStore';
import { isDemoModeEffective } from '../../state/demo-mode-mask';
import { OrcaGroupedCard } from '../../ui/OrcaPrimitives';
import {
  OrcaIconSize,
  OrcaSpacing,
  contentMaxWidth,
  horizontalInset,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { PageHeaderBar } from '../../ui/StatusViews';
import { TailscaleSection } from '../hosts/TailscaleSection';

@Component
export struct TailscaleSettings {
  store: AppStore = new AppStore();
  @Prop rev: number = 0;
  onBack: () => void = () => {};

  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;
  @StorageProp('windowBreakpoint') private breakpoint: BreakpointType = 'sm';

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
          .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
          .padding({
            left: horizontalInset(this.breakpoint),
            right: horizontalInset(this.breakpoint),
            top: OrcaSpacing.SM,
            bottom: safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.XL)
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
  }
}
