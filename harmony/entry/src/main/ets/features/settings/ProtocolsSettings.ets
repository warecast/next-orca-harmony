import { BackendKind } from '../../backends/core/backend-types';
import { BackendPlugin } from '../../backends/core/backend-plugin-runtime';
import { isSshNativeAvailable } from '../../backends/core/ssh-native-bridge';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType, ROUTE_SETTINGS_ORCA } from '../../navigation/Routes';
import { ShellStore } from '../../state/ShellStore';
import { appAccent } from '../../ui/AppAccentTheme';
import { resolveProtocolIconId } from '../../ui/icons/AppIconRegistry';
import {
  AppSettingsDivider,
  AppSettingsPage,
  AppSettingsSection,
  SETTINGS_DIVIDER_INSET_ICON
} from '../../ui/AppSettingsShell';
import { SettingsRowItem } from '../../ui/SwipeRows';

@ComponentV2
export struct ProtocolsSettings {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};
  @Event onNavigate: (route: string) => void = () => {};
  @Event onOpenProtocolDetail: (backend: BackendKind) => void = () => {};

  private enabledPlugins(): BackendPlugin[] {
    const _rev = this.rev;
    void _rev;
    const _shellRev = this.shell.rev;
    void _shellRev;
    return this.shell.listEnabledPlugins();
  }

  private countDotColor(total: number, ready: number): Resource | null {
    if (total === 0) {
      return null;
    }
    return ready > 0 ? $r('app.color.orca_done') : $r('app.color.orca_muted');
  }

  private countTrailing(total: number, ready: number): string {
    if (total === 0) {
      return t('settings.harmony.protocols.addAction');
    }
    return `${ready}/${total}`;
  }

  private subtitleForBackend(kind: BackendKind): string {
    if (kind === 'herdr') {
      return t('settings.harmony.protocols.herdrSubtitle');
    }
    if (kind === 'tmux') {
      return t('settings.harmony.protocols.tmuxSubtitle');
    }
    if (kind === 'ssh') {
      return t('settings.harmony.protocols.sshSubtitle');
    }
    if (kind === 'rex') {
      return t('settings.harmony.protocols.rexSubtitle');
    }
    if (kind === 'orca') {
      return t('settings.harmony.protocols.orcaSubtitle');
    }
    return '';
  }

  build() {
    AppSettingsPage({
      title: t('settings.harmony.protocols.title'),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      AppSettingsSection({
        title: t('settings.harmony.protocols.backendsSection'),
        footer: t('settings.harmony.protocols.backendsFooter')
      }) {
        ForEach(
          this.enabledPlugins(),
          (plugin: BackendPlugin, idx: number) => {
            Column() {
              if (idx > 0) {
                AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
              }
              SettingsRowItem({
                title: plugin.descriptor.kind === 'orca'
                  ? t('settings.harmony.orca.title')
                  : plugin.descriptor.displayName,
                subtitle: this.subtitleForBackend(plugin.descriptor.kind),
                trailingValue: this.countTrailing(
                  plugin.getHostStats().hostCount,
                  plugin.getHostStats().onlineHostCount
                ),
                trailingDotColor: this.countDotColor(
                  plugin.getHostStats().hostCount,
                  plugin.getHostStats().onlineHostCount
                ),
                leadingIconId: resolveProtocolIconId(plugin.descriptor.kind),
                leadingSymbolColor: appAccent.accent,
                leadingVariant: 'tinted',
                grouped: true,
                onTap: () => {
                  if (plugin.descriptor.kind === 'orca') {
                    this.onNavigate(ROUTE_SETTINGS_ORCA);
                  } else {
                    this.onOpenProtocolDetail(plugin.descriptor.kind);
                  }
                }
              })
            }
            .width('100%')
          },
          (plugin: BackendPlugin) =>
            `${plugin.descriptor.kind}:${plugin.getHostStats().hostCount}:${plugin.getHostStats().onlineHostCount}`
        )
      }

      AppSettingsSection({ title: t('settings.harmony.protocols.capabilitiesSection') }) {
        SettingsRowItem({
          title: t('settings.harmony.protocols.osc52Title'),
          subtitle: t('settings.harmony.protocols.osc52Subtitle'),
          trailingValue: t('settings.harmony.protocols.osc52Active'),
          trailingDotColor: $r('app.color.orca_done'),
          showChevron: false,
          leadingSymbol: $r('sys.symbol.doc_text'),
          leadingSymbolColor: appAccent.accent,
          grouped: true,
          onTap: () => {}
        })
        AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsRowItem({
          title: t('settings.harmony.protocols.sshBridgeTitle'),
          trailingValue: isSshNativeAvailable()
            ? t('settings.harmony.protocols.sshBridgeReady')
            : t('settings.harmony.protocols.sshBridgeUnavailable'),
          trailingDotColor: isSshNativeAvailable()
            ? $r('app.color.orca_done')
            : $r('app.color.orca_muted'),
          showChevron: false,
          leadingIconId: 'proto_ssh',
          leadingSymbolColor: isSshNativeAvailable()
            ? appAccent.accent
            : $r('app.color.orca_muted'),
          leadingVariant: isSshNativeAvailable() ? 'tinted' : 'muted',
          grouped: true,
          onTap: () => {}
        })
      }
    }
  }
}
