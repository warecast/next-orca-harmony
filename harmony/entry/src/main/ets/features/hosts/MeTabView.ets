import { t } from '../../i18n/harmony-i18n';
import {
  BreakpointType,
  ROUTE_SETTINGS_ABOUT,
  ROUTE_SETTINGS_APPEARANCE,
  ROUTE_SETTINGS_DEMO_MODE,
  ROUTE_SETTINGS_DIAGNOSTICS,
  ROUTE_SETTINGS_NOTIFICATIONS,
  ROUTE_SETTINGS_SECURITY,
  ROUTE_SETTINGS_TAILSCALE,
  ROUTE_SETTINGS_TERMINAL
} from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { AppStore } from '../../state/AppStore';
import { embeddedTailscaleService } from '../../tailscale/embedded-tailscale-service';
import {
  createInitialTailscaleSnapshot,
  TailscaleStateSnapshot,
  tailscaleStatusLabel
} from '../../tailscale/tailscale-types';
import { showToastMessage } from '../../ui/Feedback';
import { OrcaIcons } from '../../ui/OrcaIcons';
import { OrcaGroupedCard } from '../../ui/OrcaPrimitives';
import { orcaSheetOptions } from '../../ui/OrcaSheet';
import {
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTouch,
  OrcaTypography,
  contentMaxWidth,
  floatingTabBottomClearance,
  horizontalInset
} from '../../ui/OrcaTheme';
import { SettingsRowItem } from '../../ui/SwipeRows';
import { HostDeviceCard } from './HostDeviceCard';
import { HostNetworkSheet } from './HostNetworkSheet';
import {
  confirmRemoveHostDialog,
  countConnectedHosts,
  filterHostsByQuery,
  reconnectHostWithFeedback,
  showHostActionSheetMenu,
  showHostDiagnosticsDialog
} from './host-device-actions';

@Component
export struct MeTabView {
  store: AppStore = new AppStore();
  @Prop @Watch('syncFromStore') rev: number = 0;
  @Prop breakpoint: BreakpointType = 'sm';
  onOpenPairSheet: () => void = () => {};

  @State private hosts: PairedHost[] = [];
  @State private connectedIds: string[] = [];
  @State private searchQuery: string = '';
  @State private refreshing: boolean = false;
  @State private reconnectingIds: string[] = [];
  @State private networkSheetOpen: boolean = false;
  @State private networkSheetHostId: string = '';
  @State private tailscaleSnap: TailscaleStateSnapshot = createInitialTailscaleSnapshot();
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;

  private unsubscribeTailscale: (() => void) | null = null;

  aboutToAppear(): void {
    this.syncFromStore();
    this.tailscaleSnap = embeddedTailscaleService.getSnapshot();
    this.unsubscribeTailscale = embeddedTailscaleService.onStateChange((next: TailscaleStateSnapshot) => {
      this.tailscaleSnap = next;
    });
  }

  aboutToDisappear(): void {
    if (this.unsubscribeTailscale) {
      this.unsubscribeTailscale();
      this.unsubscribeTailscale = null;
    }
  }

  private tailscaleTrailingText(): string {
    if (this.tailscaleSnap.state === 'running') {
      return this.store.displayIp(this.tailscaleSnap.selfIp) || t('settings.harmony.menu.tailscaleConnected');
    }
    if (this.tailscaleSnap.state === 'starting' || this.tailscaleSnap.state === 'needs-login') {
      return tailscaleStatusLabel(this.tailscaleSnap.state, this.store.language);
    }
    return t('settings.harmony.menu.tailscaleNotConnected');
  }

  private tailscaleSubtitleText(): string {
    if (this.tailscaleSnap.state === 'running' && this.tailscaleSnap.tailnetName) {
      return this.store.displayTailnet(this.tailscaleSnap.tailnetName);
    }
    return t('settings.harmony.menu.tailscaleSubtitle');
  }

