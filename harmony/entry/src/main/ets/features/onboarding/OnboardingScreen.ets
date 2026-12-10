import { common } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { AppStore } from '../../state/AppStore';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { SPRING_SMOOTH, STEP_SLIDE_TRANSITION } from '../../ui/OrcaMotion';
import { OrcaPrimaryButton, OrcaSecondaryButton, OrcaStatusPill } from '../../ui/OrcaPrimitives';
import {
  OrcaFeedback,
  OrcaRadius,
  OrcaShadow,
  OrcaSpacing,
  OrcaTouch,
  OrcaTypography,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { t } from '../../i18n/harmony-i18n';

@ComponentV2
export struct OnboardingScreen {
  @Param store: AppStore = new AppStore();
  @Param rev: number = 0;
  @Event onFinish: () => void = () => {};
  @Event onStartPair: () => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();
  @Local private step: number = 0;
  @Local private notificationRequested: boolean = false;


  private async requestNotifications(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await notificationManager.requestEnableNotification(ctx);
      this.notificationRequested = true;
      this.store.kits?.haptics.notify('success');
    } catch {
      this.notificationRequested = true;
    }
  }

  private advanceStep(): void {
    try {
      this.getUIContext().animateTo({ curve: SPRING_SMOOTH }, () => {
        this.step = Math.min(2, this.step + 1);
      });
    } catch {
      this.step = Math.min(2, this.step + 1);
    }
  }

  build() {
    Column() {
      Column({ space: OrcaSpacing.LGX }) {
        Row() {
          Blank()
          Button(t('home.onboarding.skip'), { type: ButtonType.Normal })
            .constraintSize({ minWidth: OrcaTouch.MIN_TARGET, minHeight: OrcaTouch.ICON_BUTTON })
            .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
            .borderRadius(OrcaRadius.TILE)
            .backgroundColor(Color.Transparent)
            .fontColor($r('app.color.orca_muted'))
            .fontSize($r('app.float.orca_navaction_size'))
            .fontWeight(FontWeight.Medium)
            .stateEffect(false)
            .stateStyles({
              normal: { .opacity(1) },
              pressed: { .opacity(OrcaFeedback.PRESSED_OPACITY) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .hoverEffect(HoverEffect.Highlight)
            .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
            .accessibilityText(t('home.onboarding.skipA11y'))
            .onClick(() => {
              this.store.kits?.haptics.impact('light');
              this.store.completeOnboarding();
              this.onFinish();
            })
        }
        .width('100%')
        .height(48)

        Column({ space: 14 }) {
          if (this.step === 0) {
            Column({ space: 14 }) {
              Stack({ alignContent: Alignment.Center }) {
                Image($r('app.media.orca_desktop'))
                  .width(38)
                  .height(38)
              }
              .width(80)
              .height(80)
              .borderRadius(OrcaRadius.CARD)
              .backgroundColor($r('app.color.orca_card'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .shadow(OrcaShadow.HAIRLINE)
              .margin({ bottom: OrcaSpacing.SM })

              Text(t('home.onboarding.welcomeTitle'))
                .fontSize($r('app.float.orca_pagetitle_size'))
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.orca_foreground'))
                .textAlign(TextAlign.Center)

              Text(t('home.onboarding.welcomeBody'))
                .fontSize($r('app.float.orca_body_size'))
                .lineHeight($r('app.float.orca_body_line'))
                .fontColor($r('app.color.orca_muted'))
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .transition(STEP_SLIDE_TRANSITION)
          } else if (this.step === 1) {
            Column({ space: 14 }) {
              Stack({ alignContent: Alignment.Center }) {
                Image($r('app.media.orca_laptop'))
                  .width(38)
                  .height(38)
              }
              .width(80)
              .height(80)
              .borderRadius(OrcaRadius.CARD)
              .backgroundColor($r('app.color.orca_card'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .shadow(OrcaShadow.HAIRLINE)
              .margin({ bottom: OrcaSpacing.SM })

              Text(t('home.onboarding.pairingTitle'))
                .fontSize($r('app.float.orca_pagetitle_size'))
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.orca_foreground'))
                .textAlign(TextAlign.Center)

              Text(t('home.onboarding.pairingBody'))
                .fontSize($r('app.float.orca_body_size'))
                .lineHeight($r('app.float.orca_body_line'))
                .fontColor($r('app.color.orca_muted'))
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .transition(STEP_SLIDE_TRANSITION)
          } else {
            Column({ space: 14 }) {
              Stack({ alignContent: Alignment.Center }) {
                Image($r('app.media.orca_bell'))
                  .width(38)
                  .height(38)
              }
              .width(80)
              .height(80)
              .borderRadius(OrcaRadius.CARD)
              .backgroundColor($r('app.color.orca_card'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .shadow(OrcaShadow.HAIRLINE)
              .margin({ bottom: OrcaSpacing.SM })

              Text(t('home.onboarding.notifyTitle'))
                .fontSize($r('app.float.orca_pagetitle_size'))
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.orca_foreground'))
                .textAlign(TextAlign.Center)

              Text(t('home.onboarding.notifyBody'))
                .fontSize($r('app.float.orca_body_size'))
                .lineHeight($r('app.float.orca_body_line'))
                .fontColor($r('app.color.orca_muted'))
                .textAlign(TextAlign.Center)

              if (!this.notificationRequested) {
                Column() {
                  OrcaSecondaryButton({
                    label: t('home.onboarding.enableNotifications'),
                    leadingSymbol: $r('sys.symbol.bell_fill'),
                    onTap: () => {
                      void this.requestNotifications();
                    }
                  })
                }
                .width('100%')
                .margin({ top: OrcaSpacing.MD })
              } else {
                Column() {
                  OrcaStatusPill({
                    label: t('home.onboarding.notificationsUpdated'),
                    tone: 'done',
                    leadingSymbol: $r('sys.symbol.checkmark_circle_fill')
                  })
                }
                .margin({ top: OrcaSpacing.SM })
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .transition(STEP_SLIDE_TRANSITION)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

        // Step progress pills (active capsule 20x7vp)
        Row({ space: OrcaSpacing.SM }) {
          ForEach([0, 1, 2], (idx: number) => {
            Row()
              .width(this.step === idx ? 20 : 7)
              .height(7)
              .borderRadius(OrcaRadius.PILL)
              .backgroundColor(this.step === idx ? $r('app.color.orca_primary') : $r('app.color.orca_border'))
              .animation({ curve: SPRING_SMOOTH })
          }, (idx: number) => String(idx))
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)

        Column({ space: 10 }) {
          if (this.step < 2) {
            OrcaPrimaryButton({
              label: t('home.onboarding.next'),
              onTap: () => this.advanceStep()
            })
          } else {
            OrcaPrimaryButton({
              label: t('home.onboarding.pairNow'),
              leadingSymbol: $r('sys.symbol.qrcode'),
              onTap: () => {
                this.store.completeOnboarding();
                this.onStartPair();
              }
            })
            OrcaSecondaryButton({
              label: t('home.onboarding.continueHome'),
              onTap: () => {
                this.store.completeOnboarding();
                this.onFinish();
              }
            })
          }
        }
        .width('100%')
        .padding({ bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, OrcaSpacing.LGX) })
      }
      .width('100%')
      .height('100%')
      .constraintSize({ maxWidth: 440 })
      .padding({
        left: OrcaSpacing.LGX,
        right: OrcaSpacing.LGX,
        top: this.metrics.statusBarHeightVp + OrcaSpacing.SM
      })
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.orca_background'))
  }
}
