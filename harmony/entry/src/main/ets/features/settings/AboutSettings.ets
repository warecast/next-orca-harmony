import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { APP_VERSION, HARMONY_API_VERSION, MOBILE_PROTOCOL, ORCA_BASELINE } from '../../protocol/build-info';
import { AppStore } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { OrcaGroupedCard, OrcaSecondaryButton } from '../../ui/OrcaPrimitives';
import {
  OrcaRadius,
  OrcaShadow,
  OrcaSpacing,
  OrcaTouch,
  OrcaTypography,
  contentMaxWidth,
  horizontalInset,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { PageHeaderBar } from '../../ui/StatusViews';

@Component
export struct AboutSettings {
  store: AppStore = new AppStore();
  @Watch('onRevChanged') @Prop rev: number = 0;
  onBack: () => void = () => {};
  onOpenOnboarding: () => void = () => {};

  @State private renderRev: number = 0;
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;
  @StorageProp('windowBreakpoint') private breakpoint: BreakpointType = 'sm';

  aboutToAppear(): void {
    this.renderRev = this.rev;
  }

  private onRevChanged(): void {
    this.renderRev = this.rev;
  }

  private summaryText(): string {
    const params = buildI18nParams('version', APP_VERSION, 'api', HARMONY_API_VERSION);
    params['protocol'] = MOBILE_PROTOCOL;
    return t('settings.harmony.about.summaryLine', params);
  }

  build() {
    Column({ space: 0 }) {
      PageHeaderBar({
        title: t('settings.menuItems.about'),
        onBack: () => this.onBack()
      })

      Scroll() {
        Column() {
          Column({ space: OrcaSpacing.LG }) {
            OrcaGroupedCard({ cardPadding: OrcaSpacing.XL }) {
              Column({ space: 10 }) {
                Stack({ alignContent: Alignment.Center }) {
                  Image($r('app.media.orca_desktop'))
                    .width(34)
                    .height(34)
                }
                .width(64)
                .height(64)
                .borderRadius(OrcaRadius.SURFACE)
                .backgroundColor($r('app.color.orca_surface_raised'))
                .border({ width: 0.5, color: $r('app.color.orca_border') })
                .shadow(OrcaShadow.HAIRLINE)
                .margin({ bottom: OrcaSpacing.XS })

                Text(t('settings.harmony.about.appName'))
                  .fontWeight(FontWeight.Bold)
                  .fontSize($r('app.float.orca_pagetitle_size'))
                  .fontColor($r('app.color.orca_foreground'))
                Text(t('settings.harmony.about.subtitle'))
                  .fontSize($r('app.float.orca_rowsubtitle_size'))
                  .fontColor($r('app.color.orca_muted'))
                  .textAlign(TextAlign.Center)
                Text(this.renderRev >= 0 ? this.summaryText() : '')
                  .fontSize($r('app.float.orca_rowsubtitle_size'))
                  .fontColor($r('app.color.orca_muted'))
                Text(t('settings.harmony.about.baseline', buildI18nParams('baseline', ORCA_BASELINE.slice(0, 8))))
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontFamily(OrcaTypography.MONO_FAMILY)
                  .fontColor($r('app.color.orca_text_tertiary'))

                Column() {
                  OrcaSecondaryButton({
                    label: t('settings.harmony.about.replayOnboarding'),
                    fullWidth: false,
                    buttonHeight: OrcaTouch.ICON_BUTTON,
                    onTap: () => this.onOpenOnboarding()
                  })
                }
                .margin({ top: OrcaSpacing.SM })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Center)
            }

            Column() {
              Text(t('settings.harmony.about.versionDetails'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard() {
                Row() {
                  Text(t('settings.harmony.about.versionLabel'))
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .layoutWeight(1)
                  Text(t('settings.harmony.about.version', buildI18nParams('version', APP_VERSION)))
                    .fontSize($r('app.float.orca_rowsubtitle_size'))
                    .fontColor($r('app.color.orca_muted'))
                }
                .width('100%')
                .constraintSize({ minHeight: 52 })
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: 10, bottom: 10 })
                .accessibilityGroup(true)

                Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

                Row() {
                  Text(t('settings.harmony.about.sdkLabel'))
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .layoutWeight(1)
                  Text(`API ${HARMONY_API_VERSION}`)
                    .fontSize($r('app.float.orca_rowsubtitle_size'))
                    .fontColor($r('app.color.orca_muted'))
                }
                .width('100%')
                .constraintSize({ minHeight: 52 })
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: 10, bottom: 10 })
                .accessibilityGroup(true)

                Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

                Row() {
                  Text(t('settings.harmony.about.mobileProtocol'))
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .layoutWeight(1)
                  Text(`v${MOBILE_PROTOCOL}`)
                    .fontSize($r('app.float.orca_rowsubtitle_size'))
                    .fontColor($r('app.color.orca_muted'))
                }
                .width('100%')
                .constraintSize({ minHeight: 52 })
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: 10, bottom: 10 })
                .accessibilityGroup(true)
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
