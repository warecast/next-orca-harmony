import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { AppStore } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { showToastMessage } from '../../ui/Feedback';
import {
  OrcaGroupedCard,
  OrcaIconButton,
  OrcaPrimaryButton,
  OrcaSecondaryButton
} from '../../ui/OrcaPrimitives';
import { orcaSheetOptions } from '../../ui/OrcaSheet';
import {
  OrcaIconSize,
  OrcaSpacing,
  OrcaTouch,
  contentMaxWidth,
  gridLanes,
  horizontalInset,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { EmptyStateView, PageHeaderBar } from '../../ui/StatusViews';
import { OrcaSwipeActionButton } from '../../ui/SwipeRows';
import { HostDeviceCard } from './HostDeviceCard';
import { HostNetworkSheet } from './HostNetworkSheet';
import {
  confirmRemoveHostDialog,
  copyHostEndpoint,
  countConnectedHosts,
  reconnectHostWithFeedback,
  showHostDiagnosticsDialog
} from './host-device-actions';

@Component
export struct DevicesTabView {
  store: AppStore = new AppStore();
  @Prop @Watch('syncFromStore') rev: number = 0;
  @Prop breakpoint: BreakpointType = 'sm';
  @Prop inSplitPane: boolean = false;
  onBack: () => void = () => {};
  onOpenPairSheet: () => void = () => {};

  @State private hosts: PairedHost[] = [];
  @State private connectedIds: string[] = [];
  @State private refreshing: boolean = false;
  @State private reconnectingIds: string[] = [];
  @State private networkSheetOpen: boolean = false;
  @State private networkSheetHostId: string = '';
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;

  aboutToAppear(): void {
    this.syncFromStore();
  }

  private syncFromStore(): void {
    this.hosts = this.store.hosts.slice();
    this.connectedIds = this.store.connectedIds.slice();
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
  private headerTrailing() {
    OrcaIconButton({
      symbol: $r('sys.symbol.plus'),
      iconSize: OrcaIconSize.LG,
      glass: true,
      iconColor: $r('app.color.orca_blue'),
      a11yLabel: t('hosts.tab.addDevice'),
      onTap: () => {
        this.store.kits?.haptics.impact('selection');
        this.onOpenPairSheet();
      }
    })
  }

  @Builder
  private deviceSwipeActions(host: PairedHost) {
    Row({ space: OrcaSpacing.XS }) {
      OrcaSwipeActionButton({
        symbol: $r('sys.symbol.arrow_clockwise'),
        label: t('hosts.devices.reconnect'),
        bgColor: $r('app.color.orca_blue'),
        fgColor: $r('app.color.orca_button_primary_fg'),
        a11yLabel: t('hosts.tab.reconnectDeviceA11y', buildI18nParams('name', this.store.displayHostName(host.id, host.name))),
        onTap: () => {
          void this.reconnectDevice(host);
        }
      })
      OrcaSwipeActionButton({
        symbol: $r('sys.symbol.gearshape'),
        label: t('hosts.tab.network'),
        bgColor: $r('app.color.orca_button_secondary_bg'),
        fgColor: $r('app.color.orca_button_secondary_fg'),
        a11yLabel: t('hosts.tab.networkSettingsA11y', buildI18nParams('name', this.store.displayHostName(host.id, host.name))),
        onTap: () => this.openNetworkSettings(host)
      })
    }
    .height('100%')
    .padding({ left: OrcaSpacing.SM })
  }

  @Builder
  private summaryHeader() {
    Column() {
      Column() {
        this.summaryCard()
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ top: OrcaSpacing.SM, bottom: OrcaSpacing.MD })
  }

  @Builder
  private summaryCard() {
    OrcaGroupedCard({ cardPadding: OrcaSpacing.LG }) {
      Column({ space: OrcaSpacing.MD }) {
        Row({ space: OrcaSpacing.MD }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.computer'))
              .fontSize(OrcaIconSize.XXL)
              .fontColor([this.connectedCount() > 0 ? $r('app.color.orca_blue') : $r('app.color.orca_muted')])
          }
          .width(44)
          .height(44)
          .borderRadius(14)
          .backgroundColor($r('app.color.orca_accent'))

          Column({ space: OrcaSpacing.XXS }) {
            Text(
              this.hosts.length === 0
                ? t('hosts.devices.noPaired')
                : t('hosts.tab.connectedProgress', buildI18nParams('connected', this.connectedCount(), 'total', this.hosts.length))
            )
              .fontSize($r('app.float.orca_navtitle_size'))
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.orca_foreground'))
            Text(t('hosts.tab.subtitle'))
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_muted'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')

        Row({ space: 10 }) {
          Column() {
            OrcaSecondaryButton({
              label: this.refreshing
                ? t('hosts.tab.refreshing')
                : t('hosts.tab.refreshAll'),
              leadingSymbol: $r('sys.symbol.arrow_clockwise'),
              buttonHeight: OrcaTouch.COMPACT_CHIP,
              isEnabled: !this.refreshing && this.hosts.length > 0,
              onTap: () => {
                void this.handleRefreshAll();
              }
            })
          }
          .layoutWeight(1)

          Column() {
            OrcaPrimaryButton({
              label: t('hosts.tab.addDevice'),
              leadingSymbol: $r('sys.symbol.plus'),
              buttonHeight: OrcaTouch.COMPACT_CHIP,
              onTap: () => {
                this.onOpenPairSheet();
              }
            })
          }
          .layoutWeight(1)
        }
        .width('100%')
      }
      .width('100%')
    }
  }

  build() {
    Column({ space: 0 }) {
      PageHeaderBar({
        title: t('hosts.tab.myDevices'),
        subtitle: this.hosts.length > 0
          ? t('hosts.tab.connectedProgress', buildI18nParams('connected', this.connectedCount(), 'total', this.hosts.length))
          : '',
        showBack: true,
        backA11y: t('common.back'),
        onBack: () => this.onBack(),
        trailing: () => {
          this.headerTrailing();
        }
      })

      if (this.hosts.length === 0) {
        Column() {
          EmptyStateView({
            icon: $r('app.media.orca_laptop'),
            title: t('hosts.tab.noPairedDevices'),
            subtitle: t('home.emptyState.openSettingsMobile'),
            actionLabel: t('hosts.tab.addDevice'),
            actionSymbol: $r('sys.symbol.plus'),
            onAction: () => {
              this.onOpenPairSheet();
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({
          left: horizontalInset(this.breakpoint),
          right: horizontalInset(this.breakpoint),
          bottom: safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.XL)
        })
      } else {
        Refresh({ refreshing: $$this.refreshing }) {
          List({ space: OrcaSpacing.MD }) {
            ListItemGroup({ header: this.summaryHeader(), space: OrcaSpacing.MD }) {
              ForEach(this.hosts, (host: PairedHost) => {
                ListItem() {
                  Column() {
                    HostDeviceCard({
                      store: this.store,
                      host: host,
                      summary: this.store.hostSummary(host),
                      reconnecting: this.isHostReconnecting(host.id),
                      embedded: false,
                      showCopyAction: true,
                      useLongPressActionSheet: false,
                      onOpenNetwork: () => this.openNetworkSettings(host),
                      onReconnect: () => void this.reconnectDevice(host),
                      onOpenManage: () => this.openManageHost(host),
                      onDisconnect: () => this.disconnectDevice(host),
                      onDiagnostics: () => showHostDiagnosticsDialog(this.store, host, this.store.hostSummary(host), this.getUIContext()),
                      onRemove: () => confirmRemoveHostDialog(this.store, host, this.getUIContext(), () => this.syncFromStore()),
                      onCopyEndpoint: () => copyHostEndpoint(this.store, host, this.getUIContext())
                    })
                  }
                  .width('100%')
                  .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
                }
                .width('100%')
                .swipeAction({
                  end: {
                    builder: () => {
                      this.deviceSwipeActions(host);
                    }
                  },
                  edgeEffect: SwipeEdgeEffect.Spring
                })
              }, (host: PairedHost) => `device:${host.id}:${host.endpoint}:${host.vpnEndpoint ?? ''}:${host.connectionPreference ?? 'auto'}:${this.connectedIds.includes(host.id) ? 1 : 0}:${this.reconnectingIds.includes(host.id) ? 1 : 0}:${this.store.demoModeEnabled ? 1 : 0}:${this.store.demoSessionFilter}`)
            }
          }
          .lanes(gridLanes(this.breakpoint, this.inSplitPane), OrcaSpacing.MD)
          .alignListItem(ListItemAlign.Center)
          .cachedCount(6)
          .chainAnimation(true)
          .width('100%')
          .height('100%')
          .padding({
            left: horizontalInset(this.breakpoint),
            right: horizontalInset(this.breakpoint),
            bottom: safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.XL)
          })
          .scrollBar(BarState.Auto)
          .scrollBarWidth(3)
          .fadingEdge(true)
          .edgeEffect(EdgeEffect.Spring)
        }
        .layoutWeight(1)
        .width('100%')
        .onRefreshing(() => void this.handleRefreshAll())
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
    .bindSheet($$this.networkSheetOpen, this.networkSheetBuilder(), orcaSheetOptions(this.breakpoint, SheetSize.LARGE))
  }
}
