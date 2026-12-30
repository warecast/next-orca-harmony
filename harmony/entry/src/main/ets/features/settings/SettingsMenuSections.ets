import { herdrStore } from '../../backends/herdr/herdr-session-store';
import { tmuxStore } from '../../backends/tmux/tmux-session-store';
import { t } from '../../i18n/harmony-i18n';
import {
  ROUTE_SETTINGS_ABOUT,
  ROUTE_SETTINGS_APPEARANCE,
  ROUTE_SETTINGS_DEMO_MODE,
  ROUTE_SETTINGS_DEVICES,
  ROUTE_SETTINGS_DIAGNOSTICS,
  ROUTE_SETTINGS_NOTIFICATIONS,
  ROUTE_SETTINGS_ORCA,
  ROUTE_SETTINGS_PROTOCOLS,
  ROUTE_SETTINGS_SECURITY,
  ROUTE_SETTINGS_TAILSCALE,
  ROUTE_SETTINGS_TERMINAL
} from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { APP_VERSION, DEMO_MODE_AVAILABLE } from '../../protocol/build-info';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { isDemoModeEffective } from '../../state/demo-mode-mask';
import { embeddedTailscaleService } from '../../tailscale/embedded-tailscale-service';
import {
  createInitialTailscaleSnapshot,
  TailscaleStateSnapshot,
  tailscaleStatusLabel
} from '../../tailscale/tailscale-types';
import { OrcaIcons } from '../../ui/OrcaIcons';
import {
  OrcaSettingsDivider,
  OrcaSettingsSection,
  SETTINGS_DIVIDER_INSET_ICON
} from '../../ui/OrcaSettingsShell';
import { OrcaSpacing } from '../../ui/OrcaTheme';
import { GlassIconVariant } from '../../ui/PodPilotGlassIcon';
import { SettingsRowItem } from '../../ui/SwipeRows';
import { countConnectedHosts } from '../hosts/host-device-actions';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
struct SettingsDestinationRow {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param trailingValue: string = '';
  @Param leadingSymbol: Resource = $r('sys.symbol.gearshape');
  @Param leadingSymbolColor: ResourceColor | null = null;
  @Param leadingVariant: GlassIconVariant | null = null;
  @Param trailingDotColor: Resource | null = null;
  @Param selected: boolean = false;
  @Event onTap: () => void = () => {};

  build() {
    Column() {
      SettingsRowItem({
        title: this.title,
        subtitle: this.subtitle,
        trailingValue: this.trailingValue,
        trailingDotColor: this.trailingDotColor,
        leadingSymbol: this.leadingSymbol,
        leadingSymbolColor: this.leadingSymbolColor,
        leadingVariant: this.leadingVariant,
        grouped: true,
        onTap: () => this.onTap()
      })
    }
    .width('100%')
    .backgroundColor(this.selected ? appAccent.selectedBg : Color.Transparent)
  }
}

@ComponentV2
export struct SettingsMenuSections {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param showDevicesAndWorkspaces: boolean = true;
  @Param inSplitPane: boolean = false;
  @Param navDepth: number = 0;
  @Param activeSettingsRoute: string = '';
  @Param refreshing: boolean = false;
  @Param sectionGap: number = OrcaSpacing.LG;
  @Event onSelectRoute: (route: string) => void = () => {};

  @Local private tailscaleSnap: TailscaleStateSnapshot = createInitialTailscaleSnapshot();
  private unsubscribeTailscale: (() => void) | null = null;

  aboutToAppear(): void {
    this.tailscaleSnap = embeddedTailscaleService.getSnapshot();
    this.unsubscribeTailscale = embeddedTailscaleService.onStateChange((next: TailscaleStateSnapshot) => {
      this.tailscaleSnap = next;
    });
    if (embeddedTailscaleService.isAvailable()) {
      void embeddedTailscaleService.refreshStatus();
    }
  }

  aboutToDisappear(): void {
    if (this.unsubscribeTailscale) {
      this.unsubscribeTailscale();
      this.unsubscribeTailscale = null;
    }
  }

  @Computed
  get totalHostCount(): number {
    const _hRev = herdrStore.rev;
    const _tRev = tmuxStore.rev;
    void _hRev;
    void _tRev;
    return this.store.hosts.length + herdrStore.listHosts().length + tmuxStore.listHosts().length;
  }

  @Computed
  get totalConnectedCount(): number {
    const _hRev = herdrStore.rev;
    const _tRev = tmuxStore.rev;
    void _hRev;
    void _tRev;
    let count = countConnectedHosts(this.store.hosts, this.store.connectedIds);
    const herdrHosts = herdrStore.listHosts();
    for (let i = 0; i < herdrHosts.length; i++) {
      if (herdrStore.getStatus(herdrHosts[i].id) === 'ready') {
        count += 1;
      }
    }
    const tmuxHosts = tmuxStore.listHosts();
    for (let i = 0; i < tmuxHosts.length; i++) {
      if (tmuxStore.getStatus(tmuxHosts[i].id) === 'ready') {
        count += 1;
      }
    }
    return count;
  }

