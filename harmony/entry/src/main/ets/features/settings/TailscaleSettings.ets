import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { isDemoModeEffective } from '../../state/demo-mode-mask';
import { OrcaSettingsPage, OrcaSettingsSection } from '../../ui/OrcaSettingsShell';
import { OrcaIconSize, OrcaSpacing } from '../../ui/OrcaTheme';
import { TailscaleSection } from '../hosts/TailscaleSection';
import { TailscaleControlServerSection } from './TailscaleControlServerSection';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct TailscaleSettings {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  @Local private serverExpandTrigger: number = 0;

  build() {
    OrcaSettingsPage({
      title: 'Tailscale',
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      OrcaSettingsSection({
        title: t('settings.harmony.tailscale.embeddedTitle'),
        footer: t('settings.harmony.tailscale.subtitle')
      }) {
        TailscaleSection({
          language: this.store.language,
          demoMode: isDemoModeEffective(this.store.demoModeEnabled),
          onEditServer: () => {
            this.serverExpandTrigger += 1;
          }
        })
      }

      OrcaSettingsSection({
        title: t('settings.harmony.tailscale.advancedSectionTitle'),
        footer: t('settings.harmony.tailscale.advancedSectionFooter')
      }) {
        TailscaleControlServerSection({
          language: this.store.language,
          demoMode: isDemoModeEffective(this.store.demoModeEnabled),
          expandTrigger: this.serverExpandTrigger
        })
      }

      OrcaSettingsSection({
        title: t('settings.harmony.tailscale.multiDeviceTitle'),
        cardPadding: OrcaSpacing.LG
      }) {
        Column({ space: OrcaSpacing.SM }) {
          Row({ space: OrcaSpacing.SM }) {
            SymbolGlyph($r('sys.symbol.link'))
              .fontSize(OrcaIconSize.LG)
              .fontColor([appAccent.accent])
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
