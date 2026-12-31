import { KeyCode } from '@kit.InputKit';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { OrcaBackendStore, HostSummary, connectionStateLabel } from '../../backends/orca/orca-backend-store';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { ActionSheetOption, showAlertMessage, showConfirmDialog, showNativeActionSheet } from '../../ui/Feedback';
import { AppSecondaryButton, AppStatusPill } from '../../ui/AppPrimitives';
import {
  AppIconSize,
  AppRadius,
  AppShadow,
  AppSpacing,
  AppTouch,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { UnifiedHostSummary } from '../../backends/core/backend-plugin';
import { BackendPlugin } from '../../backends/core/backend-plugin-runtime';
import { BackendKind } from '../../backends/core/backend-types';
import { ShellStore } from '../../state/ShellStore';
import { UnifiedSidebarHostRow } from './UnifiedInboxRows';
import { StatusDot } from '../../ui/StatusViews';
import { PodPilotGlassIcon } from '../../ui/PodPilotGlassIcon';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
struct SidebarHostRow {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param host: PairedHost = { id: '', name: '', endpoint: '', publicKeyB64: '', fingerprint: '' };
  @Param isSelected: boolean = false;
  @Param isFocused: boolean = false;
  @Event onSelect: () => void = () => {};
  @Event onLongPress: () => void = () => {};

  @Local private hovered: boolean = false;

  private rowBackground(): ResourceColor {
    if (this.isSelected) {
      return appAccent.selectedBg;
    }
    if (this.hovered || this.isFocused) {
      return $r('app.color.orca_pressed');
    }
    return Color.Transparent;
  }

  build() {
    Row({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        StatusDot({
          state: this.store.hostSummary(this.host).connected
            ? 'connected'
            : (this.store.hostSummary(this.host).state === 'auth-failed' ? 'auth-failed' : 'inactive'),
          dotSize: 8
        })
      }
      .width(18)
      .height(20)

      Column({ space: AppSpacing.XXS }) {
        Text(this.store.displayHostName(this.host.id, this.host.name))
          .fontSize($r('app.float.orca_code_size'))
          .fontWeight(this.isSelected ? FontWeight.Bold : FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(
          this.store.hostSummary(this.host).connected
            ? this.store.hostSummary(this.host).worktreeSummary
            : connectionStateLabel(this.store.hostSummary(this.host).state, this.store.language)
        )
          .fontSize($r('app.float.orca_badge_size'))
          .fontColor($r('app.color.orca_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.store.hostNeedsYouCount(this.host.id) > 0) {
        AppStatusPill({
          label: String(this.store.hostNeedsYouCount(this.host.id)),
          tone: 'question',
          solid: true
        })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 54 })
    .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
    .borderRadius(AppRadius.SURFACE)
    .backgroundColor(this.rowBackground())
    .border({
      width: (this.isSelected || this.isFocused) ? 0.5 : 0,
      color: $r('app.color.orca_border')
    })
    .stateStyles({
      normal: { .backgroundColor(this.rowBackground()) },
      pressed: { .backgroundColor($r('app.color.orca_pressed')) }
    })
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .hoverEffect(HoverEffect.Highlight)
    .onHover((hovered: boolean) => {
      this.hovered = hovered;
    })
    .accessibilityGroup(true)
    .accessibilityText(this.store.displayHostName(this.host.id, this.host.name))
    .onClick(() => this.onSelect())
    .gesture(
      LongPressGesture({ repeat: false, duration: 420 })
        .onAction(() => this.onLongPress())
    )
  }
}

@ComponentV2
export struct DeviceSidebar {
  @Param shell: ShellStore = new ShellStore();
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Param embedded: boolean = false;
  @Event onOpenPair: () => void = () => {};
  @Event onScanPair: () => void = () => {};
  @Event onOpenHost: (host: PairedHost) => void = () => {};
  @Event onOpenProtocolHost: (backend: BackendKind, hostId: string) => void = () => {};
  @Event onOpenProtocolPair: (backend: BackendKind) => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();
  private readonly listScroller: Scroller = new Scroller();
  @Local private allDevicesHovered: boolean = false;
  @Local private focusedIndex: number = -1;

  private closeOverlayIfNeeded(): void {
    if (!this.embedded) {
      this.store.setDeviceSidebarOpen(false);
    }
  }

  private selectDeviceAndMaybeClose(hostId: string): void {
    this.store.kits?.haptics.impact('selection');
    this.store.selectDevice(hostId);
    this.closeOverlayIfNeeded();
  }

  private handleSidebarKeyEvent(event: KeyEvent): boolean {
    if (event.type !== KeyType.Down) {
      return false;
    }
    const maxIndex = this.store.hosts.length;
    if (event.keyCode === KeyCode.KEYCODE_DPAD_DOWN) {
      this.focusedIndex = Math.min(maxIndex, this.focusedIndex + 1);
      if (this.focusedIndex > 0) {
        this.listScroller.scrollToIndex(this.focusedIndex - 1, true);
      }
      return true;
    }
    if (event.keyCode === KeyCode.KEYCODE_DPAD_UP) {
      this.focusedIndex = Math.max(0, this.focusedIndex - 1);
      if (this.focusedIndex > 0) {
        this.listScroller.scrollToIndex(this.focusedIndex - 1, true);
      }
      return true;
    }
    if (event.keyCode === KeyCode.KEYCODE_ENTER || event.keyCode === KeyCode.KEYCODE_NUMPAD_ENTER) {
      if (this.focusedIndex === 0) {
        this.selectDeviceAndMaybeClose('');
        return true;
      }
      if (this.focusedIndex > 0 && this.focusedIndex <= this.store.hosts.length) {
        this.selectDeviceAndMaybeClose(this.store.hosts[this.focusedIndex - 1].id);
        return true;
      }
    }
    return false;
  }

  private externalHosts(): UnifiedHostSummary[] {
    const _rev = this.shell.rev;
    void _rev;
    return this.shell.listAllHosts().filter((h: UnifiedHostSummary) => h.backend !== 'orca');
  }

  private externalOnlineCount(): number {
    const hosts = this.externalHosts();
    let count = 0;
    for (let i = 0; i < hosts.length; i++) {
      if (hosts[i].connected) {
        count += 1;
      }
    }
    return count;
  }

  private externalNeedsYouCount(): number {
    const hosts = this.externalHosts();
    let count = 0;
    for (let i = 0; i < hosts.length; i++) {
      count += hosts[i].needsYouCount;
    }
    return count;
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
    const plugins: BackendPlugin[] = this.shell.listEnabledPlugins();
    for (let i = 0; i < plugins.length; i++) {
      const p = plugins[i];
      if (p.descriptor.kind === 'orca' || !p.getSshPairConfig) {
        continue;
      }
      const kind = p.descriptor.kind;
      const label = kind === 'herdr'
        ? t('herdr.sidebar.addHost')
        : (kind === 'tmux'
          ? t('tmux.sidebar.addHost')
          : (kind === 'ssh'
            ? t('ssh.sidebar.addHost')
            : (kind === 'rex' ? t('rex.sidebar.addHost') : p.descriptor.displayName)));
      options.push({
        title: label,
        action: () => {
          this.closeOverlayIfNeeded();
          this.onOpenProtocolPair(kind);
        }
      });
    }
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

  private showExternalHostActionSheet(host: UnifiedHostSummary): void {
    this.store.kits?.haptics.impact('medium');
    const options: ActionSheetOption[] = [
      {
        title: t('home.sidebar.openDetails'),
        action: () => {
          this.closeOverlayIfNeeded();
          this.onOpenProtocolHost(host.backend, host.hostId);
        }
      },
      {
        title: t('home.sidebar.reconnect'),
        action: () => {
          this.store.kits?.haptics.impact('light');
          void this.shell.connectHost(host.backend, host.hostId);
        }
      },
      {
        title: t('home.screen.removeComputerTitle'),
        action: () => {
          showConfirmDialog({
            title: host.backend === 'herdr'
              ? t('herdr.host.deleteConfirmTitle')
              : (host.backend === 'tmux'
                ? t('tmux.host.removeHost')
                : (host.backend === 'rex' ? t('rex.host.removeHost') : t('ssh.host.removeHost'))),
            message: host.backend === 'herdr'
              ? t('herdr.host.deleteConfirmBody')
              : (host.backend === 'tmux'
                ? t('tmux.host.removeHostConfirm', buildI18nParams('name', host.name))
                : (host.backend === 'rex'
                  ? t('rex.host.removeHostConfirm', buildI18nParams('name', host.name))
                  : t('ssh.host.removeHostConfirm', buildI18nParams('name', host.name)))),
            confirmLabel: t('common.remove'),
            cancelLabel: t('common.cancel'),
            destructive: true,
            onConfirm: () => {
              void this.shell.removeHost(host.backend, host.hostId);
            }
          }, this.getUIContext());
        }
      }
    ];
    showNativeActionSheet(
      host.name,
      `${host.backend.toUpperCase()} · ${host.endpoint}`,
      options,
      t('common.cancel'),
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
      // Header: collapse toggle (overlay) + "Devices" + online count
      Column() {
        Row({ space: AppSpacing.SM }) {
          if (!this.embedded) {
            Blank()
              .width(AppTouch.ICON_BUTTON)
              .height(AppTouch.ICON_BUTTON)
          }

          Column({ space: AppSpacing.XXS }) {
            Text(t('home.sidebar.devices'))
              .fontSize($r('app.float.orca_detailtitle_size'))
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.orca_foreground'))
            if (this.store.hosts.length > 0 || this.externalHosts().length > 0) {
              Text(
                t(
                  'home.sidebar.onlineProgress',
                  buildI18nParams(
                    'online',
                    this.store.onlineDeviceCount() + this.externalOnlineCount(),
                    'total',
                    this.store.hosts.length + this.externalHosts().length
                  )
                )
              )
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
            }
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .height(56)
        .alignItems(VerticalAlign.Center)
        .padding({
          left: (!this.embedded ? AppSpacing.MD : AppSpacing.LG) + this.metrics.cutoutLeftVp,
          right: AppSpacing.MD
        })
      }
      .width('100%')
      .padding({ top: this.metrics.statusBarHeightVp })

      // "Show All Devices" row
      Column() {
        Row({ space: 10 }) {
          PodPilotGlassIcon({
            symbol: $r('sys.symbol.desktop'),
            badgeSize: 30,
            glyphSize: AppIconSize.MD,
            variant: this.store.catalogHost === '' ? 'vivid' : 'muted'
          })

          Text(t('home.sidebar.allDevices'))
            .fontSize($r('app.float.orca_code_size'))
            .fontWeight(this.store.catalogHost === '' ? FontWeight.Bold : FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (this.store.totalNeedsYouCount() + this.externalNeedsYouCount() > 0) {
            AppStatusPill({
              label: String(this.store.totalNeedsYouCount() + this.externalNeedsYouCount()),
              tone: 'question',
              solid: true
            })
          }
        }
        .width('100%')
        .constraintSize({ minHeight: AppTouch.MIN_TARGET })
        .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
        .borderRadius(AppRadius.SURFACE)
        .backgroundColor(
          this.store.catalogHost === ''
            ? appAccent.selectedBg
            : ((this.allDevicesHovered || this.focusedIndex === 0) ? $r('app.color.orca_pressed') : Color.Transparent)
        )
        .border({
          width: (this.store.catalogHost === '' || this.focusedIndex === 0) ? 0.5 : 0,
          color: $r('app.color.orca_border')
        })
        .stateStyles({
          normal: {
            .backgroundColor(
              this.store.catalogHost === ''
                ? appAccent.selectedBg
                : ((this.allDevicesHovered || this.focusedIndex === 0) ? $r('app.color.orca_pressed') : Color.Transparent)
            )
          },
          pressed: { .backgroundColor($r('app.color.orca_pressed')) }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .hoverEffect(HoverEffect.Highlight)
        .onHover((hovered: boolean) => {
          this.allDevicesHovered = hovered;
        })
        .accessibilityGroup(true)
        .accessibilityText(t('home.sidebar.allDevices'))
        .onClick(() => {
          this.focusedIndex = 0;
          this.selectDeviceAndMaybeClose('');
        })
      }
      .width('100%')
      .padding({ left: 10, right: 10, bottom: AppSpacing.SM })

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)
        .margin({ left: 14, right: 14, bottom: AppSpacing.XSM })

      // Paired Hosts List
      List({ space: AppSpacing.XS, scroller: this.listScroller }) {
        if (this.store.hosts.length === 0 && this.externalHosts().length === 0) {
          ListItem() {
            Text(t('home.sidebar.noPairedDevices'))
              .fontSize($r('app.float.orca_footnote_size'))
              .fontColor($r('app.color.orca_muted'))
              .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.LGX })
              .width('100%')
          }
        } else {
          ForEach(this.store.hosts, (host: PairedHost, idx: number) => {
            ListItem() {
              SidebarHostRow({
                store: this.store,
                host: host,
                isSelected: this.store.catalogHost === host.id,
                isFocused: this.focusedIndex === idx + 1,
                onSelect: () => {
                  this.focusedIndex = idx + 1;
                  this.selectDeviceAndMaybeClose(host.id);
                },
                onLongPress: () => this.showHostActionSheet(host)
              })
            }
            .padding({ left: 10, right: 10 })
          }, (host: PairedHost) => `sidebar-host:${host.id}`)

          if (this.externalHosts().length > 0) {
            ListItem() {
              Text(t('settings.harmony.protocols.title'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .padding({
                  left: AppSpacing.LG,
                  right: AppSpacing.LG,
                  top: this.store.hosts.length > 0 ? AppSpacing.SM : AppSpacing.XXS,
                  bottom: AppSpacing.XXS
                })
                .width('100%')
            }

            ForEach(this.externalHosts(), (eHost: UnifiedHostSummary) => {
              ListItem() {
                UnifiedSidebarHostRow({
                  host: eHost,
                  onSelect: () => {
                    this.store.kits?.haptics.impact('selection');
                    this.closeOverlayIfNeeded();
                    this.onOpenProtocolHost(eHost.backend, eHost.hostId);
                  }
                })
                .gesture(
                  LongPressGesture({ repeat: false, duration: 420 })
                    .onAction(() => this.showExternalHostActionSheet(eHost))
                )
              }
              .padding({ left: 10, right: 10 })
            }, (eHost: UnifiedHostSummary) => `sidebar-ext:${eHost.backend}:${eHost.hostId}:${eHost.status}:${eHost.needsYouCount}:${eHost.workingCount}`)
          }
        }
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(appScrollBarState(this.metrics.windowBreakpoint, this.metrics.is2in1))
      .scrollBarWidth(appScrollBarWidth(this.metrics.windowBreakpoint, this.metrics.is2in1))
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })

      // Bottom-pinned "Add New Device" action
      Column({ space: 10 }) {
        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)
        AppSecondaryButton({
          label: t('home.sidebar.addNewDevice'),
          leadingSymbol: $r('sys.symbol.plus'),
          onTap: () => this.openAddDeviceSheet()
        })
      }
      .width('100%')
      .padding({
        left: AppSpacing.MD,
        right: AppSpacing.MD,
        bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, AppSpacing.MD)
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_panel'))
    .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
    .border({ width: { right: 0.5 }, color: $r('app.color.orca_floating_border') })
    .shadow(this.embedded ? undefined : AppShadow.FLOATING)
    .focusable(true)
    .onKeyEvent((event: KeyEvent) => this.handleSidebarKeyEvent(event))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