  private isRouteSelected(route: string): boolean {
    return this.inSplitPane && this.navDepth > 0 && this.activeSettingsRoute === route;
  }

  private hostsPreviewLine(): string {
    const _hRev = herdrStore.rev;
    const _tRev = tmuxStore.rev;
    void _hRev;
    void _tRev;
    const allNames: string[] = [];
    this.store.hosts.forEach((host: PairedHost) => {
      allNames.push(this.store.displayHostName(host.id, host.name));
    });
    const herdrHosts = herdrStore.listHosts();
    for (let i = 0; i < herdrHosts.length; i++) {
      allNames.push(herdrHosts[i].name);
    }
    const tmuxHosts = tmuxStore.listHosts();
    for (let i = 0; i < tmuxHosts.length; i++) {
      allNames.push(tmuxHosts[i].name);
    }
    if (allNames.length === 0) {
      return '';
    }
    const preview = allNames.slice(0, 2);
    if (allNames.length > 2) {
      return `${preview.join(' · ')} +${allNames.length - 2}`;
    }
    return preview.join(' · ');
  }

  private deviceStatusDotColor(): Resource {
    if (this.refreshing) {
      return $r('app.color.orca_working');
    }
    if (this.totalConnectedCount > 0) {
      return $r('app.color.orca_done');
    }
    return $r('app.color.orca_muted');
  }

  private deviceStatusLabel(): string {
    if (this.refreshing) {
      return t('hosts.tab.refreshingShort');
    }
    if (this.totalConnectedCount > 0) {
      return t('transport.state.connected');
    }
    return t('platform.state.notConnected');
  }

  private protocolsTrailingText(): string {
    const _hRev = herdrStore.rev;
    const _tRev = tmuxStore.rev;
    void _hRev;
    void _tRev;
    let configured = 0;
    if (this.store.hosts.length > 0) {
      configured += 1;
    }
    if (herdrStore.listHosts().length > 0) {
      configured += 1;
    }
    if (tmuxStore.listHosts().length > 0) {
      configured += 1;
    }
    return `${configured}/3`;
  }

  private orcaTrailingText(): string {
    if (this.store.settingsState.defaultAgentView === 'chat') {
      return t('settings.harmony.defaultAgentView.chatUi');
    }
    return t('settings.harmony.defaultAgentView.tui');
  }

  private tailscaleStatusDotColor(): Resource {
    if (isDemoModeEffective(this.store.demoModeEnabled) || this.tailscaleSnap.state === 'running') {
      return $r('app.color.orca_done');
    }
    if (this.tailscaleSnap.state === 'starting' || this.tailscaleSnap.state === 'needs-login') {
      return $r('app.color.orca_working');
    }
    return $r('app.color.orca_muted');
  }

  private tailscaleTrailingText(): string {
    if (isDemoModeEffective(this.store.demoModeEnabled)) {
      return '100.64.•••.•••';
    }
    if (this.tailscaleSnap.state === 'running') {
      return this.store.displayIp(this.tailscaleSnap.selfIp) || t('settings.harmony.menu.tailscaleConnected');
    }
    if (this.tailscaleSnap.state === 'starting' || this.tailscaleSnap.state === 'needs-login') {
      return tailscaleStatusLabel(this.tailscaleSnap.state, this.store.language);
    }
    return t('settings.harmony.menu.tailscaleNotConnected');
  }

  private tailscaleSubtitleText(): string {
    if (isDemoModeEffective(this.store.demoModeEnabled)) {
      return 'demo-tailnet.ts.net';
    }
    if (this.tailscaleSnap.state === 'running' && this.tailscaleSnap.tailnetName) {
      return this.store.displayTailnet(this.tailscaleSnap.tailnetName);
    }
    return '';
  }

  private appearanceTrailingText(): string {
    const themeLabel = this.store.themeName(this.store.themeIndex);
    const fontPref = this.store.settingsState.fontScalePreference;
    if (fontPref === 'system') {
      return themeLabel;
    }
    const pct = Math.round(this.store.settingsState.effectiveFontScale() * 100);
    return `${themeLabel} · ${pct}%`;
  }

