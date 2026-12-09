import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { AppStore, HostSummary, connectionStateLabel } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { ActionSheetOption, showAlertMessage, showConfirmDialog, showNativeActionSheet } from '../../ui/Feedback';
import { OrcaIconButton, OrcaSecondaryButton, OrcaStatusPill } from '../../ui/OrcaPrimitives';
import { OrcaIconSize, OrcaRadius, OrcaShadow, OrcaSpacing, OrcaTouch, safeBottomInset } from '../../ui/OrcaTheme';
import { StatusDot } from '../../ui/StatusViews';

@Component
export struct DeviceSidebar {
  store: AppStore = new AppStore();
  @Watch('syncFromStore') @Prop rev: number = 0;
  @Prop breakpoint: BreakpointType = 'sm';
  onOpenPair: () => void = () => {};
  onScanPair: () => void = () => {};
  onOpenHost: (host: PairedHost) => void = () => {};

  @State private hosts: PairedHost[] = [];
  @State private catalogHost: string = '';
  @State private onlineCount: number = 0;
  @State private totalNeedsYou: number = 0;
  @StorageProp('statusBarHeightVp') private statusBarHeightVp: number = 0;
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;

  aboutToAppear(): void {
    this.syncFromStore();
  }

  private syncFromStore(): void {
    this.hosts = this.store.hosts.slice();
    this.catalogHost = this.store.catalogHost;
    this.onlineCount = this.store.onlineDeviceCount();
    this.totalNeedsYou = this.store.totalNeedsYouCount();
  }

  private closeOverlayIfNeeded(): void {
    this.store.setDeviceSidebarOpen(false);
  }

  private selectDeviceAndMaybeClose(hostId: string): void {
    this.store.kits?.haptics.impact('selection');
    this.store.selectDevice(hostId);
    this.closeOverlayIfNeeded();
  }

  private openAddDeviceSheet(): void {
    this.store.kits?.haptics.impact('light');
    const options: ActionSheetOption[] = [
      {
        title: t('app.pairScan.scanCode'),
        action: () => {
          this.closeOverlayIfNeeded();
          this.onScanPair();
        }
      },
      {
        title: t('app.pairScan.pasteCode'),
        action: () => {
          this.closeOverlayIfNeeded();
          this.onOpenPair();
        }
      }
    ];
    showNativeActionSheet(
      t('home.sidebar.addNewDevice'),
      t('home.sidebar.addDeviceSubtitle'),
      options,
      t('common.cancel'),
      this.getUIContext()
    );
  }

  private confirmRemoveHost(host: PairedHost): void {
    const displayName = this.store.displayHostName(host.id, host.name);
    showConfirmDialog({
      title: t('home.screen.removeComputerTitle'),
      message: `${t('home.screen.removeComputerTitle')} · ${displayName}`,
      confirmLabel: t('common.remove'),
      cancelLabel: t('common.cancel'),
      destructive: true,
      onConfirm: () => {
        void this.store.removeHost(host);
      }
    }, this.getUIContext());
  }

  private showHostDiagnostics(host: PairedHost, summary: HostSummary): void {
    const stateText = connectionStateLabel(summary.state, this.store.language);
    const capsCount = this.store.service?.capabilities.get(host.id)?.length ?? 0;
    const lines: string[] = [
      `${t('home.sidebar.host')}: ${this.store.displayHostName(host.id, host.name)}`,
      `${t('home.sidebar.endpoint')}: ${summary.machineLine}`,
      `${t('home.sidebar.status')}: ${stateText}`,
      `${t('home.sidebar.workspaces')}: ${summary.worktreeSummary}`,
      `${t('home.sidebar.needsYou')}: ${summary.needsYouCount}`,
      `${t('home.sidebar.capabilities')}: ${capsCount}`
    ];
    showAlertMessage(
      t('home.sidebar.diagnosticsTitle'),
      lines.join('\n'),
      t('home.harmony.done'),
      this.getUIContext()
    );
  }

