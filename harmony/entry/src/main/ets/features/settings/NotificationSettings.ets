import { common } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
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
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;
  @StorageProp('windowBreakpoint') private breakpoint: BreakpointType = 'sm';

  aboutToAppear(): void {
    this.liveViewSupported = this.store.liveViewSupported;
    if (this.store.kits) {
      this.pushNote = this.store.kits.push.getStatusNote();
      void this.store.kits.liveView.isSupported().then((ok: boolean) => {
        this.liveViewSupported = ok;
      });
    }
  }

  private openSystemNotificationSettings(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    notificationManager.openNotificationSettings(ctx)
      .catch((error: Error) => {
        showHarmonySnackBar(this.getUIContext(), error.message, true);
      });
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
                    void this.store.setNotificationsEnabled(checked);
                    showToastMessage(
                      checked
                        ? t('settings.harmony.notifications.enabled')
                        : t('settings.harmony.notifications.disabled'),
                      1800,
                      this.getUIContext()
                    );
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
                  subtitle: this.liveViewSupported
                    ? t('settings.harmony.notifications.liveViewDescAvailable')
                    : t('settings.harmony.notifications.liveViewDescUnavailable'),
                  isOn: this.store.liveViewEnabled,
                  grouped: true,
                  showDivider: true,
                  onChange: (checked: boolean) => {
                    this.store.setLiveViewEnabled(checked);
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
                    label: this.liveViewSupported
                      ? t('settings.harmony.notifications.supported')
                      : t('settings.harmony.notifications.unavailable'),
                    tone: this.liveViewSupported ? 'done' : 'muted'
                  })
                }
                .width('100%')
                .constraintSize({ minHeight: 56 })
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: OrcaSpacing.MD })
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
