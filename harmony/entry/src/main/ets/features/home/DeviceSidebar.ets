import { KeyCode } from '@kit.InputKit';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { OrcaBackendStore, HostSummary, connectionStateLabel } from '../../backends/orca/orca-backend-store';
import { isDemoModeEffective } from '../../state/demo-mode-mask';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { ActionSheetOption, showAlertMessage, showConfirmDialog, showNativeActionSheet } from '../../ui/Feedback';
import { OrcaSecondaryButton, OrcaStatusPill } from '../../ui/OrcaPrimitives';
import {
  OrcaIconSize,
  OrcaRadius,
  OrcaShadow,
  OrcaSpacing,
  OrcaTouch,
  orcaScrollBarState,
  orcaScrollBarWidth,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { HerdrHostRecord } from '../../backends/herdr/herdr-host-config';
import { herdrStore } from '../../backends/herdr/herdr-session-store';
import { TmuxHostRecord } from '../../backends/tmux/tmux-host-config';
import { tmuxStore } from '../../backends/tmux/tmux-session-store';
import { SidebarHerdrHostRow } from '../herdr/HerdrNativeRows';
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

      Column({ space: OrcaSpacing.XXS }) {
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
        OrcaStatusPill({
          label: String(this.store.hostNeedsYouCount(this.host.id)),
          tone: 'question',
          solid: true
        })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 54 })
    .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.SM, bottom: OrcaSpacing.SM })
    .borderRadius(OrcaRadius.SURFACE)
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
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Param embedded: boolean = false;
  @Event onOpenPair: () => void = () => {};
  @Event onScanPair: () => void = () => {};
  @Event onOpenHost: (host: PairedHost) => void = () => {};
  @Event onOpenHerdrHost: (hostId: string) => void = () => {};
  @Event onOpenHerdrPair: () => void = () => {};
  @Event onOpenTmuxHost: (hostId: string) => void = () => {};
  @Event onOpenTmuxPair: () => void = () => {};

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

  private herdrHosts(): HerdrHostRecord[] {
    if (isDemoModeEffective(this.store.demoModeEnabled)) {
      return [];
    }
    const _rev = herdrStore.rev;
    void _rev;
    return herdrStore.listHosts();
  }

  private tmuxHosts(): TmuxHostRecord[] {
    if (isDemoModeEffective(this.store.demoModeEnabled)) {
      return [];
    }
    const _rev = tmuxStore.rev;
    void _rev;
    return tmuxStore.listHosts();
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
      },
      {
        title: t('herdr.sidebar.addHost'),
        action: () => {
          this.closeOverlayIfNeeded();
          this.onOpenHerdrPair();
        }
      },
      {
        title: t('tmux.sidebar.addHost'),
        action: () => {
          this.closeOverlayIfNeeded();
          this.onOpenTmuxPair();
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

  private showHerdrHostActionSheet(host: HerdrHostRecord): void {
    this.store.kits?.haptics.impact('medium');
    const options: ActionSheetOption[] = [
      {
        title: t('home.sidebar.openDetails'),
        action: () => {
          this.closeOverlayIfNeeded();
          this.onOpenHerdrHost(host.id);
        }
      },
      {
        title: t('home.sidebar.reconnect'),
        action: () => {
          this.store.kits?.haptics.impact('light');
          void herdrStore.connectHost(host.id);
        }
      },
      {
        title: t('home.screen.removeComputerTitle'),
        action: () => {
          showConfirmDialog({
            title: t('herdr.host.deleteConfirmTitle'),
            message: t('herdr.host.deleteConfirmBody'),
            confirmLabel: t('common.remove'),
            cancelLabel: t('common.cancel'),
            destructive: true,
            onConfirm: () => {
              void herdrStore.removeHost(host.id);
            }
          }, this.getUIContext());
        }
      }
    ];
    showNativeActionSheet(
      host.name,
      `Herdr · ${host.username}@${host.host}:${host.port}`,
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
        Row({ space: OrcaSpacing.SM }) {
          if (!this.embedded) {
            Blank()
              .width(OrcaTouch.ICON_BUTTON)
              .height(OrcaTouch.ICON_BUTTON)
          }

          Column({ space: OrcaSpacing.XXS }) {
            Text(t('home.sidebar.devices'))
              .fontSize($r('app.float.orca_detailtitle_size'))
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.orca_foreground'))
            if (this.store.hosts.length > 0 || this.herdrHosts().length > 0) {
              Text(
                t(
                  'home.sidebar.onlineProgress',
                  buildI18nParams(
                    'online',
                    this.store.onlineDeviceCount() + herdrStore.getOnlineHostCount(),
                    'total',
                    this.store.hosts.length + this.herdrHosts().length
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
          left: (!this.embedded ? OrcaSpacing.MD : OrcaSpacing.LG) + this.metrics.cutoutLeftVp,
          right: OrcaSpacing.MD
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
            glyphSize: OrcaIconSize.MD,
            variant: this.store.catalogHost === '' ? 'vivid' : 'muted'
          })

          Text(t('home.sidebar.allDevices'))
            .fontSize($r('app.float.orca_code_size'))
            .fontWeight(this.store.catalogHost === '' ? FontWeight.Bold : FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (this.store.totalNeedsYouCount() + herdrStore.getTotalAttentionCounts().needsYou > 0) {
            OrcaStatusPill({
              label: String(this.store.totalNeedsYouCount() + herdrStore.getTotalAttentionCounts().needsYou),
              tone: 'question',
              solid: true
            })
          }
        }
        .width('100%')
        .constraintSize({ minHeight: OrcaTouch.MIN_TARGET })
        .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.SM, bottom: OrcaSpacing.SM })
        .borderRadius(OrcaRadius.SURFACE)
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
      .padding({ left: 10, right: 10, bottom: OrcaSpacing.SM })

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)
        .margin({ left: 14, right: 14, bottom: OrcaSpacing.XSM })

      // Paired Hosts List
      List({ space: OrcaSpacing.XS, scroller: this.listScroller }) {
        if (this.store.hosts.length === 0 && this.herdrHosts().length === 0 && this.tmuxHosts().length === 0) {
          ListItem() {
            Text(t('home.sidebar.noPairedDevices'))
              .fontSize($r('app.float.orca_footnote_size'))
              .fontColor($r('app.color.orca_muted'))
              .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.LGX })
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

          if (this.herdrHosts().length > 0) {
            ListItem() {
              Text(t('herdr.sidebar.sectionTitle'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .padding({
                  left: OrcaSpacing.LG,
                  right: OrcaSpacing.LG,
                  top: this.store.hosts.length > 0 ? OrcaSpacing.SM : OrcaSpacing.XXS,
                  bottom: OrcaSpacing.XXS
                })
                .width('100%')
            }

            ForEach(this.herdrHosts(), (hHost: HerdrHostRecord) => {
              ListItem() {
                SidebarHerdrHostRow({
                  host: hHost,
                  status: herdrStore.getStatus(hHost.id),
                  activeCount: herdrStore.getAttentionCounts(hHost.id).total,
                  needsYouCount: herdrStore.getAttentionCounts(hHost.id).needsYou,
                  onSelect: () => {
                    this.store.kits?.haptics.impact('selection');
                    this.closeOverlayIfNeeded();
                    this.onOpenHerdrHost(hHost.id);
                  },
                  onLongPress: () => this.showHerdrHostActionSheet(hHost)
                })
              }
              .padding({ left: 10, right: 10 })
            }, (hHost: HerdrHostRecord) => `sidebar-herdr:${hHost.id}:${herdrStore.getStatus(hHost.id)}:${herdrStore.getAttentionCounts(hHost.id).total}:${herdrStore.getAttentionCounts(hHost.id).needsYou}`)
          }
          if (this.tmuxHosts().length > 0) {
            ListItem() {
              Text(t('tmux.sectionTitle'))
                .fontSize($r('app.float.orca_badge_size'))
                .fontColor($r('app.color.orca_muted'))
                .padding({
                  left: OrcaSpacing.MD + 4,
                  right: OrcaSpacing.MD,
                  top: OrcaSpacing.SM,
                  bottom: OrcaSpacing.XXS
                })
                .width('100%')
            }

            ForEach(this.tmuxHosts(), (tHost: TmuxHostRecord) => {
              ListItem() {
                Row({ space: 10 }) {
                  StatusDot({
                    state: tmuxStore.getStatus(tHost.id) === 'ready'
                      ? 'connected'
                      : (tmuxStore.getStatus(tHost.id) === 'connecting' || tmuxStore.getStatus(tHost.id) === 'reconnecting'
                        ? 'working'
                        : 'inactive'),
                    dotSize: 8
                  })
                  Column({ space: 2 }) {
                    Text(tHost.name)
                      .fontSize($r('app.float.orca_code_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.orca_foreground'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(`tmux · ${tHost.host}`)
                      .fontSize($r('app.float.orca_badge_size'))
                      .fontColor($r('app.color.orca_muted'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  if (tmuxStore.getAttentionCounts(tHost.id).needsYou > 0) {
                    OrcaStatusPill({
                      label: String(tmuxStore.getAttentionCounts(tHost.id).needsYou),
                      tone: 'question',
                      solid: true
                    })
                  }
                }
                .width('100%')
                .constraintSize({ minHeight: 50 })
                .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.SM, bottom: OrcaSpacing.SM })
                .borderRadius(OrcaRadius.SURFACE)
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  this.store.kits?.haptics.impact('selection');
                  this.closeOverlayIfNeeded();
                  this.onOpenTmuxHost(tHost.id);
                })
              }
              .padding({ left: 10, right: 10 })
            }, (tHost: TmuxHostRecord) => `sidebar-tmux:${tHost.id}:${tmuxStore.getStatus(tHost.id)}:${tmuxStore.getAttentionCounts(tHost.id).total}:${tmuxStore.getAttentionCounts(tHost.id).needsYou}`)
          }
        }
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(orcaScrollBarState(this.metrics.windowBreakpoint, this.metrics.is2in1))
      .scrollBarWidth(orcaScrollBarWidth(this.metrics.windowBreakpoint, this.metrics.is2in1))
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
        bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, OrcaSpacing.MD)
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_panel'))
    .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
    .border({ width: { right: 0.5 }, color: $r('app.color.orca_floating_border') })
    .shadow(this.embedded ? undefined : OrcaShadow.FLOATING)
    .focusable(true)
    .onKeyEvent((event: KeyEvent) => this.handleSidebarKeyEvent(event))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
