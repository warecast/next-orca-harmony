import { common } from '@kit.AbilityKit';
import { LengthMetrics } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { notificationManager } from '@kit.NotificationKit';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import {
  EFFECTIVE_PUSH_GATEWAY_URL,
  HAS_CONFIGURED_PUSH_GATEWAY
} from '../../protocol/build-info';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { showHarmonySnackBar, showToastMessage } from '../../ui/Feedback';
import { AppToggleRow } from '../../ui/AppFormRows';
import { AppGroupedCard, AppPrimaryButton, AppStatusPill } from '../../ui/AppPrimitives';
import {
  AppSettingsDivider,
  AppSettingsPage,
  AppSettingsSection,
  SETTINGS_DIVIDER_INSET_ICON
} from '../../ui/AppSettingsShell';
import { AppSheetHeader, appSheetOptions } from '../../ui/AppSheet';
import { AppRadius, AppSpacing, AppTypography, safeBottomInset } from '../../ui/AppTheme';
import { SettingsRowItem } from '../../ui/SwipeRows';
import { appAccent } from '../../ui/AppAccentTheme';

const DESKTOP_GATEWAY_ENV_TEMPLATE: string = `ORCA_PUSH_GATEWAY_URL=${EFFECTIVE_PUSH_GATEWAY_URL}`;