  private showHostActionSheet(host: PairedHost): void {
    const summary: HostSummary = this.store.hostSummary(host);
    this.store.kits?.haptics.impact('medium');
    const options: ActionSheetOption[] = [
      {
        title: t('home.sidebar.openDetails'),
        action: () => {
          this.closeOverlayIfNeeded();
          this.onOpenHost(host);
        }
      },
      {
        title: t('home.sidebar.reconnect'),
        action: () => {
          this.store.kits?.haptics.impact('light');
          void this.store.reconnectHost(host.id);
        }
      }
    ];
    if (summary.connected) {
      options.push({
        title: t('home.sidebar.disconnect'),
        action: () => {
          this.store.kits?.haptics.impact('light');
          this.store.disconnectHost(host.id);
        }
      });
    }
    options.push({
      title: t('home.sidebar.diagnostics'),
      action: () => this.showHostDiagnostics(host, summary)
    });
    options.push({
      title: t('home.screen.removeComputerTitle'),
      action: () => this.confirmRemoveHost(host)
    });
    const statusLine = `${connectionStateLabel(summary.state, this.store.language)} · ${summary.machineLine}`;
    showNativeActionSheet(
      this.store.displayHostName(host.id, host.name),
      statusLine,
      options,
      t('common.cancel'),
      this.getUIContext()
    );
  }

