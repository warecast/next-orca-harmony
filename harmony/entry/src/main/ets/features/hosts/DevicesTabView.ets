import { LengthMetrics } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { SshHostRecord } from '../../backends/core/ssh-host-config';
import { HerdrHostRecord } from '../../backends/herdr/herdr-host-config';
import { herdrStore } from '../../backends/herdr/herdr-session-store';
import { TmuxHostRecord } from '../../backends/tmux/tmux-host-config';
import { tmuxStore } from '../../backends/tmux/tmux-session-store';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { showConfirmDialog, showToastMessage } from '../../ui/Feedback';
import { orcaContextMenuOptions } from '../../ui/OrcaMotion';
import {
  OrcaGroupedCard,
  OrcaIconButton,
  OrcaSecondaryButton,
  OrcaStatusPill
} from '../../ui/OrcaPrimitives';
import { orcaSheetOptions } from '../../ui/OrcaSheet';
import {
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTouch,
  chunkGridRows,
  contentMaxWidth,
  emptyGridSlotIndices,
  gridLanes,
  horizontalInset,
  orcaScrollBarState,
  orcaScrollBarWidth,
  responsiveCardPadding,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { EmptyStateView, PageHeaderBar } from '../../ui/StatusViews';
import { PodPilotGlassIcon } from '../../ui/PodPilotGlassIcon';
import { OrcaSwipeActionButton } from '../../ui/SwipeRows';
import {
  buildHostDeviceOverflowMenu,
  HostDeviceCard,
  HostDeviceCardActions,
  HostDeviceCardUpper
} from './HostDeviceCard';
import { HostNetworkSheet } from './HostNetworkSheet';
import {
  buildSshHostOverflowMenu,
  SshHostCard,
  SshHostCardActions,
  SshHostCardUpper,
  SshProtocolKind
} from './SshHostCard';
import {
  confirmRemoveHostDialog,
  copyHostEndpoint,
  countConnectedHosts,
  reconnectHostWithFeedback,
  showHostDiagnosticsDialog
} from './host-device-actions';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct DevicesTabView {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Param inSplitPane: boolean = false;
  @Event onBack: () => void = () => {};
  @Event onOpenPairSheet: () => void = () => {};
  @Event onOpenHerdrHost: (hostId: string) => void = () => {};
  @Event onOpenHerdrPair: (hostId?: string) => void = () => {};
  @Event onOpenTmuxHost: (hostId: string) => void = () => {};
  @Event onOpenTmuxPair: (hostId?: string) => void = () => {};

  private readonly listScroller: Scroller = new Scroller();

  @Local private refreshing: boolean = false;
  private refreshInFlight: boolean = false;
  @Local private reconnectingIds: string[] = [];
  @Local private networkSheetOpen: boolean = false;
  @Local private networkSheetHostId: string = '';
  @Local private localWidthVp: number = 0;

  private get herdrHosts(): HerdrHostRecord[] {
    const _rev = herdrStore.rev;
    void _rev;
    return herdrStore.listHosts();
  }

  private get tmuxHosts(): TmuxHostRecord[] {
    const _rev = tmuxStore.rev;
    void _rev;
    return tmuxStore.listHosts();
  }

  private effectiveBreakpoint(): BreakpointType {
    return getWindowMetrics().windowBreakpoint;
  }

  private effectiveLanes(): number {
    return gridLanes(this.effectiveBreakpoint(), this.inSplitPane, this.localWidthVp);
  }

  private connectedCount(): number {
    return countConnectedHosts(this.store.hosts, this.store.connectedIds);
  }

  private herdrConnectedCount(): number {
    let count = 0;
    const hosts = this.herdrHosts;
    for (let i = 0; i < hosts.length; i++) {
      if (herdrStore.getStatus(hosts[i].id) === 'ready') {
        count += 1;
      }
    }
    return count;
  }

  private tmuxConnectedCount(): number {
    let count = 0;
    const hosts = this.tmuxHosts;
    for (let i = 0; i < hosts.length; i++) {
      if (tmuxStore.getStatus(hosts[i].id) === 'ready') {
        count += 1;
      }
    }
    return count;
  }

  private totalHostCount(): number {
    return this.store.hosts.length + this.herdrHosts.length + this.tmuxHosts.length;
  }

  private totalConnectedCount(): number {
    return this.connectedCount() + this.herdrConnectedCount() + this.tmuxConnectedCount();
  }

  private isHostReconnecting(hostId: string): boolean {
    return this.reconnectingIds.includes(hostId);
  }

  private openHostOverview(host: PairedHost): void {
    this.store.kits?.haptics.impact('selection');
    this.store.openRoute({ kind: 'host', hostId: host.id });
  }

  private openNetworkSettings(host: PairedHost): void {
    this.store.kits?.haptics.impact('selection');
    this.networkSheetHostId = host.id;
    this.networkSheetOpen = true;
  }

  private async handleRefreshAll(): Promise<void> {
    if (this.refreshInFlight) {
      return;
    }
    this.refreshInFlight = true;
    this.refreshing = true;
    try {
      const tasks: Promise<void>[] = [];
      if (this.store.hosts.length > 0) {
        tasks.push(this.store.refreshAllHosts());
      }
      if (this.herdrHosts.length > 0) {
        tasks.push(herdrStore.refreshAllHosts());
      }
      if (this.tmuxHosts.length > 0) {
        tmuxStore.onNetworkAvailable();
      }
      await Promise.all(tasks);
      if (!this.store.demoModeEnabled) {
        showToastMessage(t('hosts.tab.refreshed'), 1800, this.getUIContext());
      }
    } finally {
      this.refreshInFlight = false;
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
      await reconnectHostWithFeedback(this.store, host, this.getUIContext(), () => {});
    } finally {
      this.reconnectingIds = this.reconnectingIds.filter((id: string) => id !== host.id);
    }
  }

  private disconnectDevice(host: PairedHost): void {
    this.store.kits?.haptics.impact('light');
    this.store.disconnectHost(host.id);
  }

  private sshActiveCountLabel(protocol: SshProtocolKind, hostId: string): string {
    if (protocol === 'herdr') {
      const total = herdrStore.getAttentionCounts(hostId).total;
      return total > 0 ? t('herdr.host.terminalsCount', buildI18nParams('count', total)) : '';
    }
    const panes = tmuxStore.getPanes(hostId).length;
    return panes > 0 ? t('tmux.host.panesCount', buildI18nParams('count', panes)) : '';
  }

  private async reconnectSshHost(protocol: SshProtocolKind, host: SshHostRecord): Promise<void> {
    if (this.isHostReconnecting(host.id)) {
      return;
    }
    this.store.kits?.haptics.impact('light');
    this.reconnectingIds = this.reconnectingIds.concat(host.id);
    try {
      if (protocol === 'herdr') {
        await herdrStore.connectHost(host.id);
        if (herdrStore.getStatus(host.id) === 'ready') {
          showToastMessage(t('hosts.tab.connectedTo', buildI18nParams('name', host.name)), 1800, this.getUIContext());
        } else {
          showToastMessage(t('hosts.tab.couldNotReach', buildI18nParams('name', host.name)), 2200, this.getUIContext());
        }
      } else {
        await tmuxStore.connectHost(host.id);
        if (tmuxStore.getStatus(host.id) === 'ready') {
          showToastMessage(t('hosts.tab.connectedTo', buildI18nParams('name', host.name)), 1800, this.getUIContext());
        } else {
          showToastMessage(t('hosts.tab.couldNotReach', buildI18nParams('name', host.name)), 2200, this.getUIContext());
        }
      }
    } finally {
      this.reconnectingIds = this.reconnectingIds.filter((id: string) => id !== host.id);
    }
  }

  private disconnectSshHost(protocol: SshProtocolKind, host: SshHostRecord): void {
    this.store.kits?.haptics.impact('light');
    if (protocol === 'herdr') {
      void herdrStore.disconnectHost(host.id);
    } else {
      void tmuxStore.disconnectHost(host.id);
    }
  }

  private copySshEndpoint(host: SshHostRecord): void {
    const cmd = host.port !== 22
      ? `ssh -p ${host.port} ${host.username}@${host.host}`
      : `ssh ${host.username}@${host.host}`;
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, cmd);
      pasteboard.getSystemPasteboard().setDataSync(data);
      this.store.kits?.haptics.impact('light');
      showToastMessage(t('hosts.tab.endpointCopied'), 1600, this.getUIContext());
    } catch {
      // Ignore pasteboard error
    }
  }

  private confirmRemoveSshHost(protocol: SshProtocolKind, host: SshHostRecord): void {
    showConfirmDialog(
      {
        title: protocol === 'herdr' ? t('herdr.host.deleteConfirmTitle') : t('tmux.host.removeHost'),
        message: protocol === 'herdr'
          ? t('herdr.host.deleteConfirmBody')
          : t('tmux.host.removeHostConfirm', buildI18nParams('name', host.name)),
        confirmLabel: protocol === 'herdr' ? t('herdr.host.actionDelete') : t('tmux.host.removeHost'),
        cancelLabel: t('common.cancel'),
        destructive: true,
        onConfirm: () => {
          const task = protocol === 'herdr'
            ? herdrStore.removeHost(host.id)
            : tmuxStore.removeHost(host.id);
          void task.then(() => {
            showToastMessage(t('hosts.tab.removed', buildI18nParams('name', host.name)), 1800, this.getUIContext());
          });
        }
      },
      this.getUIContext()
    );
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
      iconColor: appAccent.accent,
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
        bgColor: appAccent.accent,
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
  private sshSwipeActions(protocol: SshProtocolKind, host: SshHostRecord) {
    Row({ space: OrcaSpacing.XS }) {
      OrcaSwipeActionButton({
        symbol: $r('sys.symbol.arrow_clockwise'),
        label: t('hosts.devices.reconnect'),
        bgColor: appAccent.accent,
        fgColor: $r('app.color.orca_button_primary_fg'),
        a11yLabel: t('hosts.tab.reconnectDeviceA11y', buildI18nParams('name', host.name)),
        onTap: () => {
          void this.reconnectSshHost(protocol, host);
        }
      })
      OrcaSwipeActionButton({
        symbol: $r('sys.symbol.gearshape'),
        label: t('tmux.host.edit'),
        bgColor: $r('app.color.orca_button_secondary_bg'),
        fgColor: $r('app.color.orca_button_secondary_fg'),
        a11yLabel: `${host.name} · ${t('tmux.host.edit')}`,
        onTap: () => {
          if (protocol === 'herdr') {
            this.onOpenHerdrPair(host.id);
          } else {
            this.onOpenTmuxPair(host.id);
          }
        }
      })
    }
    .height('100%')
    .padding({ left: OrcaSpacing.SM })
  }

  @Builder
  private hostContextMenu(host: PairedHost) {
    buildHostDeviceOverflowMenu(
      this.store.hostSummary(host).connected,
      true,
      () => this.openNetworkSettings(host),
      () => void this.reconnectDevice(host),
      () => copyHostEndpoint(this.store, host, this.getUIContext()),
      () => this.disconnectDevice(host),
      () => showHostDiagnosticsDialog(this.store, host, this.store.hostSummary(host), this.getUIContext()),
      () => confirmRemoveHostDialog(this.store, host, this.getUIContext(), () => {}),
      () => this.openHostOverview(host)
    );
  }

  @Builder
  private sshContextMenu(protocol: SshProtocolKind, host: SshHostRecord) {
    buildSshHostOverflowMenu(
      (protocol === 'herdr' ? herdrStore.getStatus(host.id) : tmuxStore.getStatus(host.id)) === 'ready',
      () => {
        if (protocol === 'herdr') {
          this.onOpenHerdrHost(host.id);
        } else {
          this.onOpenTmuxHost(host.id);
        }
      },
      () => {
        if (protocol === 'herdr') {
          this.onOpenHerdrPair(host.id);
        } else {
          this.onOpenTmuxPair(host.id);
        }
      },
      () => void this.reconnectSshHost(protocol, host),
      () => this.copySshEndpoint(host),
      () => this.disconnectSshHost(protocol, host),
      () => this.confirmRemoveSshHost(protocol, host)
    );
  }

  @Builder
  private protocolSectionHeader(title: string, count: number, onAdd: () => void) {
    Row({ space: OrcaSpacing.SM }) {
      Text(`${title} · ${count}`)
        .fontSize($r('app.float.orca_meta_size'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.orca_muted'))
        .layoutWeight(1)
      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.plus'))
          .fontSize(OrcaIconSize.XS)
          .fontColor([appAccent.accent])
        Text(t('hosts.tab.addShort'))
          .fontSize($r('app.float.orca_meta_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor(appAccent.accent)
      }
      .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM, top: 4, bottom: 4 })
      .borderRadius(OrcaRadius.PILL)
      .backgroundColor($r('app.color.orca_accent'))
      .onClick(() => onAdd())
    }
    .width('100%')
    .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
    .padding({ top: OrcaSpacing.MD, bottom: OrcaSpacing.XS })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private summaryHeader() {
    Column() {
      Column() {
        OrcaGroupedCard({ cardPadding: OrcaSpacing.LG }) {
          Column({ space: OrcaSpacing.MD }) {
            Row({ space: OrcaSpacing.MD }) {
              PodPilotGlassIcon({
                symbol: $r('sys.symbol.computer_host_fill'),
                badgeSize: 46,
                glyphSize: OrcaIconSize.XXL,
                variant: this.totalConnectedCount() > 0 ? 'vivid' : 'tinted',
                showGlow: this.totalConnectedCount() > 0,
                effect: 'hierarchical',
                effectActive: this.refreshing
              })

              Column({ space: OrcaSpacing.XXS }) {
                Text(
                  t(
                    'hosts.tab.connectedProgress',
                    buildI18nParams('connected', this.totalConnectedCount(), 'total', this.totalHostCount())
                  )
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

            Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(OrcaSpacing.XSM), cross: LengthMetrics.vp(OrcaSpacing.XSM) } }) {
              if (this.herdrHosts.length > 0) {
                OrcaStatusPill({
                  label: `Herdr · ${this.herdrConnectedCount()}/${this.herdrHosts.length}`,
                  tone: this.herdrConnectedCount() > 0 ? 'accent' : 'muted'
                })
              }
              if (this.tmuxHosts.length > 0) {
                OrcaStatusPill({
                  label: `tmux · ${this.tmuxConnectedCount()}/${this.tmuxHosts.length}`,
                  tone: this.tmuxConnectedCount() > 0 ? 'accent' : 'muted'
                })
              }
              if (this.store.hosts.length > 0) {
                OrcaStatusPill({
                  label: `Orca · ${this.connectedCount()}/${this.store.hosts.length}`,
                  tone: this.connectedCount() > 0 ? 'accent' : 'muted'
                })
              }
            }
            .width('100%')

            OrcaSecondaryButton({
              label: this.refreshing ? t('hosts.tab.refreshing') : t('hosts.tab.refreshAll'),
              leadingSymbol: $r('sys.symbol.arrow_clockwise'),
              buttonHeight: OrcaTouch.COMPACT_CHIP,
              isEnabled: !this.refreshing && this.totalHostCount() > 0,
              onTap: () => {
                void this.handleRefreshAll();
              }
            })
          }
          .width('100%')
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ top: OrcaSpacing.SM, bottom: OrcaSpacing.XS })
  }

  @Builder
  private sshSectionItems(protocol: SshProtocolKind, hosts: SshHostRecord[]) {
    if (this.effectiveLanes() <= 1) {
      ForEach(hosts, (host: SshHostRecord) => {
        ListItem() {
          Column() {
            SshHostCard({
              protocol: protocol,
              host: host,
              status: protocol === 'herdr' ? herdrStore.getStatus(host.id) : tmuxStore.getStatus(host.id),
              errorText: protocol === 'herdr' ? herdrStore.getError(host.id) : tmuxStore.getError(host.id),
              reconnecting: this.isHostReconnecting(host.id),
              activeCountLabel: this.sshActiveCountLabel(protocol, host.id),
              needsYouCount: protocol === 'herdr'
                ? herdrStore.getAttentionCounts(host.id).needsYou
                : tmuxStore.getAttentionCounts(host.id).needsYou,
              demoMode: this.store.demoModeEnabled,
              breakpoint: this.effectiveBreakpoint(),
              onOpenHost: () => {
                if (protocol === 'herdr') {
                  this.onOpenHerdrHost(host.id);
                } else {
                  this.onOpenTmuxHost(host.id);
                }
              },
              onEditHost: () => {
                if (protocol === 'herdr') {
                  this.onOpenHerdrPair(host.id);
                } else {
                  this.onOpenTmuxPair(host.id);
                }
              },
              onReconnect: () => void this.reconnectSshHost(protocol, host),
              onDisconnect: () => this.disconnectSshHost(protocol, host),
              onCopyEndpoint: () => this.copySshEndpoint(host),
              onRemove: () => this.confirmRemoveSshHost(protocol, host)
            })
          }
          .width('100%')
          .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
        }
        .width('100%')
        .swipeAction({
          end: {
            builder: () => {
              this.sshSwipeActions(protocol, host);
            }
          },
          edgeEffect: SwipeEdgeEffect.Spring
        })
      }, (host: SshHostRecord) => {
        const st = protocol === 'herdr' ? herdrStore.getStatus(host.id) : tmuxStore.getStatus(host.id);
        const ny = protocol === 'herdr'
          ? herdrStore.getAttentionCounts(host.id).needsYou
          : tmuxStore.getAttentionCounts(host.id).needsYou;
        return `${protocol}:${host.id}:${st}:${ny}:${this.isHostReconnecting(host.id) ? 1 : 0}:${this.effectiveBreakpoint()}`;
      })
    } else {
      ForEach(
        chunkGridRows(hosts, this.effectiveLanes()),
        (row: SshHostRecord[]) => {
          ListItem() {
            Column() {
              Flex({
                direction: FlexDirection.Row,
                alignItems: ItemAlign.Stretch,
                space: { main: LengthMetrics.vp(OrcaSpacing.MD) }
              }) {
                ForEach(row, (host: SshHostRecord) => {
                  Column() {
                    SshHostCardUpper({
                      protocol: protocol,
                      host: host,
                      status: protocol === 'herdr' ? herdrStore.getStatus(host.id) : tmuxStore.getStatus(host.id),
                      errorText: protocol === 'herdr' ? herdrStore.getError(host.id) : tmuxStore.getError(host.id),
                      reconnecting: this.isHostReconnecting(host.id),
                      activeCountLabel: this.sshActiveCountLabel(protocol, host.id),
                      needsYouCount: protocol === 'herdr'
                        ? herdrStore.getAttentionCounts(host.id).needsYou
                        : tmuxStore.getAttentionCounts(host.id).needsYou,
                      demoMode: this.store.demoModeEnabled,
                      breakpoint: this.effectiveBreakpoint(),
                      onOpenHost: () => {
                        if (protocol === 'herdr') {
                          this.onOpenHerdrHost(host.id);
                        } else {
                          this.onOpenTmuxHost(host.id);
                        }
                      },
                      onEditHost: () => {
                        if (protocol === 'herdr') {
                          this.onOpenHerdrPair(host.id);
                        } else {
                          this.onOpenTmuxPair(host.id);
                        }
                      },
                      onReconnect: () => void this.reconnectSshHost(protocol, host),
                      onDisconnect: () => this.disconnectSshHost(protocol, host),
                      onCopyEndpoint: () => this.copySshEndpoint(host),
                      onRemove: () => this.confirmRemoveSshHost(protocol, host)
                    })

                    SshHostCardActions({
                      reconnecting: this.isHostReconnecting(host.id),
                      onOpenHost: () => {
                        if (protocol === 'herdr') {
                          this.onOpenHerdrHost(host.id);
                        } else {
                          this.onOpenTmuxHost(host.id);
                        }
                      },
                      onEditHost: () => {
                        if (protocol === 'herdr') {
                          this.onOpenHerdrPair(host.id);
                        } else {
                          this.onOpenTmuxPair(host.id);
                        }
                      },
                      onReconnect: () => void this.reconnectSshHost(protocol, host)
                    })
                      .margin({ top: OrcaSpacing.MD })
                  }
                  .layoutWeight(1)
                  .justifyContent(FlexAlign.SpaceBetween)
                  .alignItems(HorizontalAlign.Start)
                  .padding(responsiveCardPadding(this.effectiveBreakpoint()))
                  .backgroundColor(appAccent.cardBg)
                  .borderRadius(OrcaRadius.CARD)
                  .border({ width: 0.5, color: appAccent.cardBorder })
                  .hoverEffect(HoverEffect.Highlight)
                  .accessibilityGroup(true)
                  .bindContextMenu(
                    this.sshContextMenu(protocol, host),
                    ResponseType.LongPress,
                    orcaContextMenuOptions()
                  )
                }, (host: SshHostRecord) => {
                  const st = protocol === 'herdr' ? herdrStore.getStatus(host.id) : tmuxStore.getStatus(host.id);
                  const ny = protocol === 'herdr'
                    ? herdrStore.getAttentionCounts(host.id).needsYou
                    : tmuxStore.getAttentionCounts(host.id).needsYou;
                  return `${protocol}:${host.id}:${st}:${ny}:${this.isHostReconnecting(host.id) ? 1 : 0}:${this.effectiveBreakpoint()}`;
                })

                if (row.length < this.effectiveLanes()) {
                  ForEach(
                    emptyGridSlotIndices(this.effectiveLanes() - row.length),
                    (slotIdx: number) => {
                      Column().layoutWeight(1)
                    },
                    (slotIdx: number) => `empty:${protocol}:${slotIdx}`
                  )
                }
              }
              .width('100%')
            }
            .width('100%')
            .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
          }
          .width('100%')
        },
        (row: SshHostRecord[]) => `${protocol}:${row.map((h: SshHostRecord) => {
          const st = protocol === 'herdr' ? herdrStore.getStatus(h.id) : tmuxStore.getStatus(h.id);
          return `${h.id}:${st}:${this.isHostReconnecting(h.id) ? 1 : 0}`;
        }).join('|')}:${this.effectiveLanes()}:${this.effectiveBreakpoint()}`
      )
    }
  }

  build() {
    Column({ space: 0 }) {
      PageHeaderBar({
        title: t('hosts.tab.myDevices'),
        subtitle: this.totalHostCount() > 0
          ? t('hosts.tab.connectedProgress', buildI18nParams('connected', this.totalConnectedCount(), 'total', this.totalHostCount()))
          : '',
        showBack: true,
        backA11y: t('common.back'),
        onBack: () => this.onBack(),
        trailing: () => {
          this.headerTrailing();
        }
      })

      if (this.totalHostCount() === 0) {
        Column() {
          EmptyStateView({
            symbolIcon: $r('sys.symbol.desktop'),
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
          left: horizontalInset(this.effectiveBreakpoint()),
          right: horizontalInset(this.effectiveBreakpoint()),
          bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, OrcaSpacing.XL)
        })
      } else {
        Refresh({ refreshing: this.refreshing!! }) {
          List({ space: OrcaSpacing.MD, scroller: this.listScroller }) {
            ListItem() {
              this.summaryHeader()
            }
            .width('100%')

            if (this.herdrHosts.length > 0) {
              ListItemGroup({
                header: this.protocolSectionHeader(t('herdr.sectionTitle'), this.herdrHosts.length, () => this.onOpenHerdrPair()),
                space: OrcaSpacing.MD
              }) {
                this.sshSectionItems('herdr', this.herdrHosts)
              }
            }

            if (this.tmuxHosts.length > 0) {
              ListItemGroup({
                header: this.protocolSectionHeader(t('tmux.sectionTitle'), this.tmuxHosts.length, () => this.onOpenTmuxPair()),
                space: OrcaSpacing.MD
              }) {
                this.sshSectionItems('tmux', this.tmuxHosts)
              }
            }

            if (this.store.hosts.length > 0) {
              ListItemGroup({
                header: this.protocolSectionHeader(t('settings.harmony.orca.title'), this.store.hosts.length, () => this.onOpenPairSheet()),
                space: OrcaSpacing.MD
              }) {
                if (this.effectiveLanes() <= 1) {
                  ForEach(this.store.hosts, (host: PairedHost) => {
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
                          breakpoint: this.effectiveBreakpoint(),
                          onOpenHost: () => this.openHostOverview(host),
                          onOpenNetwork: () => this.openNetworkSettings(host),
                          onReconnect: () => void this.reconnectDevice(host),
                          onDisconnect: () => this.disconnectDevice(host),
                          onDiagnostics: () => showHostDiagnosticsDialog(this.store, host, this.store.hostSummary(host), this.getUIContext()),
                          onRemove: () => confirmRemoveHostDialog(this.store, host, this.getUIContext(), () => {}),
                          onCopyEndpoint: () => copyHostEndpoint(this.store, host, this.getUIContext())
                        })
                      }
                      .width('100%')
                      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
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
                  }, (host: PairedHost) => `${host.id}:${this.isHostReconnecting(host.id) ? 1 : 0}:${this.effectiveBreakpoint()}`)
                } else {
                  ForEach(
                    chunkGridRows(this.store.hosts, this.effectiveLanes()),
                    (row: PairedHost[]) => {
                      ListItem() {
                        Column() {
                          Flex({
                            direction: FlexDirection.Row,
                            alignItems: ItemAlign.Stretch,
                            space: { main: LengthMetrics.vp(OrcaSpacing.MD) }
                          }) {
                            ForEach(row, (host: PairedHost) => {
                              Column() {
                                HostDeviceCardUpper({
                                  store: this.store,
                                  host: host,
                                  summary: this.store.hostSummary(host),
                                  reconnecting: this.isHostReconnecting(host.id),
                                  showCopyAction: true,
                                  breakpoint: this.effectiveBreakpoint(),
                                  onOpenHost: () => this.openHostOverview(host),
                                  onOpenNetwork: () => this.openNetworkSettings(host),
                                  onReconnect: () => void this.reconnectDevice(host),
                                  onDisconnect: () => this.disconnectDevice(host),
                                  onDiagnostics: () => showHostDiagnosticsDialog(this.store, host, this.store.hostSummary(host), this.getUIContext()),
                                  onRemove: () => confirmRemoveHostDialog(this.store, host, this.getUIContext(), () => {}),
                                  onCopyEndpoint: () => copyHostEndpoint(this.store, host, this.getUIContext())
                                })

                                HostDeviceCardActions({
                                  reconnecting: this.isHostReconnecting(host.id),
                                  onOpenHost: () => this.openHostOverview(host),
                                  onOpenNetwork: () => this.openNetworkSettings(host),
                                  onReconnect: () => void this.reconnectDevice(host)
                                })
                                  .margin({ top: OrcaSpacing.MD })
                              }
                              .layoutWeight(1)
                              .justifyContent(FlexAlign.SpaceBetween)
                              .alignItems(HorizontalAlign.Start)
                              .padding(responsiveCardPadding(this.effectiveBreakpoint()))
                              .backgroundColor(appAccent.cardBg)
                              .borderRadius(OrcaRadius.CARD)
                              .border({ width: 0.5, color: appAccent.cardBorder })
                              .hoverEffect(HoverEffect.Highlight)
                              .accessibilityGroup(true)
                              .bindContextMenu(
                                this.hostContextMenu(host),
                                ResponseType.LongPress,
                                orcaContextMenuOptions()
                              )
                            }, (host: PairedHost) => `${host.id}:${this.isHostReconnecting(host.id) ? 1 : 0}:${this.effectiveBreakpoint()}`)

                            if (row.length < this.effectiveLanes()) {
                              ForEach(
                                emptyGridSlotIndices(this.effectiveLanes() - row.length),
                                (slotIdx: number) => {
                                  Column().layoutWeight(1)
                                },
                                (slotIdx: number) => `empty:${slotIdx}`
                              )
                            }
                          }
                          .width('100%')
                        }
                        .width('100%')
                        .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                      }
                      .width('100%')
                    },
                    (row: PairedHost[]) => `${row.map((h: PairedHost) => `${h.id}:${this.isHostReconnecting(h.id) ? 1 : 0}`).join('|')}:${this.effectiveLanes()}:${this.effectiveBreakpoint()}`
                  )
                }
              }
            }
          }
          .alignListItem(ListItemAlign.Center)
          .cachedCount(6)
          .chainAnimation(true)
          .width('100%')
          .height('100%')
          .padding({
            left: horizontalInset(this.effectiveBreakpoint()),
            right: horizontalInset(this.effectiveBreakpoint()),
            bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, OrcaSpacing.XL)
          })
          .scrollBar(orcaScrollBarState(this.effectiveBreakpoint(), getWindowMetrics().is2in1))
          .scrollBarWidth(orcaScrollBarWidth(this.effectiveBreakpoint(), getWindowMetrics().is2in1))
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
    .backgroundColor(appAccent.pageBg)
    .onAreaChange((_old: Area, area: Area) => {
      const nextWidth = Number(area.width);
      if (nextWidth > 0 && nextWidth !== this.localWidthVp) {
        this.localWidthVp = nextWidth;
      }
    })
    .bindSheet(this.networkSheetOpen!!, this.networkSheetBuilder(), orcaSheetOptions(this.effectiveBreakpoint(), SheetSize.LARGE))
  }
}
