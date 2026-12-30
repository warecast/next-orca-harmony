import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { isDemoModeEffective } from '../../state/demo-mode-mask';
import { ShellStore } from '../../state/ShellStore';
import { AppSettingsPage, AppSettingsSection } from '../../ui/AppSettingsShell';
import { AppIconSize, AppSpacing } from '../../ui/AppTheme';
import { TAILSCALE_ICON_IMAGE } from '../../ui/AppProtocolMeta';
import { PodPilotGlassIcon } from '../../ui/PodPilotGlassIcon';
import { TailscaleSection } from '../hosts/TailscaleSection';
import { TailscaleControlServerSection } from './TailscaleControlServerSection';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct TailscaleSettings {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  @Local private serverExpandTrigger: number = 0;

  build() {
    AppSettingsPage({
      title: 'Tailscale',
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      AppSettingsSection({
        title: t('settings.harmony.tailscale.embeddedTitle'),
        footer: t('settings.harmony.tailscale.subtitle')
      }) {
        TailscaleSection({
          language: this.shell.language,
          demoMode: isDemoModeEffective(this.shell.demoModeEnabled),
          onEditServer: () => {
            this.serverExpandTrigger += 1;
          }
        })
      }

      AppSettingsSection({
        title: t('settings.harmony.tailscale.advancedSectionTitle'),
        footer: t('settings.harmony.tailscale.advancedSectionFooter')
      }) {
        TailscaleControlServerSection({
          language: this.shell.language,
          demoMode: isDemoModeEffective(this.shell.demoModeEnabled),
          expandTrigger: this.serverExpandTrigger
        })
      }

      AppSettingsSection({
        title: t('settings.harmony.tailscale.multiDeviceTitle'),
        cardPadding: AppSpacing.LG
      }) {
        Column({ space: AppSpacing.SM }) {
          Row({ space: AppSpacing.SM }) {
            PodPilotGlassIcon({
              image: TAILSCALE_ICON_IMAGE,
              badgeSize: 28,
              glyphSize: AppIconSize.MD,
              variant: 'tinted'
            })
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
  }
}
