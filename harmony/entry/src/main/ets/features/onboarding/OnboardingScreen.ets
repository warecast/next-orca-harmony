import { LengthMetrics } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { ShellStore } from '../../state/ShellStore';
import { SPRING_SMOOTH, STEP_SLIDE_TRANSITION } from '../../ui/AppMotion';
import { AppPrimaryButton, AppSecondaryButton, AppStatusPill } from '../../ui/AppPrimitives';
import { resolveProtocolVisualMeta } from '../../ui/AppProtocolMeta';
import { resolveProtocolIconId } from '../../ui/icons/AppIconRegistry';
import { PodPilotBrandEmblem, PodPilotGlassIcon } from '../../ui/PodPilotGlassIcon';
import {
  AppFeedback,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography,
  safeBottomInset
} from '../../ui/AppTheme';
import { t } from '../../i18n/harmony-i18n';

@ComponentV2
export struct OnboardingScreen {
  @Param shell: ShellStore = new ShellStore();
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
      this.shell.kits?.haptics.notify('success');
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
      Column({ space: AppSpacing.LGX }) {
        Row() {
          Blank()
          Button(t('home.onboarding.skip'), { type: ButtonType.Normal })
            .constraintSize({ minWidth: AppTouch.MIN_TARGET, minHeight: AppTouch.ICON_BUTTON })
            .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
            .borderRadius(AppRadius.TILE)
            .backgroundColor(Color.Transparent)
            .fontColor($r('app.color.orca_muted'))
            .fontSize($r('app.float.orca_navaction_size'))
            .fontWeight(FontWeight.Medium)
            .stateEffect(false)
            .stateStyles({
              normal: { .opacity(1) },
              pressed: { .opacity(AppFeedback.PRESSED_OPACITY) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .hoverEffect(HoverEffect.Highlight)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .accessibilityText(t('home.onboarding.skipA11y'))
            .id('podpilot_onboarding_skip')
            .onClick(() => {
              this.shell.kits?.haptics.impact('light');
              this.shell.completeOnboarding();
              this.onFinish();
            })
        }
        .width('100%')
        .height(48)

        Column({ space: 14 }) {
          if (this.step === 0) {
            Column({ space: 14 }) {
              PodPilotBrandEmblem({ emblemSize: 80 })
                .margin({ bottom: AppSpacing.SM })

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
              PodPilotGlassIcon({
                iconId: 'devices',
                badgeSize: 80,
                glyphSize: 32,
                variant: 'hero',
                showGlow: true,
                effect: 'appear'
              })
                .margin({ bottom: AppSpacing.SM })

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

              Flex({
                wrap: FlexWrap.Wrap,
                justifyContent: FlexAlign.Center,
                space: { main: LengthMetrics.vp(AppSpacing.XS), cross: LengthMetrics.vp(AppSpacing.XS) }
              }) {
                ForEach(['orca', 'herdr', 'rex', 'tmux', 'ssh'], (kind: string) => {
                  AppStatusPill({
                    label: resolveProtocolVisualMeta(kind).label,
                    leadingIconId: resolveProtocolIconId(kind),
                    tone: 'accent'
                  })
                }, (kind: string) => kind)
              }
              .width('100%')
              .margin({ top: AppSpacing.SM })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .transition(STEP_SLIDE_TRANSITION)
          } else {
            Column({ space: 14 }) {
              PodPilotGlassIcon({
                symbol: $r('sys.symbol.bell_fill'),
                badgeSize: 80,
                glyphSize: 32,
                variant: 'hero',
                showGlow: true,
                effect: 'appear'
              })
                .margin({ bottom: AppSpacing.SM })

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
                  AppSecondaryButton({
                    label: t('home.onboarding.enableNotifications'),
                    leadingSymbol: $r('sys.symbol.bell_fill'),
                    onTap: () => {
                      void this.requestNotifications();
                    }
                  })
                }
                .width('100%')
                .margin({ top: AppSpacing.MD })
              } else {
                Column() {
                  AppStatusPill({
                    label: t('home.onboarding.notificationsUpdated'),
                    tone: 'done',
                    leadingSymbol: $r('sys.symbol.checkmark_circle_fill')
                  })
                }
                .margin({ top: AppSpacing.SM })
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .transition(STEP_SLIDE_TRANSITION)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG })
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

        // Step progress pills (active capsule 20x7vp)
        Row({ space: AppSpacing.SM }) {
          ForEach([0, 1, 2], (idx: number) => {
            Row()
              .width(this.step === idx ? 20 : 7)
              .height(7)
              .borderRadius(AppRadius.PILL)
              .backgroundColor(this.step === idx ? $r('app.color.orca_primary') : $r('app.color.orca_border'))
              .animation({ curve: SPRING_SMOOTH })
          }, (idx: number) => String(idx))
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)

        Column({ space: 10 }) {
          if (this.step < 2) {
            AppPrimaryButton({
              label: t('home.onboarding.next'),
              onTap: () => this.advanceStep()
            })
          } else {
            AppPrimaryButton({
              label: t('home.onboarding.pairNow'),
              leadingSymbol: $r('sys.symbol.plus_circle_fill'),
              onTap: () => {
                this.shell.completeOnboarding();
                this.onStartPair();
              }
            })
            AppSecondaryButton({
              label: t('home.onboarding.continueHome'),
              onTap: () => {
                this.shell.completeOnboarding();
                this.onFinish();
              }
            })
          }
        }
        .width('100%')
        .padding({ bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, AppSpacing.LGX) })
      }
      .width('100%')
      .height('100%')
      .constraintSize({ maxWidth: 440 })
      .padding({
        left: AppSpacing.LGX,
        right: AppSpacing.LGX,
        top: this.metrics.statusBarHeightVp + AppSpacing.SM
      })
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.orca_background'))
  }
}