  private demoModeTrailingText(): string {
    if (!this.store.demoModeEnabled) {
      return t('settings.harmony.menu.off');
    }
    return this.store.demoSessionFilter
      ? `${t('settings.harmony.menu.on')} · ${this.store.demoSessionFilter}`
      : t('settings.harmony.menu.on');
  }

  private syncFromStore(): void {
    this.hosts = this.store.hosts.slice();
    this.connectedIds = this.store.connectedIds.slice();
    this.searchQuery = this.store.getSearchQueryForTab(4);
  }

  private filteredHosts(): PairedHost[] {
    return filterHostsByQuery(this.store, this.hosts, this.searchQuery);
  }

  private connectedCount(): number {
    return countConnectedHosts(this.hosts, this.connectedIds);
  }

  private isHostReconnecting(hostId: string): boolean {
    return this.reconnectingIds.includes(hostId);
  }

  private openNetworkSettings(host: PairedHost): void {
    this.store.kits?.haptics.impact('selection');
    this.networkSheetHostId = host.id;
    this.networkSheetOpen = true;
  }

  private openManageHost(host: PairedHost): void {
    this.store.kits?.haptics.impact('selection');
    void this.store.openHost(host);
    this.store.openRoute({ kind: 'host', hostId: host.id });
  }

  private openSettingsRoute(route: string): void {
    this.store.kits?.haptics.impact('selection');
    this.store.openRoute({ kind: 'settings', route: route });
  }

  private async handleRefreshAll(): Promise<void> {
    if (this.refreshing) {
      return;
    }
    this.refreshing = true;
    try {
      await this.store.refreshAllHosts();
      this.syncFromStore();
      if (!this.store.demoModeEnabled) {
        showToastMessage(
          t('hosts.tab.refreshed'),
          1800,
          this.getUIContext()
        );
      }
    } finally {
      this.refreshing = false;
    }
  }

  private async reconnectDevice(host: PairedHost): Promise<void> {
    if (this.isHostReconnecting(host.id)) {
      return;
    }
    this.store.kits?.haptics.impact('light');
    this.reconnectingIds = this.reconnectingIds.concat(host.id);
    try {
      await reconnectHostWithFeedback(this.store, host, this.getUIContext(), () => {
        this.syncFromStore();
      });
    } finally {
      this.reconnectingIds = this.reconnectingIds.filter((id: string) => id !== host.id);
    }
  }

  private disconnectDevice(host: PairedHost): void {
    this.store.kits?.haptics.impact('light');
    this.store.disconnectHost(host.id);
    this.syncFromStore();
  }

  private openHostActionSheet(host: PairedHost): void {
    const uiContext = this.getUIContext();
    showHostActionSheetMenu(this.store, host, uiContext, {
      onOpenNetwork: () => this.openNetworkSettings(host),
      onReconnect: () => void this.reconnectDevice(host),
      onOpenManage: () => this.openManageHost(host),
      onDisconnect: () => this.disconnectDevice(host),
      onDiagnostics: () => showHostDiagnosticsDialog(this.store, host, this.store.hostSummary(host), uiContext),
      onRemove: () => confirmRemoveHostDialog(this.store, host, uiContext, () => this.syncFromStore())
    });
  }

  @Builder
  private networkSheetBuilder() {
    HostNetworkSheet({
      store: this.store,
      rev: this.rev,
      hostId: this.networkSheetHostId,
      onClose: () => {
        this.networkSheetOpen = false;
      }
    })
  }

