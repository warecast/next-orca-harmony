import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { buildI18nParams } from '../../state/SettingsState';
import { ShellStore } from '../../state/ShellStore';
import { AppToggleRow } from '../../ui/AppFormRows';
import { AppSettingsPage, AppSettingsSection } from '../../ui/AppSettingsShell';
import { AppIconSize, AppSpacing } from '../../ui/AppTheme';

@ComponentV2
export struct SecuritySettings {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  @Local private availabilityText: string = '';
  @Local private available: boolean = false;

  aboutToAppear(): void {
    void this.checkAvailability();
  }

  private async checkAvailability(): Promise<void> {
    if (!this.shell.kits) {
      this.availabilityText = t('settings.harmony.security.unavailable');
      return;
    }
    const status = await this.shell.kits.auth.isAvailable();
    this.available = status.available;
    this.availabilityText = status.available
      ? t('settings.harmony.security.supportedMethods', buildI18nParams('methods', status.supportedKinds.join(', ')))
      : status.message;
  }

  private async toggleBiometric(next: boolean): Promise<void> {
    if (!this.shell.kits) {
      this.shell.setBanner(t('settings.harmony.security.unavailable'), true);
      this.shell.notify();
      return;
    }
    const result = await this.shell.kits.auth.authenticate({
      title: next
        ? t('settings.harmony.security.enableTitle')
        : t('settings.harmony.security.disableTitle'),
      reason: next
        ? t('settings.harmony.security.enableReason')
        : t('settings.harmony.security.disableReason'),
      allowPinFallback: true
    });
    if (!result.authenticated) {
      if (!result.cancelled && result.message) {
        this.shell.setBanner(result.message, true);
      }
      this.shell.notify();
      return;
    }
    this.shell.setBiometricGuardEnabled(next);
  }

  build() {
    AppSettingsPage({
      title: t('settings.harmony.security.title'),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      AppSettingsSection({
        title: t('settings.harmony.security.authSection'),
        footer: this.availabilityText
      }) {
        AppToggleRow({
          title: t('settings.harmony.security.biometricGuard'),
          subtitle: t('settings.harmony.security.biometricGuardDesc'),
          isOn: this.shell.biometricGuardEnabled,
          isEnabled: this.available || this.shell.biometricGuardEnabled,
          grouped: true,
          showDivider: true,
          onChange: (v: boolean) => {
            void this.toggleBiometric(v);
          }
        })

        AppToggleRow({
          title: t('settings.harmony.security.privacyScreen'),
          subtitle: t('settings.harmony.security.privacyScreenDesc'),
          isOn: this.shell.windowPrivacyModeEnabled,
          isEnabled: true,
          grouped: true,
          showDivider: false,
          onChange: (v: boolean) => {
            this.shell.setWindowPrivacyModeEnabled(v);
          }
        })
      }

      AppSettingsSection({
        title: t('settings.harmony.security.encryptionSection'),
        cardPadding: AppSpacing.LG
      }) {
        Column({ space: AppSpacing.SM }) {
          Row({ space: AppSpacing.SM }) {
            SymbolGlyph($r('sys.symbol.checkmark_shield_fill'))
              .fontSize(AppIconSize.LG)
              .fontColor([$r('app.color.orca_done')])
            Text(t('settings.harmony.security.e2eeStorage'))
              .layoutWeight(1)
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text(t('settings.harmony.security.e2eeStorageDesc'))
            .fontSize($r('app.float.orca_rowsubtitle_size'))
            .lineHeight(19)
            .fontColor($r('app.color.orca_muted'))
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
    }
  }
}
