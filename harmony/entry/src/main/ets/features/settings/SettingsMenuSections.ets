import { codeHostStore } from '../../application/code-host/code-host-store';
import { buildI18nParams } from '../../state/SettingsState';
import { ShellStore } from '../../state/ShellStore';
import { t } from '../../i18n/harmony-i18n';
import {
  ROUTE_CODE_HOST,
  ROUTE_SETTINGS_ABOUT,
  ROUTE_SETTINGS_APPEARANCE,
  ROUTE_SETTINGS_CODE_HOST,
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
import { APP_VERSION, DEMO_MODE_AVAILABLE } from '../../protocol/build-info';
import { isDemoModeEffective } from '../../state/demo-mode-mask';
import { embeddedTailscaleService } from '../../tailscale/embedded-tailscale-service';
import {
  createInitialTailscaleSnapshot,
  TailscaleStateSnapshot,
  tailscaleStatusLabel
} from '../../tailscale/tailscale-types';
import { AppIcons } from '../../ui/AppIcons';
import { TAILSCALE_ICON_IMAGE } from '../../ui/AppProtocolMeta';
import {
  AppSettingsDivider,
  AppSettingsSection,
  SETTINGS_DIVIDER_INSET_ICON
} from '../../ui/AppSettingsShell';
import { AppSpacing } from '../../ui/AppTheme';
import { GlassIconVariant } from '../../ui/PodPilotGlassIcon';
import { SettingsRowItem } from '../../ui/SwipeRows';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
struct SettingsDestinationRow {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param trailingValue: string = '';
  @Param leadingSymbol: Resource = $r('sys.symbol.gearshape');
  @Param leadingImage: Resource | null = null;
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
        leadingImage: this.leadingImage,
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
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param showDevicesAndWorkspaces: boolean = true;
  @Param inSplitPane: boolean = false;
  @Param navDepth: number = 0;
  @Param activeSettingsRoute: string = '';
  @Param refreshing: boolean = false;
  @Param sectionGap: number = AppSpacing.LG;
  @Event onSelectRoute: (route: string) => void = () => {};

  @Local private tailscaleSnap: TailscaleStateSnapshot = createInitialTailscaleSnapshot();
  @Local private codeHostRev: number = 0;
  private unsubscribeTailscale: (() => void) | null = null;
  private unsubscribeCodeHost: (() => void) | null = null;

  aboutToAppear(): void {
    this.tailscaleSnap = embeddedTailscaleService.getSnapshot();
    this.codeHostRev = codeHostStore.rev;
    this.unsubscribeTailscale = embeddedTailscaleService.onStateChange((next: TailscaleStateSnapshot) => {
      this.tailscaleSnap = next;
    });
    this.unsubscribeCodeHost = codeHostStore.subscribe(() => {
      this.codeHostRev = codeHostStore.rev;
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
    if (this.unsubscribeCodeHost) {
      this.unsubscribeCodeHost();
      this.unsubscribeCodeHost = null;
    }
  }

  private codeHostTrailingText(): string {
    const _rev = this.codeHostRev;
    void _rev;
    if (!codeHostStore.isConfigured()) {
      return t('codehost.notConfigured');
    }
    const label = codeHostStore.isReadOnlyMode()
      ? `gh @${codeHostStore.config.ghHostLabel || codeHostStore.config.ghHostId}`
      : `@${codeHostStore.config.username}`;
    const repoCount = codeHostStore.config.watchedRepos.length;
    if (repoCount > 0) {
      return `${label} · ${t('codehost.reposCount', buildI18nParams('count', repoCount))}`;
    }
    return label;
  }

  @Computed
  get totalHostCount(): number {
    const _rev = this.shell.rev;
    void _rev;
    return this.shell.totalHostCount();
  }

  @Computed
  get totalConnectedCount(): number {
    const _rev = this.shell.rev;
    void _rev;
    return this.shell.totalOnlineHostCount();
  }

  private isRouteSelected(route: string): boolean {
    return this.inSplitPane && this.navDepth > 0 && this.activeSettingsRoute === route;
  }

  private hostsPreviewLine(): string {
    const _rev = this.shell.rev;
    void _rev;
    const allHosts = this.shell.listAllHosts();
    const allNames: string[] = [];
    for (let i = 0; i < allHosts.length; i++) {
      allNames.push(allHosts[i].name);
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
    const _rev = this.shell.rev;
    void _rev;
    const plugins = this.shell.listEnabledPlugins();
    let configured = 0;
    for (let i = 0; i < plugins.length; i++) {
      if (plugins[i].getHostStats().hostCount > 0) {
        configured += 1;
      }
    }
    return `${configured}/${plugins.length}`;
  }

  private orcaTrailingText(): string {
    if (this.shell.settingsState.defaultAgentView === 'chat') {
      return t('settings.harmony.defaultAgentView.chatUi');
    }
    return t('settings.harmony.defaultAgentView.tui');
  }

  private tailscaleStatusDotColor(): Resource {
    if (isDemoModeEffective(this.shell.demoModeEnabled) || this.tailscaleSnap.state === 'running') {
      return $r('app.color.orca_done');
    }
    if (this.tailscaleSnap.state === 'starting' || this.tailscaleSnap.state === 'needs-login') {
      return $r('app.color.orca_working');
    }
    return $r('app.color.orca_muted');
  }

  private tailscaleTrailingText(): string {
    if (isDemoModeEffective(this.shell.demoModeEnabled)) {
      return '100.64.•••.•••';
    }
    if (this.tailscaleSnap.state === 'running') {
      return this.shell.displayIp(this.tailscaleSnap.selfIp) || t('settings.harmony.menu.tailscaleConnected');
    }
    if (this.tailscaleSnap.state === 'starting' || this.tailscaleSnap.state === 'needs-login') {
      return tailscaleStatusLabel(this.tailscaleSnap.state, this.shell.language);
    }
    return t('settings.harmony.menu.tailscaleNotConnected');
  }

  private tailscaleSubtitleText(): string {
    if (isDemoModeEffective(this.shell.demoModeEnabled)) {
      return 'demo-tailnet.ts.net';
    }
    if (this.tailscaleSnap.state === 'running' && this.tailscaleSnap.tailnetName) {
      return this.shell.displayTailnet(this.tailscaleSnap.tailnetName);
    }
    return '';
  }

  private appearanceTrailingText(): string {
    const themeLabel = this.shell.themeName(this.shell.themeIndex);
    const fontPref = this.shell.settingsState.fontScalePreference;
    if (fontPref === 'system') {
      return themeLabel;
    }
    const pct = Math.round(this.shell.settingsState.effectiveFontScale() * 100);
    return `${themeLabel} · ${pct}%`;
  }

  build() {
    Column({ space: this.sectionGap }) {
      AppSettingsSection({ title: t('settings.harmony.menu.hostsAndProtocols') }) {
        SettingsDestinationRow({
          title: t('hosts.tab.myDevices'),
          subtitle: this.hostsPreviewLine(),
          trailingValue: this.totalHostCount > 0
            ? `${this.totalConnectedCount}/${this.totalHostCount} · ${this.deviceStatusLabel()}`
            : t('hosts.devices.noPaired'),
          trailingDotColor: this.totalHostCount > 0 ? this.deviceStatusDotColor() : null,
          leadingSymbol: $r('sys.symbol.computer_host_fill'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'tinted',
          selected: this.isRouteSelected(ROUTE_SETTINGS_DEVICES),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_DEVICES)
        })
        AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsDestinationRow({
          title: t('settings.menuItems.terminal'),
          subtitle: t('settings.harmony.menu.terminalSubtitle'),
          trailingValue: `${this.shell.terminalFont}pt`,
          leadingSymbol: AppIcons.TUI,
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'tinted',
          selected: this.isRouteSelected(ROUTE_SETTINGS_TERMINAL),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_TERMINAL)
        })
        AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsDestinationRow({
          title: t('settings.harmony.menu.protocolsTitle'),
          subtitle: t('settings.harmony.menu.protocolsSubtitle'),
          trailingValue: this.protocolsTrailingText(),
          leadingSymbol: $r('sys.symbol.key_shield_fill'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'tinted',
          selected: this.isRouteSelected(ROUTE_SETTINGS_PROTOCOLS),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_PROTOCOLS)
        })
        AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsDestinationRow({
          title: 'Tailscale',
          subtitle: this.tailscaleSubtitleText(),
          trailingValue: this.tailscaleTrailingText(),
          trailingDotColor: this.tailscaleStatusDotColor(),
          leadingImage: TAILSCALE_ICON_IMAGE,
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'tinted',
          selected: this.isRouteSelected(ROUTE_SETTINGS_TAILSCALE),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_TAILSCALE)
        })
        AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsDestinationRow({
          title: t('codehost.settingsTitle'),
          subtitle: t('codehost.tabPrs') + ' / ' + t('codehost.tabIssues'),
          trailingValue: this.codeHostTrailingText(),
          leadingSymbol: $r('sys.symbol.link'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'tinted',
          selected: this.isRouteSelected(ROUTE_CODE_HOST) || this.isRouteSelected(ROUTE_SETTINGS_CODE_HOST),
          onTap: () => this.onSelectRoute(codeHostStore.isConfigured() ? ROUTE_CODE_HOST : ROUTE_SETTINGS_CODE_HOST)
        })
      }

      AppSettingsSection({ title: t('settings.harmony.menu.general') }) {
        SettingsDestinationRow({
          title: t('settings.menuItems.appearance'),
          trailingValue: this.appearanceTrailingText(),
          leadingSymbol: $r('sys.symbol.paintpalette_fill'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'tinted',
          selected: this.isRouteSelected(ROUTE_SETTINGS_APPEARANCE),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_APPEARANCE)
        })
        AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsDestinationRow({
          title: t('settings.harmony.menu.notificationsTitle'),
          trailingValue: this.shell.notificationsEnabled
            ? t('settings.harmony.menu.on')
            : t('settings.harmony.menu.off'),
          leadingSymbol: $r('sys.symbol.bell_fill'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'tinted',
          selected: this.isRouteSelected(ROUTE_SETTINGS_NOTIFICATIONS),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_NOTIFICATIONS)
        })
        AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsDestinationRow({
          title: t('settings.harmony.menu.securityTitle'),
          trailingValue: this.shell.biometricGuardEnabled
            ? t('settings.harmony.menu.on')
            : t('settings.harmony.menu.off'),
          leadingSymbol: $r('sys.symbol.checkmark_shield_fill'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'tinted',
          selected: this.isRouteSelected(ROUTE_SETTINGS_SECURITY),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_SECURITY)
        })
      }

      AppSettingsSection({ title: t('settings.harmony.menu.backendSpecific') }) {
        SettingsDestinationRow({
          title: t('settings.harmony.menu.orcaDesktopTitle'),
          subtitle: t('settings.harmony.menu.orcaDesktopSubtitle'),
          trailingValue: this.orcaTrailingText(),
          leadingSymbol: $r('sys.symbol.square_fill_grid_2x2'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'tinted',
          selected: this.isRouteSelected(ROUTE_SETTINGS_ORCA),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_ORCA)
        })
      }

      AppSettingsSection({ title: t('settings.harmony.menu.supportAndAbout') }) {
        if (DEMO_MODE_AVAILABLE) {
          SettingsDestinationRow({
            title: t('settings.harmony.menu.demoModeTitle'),
            trailingValue: this.shell.demoModeEnabled
              ? t('settings.harmony.menu.on')
              : t('settings.harmony.menu.off'),
            leadingSymbol: $r('sys.symbol.eye_slash'),
            leadingSymbolColor: appAccent.accent,
            leadingVariant: 'tinted',
            selected: this.isRouteSelected(ROUTE_SETTINGS_DEMO_MODE),
            onTap: () => this.onSelectRoute(ROUTE_SETTINGS_DEMO_MODE)
          })
          AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        }
        SettingsDestinationRow({
          title: t('settings.harmony.menu.diagnosticsTitle'),
          leadingSymbol: $r('sys.symbol.wrench_and_screwdriver_fill'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'tinted',
          selected: this.isRouteSelected(ROUTE_SETTINGS_DIAGNOSTICS),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_DIAGNOSTICS)
        })
        AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsDestinationRow({
          title: t('settings.menuItems.about'),
          trailingValue: `v${APP_VERSION}`,
          leadingSymbol: $r('sys.symbol.info_circle_fill'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'tinted',
          selected: this.isRouteSelected(ROUTE_SETTINGS_ABOUT),
          onTap: () => this.onSelectRoute(ROUTE_SETTINGS_ABOUT)
        })
      }
    }
    .width('100%')
  }
}
