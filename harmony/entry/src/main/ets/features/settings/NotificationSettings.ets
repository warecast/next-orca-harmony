import { common } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { LiveViewSupportIssue } from '../../platform/contracts';
import { AppStore } from '../../state/AppStore';
import { showHarmonySnackBar, showToastMessage } from '../../ui/Feedback';
import { OrcaToggleRow } from '../../ui/OrcaFormRows';
import { OrcaGroupedCard, OrcaStatusPill } from '../../ui/OrcaPrimitives';
import {
  OrcaSpacing,
  contentMaxWidth,
  horizontalInset,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { PageHeaderBar } from '../../ui/StatusViews';
import { SettingsRowItem } from '../../ui/SwipeRows';

@Component
export struct NotificationSettings {
  store: AppStore = new AppStore();
  @Prop rev: number = 0;
  onBack: () => void = () => {};

  @State private pushNote: string = '';
  @State private liveViewSupported: boolean = false;
  @State private liveViewSupportIssue: LiveViewSupportIssue = 'none';
  @StorageProp('appForeground') @Watch('onForegroundChange') private appForeground: boolean = true;
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;
  @StorageProp('windowBreakpoint') private breakpoint: BreakpointType = 'sm';

  aboutToAppear(): void {
    this.liveViewSupported = this.store.liveViewSupported;
    this.liveViewSupportIssue = this.store.liveViewSupportIssue;
    if (this.store.kits) {
      this.pushNote = this.store.kits.push.getStatusNote();
      void this.refreshSupportState();
    }
  }

  private onForegroundChange(): void {
    if (this.appForeground) {
      void this.refreshSupportState();
    }
  }

  private async refreshSupportState(): Promise<void> {
    const supported = await this.store.refreshLiveViewSupport();
    this.liveViewSupported = supported;
    this.liveViewSupportIssue = this.store.liveViewSupportIssue;
  }

  private liveViewSubtitle(): string {
    if (this.liveViewSupported) {
      return t('settings.harmony.notifications.liveViewDescAvailable');
    }
    if (this.liveViewSupportIssue === 'no-entitlement') {
      return t('settings.harmony.notifications.liveViewNoEntitlementDesc');
    }
    return t('settings.harmony.notifications.liveViewSystemOffDesc');
  }

  private liveViewCapabilityLabel(): string {
    if (this.liveViewSupported) {
      return t('settings.harmony.notifications.supported');
    }
    if (this.liveViewSupportIssue === 'no-entitlement') {
      return t('settings.harmony.notifications.liveViewEntitlementMissing');
    }
    return t('settings.harmony.notifications.liveViewSystemDisabled');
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

  private openSystemNotificationSettings(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    notificationManager.openNotificationSettings(ctx)
      .catch((error: Error) => {
        showHarmonySnackBar(this.getUIContext(), error.message, true);
      });
  }

  private async triggerTestLiveView(): Promise<void> {
    if (!this.store.kits) {
      return;
    }
    const isZh = this.store.language.startsWith('zh');
    const result = await this.store.kits.liveView.upsertAgentStatus({
      liveViewId: 402601,
      hostId: 'test',
      hostName: 'Test',
      worktreeId: 'test',
      paneKey: 'test',
      agentName: 'Orca',
      agentType: 'claude',
      title: isZh ? '实况窗测试' : 'Live View Test',
      statusText: t('platform.state.liveViewInProgress'),
      phase: 'running',
      startedAtMs: Date.now(),
      sound: false
    });
    await this.refreshSupportState();
    const msg = result.ok
      ? `OK: ${result.message}`
      : `ERR ${result.code ?? -1}: ${result.message}`;
    showToastMessage(msg, 3500, this.getUIContext());
  }

  build() {
    Column({ space: 0 }) {
      PageHeaderBar({
        title: t('settings.menuItems.notifications'),
        onBack: () => this.onBack()
      })

      Scroll() {
        Column() {
          Column({ space: OrcaSpacing.LG }) {
            Column() {
              Text(t('settings.harmony.notifications.systemPermissions'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard() {
                OrcaToggleRow({
                  title: t('settings.harmony.notifications.enableNotifications'),
                  subtitle: t('settings.harmony.notifications.localAlertsDesc'),
                  isOn: this.store.notificationsEnabled,
                  grouped: true,
                  showDivider: true,
                  onChange: (checked: boolean) => {
                    void this.handleNotificationToggle(checked);
                  }
                })

                SettingsRowItem({
                  title: t('settings.harmony.notifications.systemTitle'),
                  subtitle: t('settings.harmony.notifications.systemSubtitle'),
                  leadingSymbol: $r('sys.symbol.bell_fill'),
                  leadingSymbolColor: $r('app.color.orca_question'),
                  grouped: true,
                  onTap: () => this.openSystemNotificationSettings()
                })
              }
            }
            .width('100%')

            if (this.store.notificationsEnabled) {
              Column() {
                Text(t('settings.harmony.notifications.deliveryRules'))
                  .fontSize($r('app.float.orca_sectionheader_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_muted'))
                  .width('100%')
                  .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

                OrcaGroupedCard() {
                  OrcaToggleRow({
                    title: t('settings.harmony.notifications.onlyDesktopAway'),
                    subtitle: t('settings.harmony.notifications.onlyDesktopAwayDesc'),
                    isOn: this.store.notifyOnlyWhenDesktopAway,
                    grouped: true,
                    showDivider: true,
                    onChange: (v: boolean) => this.store.setNotifyOnlyWhenDesktopAway(v)
                  })
                  OrcaToggleRow({
                    title: t('settings.harmony.notifications.onlyNeedsInput'),
                    subtitle: t('settings.harmony.notifications.onlyNeedsInputDesc'),
                    isOn: this.store.notifyOnlyWhenAgentNeedsInput,
                    grouped: true,
                    showDivider: true,
                    onChange: (v: boolean) => this.store.setNotifyOnlyWhenAgentNeedsInput(v)
                  })
                  OrcaToggleRow({
                    title: t('settings.harmony.notifications.muteViewing'),
                    subtitle: t('settings.harmony.notifications.muteViewingDesc'),
                    isOn: this.store.notifySuppressWhileViewing,
                    grouped: true,
                    showDivider: true,
                    onChange: (v: boolean) => this.store.setNotifySuppressWhileViewing(v)
                  })
                  OrcaToggleRow({
                    title: t('settings.harmony.notifications.sound'),
                    subtitle: t('settings.harmony.notifications.soundDesc'),
                    isOn: this.store.notifySound,
                    grouped: true,
                    showDivider: false,
                    onChange: (v: boolean) => this.store.setNotifySound(v)
                  })
                }
              }
              .width('100%')
            }

            Column() {
              Text(t('settings.harmony.notifications.pushAndLive'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard() {
                Column({ space: OrcaSpacing.XS }) {
                  Row({ space: OrcaSpacing.SM }) {
                    Text('HarmonyOS Push Kit')
                      .fontSize($r('app.float.orca_rowtitle_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.orca_foreground'))
                      .layoutWeight(1)
                    OrcaStatusPill({
                      label: this.store.kits?.push.isSupported()
                        ? t('settings.harmony.notifications.registered')
                        : t('settings.harmony.notifications.localOnly'),
                      tone: this.store.kits?.push.isSupported() ? 'done' : 'muted'
                    })
                  }
                  .width('100%')
                  if (this.pushNote) {
                    Text(this.pushNote)
                      .fontSize($r('app.float.orca_rowsubtitle_size'))
                      .fontColor($r('app.color.orca_muted'))
                      .width('100%')
                  }
                }
                .width('100%')
                .constraintSize({ minHeight: 56 })
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: OrcaSpacing.MD })
                .accessibilityGroup(true)
                .justifyContent(FlexAlign.Center)

                Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

                OrcaToggleRow({
                  title: t('settings.harmony.notifications.liveViewTitle'),
                  subtitle: this.liveViewSubtitle(),
                  isOn: this.store.liveViewEnabled,
                  grouped: true,
                  showDivider: true,
                  onChange: (checked: boolean) => {
                    this.store.setLiveViewEnabled(checked);
                    void this.refreshSupportState();
                    showToastMessage(
                      checked
                        ? t('settings.harmony.notifications.liveViewEnabled')
                        : t('settings.harmony.notifications.liveViewDisabled'),
                      1800,
                      this.getUIContext()
                    );
                  }
                })

                Row({ space: OrcaSpacing.SM }) {
                  Text(t('settings.harmony.notifications.liveViewCapability'))
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .layoutWeight(1)
                  OrcaStatusPill({
                    label: this.liveViewCapabilityLabel(),
                    tone: this.liveViewSupported ? 'done' : 'muted'
                  })
                }
                .width('100%')
                .constraintSize({ minHeight: 56 })
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: OrcaSpacing.MD })
                .accessibilityGroup(true)

                if (this.store.liveViewEnabled && !this.liveViewSupported && this.liveViewSupportIssue !== 'no-entitlement') {
                  Divider()
                    .color($r('app.color.orca_separator'))
                    .strokeWidth(0.5)
                    .margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

                  SettingsRowItem({
                    title: t('settings.harmony.notifications.liveViewOpenSystemSettings'),
                    subtitle: t('settings.harmony.notifications.liveViewOpenSystemSettingsHint'),
                    leadingSymbol: $r('sys.symbol.gearshape'),
                    leadingSymbolColor: $r('app.color.orca_question'),
                    grouped: true,
                    onTap: () => this.openSystemNotificationSettings()
                  })
                }

                if (this.store.liveViewEnabled) {
                  Divider()
                    .color($r('app.color.orca_separator'))
                    .strokeWidth(0.5)
                    .margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

                  SettingsRowItem({
                    title: this.store.language.startsWith('zh') ? '发送测试实况窗' : 'Send Test Live View',
                    subtitle: this.store.language.startsWith('zh')
                      ? '立即测试系统实况窗权限并显示返回码'
                      : 'Trigger a test Live View and display the result code',
                    leadingSymbol: $r('sys.symbol.play_circle'),
                    leadingSymbolColor: $r('app.color.orca_blue'),
                    grouped: true,
                    onTap: () => {
                      void this.triggerTestLiveView();
                    }
                  })
                }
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