function pushGatewayHost(url: string): string {
  return url.replace(/^https?:\/\//i, '').replace(/\/+$/, '');
}

function buildPushGatewayGuideParams(): Record<string, string | number | boolean> {
  return {
    'gatewayUrl': EFFECTIVE_PUSH_GATEWAY_URL,
    'gatewayHost': HAS_CONFIGURED_PUSH_GATEWAY
      ? pushGatewayHost(EFFECTIVE_PUSH_GATEWAY_URL)
      : pushGatewayHost(EFFECTIVE_PUSH_GATEWAY_URL)
  };
}

interface SystemNotificationChannelState {
  notificationEnabled?: boolean;
  bannerEnabled?: boolean;
  lockScreenEnabled?: boolean;
  badgeNumberEnabled?: boolean;
}

@ComponentV2
export struct NotificationSettings {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  @Local private pushNote: string = '';
  @Local private pushRegistered: boolean = false;
  @Local private testingPush: boolean = false;
  @Local private unregisteringPush: boolean = false;
  @Local private systemSettingResult: SystemNotificationChannelState | null = null;
  @Local private selfHostedGuideOpen: boolean = false;
  private unsubscribePushStatus: (() => void) | null = null;

  aboutToAppear(): void {
    this.refreshPushStatus();
    if (this.store.kits) {
      this.unsubscribePushStatus = this.store.kits.push.subscribeStatusChange(() => {
        this.refreshPushStatus();
      });
    }
  }

  aboutToDisappear(): void {
    if (this.unsubscribePushStatus) {
      this.unsubscribePushStatus();
      this.unsubscribePushStatus = null;
    }
  }

  private refreshPushStatus(): void {
    if (this.store.kits) {
      this.pushNote = this.store.kits.push.getStatusNote();
      this.pushRegistered = this.store.kits.push.isRegistered();
    }
  }

  private async handleNotificationToggle(checked: boolean): Promise<void> {
    const actual = await this.store.setNotificationsEnabled(checked);
    if (checked && !actual) {
      showToastMessage(
        t('settings.harmony.notifications.permissionDenied'),
        2400,
        this.getUIContext()
      );
      return;
    }
    showToastMessage(
      actual
        ? t('settings.harmony.notifications.enabled')
        : t('settings.harmony.notifications.disabled'),
      1800,
      this.getUIContext()
    );
  }

  private isZh(): boolean {
    return this.store.language.toLowerCase().startsWith('zh');
  }

  private openSystemNotificationSettings(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (deviceInfo.apiAvailable('26.0.0') && canIUse('SystemCapability.Notification.NotificationSettings')) {
      void this.openSystemNotificationSettingsApi26(ctx);
      return;
    }
    notificationManager.openNotificationSettings(ctx)
      .catch((error: Error) => {
        showHarmonySnackBar(this.getUIContext(), error.message, true);
      });
  }

  private async openSystemNotificationSettingsApi26(ctx: common.UIAbilityContext): Promise<void> {
    if (!deviceInfo.apiAvailable('26.0.0')) {
      return;
    }
    try {
      const res = await notificationManager.openNotificationSettingsWithResult(ctx);
      this.systemSettingResult = {
        notificationEnabled: res.notificationEnabled,
        bannerEnabled: res.bannerEnabled,
        lockScreenEnabled: res.lockScreenEnabled,
        badgeNumberEnabled: res.badgeNumberEnabled
      };
      if (res.notificationEnabled === false) {
        showToastMessage(
          t('settings.harmony.notifications.permissionDenied'),
          2400,
          this.getUIContext()
        );
      } else if (res.bannerEnabled === false || res.lockScreenEnabled === false) {
        showToastMessage(
          this.isZh()
            ? '部分系统通知展示通道已关闭，可能收不到横幅或锁屏提醒。'
            : 'Some system alert channels are disabled; banner or lock-screen alerts may be hidden.',
          2400,
          this.getUIContext()
        );
      }
    } catch (error) {
      showHarmonySnackBar(this.getUIContext(), (error as Error).message, true);
    }
  }

  private channelStateLabel(nameZh: string, nameEn: string, enabled?: boolean): string {
    const label = this.isZh() ? nameZh : nameEn;
    const state = enabled === false
      ? (this.isZh() ? '已关闭' : 'Off')
      : (this.isZh() ? '已开启' : 'On');
    return `${label}: ${state}`;
  }

  private async copyDesktopEnvTemplate(): Promise<void> {
    const copied = this.store.kits
      ? await this.store.kits.pasteboard.copyText(DESKTOP_GATEWAY_ENV_TEMPLATE)
      : false;
    if (copied) {
      showToastMessage(
        t('settings.harmony.notifications.envCommandCopied'),
        2000,
        this.getUIContext()
      );
    }
  }

  private testPushSubtitle(): string {
    if (this.testingPush) {
      return t('settings.harmony.notifications.testPushSending');
    }
    const targetHost = this.store.resolveTestPushTargetHost();
    if (targetHost) {
      const hostName = this.store.displayHostName(targetHost.id, targetHost.name);
      return t('settings.harmony.notifications.testPushSubtitleWithHost', buildI18nParams('host', hostName));
    }
    return t('settings.harmony.notifications.testPushSubtitle');
  }

  private async handleTestPush(): Promise<void> {
    if (this.testingPush) {
      return;
    }
    this.testingPush = true;
    try {
      const outcome = await this.store.sendTestRemotePush();
      this.refreshPushStatus();
      if (outcome.accepted) {
        const message = outcome.hostName
          ? t('settings.harmony.notifications.testPushSentWithHost', buildI18nParams('host', outcome.hostName))
          : t('settings.harmony.notifications.testPushSent');
        showToastMessage(message, 2400, this.getUIContext());
        return;
      }
      if (outcome.reason === 'disconnected') {
        showToastMessage(
          t('settings.harmony.notifications.testPushDisconnected'),
          2400,
          this.getUIContext()
        );
      } else if (outcome.reason === 'notifications_disabled') {
        showToastMessage(
          t('settings.harmony.notifications.testPushDisabled'),
          2400,
          this.getUIContext()
        );
      } else if (outcome.reason === 'not_registered' || outcome.reason === 'unavailable') {
        showToastMessage(
          t('settings.harmony.notifications.testPushNotConfigured'),
          2800,
          this.getUIContext()
        );
      } else if (outcome.reason === 'hms_daily_limit_exceeded') {
        showToastMessage(
          t('settings.harmony.notifications.testPushRateLimited'),
          2800,
          this.getUIContext()
        );
      } else {
        showToastMessage(
          t('settings.harmony.notifications.testPushFailed', buildI18nParams('reason', outcome.reason || 'unknown')),
          2800,
          this.getUIContext()
        );
      }
    } finally {
      this.testingPush = false;
    }
  }

  private async handleUnregisterPush(): Promise<void> {
    if (this.unregisteringPush) {
      return;
    }
    this.unregisteringPush = true;
    try {
      await this.store.unregisterRemotePush();
      this.refreshPushStatus();
      showToastMessage(
        t('settings.harmony.notifications.unregisterPushDone'),
        2200,
        this.getUIContext()
      );
    } finally {
      this.unregisteringPush = false;
    }
  }

  @Builder
  private selfHostedGuideStep(title: string, body: string) {
    AppGroupedCard({
      cardRadius: AppRadius.CARD,
      cardPadding: AppSpacing.LG
    }) {
      Column({ space: AppSpacing.XS }) {
        Text(title)
          .fontSize($r('app.float.orca_rowtitle_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .width('100%')
        Text(body)
          .fontSize($r('app.float.orca_rowsubtitle_size'))
          .fontColor($r('app.color.orca_muted'))
          .lineHeight(20)
          .width('100%')
      }
      .width('100%')
    }
  }

  @Builder
  private selfHostedGuideSheetBuilder() {
    Column() {
      AppSheetHeader({
        title: t('settings.harmony.notifications.selfHostedGuideTitle'),
        actionLabel: t('common.done'),
        onAction: () => {
          this.selfHostedGuideOpen = false;
        }
      })

      Scroll() {
        Column({ space: AppSpacing.MD }) {
          Column({ space: AppSpacing.XS }) {
            Text(t('settings.harmony.notifications.selfHostedPrivacyTitle'))
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .width('100%')
            Text(t('settings.harmony.notifications.selfHostedPrivacyBody', buildPushGatewayGuideParams()))
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontColor($r('app.color.orca_muted'))
              .lineHeight(20)
              .width('100%')
          }
          .width('100%')
          .padding(AppSpacing.LG)
          .borderRadius(AppRadius.CARD)
          .backgroundColor(appAccent.tokenBg)
          .border({ width: 0.5, color: $r('app.color.orca_border') })

          this.selfHostedGuideStep(
            t('settings.harmony.notifications.selfHostedStep1Title'),
            t('settings.harmony.notifications.selfHostedStep1Body', buildPushGatewayGuideParams())
          )
          this.selfHostedGuideStep(
            t('settings.harmony.notifications.selfHostedStep2Title'),
            t('settings.harmony.notifications.selfHostedStep2Body', buildPushGatewayGuideParams())
          )
          this.selfHostedGuideStep(
            t('settings.harmony.notifications.selfHostedStep3Title'),
            t('settings.harmony.notifications.selfHostedStep3Body')
          )

          Column({ space: AppSpacing.SM }) {
            Text(DESKTOP_GATEWAY_ENV_TEMPLATE)
              .fontSize($r('app.float.orca_meta_size'))
              .fontFamily(AppTypography.MONO_FAMILY)
              .fontColor($r('app.color.orca_foreground'))
              .width('100%')
              .padding(AppSpacing.MD)
              .borderRadius(AppRadius.CONTROL)
              .backgroundColor($r('app.color.orca_surface_raised'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .copyOption(CopyOptions.LocalDevice)

            AppPrimaryButton({
              label: t('settings.harmony.notifications.copyEnvCommand'),
              onTap: () => {
                void this.copyDesktopEnvTemplate();
              }
            })
          }
          .width('100%')
        }
        .width('100%')
        .padding({
          left: AppSpacing.LG,
          right: AppSpacing.LG,
          top: AppSpacing.SM,
          bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.LGX)
        })
      }
      .layoutWeight(1)
      .width('100%')
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_sheet_surface'))
  }

  build() {
    AppSettingsPage({
      title: t('settings.menuItems.notifications'),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      AppSettingsSection({
        title: t('settings.harmony.notifications.systemPermissions')
      }) {
        AppToggleRow({
          title: t('settings.harmony.notifications.enableNotifications'),
          subtitle: t('settings.harmony.notifications.localAlertsDesc'),
          isOn: this.store.notificationsEnabled,
          grouped: true,
          showDivider: false,
          onChange: (checked: boolean) => {
            void this.handleNotificationToggle(checked);
          }
        })
        AppSettingsDivider()

        SettingsRowItem({
          title: t('settings.harmony.notifications.systemTitle'),
          subtitle: t('settings.harmony.notifications.systemSubtitle'),
          leadingSymbol: $r('sys.symbol.bell_fill'),
          leadingSymbolColor: appAccent.accent,
          grouped: true,
          onTap: () => this.openSystemNotificationSettings()
        })

        if (this.systemSettingResult !== null) {
          AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
          Column({ space: AppSpacing.SM }) {
            Flex({
              wrap: FlexWrap.Wrap,
              space: { main: LengthMetrics.vp(AppSpacing.XS), cross: LengthMetrics.vp(AppSpacing.XS) }
            }) {
              AppStatusPill({
                label: this.channelStateLabel('总开关', 'Master', this.systemSettingResult.notificationEnabled),
                tone: this.systemSettingResult.notificationEnabled === false ? 'question' : 'done'
              })
              AppStatusPill({
                label: this.channelStateLabel('横幅', 'Banner', this.systemSettingResult.bannerEnabled),
                tone: this.systemSettingResult.bannerEnabled === false ? 'question' : 'done'
              })
              AppStatusPill({
                label: this.channelStateLabel('锁屏', 'Lock screen', this.systemSettingResult.lockScreenEnabled),
                tone: this.systemSettingResult.lockScreenEnabled === false ? 'question' : 'done'
              })
              AppStatusPill({
                label: this.channelStateLabel('角标', 'Badge', this.systemSettingResult.badgeNumberEnabled),
                tone: this.systemSettingResult.badgeNumberEnabled === false ? 'muted' : 'done'
              })
            }
            .width('100%')

            if (
              this.systemSettingResult.notificationEnabled === false ||
              this.systemSettingResult.bannerEnabled === false ||
              this.systemSettingResult.lockScreenEnabled === false
            ) {
              Text(
                this.isZh()
                  ? '建议开启“横幅”与“锁屏”通知，以确保后台审批与任务完成提醒及时触达。'
                  : 'Enable Banner and Lock screen notifications so approval and completion alerts surface reliably.'
              )
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_question'))
                .width('100%')
            }
          }
          .width('100%')
          .padding({
            left: AppSpacing.LG,
            right: AppSpacing.LG,
            top: AppSpacing.SM,
            bottom: AppSpacing.MD
          })
        }
      }

      if (this.store.notificationsEnabled) {
        AppSettingsSection({
          title: t('settings.harmony.notifications.deliveryRules')
        }) {
          AppToggleRow({
            title: t('settings.harmony.notifications.onlyDesktopAway'),
            subtitle: t('settings.harmony.notifications.onlyDesktopAwayDesc'),
            isOn: this.store.notifyOnlyWhenDesktopAway,
            grouped: true,
            showDivider: false,
            onChange: (v: boolean) => this.store.setNotifyOnlyWhenDesktopAway(v)
          })
          AppSettingsDivider()
          AppToggleRow({
            title: t('settings.harmony.notifications.onlyNeedsInput'),
            subtitle: t('settings.harmony.notifications.onlyNeedsInputDesc'),
            isOn: this.store.notifyOnlyWhenAgentNeedsInput,
            grouped: true,
            showDivider: false,
            onChange: (v: boolean) => this.store.setNotifyOnlyWhenAgentNeedsInput(v)
          })
          AppSettingsDivider()
          AppToggleRow({
            title: t('settings.harmony.notifications.muteViewing'),
            subtitle: t('settings.harmony.notifications.muteViewingDesc'),
            isOn: this.store.notifySuppressWhileViewing,
            grouped: true,
            showDivider: false,
            onChange: (v: boolean) => this.store.setNotifySuppressWhileViewing(v)
          })
          AppSettingsDivider()
          AppToggleRow({
            title: t('settings.harmony.notifications.sound'),
            subtitle: t('settings.harmony.notifications.soundDesc'),
            isOn: this.store.notifySound,
            grouped: true,
            showDivider: false,
            onChange: (v: boolean) => this.store.setNotifySound(v)
          })
        }
      }

      AppSettingsSection({
        title: t('settings.harmony.notifications.pushAndLive'),
        footer: this.pushNote
      }) {
        Row({ space: AppSpacing.SM }) {
          Text('HarmonyOS Push Kit')
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .layoutWeight(1)
          AppStatusPill({
            label: this.pushRegistered
              ? t('settings.harmony.notifications.registered')
              : t('settings.harmony.notifications.localOnly'),
            tone: this.pushRegistered ? 'done' : 'muted'
          })
        }
        .width('100%')
        .constraintSize({ minHeight: 52 })
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })
        .accessibilityGroup(true)

        AppSettingsDivider()

        if (this.store.notificationsEnabled) {
          SettingsRowItem({
            title: t('settings.harmony.notifications.testPushTitle'),
            subtitle: this.testPushSubtitle(),
            leadingSymbol: $r('sys.symbol.play_circle'),
            leadingSymbolColor: appAccent.accent,
            showChevron: false,
            grouped: true,
            onTap: () => {
              void this.handleTestPush();
            }
          })
          AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        }

        if (this.pushRegistered) {
          SettingsRowItem({
            title: t('settings.harmony.notifications.unregisterPushTitle'),
            subtitle: t('settings.harmony.notifications.unregisterPushSubtitle'),
            leadingSymbol: $r('sys.symbol.trash'),
            leadingSymbolColor: $r('app.color.orca_destructive'),
            destructive: true,
            showChevron: false,
            grouped: true,
            onTap: () => {
              void this.handleUnregisterPush();
            }
          })
          AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        }

        SettingsRowItem({
          title: t('settings.harmony.notifications.selfHostedGuideTitle'),
          subtitle: t('settings.harmony.notifications.selfHostedGuideSubtitle'),
          leadingSymbol: $r('sys.symbol.doc_text'),
          leadingSymbolColor: appAccent.accent,
          grouped: true,
          onTap: () => {
            this.selfHostedGuideOpen = true;
          }
        })
      }

      Column().width(0).height(0)
        .bindSheet(
          this.selfHostedGuideOpen!!,
          this.selfHostedGuideSheetBuilder(),
          appSheetOptions(this.breakpoint, SheetSize.LARGE)
        )
    }
  }
}