  build() {
    Column() {
      // Header: "Devices" + online count
      Row({ space: OrcaSpacing.SM }) {
        Column({ space: OrcaSpacing.XXS }) {
          Text(t('home.sidebar.devices'))
            .fontSize($r('app.float.orca_detailtitle_size'))
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.orca_foreground'))
          if (this.hosts.length > 0) {
            Text(t('home.sidebar.onlineProgress', buildI18nParams('online', this.onlineCount, 'total', this.hosts.length)))
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_muted'))
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        OrcaIconButton({
          symbol: $r('sys.symbol.xmark'),
          iconSize: OrcaIconSize.MD,
          a11yLabel: t('home.sidebar.closeSidebar'),
          onTap: () => this.store.setDeviceSidebarOpen(false)
        })
      }
      .width('100%')
      .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.MD, top: this.statusBarHeightVp + OrcaSpacing.SM, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      // "Show All Devices" row
      Column() {
        Row({ space: 10 }) {
          Stack({ alignContent: Alignment.Center }) {
            Image($r('app.media.orca_desktop'))
              .width(OrcaIconSize.MD)
              .height(OrcaIconSize.MD)
              .opacity(this.catalogHost === '' ? 1 : 0.72)
          }
          .width(28)
          .height(28)
          .borderRadius(14)
          .backgroundColor(this.catalogHost === '' ? $r('app.color.orca_card') : $r('app.color.orca_accent'))

          Text(t('home.sidebar.allDevices'))
            .fontSize($r('app.float.orca_code_size'))
            .fontWeight(this.catalogHost === '' ? FontWeight.Bold : FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (this.totalNeedsYou > 0) {
            OrcaStatusPill({
              label: String(this.totalNeedsYou),
              tone: 'question',
              solid: true
            })
          }
        }
        .width('100%')
        .constraintSize({ minHeight: OrcaTouch.MIN_TARGET })
        .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.SM, bottom: OrcaSpacing.SM })
        .borderRadius(OrcaRadius.SURFACE)
        .backgroundColor(this.catalogHost === '' ? $r('app.color.orca_selected') : Color.Transparent)
        .border({
          width: this.catalogHost === '' ? 0.5 : 0,
          color: $r('app.color.orca_border')
        })
        .stateStyles({
          normal: { .backgroundColor(this.catalogHost === '' ? $r('app.color.orca_selected') : Color.Transparent) },
          pressed: { .backgroundColor($r('app.color.orca_pressed')) }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .hoverEffect(HoverEffect.Highlight)
        .accessibilityGroup(true)
        .accessibilityText(t('home.sidebar.allDevices'))
        .onClick(() => this.selectDeviceAndMaybeClose(''))
      }
      .width('100%')
      .padding({ left: 10, right: 10, bottom: OrcaSpacing.SM })

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)
        .margin({ left: 14, right: 14, bottom: OrcaSpacing.XSM })

      // Paired Hosts List
      List({ space: OrcaSpacing.XS }) {
        if (this.hosts.length === 0) {
          ListItem() {
            Text(t('home.sidebar.noPairedDevices'))
              .fontSize($r('app.float.orca_footnote_size'))
              .fontColor($r('app.color.orca_muted'))
              .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.LGX })
              .width('100%')
          }
        } else {
          ForEach(this.hosts, (host: PairedHost) => {
            ListItem() {
              Row({ space: 10 }) {
                Stack({ alignContent: Alignment.Center }) {
                  StatusDot({
                    state: this.store.hostSummary(host).connected
                      ? 'connected'
                      : (this.store.hostSummary(host).state === 'auth-failed' ? 'auth-failed' : 'inactive'),
                    dotSize: 8
                  })
                }
                .width(18)
                .height(20)

                Column({ space: OrcaSpacing.XXS }) {
                  Text(this.store.displayHostName(host.id, host.name))
                    .fontSize($r('app.float.orca_code_size'))
                    .fontWeight(this.catalogHost === host.id ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(
                    this.store.hostSummary(host).connected
                      ? this.store.hostSummary(host).worktreeSummary
                      : connectionStateLabel(this.store.hostSummary(host).state, this.store.language)
                  )
                    .fontSize($r('app.float.orca_badge_size'))
                    .fontColor($r('app.color.orca_muted'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                if (this.store.hostNeedsYouCount(host.id) > 0) {
                  OrcaStatusPill({
                    label: String(this.store.hostNeedsYouCount(host.id)),
                    tone: 'question',
                    solid: true
                  })
                }
              }
              .width('100%')
              .constraintSize({ minHeight: 54 })
              .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.SM, bottom: OrcaSpacing.SM })
              .borderRadius(OrcaRadius.SURFACE)
              .backgroundColor(this.catalogHost === host.id ? $r('app.color.orca_selected') : Color.Transparent)
              .border({
                width: this.catalogHost === host.id ? 0.5 : 0,
                color: $r('app.color.orca_border')
              })
              .stateStyles({
                normal: { .backgroundColor(this.catalogHost === host.id ? $r('app.color.orca_selected') : Color.Transparent) },
                pressed: { .backgroundColor($r('app.color.orca_pressed')) }
              })
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .hoverEffect(HoverEffect.Highlight)
              .accessibilityGroup(true)
              .accessibilityText(this.store.displayHostName(host.id, host.name))
              .onClick(() => this.selectDeviceAndMaybeClose(host.id))
              .gesture(
                LongPressGesture({ repeat: false, duration: 420 })
                  .onAction(() => this.showHostActionSheet(host))
              )
            }
            .padding({ left: 10, right: 10 })
          }, (host: PairedHost) => `sidebar-host:${host.id}:${this.catalogHost}:${this.store.hostSummary(host).connected ? 1 : 0}:${this.store.hostSummary(host).state}:${this.store.hostSummary(host).worktreeSummary}:${this.store.hostNeedsYouCount(host.id)}:${this.store.demoModeEnabled ? 1 : 0}:${this.store.demoSessionFilter}`)
        }
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Auto)
      .scrollBarWidth(3)
      .edgeEffect(EdgeEffect.Spring)

      // Bottom-pinned "Add New Device" action
      Column({ space: 10 }) {
        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)
        OrcaSecondaryButton({
          label: t('home.sidebar.addNewDevice'),
          leadingSymbol: $r('sys.symbol.plus'),
          onTap: () => this.openAddDeviceSheet()
        })
      }
      .width('100%')
      .padding({
        left: OrcaSpacing.MD,
        right: OrcaSpacing.MD,
        bottom: safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.MD)
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_panel'))
    .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
    .border({ width: { right: 0.5 }, color: $r('app.color.orca_floating_border') })
    .shadow(OrcaShadow.FLOATING)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