  @Builder
  private devicesSection() {
    Column() {
      Row({ space: OrcaSpacing.SM }) {
        Text(t('hosts.tab.myDevices'))
          .fontSize($r('app.float.orca_sectionheader_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_muted'))
        if (this.hosts.length > 0) {
          Text(`${this.connectedCount()}/${this.hosts.length}`)
            .fontSize($r('app.float.orca_badge_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_muted'))
            .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
            .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM, top: OrcaSpacing.XXS, bottom: OrcaSpacing.XXS })
            .borderRadius(OrcaRadius.PILL)
            .backgroundColor($r('app.color.orca_accent'))
        }
        Blank()
        if (this.hosts.length > 0) {
          Button({ type: ButtonType.Capsule }) {
            Row({ space: OrcaSpacing.XS }) {
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(OrcaIconSize.XS)
                .fontColor([$r('app.color.orca_button_secondary_fg')])
              Text(this.refreshing ? t('hosts.tab.refreshingShort') : t('hosts.tab.refresh'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_button_secondary_fg'))
            }
            .alignItems(VerticalAlign.Center)
          }
          .height(30)
          .padding({ left: 10, right: 10 })
          .backgroundColor($r('app.color.orca_button_secondary_bg'))
          .responseRegion({ x: 0, y: -7, width: '100%', height: OrcaTouch.ICON_BUTTON })
          .enabled(!this.refreshing)
          .stateEffect(false)
          .stateStyles({
            normal: {
              .backgroundColor($r('app.color.orca_button_secondary_bg'))
            },
            pressed: {
              .backgroundColor($r('app.color.orca_pressed'))
            }
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => {
            this.store.kits?.haptics.impact('light');
            void this.handleRefreshAll();
          })
        }
        Button({ type: ButtonType.Capsule }) {
          Row({ space: OrcaSpacing.XS }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(OrcaIconSize.XS)
              .fontColor([$r('app.color.orca_button_primary_fg')])
            Text(t('hosts.tab.addDevice'))
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_button_primary_fg'))
          }
          .alignItems(VerticalAlign.Center)
        }
        .height(30)
        .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
        .backgroundColor($r('app.color.orca_button_primary_bg'))
        .responseRegion({ x: 0, y: -7, width: '100%', height: OrcaTouch.ICON_BUTTON })
        .stateEffect(false)
        .stateStyles({
          normal: {
            .opacity(1)
          },
          pressed: {
            .opacity(0.88)
          }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .hoverEffect(HoverEffect.Highlight)
        .onClick(() => {
          this.store.kits?.haptics.impact('selection');
          this.onOpenPairSheet();
        })
      }
      .width('100%')
      .padding({ left: OrcaSpacing.XS, right: OrcaSpacing.XS, bottom: OrcaSpacing.SM })
      .alignItems(VerticalAlign.Center)

      if (this.hosts.length === 0) {
        OrcaGroupedCard({ cardPadding: OrcaSpacing.LGX }) {
          Column({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.computer'))
              .fontSize(30)
              .fontColor([$r('app.color.orca_muted')])
            Text(t('hosts.tab.noPairedDevices'))
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
            Text(t('home.emptyState.openSettingsMobile'))
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_muted'))
              .textAlign(TextAlign.Center)
            Button(t('hosts.tab.addDevice'), { type: ButtonType.Capsule })
              .height(OrcaTouch.COMPACT_CHIP)
              .padding({ left: OrcaSpacing.LGX, right: OrcaSpacing.LGX })
              .fontSize($r('app.float.orca_buttoncompact_size'))
              .fontWeight(FontWeight.Medium)
              .backgroundColor($r('app.color.orca_button_primary_bg'))
              .fontColor($r('app.color.orca_button_primary_fg'))
              .margin({ top: OrcaSpacing.XS })
              .stateEffect(false)
              .stateStyles({
                normal: { .opacity(1) },
                pressed: { .opacity(0.88) }
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                this.store.kits?.haptics.impact('selection');
                this.onOpenPairSheet();
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
      } else if (this.filteredHosts().length === 0) {
        OrcaGroupedCard({ cardPadding: OrcaSpacing.LGX }) {
          Column({ space: OrcaSpacing.SM }) {
            Text(t('hosts.tab.noMatching'))
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
            Button(t('hosts.tab.clearSearch'), { type: ButtonType.Capsule })
              .height(36)
              .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
              .fontSize($r('app.float.orca_meta_size'))
              .backgroundColor($r('app.color.orca_button_secondary_bg'))
              .fontColor($r('app.color.orca_button_secondary_fg'))
              .responseRegion({ x: 0, y: -4, width: '100%', height: OrcaTouch.ICON_BUTTON })
              .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
              .stateEffect(false)
              .stateStyles({
                normal: { .backgroundColor($r('app.color.orca_button_secondary_bg')) },
                pressed: { .backgroundColor($r('app.color.orca_pressed')) }
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .hoverEffect(HoverEffect.Highlight)
              .onClick(() => {
                this.store.setSearchQueryForTab(4, '');
                this.syncFromStore();
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
      } else {
        OrcaGroupedCard() {
          ForEach(this.filteredHosts(), (host: PairedHost, idx: number) => {
            if (idx > 0) {
              Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
            }
            HostDeviceCard({
              store: this.store,
              host: host,
              summary: this.store.hostSummary(host),
              reconnecting: this.isHostReconnecting(host.id),
              embedded: true,
              showCopyAction: false,
              useLongPressActionSheet: true,
              onOpenNetwork: () => this.openNetworkSettings(host),
              onReconnect: () => void this.reconnectDevice(host),
              onOpenManage: () => this.openManageHost(host),
              onDisconnect: () => this.disconnectDevice(host),
              onDiagnostics: () => showHostDiagnosticsDialog(this.store, host, this.store.hostSummary(host), this.getUIContext()),
              onRemove: () => confirmRemoveHostDialog(this.store, host, this.getUIContext(), () => this.syncFromStore()),
              onLongPressActionSheet: () => this.openHostActionSheet(host)
            })
          }, (host: PairedHost) => `me-device:${host.id}:${host.endpoint}:${host.vpnEndpoint ?? ''}:${host.connectionPreference ?? 'auto'}:${this.connectedIds.includes(host.id) ? 1 : 0}:${this.reconnectingIds.includes(host.id) ? 1 : 0}:${this.store.demoModeEnabled ? 1 : 0}:${this.store.demoSessionFilter}`)
        }
      }
    }
    .width('100%')
  }

  build() {
    Column() {
      Refresh({ refreshing: $$this.refreshing }) {
        Scroll() {
          Column() {
            Column({ space: OrcaSpacing.LG }) {
              this.devicesSection()

              // Network (global Tailscale) grouped inset card
              Column() {
                Text(t('settings.harmony.menu.network'))
                  .fontSize($r('app.float.orca_sectionheader_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_muted'))
                  .width('100%')
                  .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })
                OrcaGroupedCard() {
                  SettingsRowItem({
                    title: 'Tailscale',
                    subtitle: this.tailscaleSubtitleText(),
                    trailingValue: this.tailscaleTrailingText(),
                    leadingSymbol: $r('sys.symbol.link'),
                    leadingSymbolColor: $r('app.color.orca_blue'),
                    grouped: true,
                    onTap: () => this.openSettingsRoute(ROUTE_SETTINGS_TAILSCALE)
                  })
                }
              }
              .width('100%')

              // General settings grouped inset card
              Column() {
                Text(t('settings.harmony.menu.general'))
                  .fontSize($r('app.float.orca_sectionheader_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_muted'))
                  .width('100%')
                  .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })
                OrcaGroupedCard() {
                  SettingsRowItem({
                    title: t('settings.menuItems.appearance'),
                    trailingValue: this.store.themeName(this.store.themeIndex),
                    leadingSymbol: $r('sys.symbol.paintpalette'),
                    leadingSymbolColor: $r('app.color.orca_blue'),
                    grouped: true,
                    onTap: () => this.openSettingsRoute(ROUTE_SETTINGS_APPEARANCE)
                  })
                  Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 60, right: OrcaSpacing.LG })
                  SettingsRowItem({
                    title: t('settings.harmony.menu.notificationsTitle'),
                    subtitle: t('settings.harmony.menu.notificationsSubtitle'),
                    trailingValue: this.store.notificationsEnabled
                      ? t('settings.harmony.menu.on')
                      : t('settings.harmony.menu.off'),
                    leadingSymbol: $r('sys.symbol.bell_fill'),
                    leadingSymbolColor: $r('app.color.orca_question'),
                    grouped: true,
                    onTap: () => this.openSettingsRoute(ROUTE_SETTINGS_NOTIFICATIONS)
                  })
                  Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 60, right: OrcaSpacing.LG })
                  SettingsRowItem({
                    title: t('settings.menuItems.terminal'),
                    trailingValue: `${this.store.terminalFont} pt`,
                    leadingSymbol: OrcaIcons.TUI,
                    leadingSymbolColor: $r('app.color.orca_foreground'),
                    grouped: true,
                    onTap: () => this.openSettingsRoute(ROUTE_SETTINGS_TERMINAL)
                  })
                }
              }
              .width('100%')

              // Security & Diagnostics grouped inset card
              Column() {
                Text(t('settings.harmony.menu.securityAndDiagnostics'))
                  .fontSize($r('app.float.orca_sectionheader_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_muted'))
                  .width('100%')
                  .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })
                OrcaGroupedCard() {
                  SettingsRowItem({
                    title: t('settings.harmony.menu.securityTitle'),
                    subtitle: t('settings.harmony.menu.securitySubtitle'),
                    trailingValue: this.store.biometricGuardEnabled
                      ? t('settings.harmony.menu.on')
                      : t('settings.harmony.menu.off'),
                    leadingSymbol: $r('sys.symbol.checkmark_shield_fill'),
                    leadingSymbolColor: $r('app.color.orca_done'),
                    grouped: true,
                    onTap: () => this.openSettingsRoute(ROUTE_SETTINGS_SECURITY)
                  })
                  Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 60, right: OrcaSpacing.LG })
                  SettingsRowItem({
                    title: t('settings.harmony.menu.demoModeTitle'),
                    subtitle: t('settings.harmony.menu.demoModeSubtitle'),
                    trailingValue: this.demoModeTrailingText(),
                    leadingSymbol: $r('sys.symbol.eye_slash'),
                    leadingSymbolColor: $r('app.color.orca_blue'),
                    grouped: true,
                    onTap: () => this.openSettingsRoute(ROUTE_SETTINGS_DEMO_MODE)
                  })
                  Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 60, right: OrcaSpacing.LG })
                  SettingsRowItem({
                    title: t('settings.harmony.menu.diagnosticsTitle'),
                    subtitle: t('settings.harmony.menu.diagnosticsSubtitle'),
                    leadingSymbol: $r('sys.symbol.wrench_and_screwdriver'),
                    leadingSymbolColor: $r('app.color.orca_status_purple'),
                    grouped: true,
                    onTap: () => this.openSettingsRoute(ROUTE_SETTINGS_DIAGNOSTICS)
                  })
                }
              }
              .width('100%')

              // About grouped inset card
              Column() {
                Text(t('settings.harmony.menu.about'))
                  .fontSize($r('app.float.orca_sectionheader_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_muted'))
                  .width('100%')
                  .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })
                OrcaGroupedCard() {
                  SettingsRowItem({
                    title: t('settings.menuItems.about'),
                    leadingSymbol: $r('sys.symbol.info_circle'),
                    leadingSymbolColor: $r('app.color.orca_muted'),
                    grouped: true,
                    onTap: () => this.openSettingsRoute(ROUTE_SETTINGS_ABOUT)
                  })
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
              bottom: floatingTabBottomClearance(this.navIndicatorHeightVp)
            })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
        .align(Alignment.TopStart)
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Auto)
        .scrollBarWidth(3)
        .fadingEdge(true)
        .edgeEffect(EdgeEffect.Spring)
      }
      .layoutWeight(1)
      .width('100%')
      .onRefreshing(() => void this.handleRefreshAll())
    }
    .width('100%')
    .height('100%')
    .bindSheet($$this.networkSheetOpen, this.networkSheetBuilder(), orcaSheetOptions(this.breakpoint, SheetSize.LARGE))
  }
}