  build() {
    Column({ space: this.sectionGap }) {
      OrcaSettingsSection({ title: t('settings.harmony.menu.hostsAndProtocols') }) {
        SettingsDestinationRow({
          title: t('hosts.tab.myDevices'),
          subtitle: this.hostsPreviewLine(),
          trailingValue: this.totalHostCount > 0
            ? `${this.totalConnectedCount}/${this.totalHostCount} · ${this.deviceStatusLabel()}`
            : t('hosts.devices.noPaired'),
          trailingDotColor: this.totalHostCount > 0 ? this.deviceStatusDotColor() : null,
          leadingSymbol: $r('sys.symbol.computer_host_fill'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'vivid',
          selected: this.isRouteSelected(ROUTE_SETTINGS_DEVICES),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_DEVICES)
        })
        OrcaSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsDestinationRow({
          title: t('settings.menuItems.terminal'),
          subtitle: t('settings.harmony.menu.terminalSubtitle'),
          trailingValue: `${this.store.terminalFont}pt`,
          leadingSymbol: OrcaIcons.TUI,
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'vivid',
          selected: this.isRouteSelected(ROUTE_SETTINGS_TERMINAL),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_TERMINAL)
        })
        OrcaSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsDestinationRow({
          title: t('settings.harmony.menu.protocolsTitle'),
          subtitle: t('settings.harmony.menu.protocolsSubtitle'),
          trailingValue: this.protocolsTrailingText(),
          leadingSymbol: $r('sys.symbol.key_shield_fill'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'vivid',
          selected: this.isRouteSelected(ROUTE_SETTINGS_PROTOCOLS),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_PROTOCOLS)
        })
        OrcaSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsDestinationRow({
          title: 'Tailscale',
          subtitle: this.tailscaleSubtitleText(),
          trailingValue: this.tailscaleTrailingText(),
          trailingDotColor: this.tailscaleStatusDotColor(),
          leadingSymbol: $r('sys.symbol.network_acceleration'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'vivid',
          selected: this.isRouteSelected(ROUTE_SETTINGS_TAILSCALE),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_TAILSCALE)
        })
      }

      OrcaSettingsSection({ title: t('settings.harmony.menu.general') }) {
        SettingsDestinationRow({
          title: t('settings.menuItems.appearance'),
          trailingValue: this.appearanceTrailingText(),
          leadingSymbol: $r('sys.symbol.paintpalette_fill'),
          leadingSymbolColor: appAccent.accent,
          selected: this.isRouteSelected(ROUTE_SETTINGS_APPEARANCE),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_APPEARANCE)
        })
        OrcaSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsDestinationRow({
          title: t('settings.harmony.menu.notificationsTitle'),
          trailingValue: this.store.notificationsEnabled
            ? t('settings.harmony.menu.on')
            : t('settings.harmony.menu.off'),
          leadingSymbol: $r('sys.symbol.bell_fill'),
          leadingSymbolColor: appAccent.accent,
          selected: this.isRouteSelected(ROUTE_SETTINGS_NOTIFICATIONS),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_NOTIFICATIONS)
        })
        OrcaSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsDestinationRow({
          title: t('settings.harmony.menu.securityTitle'),
          trailingValue: this.store.biometricGuardEnabled
            ? t('settings.harmony.menu.on')
            : t('settings.harmony.menu.off'),
          leadingSymbol: $r('sys.symbol.checkmark_shield_fill'),
          selected: this.isRouteSelected(ROUTE_SETTINGS_SECURITY),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_SECURITY)
        })
      }

      OrcaSettingsSection({ title: t('settings.harmony.menu.backendSpecific') }) {
        SettingsDestinationRow({
          title: t('settings.harmony.menu.orcaDesktopTitle'),
          subtitle: t('settings.harmony.menu.orcaDesktopSubtitle'),
          trailingValue: this.orcaTrailingText(),
          leadingSymbol: $r('sys.symbol.square_fill_grid_2x2'),
          leadingVariant: 'muted',
          selected: this.isRouteSelected(ROUTE_SETTINGS_ORCA),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_ORCA)
        })
      }

      OrcaSettingsSection({ title: t('settings.harmony.menu.supportAndAbout') }) {
        if (DEMO_MODE_AVAILABLE) {
          SettingsDestinationRow({
            title: t('settings.harmony.menu.demoModeTitle'),
            trailingValue: this.store.demoModeEnabled
              ? t('settings.harmony.menu.on')
              : t('settings.harmony.menu.off'),
            leadingSymbol: $r('sys.symbol.eye_slash'),
            leadingVariant: 'muted',
            selected: this.isRouteSelected(ROUTE_SETTINGS_DEMO_MODE),
            onTap: () => this.onSelectRoute(ROUTE_SETTINGS_DEMO_MODE)
          })
          OrcaSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        }
        SettingsDestinationRow({
          title: t('settings.harmony.menu.diagnosticsTitle'),
          leadingSymbol: $r('sys.symbol.wrench_and_screwdriver_fill'),
          leadingVariant: 'muted',
          selected: this.isRouteSelected(ROUTE_SETTINGS_DIAGNOSTICS),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_DIAGNOSTICS)
        })
        OrcaSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsDestinationRow({
          title: t('settings.menuItems.about'),
          trailingValue: `v${APP_VERSION}`,
          leadingSymbol: $r('sys.symbol.info_circle_fill'),
          leadingVariant: 'muted',
          selected: this.isRouteSelected(ROUTE_SETTINGS_ABOUT),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_ABOUT)
        })
      }
    }
    .width('100%')
  }
}
