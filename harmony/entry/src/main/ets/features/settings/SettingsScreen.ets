import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { ShellStore } from '../../state/ShellStore';
import { OrcaSettingsPage } from '../../ui/OrcaSettingsShell';
import { SettingsMenuSections } from './SettingsMenuSections';

@ComponentV2
export struct SettingsScreen {
  @Param shell: ShellStore = new ShellStore();
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};
  @Event onNavigate: (route: string) => void = () => {};

  build() {
    OrcaSettingsPage({
      title: t('common.settings'),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      SettingsMenuSections({
        shell: this.shell,
        store: this.store,
        rev: this.rev,
        showDevicesAndWorkspaces: false,
        onSelectRoute: (route: string) => this.onNavigate(route)
      })
    }
  }
}
