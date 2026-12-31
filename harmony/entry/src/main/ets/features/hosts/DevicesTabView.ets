import { LengthMetrics } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { BackendKind } from '../../backends/core/backend-types';
import { BackendPlugin } from '../../backends/core/backend-plugin-runtime';
import { UnifiedHostSummary } from '../../backends/core/backend-plugin';
import { SshHostRecord } from '../../backends/core/ssh-host-config';
import { ShellStore } from '../../state/ShellStore';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { showConfirmDialog, showToastMessage } from '../../ui/Feedback';
import { appContextMenuOptions } from '../../ui/AppMotion';
import {
  AppGroupedCard,
  AppIconButton,
  AppSecondaryButton,
  AppStatusPill
} from '../../ui/AppPrimitives';
import { appSheetOptions } from '../../ui/AppSheet';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  chunkGridRows,
  contentMaxWidth,
  emptyGridSlotIndices,
  gridLanes,
  horizontalInset,
  appScrollBarState,
  appScrollBarWidth,
  responsiveCardPadding,
  safeBottomInset
} from '../../ui/AppTheme';
import { EmptyStateView, PageHeaderBar } from '../../ui/StatusViews';
import { PodPilotGlassIcon } from '../../ui/PodPilotGlassIcon';
import { AppSwipeActionButton } from '../../ui/SwipeRows';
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

interface ExternalHostCardItem {
  backend: BackendKind;
  summary: UnifiedHostSummary;
  record: SshHostRecord;
}

@ComponentV2
export struct DevicesTabView {
  @Param shell: ShellStore = new ShellStore();
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Param inSplitPane: boolean = false;
  @Event onBack: () => void = () => {};
  @Event onOpenPairSheet: () => void = () => {};
  @Event onOpenProtocolHost: (backend: BackendKind, hostId: string) => void = () => {};
  @Event onOpenProtocolPair: (backend: BackendKind, hostId?: string) => void = () => {};

  private readonly listScroller: Scroller = new Scroller();

  @Local private refreshing: boolean = false;
  private refreshInFlight: boolean = false;
  @Local private reconnectingIds: string[] = [];
  @Local private networkSheetOpen: boolean = false;
  @Local private networkSheetHostId: string = '';
  @Local private localWidthVp: number = 0;

  private sshPlugins(): BackendPlugin[] {
    const _rev = this.shell.rev;
    void _rev;
    return this.shell.listEnabledPlugins().filter(
      (p: BackendPlugin) => p.descriptor.kind !== 'orca' && p.descriptor.transport === 'ssh'
    );
  }

  private sshItemsForPlugin(plugin: BackendPlugin): ExternalHostCardItem[] {
    const _rev = this.shell.rev;
    void _rev;
    const actions = plugin.getSshPairActions?.();
    if (!actions) {
      return [];
    }
    const summaries = plugin.listHosts();
    const out: ExternalHostCardItem[] = [];
    for (let i = 0; i < summaries.length; i++) {
      const summary = summaries[i];
      const rec = actions.getHost(summary.hostId);
      if (rec) {
        out.push({ backend: plugin.descriptor.kind, summary, record: rec });
      }
    }
    return out;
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

  private pluginConnectedCount(plugin: BackendPlugin): number {
    const stats = plugin.getHostStats();
    return stats.onlineHostCount;
  }

  private totalHostCount(): number {
    const _rev = this.shell.rev;
    void _rev;
    return this.shell.totalHostCount();
  }

  private totalConnectedCount(): number {
    const _rev = this.shell.rev;
    void _rev;
    return this.shell.totalOnlineHostCount();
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
      this.shell.onNetworkAvailable('orca');
      await Promise.all([
        this.store.hosts.length > 0 ? this.store.refreshAllHosts() : Promise.resolve(),
        this.shell.refreshAllExternalHosts('orca')
      ]);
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

  private sshActiveCountLabel(item: ExternalHostCardItem): string {
    if (item.summary.extraBadge && item.summary.extraBadge.length > 0) {
      return item.summary.extraBadge;
    }
    const active = item.summary.workingCount + item.summary.needsYouCount;
    if (active <= 0) {
      return '';
    }
    if (item.backend === 'herdr') {
      return t('herdr.host.terminalsCount', buildI18nParams('count', active));
    }
    if (item.backend === 'rex') {
      return t('rex.host.blocksCount', buildI18nParams('count', active));
    }
    return t('tmux.host.panesCount', buildI18nParams('count', active));
  }

  private async reconnectSshHost(protocol: BackendKind, host: SshHostRecord): Promise<void> {
    if (this.isHostReconnecting(host.id)) {
      return;
    }
    this.store.kits?.haptics.impact('light');
    this.reconnectingIds = this.reconnectingIds.concat(host.id);
    try {
      await this.shell.connectHost(protocol, host.id);
      const plugin = this.shell.getPlugin(protocol);
      const matched = plugin?.listHosts().find((h: UnifiedHostSummary) => h.hostId === host.id);
      if (matched && matched.connected) {
        showToastMessage(t('hosts.tab.connectedTo', buildI18nParams('name', host.name)), 1800, this.getUIContext());
      } else {
        showToastMessage(t('hosts.tab.couldNotReach', buildI18nParams('name', host.name)), 2200, this.getUIContext());
      }
    } finally {
      this.reconnectingIds = this.reconnectingIds.filter((id: string) => id !== host.id);
    }
  }

  private disconnectSshHost(protocol: BackendKind, host: SshHostRecord): void {
    this.store.kits?.haptics.impact('light');
    this.shell.disconnectHost(protocol, host.id);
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
        title: protocol === 'herdr'
          ? t('herdr.host.deleteConfirmTitle')
          : (protocol === 'tmux'
            ? t('tmux.host.removeHost')
            : (protocol === 'rex' ? t('rex.host.removeHost') : t('ssh.host.removeHost'))),
        message: protocol === 'herdr'
          ? t('herdr.host.deleteConfirmBody')
          : (protocol === 'tmux'
            ? t('tmux.host.removeHostConfirm', buildI18nParams('name', host.name))
            : (protocol === 'rex'
              ? t('rex.host.removeHostConfirm', buildI18nParams('name', host.name))
              : t('ssh.host.removeHostConfirm', buildI18nParams('name', host.name)))),
        confirmLabel: protocol === 'herdr'
          ? t('herdr.host.actionDelete')
          : (protocol === 'tmux'
            ? t('tmux.host.removeHost')
            : (protocol === 'rex' ? t('rex.host.removeHost') : t('ssh.host.removeHost'))),
        cancelLabel: t('common.cancel'),
        destructive: true,
        onConfirm: () => {
          void this.shell.removeHost(protocol, host.id).then(() => {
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
    AppIconButton({
      symbol: $r('sys.symbol.plus'),
      iconSize: AppIconSize.LG,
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
    Row({ space: AppSpacing.XS }) {
      AppSwipeActionButton({
        symbol: $r('sys.symbol.arrow_clockwise'),
        label: t('hosts.devices.reconnect'),
        bgColor: appAccent.accent,
        fgColor: $r('app.color.orca_button_primary_fg'),
        a11yLabel: t('hosts.tab.reconnectDeviceA11y', buildI18nParams('name', this.store.displayHostName(host.id, host.name))),
        onTap: () => {
          void this.reconnectDevice(host);
        }
      })
      AppSwipeActionButton({
        symbol: $r('sys.symbol.gearshape'),
        label: t('hosts.tab.network'),
        bgColor: $r('app.color.orca_button_secondary_bg'),
        fgColor: $r('app.color.orca_button_secondary_fg'),
        a11yLabel: t('hosts.tab.networkSettingsA11y', buildI18nParams('name', this.store.displayHostName(host.id, host.name))),
        onTap: () => this.openNetworkSettings(host)
      })
    }
    .height('100%')
    .padding({ left: AppSpacing.SM })
  }

  @Builder
  private sshSwipeActions(protocol: SshProtocolKind, host: SshHostRecord) {
    Row({ space: AppSpacing.XS }) {
      AppSwipeActionButton({
        symbol: $r('sys.symbol.arrow_clockwise'),
        label: t('hosts.devices.reconnect'),
        bgColor: appAccent.accent,
        fgColor: $r('app.color.orca_button_primary_fg'),
        a11yLabel: t('hosts.tab.reconnectDeviceA11y', buildI18nParams('name', host.name)),
        onTap: () => {
          void this.reconnectSshHost(protocol, host);
        }
      })
      AppSwipeActionButton({
        symbol: $r('sys.symbol.gearshape'),
        label: t('tmux.host.edit'),
        bgColor: $r('app.color.orca_button_secondary_bg'),
        fgColor: $r('app.color.orca_button_secondary_fg'),
        a11yLabel: `${host.name} · ${t('tmux.host.edit')}`,
        onTap: () => {
          this.onOpenProtocolPair(protocol, host.id);
        }
      })
    }
    .height('100%')
    .padding({ left: AppSpacing.SM })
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
  private sshContextMenu(item: ExternalHostCardItem) {
    buildSshHostOverflowMenu(
      item.summary.connected,
      () => this.onOpenProtocolHost(item.backend, item.record.id),
      () => this.onOpenProtocolPair(item.backend, item.record.id),
      () => void this.reconnectSshHost(item.backend, item.record),
      () => this.copySshEndpoint(item.record),
      () => this.disconnectSshHost(item.backend, item.record),
      () => this.confirmRemoveSshHost(item.backend, item.record)
    );
  }

  @Builder
  private protocolSectionHeader(title: string, count: number, onAdd: () => void) {
    Row({ space: AppSpacing.SM }) {
      Text(`${title} · ${count}`)
        .fontSize($r('app.float.orca_meta_size'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.orca_muted'))
        .layoutWeight(1)
      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.plus'))
          .fontSize(AppIconSize.XS)
          .fontColor([appAccent.accent])
        Text(t('hosts.tab.addShort'))
          .fontSize($r('app.float.orca_meta_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor(appAccent.accent)
      }
      .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: 4, bottom: 4 })
      .borderRadius(AppRadius.PILL)
      .backgroundColor($r('app.color.orca_accent'))
      .onClick(() => onAdd())
    }
    .width('100%')
    .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
    .padding({ top: AppSpacing.MD, bottom: AppSpacing.XS })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private summaryHeader() {
    Column() {
      Column() {
        AppGroupedCard({ cardPadding: AppSpacing.LG }) {
          Column({ space: AppSpacing.MD }) {
            Row({ space: AppSpacing.MD }) {
              PodPilotGlassIcon({
                symbol: $r('sys.symbol.computer_host_fill'),
                badgeSize: 46,
                glyphSize: AppIconSize.XXL,
                variant: this.totalConnectedCount() > 0 ? 'vivid' : 'tinted',
                showGlow: this.totalConnectedCount() > 0,
                effect: 'hierarchical',
                effectActive: this.refreshing
              })

              Column({ space: AppSpacing.XXS }) {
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

            Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(AppSpacing.XSM), cross: LengthMetrics.vp(AppSpacing.XSM) } }) {
              ForEach(
                this.sshPlugins(),
                (plugin: BackendPlugin) => {
                  if (plugin.getHostStats().hostCount > 0) {
                    AppStatusPill({
                      label: `${plugin.descriptor.displayName} · ${this.pluginConnectedCount(plugin)}/${plugin.getHostStats().hostCount}`,
                      tone: this.pluginConnectedCount(plugin) > 0 ? 'accent' : 'muted'
                    })
                  }
                },
                (plugin: BackendPlugin) => `pill:${plugin.descriptor.kind}:${plugin.getHostStats().onlineHostCount}:${plugin.getHostStats().hostCount}`
              )
              if (this.store.hosts.length > 0) {
                AppStatusPill({
                  label: `Orca · ${this.connectedCount()}/${this.store.hosts.length}`,
                  tone: this.connectedCount() > 0 ? 'accent' : 'muted'
                })
              }
            }
            .width('100%')

            AppSecondaryButton({
              label: this.refreshing ? t('hosts.tab.refreshing') : t('hosts.tab.refreshAll'),
              leadingSymbol: $r('sys.symbol.arrow_clockwise'),
              buttonHeight: AppTouch.COMPACT_CHIP,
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
    .padding({ top: AppSpacing.SM, bottom: AppSpacing.XS })
  }

  @Builder
  private sshSectionItems(protocol: SshProtocolKind, items: ExternalHostCardItem[]) {
    if (this.effectiveLanes() <= 1) {
      ForEach(items, (item: ExternalHostCardItem) => {
        ListItem() {
          Column() {
            SshHostCard({
              protocol: protocol,
              host: item.record,
              status: item.summary.status,
              errorText: item.summary.error,
              reconnecting: this.isHostReconnecting(item.record.id),
              activeCountLabel: this.sshActiveCountLabel(item),
              needsYouCount: item.summary.needsYouCount,
              demoMode: this.store.demoModeEnabled,
              breakpoint: this.effectiveBreakpoint(),
              onOpenHost: () => this.onOpenProtocolHost(protocol, item.record.id),
              onEditHost: () => this.onOpenProtocolPair(protocol, item.record.id),
              onReconnect: () => void this.reconnectSshHost(protocol, item.record),
              onDisconnect: () => this.disconnectSshHost(protocol, item.record),
              onCopyEndpoint: () => this.copySshEndpoint(item.record),
              onRemove: () => this.confirmRemoveSshHost(protocol, item.record)
            })
          }
          .width('100%')
          .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
        }
        .width('100%')
        .swipeAction({
          end: {
            builder: () => {
              this.sshSwipeActions(protocol, item.record);
            }
          },
          edgeEffect: SwipeEdgeEffect.Spring
        })
      }, (item: ExternalHostCardItem) =>
        `${protocol}:${item.record.id}:${item.summary.status}:${item.summary.needsYouCount}:${this.isHostReconnecting(item.record.id) ? 1 : 0}:${this.effectiveBreakpoint()}`
      )
    } else {
      ForEach(
        chunkGridRows(items, this.effectiveLanes()),
        (row: ExternalHostCardItem[]) => {
          ListItem() {
            Column() {
              Flex({
                direction: FlexDirection.Row,
                alignItems: ItemAlign.Stretch,
                space: { main: LengthMetrics.vp(AppSpacing.MD) }
              }) {
                ForEach(row, (item: ExternalHostCardItem) => {
                  Column() {
                    SshHostCardUpper({
                      protocol: protocol,
                      host: item.record,
                      status: item.summary.status,
                      errorText: item.summary.error,
                      reconnecting: this.isHostReconnecting(item.record.id),
                      activeCountLabel: this.sshActiveCountLabel(item),
                      needsYouCount: item.summary.needsYouCount,
                      demoMode: this.store.demoModeEnabled,
                      breakpoint: this.effectiveBreakpoint(),
                      onOpenHost: () => this.onOpenProtocolHost(protocol, item.record.id),
                      onEditHost: () => this.onOpenProtocolPair(protocol, item.record.id),
                      onReconnect: () => void this.reconnectSshHost(protocol, item.record),
                      onDisconnect: () => this.disconnectSshHost(protocol, item.record),
                      onCopyEndpoint: () => this.copySshEndpoint(item.record),
                      onRemove: () => this.confirmRemoveSshHost(protocol, item.record)
                    })

                    SshHostCardActions({
                      reconnecting: this.isHostReconnecting(item.record.id),
                      onOpenHost: () => this.onOpenProtocolHost(protocol, item.record.id),
                      onEditHost: () => this.onOpenProtocolPair(protocol, item.record.id),
                      onReconnect: () => void this.reconnectSshHost(protocol, item.record)
                    })
                      .margin({ top: AppSpacing.MD })
                  }
                  .layoutWeight(1)
                  .justifyContent(FlexAlign.SpaceBetween)
                  .alignItems(HorizontalAlign.Start)
                  .padding(responsiveCardPadding(this.effectiveBreakpoint()))
                  .backgroundColor(appAccent.cardBg)
                  .borderRadius(AppRadius.CARD)
                  .border({ width: 0.5, color: appAccent.cardBorder })
                  .hoverEffect(HoverEffect.Highlight)
                  .accessibilityGroup(true)
                  .bindContextMenu(
                    this.sshContextMenu(item),
                    ResponseType.LongPress,
                    appContextMenuOptions()
                  )
                }, (item: ExternalHostCardItem) =>
                  `${protocol}:${item.record.id}:${item.summary.status}:${item.summary.needsYouCount}:${this.isHostReconnecting(item.record.id) ? 1 : 0}:${this.effectiveBreakpoint()}`
                )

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
        (row: ExternalHostCardItem[]) => `${protocol}:${row.map((item: ExternalHostCardItem) =>
          `${item.record.id}:${item.summary.status}:${this.isHostReconnecting(item.record.id) ? 1 : 0}`
        ).join('|')}:${this.effectiveLanes()}:${this.effectiveBreakpoint()}`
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
          bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.XL)
        })
      } else {
        Refresh({ refreshing: this.refreshing!! }) {
          List({ space: AppSpacing.MD, scroller: this.listScroller }) {
            ListItem() {
              this.summaryHeader()
            }
            .width('100%')

            ForEach(
              this.sshPlugins(),
              (plugin: BackendPlugin) => {
                if (this.sshItemsForPlugin(plugin).length > 0) {
                  ListItemGroup({
                    header: this.protocolSectionHeader(
                      plugin.descriptor.displayName,
                      this.sshItemsForPlugin(plugin).length,
                      () => this.onOpenProtocolPair(plugin.descriptor.kind)
                    ),
                    space: AppSpacing.MD
                  }) {
                    this.sshSectionItems(plugin.descriptor.kind, this.sshItemsForPlugin(plugin))
                  }
                }
              },
              (plugin: BackendPlugin) => `section:${plugin.descriptor.kind}:${plugin.getRevision()}:${plugin.getHostStats().hostCount}`
            )

            if (this.store.hosts.length > 0) {
              ListItemGroup({
                header: this.protocolSectionHeader(t('settings.harmony.orca.title'), this.store.hosts.length, () => this.onOpenPairSheet()),
                space: AppSpacing.MD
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
                            space: { main: LengthMetrics.vp(AppSpacing.MD) }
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
                                  .margin({ top: AppSpacing.MD })
                              }
                              .layoutWeight(1)
                              .justifyContent(FlexAlign.SpaceBetween)
                              .alignItems(HorizontalAlign.Start)
                              .padding(responsiveCardPadding(this.effectiveBreakpoint()))
                              .backgroundColor(appAccent.cardBg)
                              .borderRadius(AppRadius.CARD)
                              .border({ width: 0.5, color: appAccent.cardBorder })
                              .hoverEffect(HoverEffect.Highlight)
                              .accessibilityGroup(true)
                              .bindContextMenu(
                                this.hostContextMenu(host),
                                ResponseType.LongPress,
                                appContextMenuOptions()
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
            bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.XL)
          })
          .scrollBar(appScrollBarState(this.effectiveBreakpoint(), getWindowMetrics().is2in1))
          .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), getWindowMetrics().is2in1))
          .fadingEdge(true)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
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
    .bindSheet(this.networkSheetOpen!!, this.networkSheetBuilder(), appSheetOptions(this.effectiveBreakpoint(), SheetSize.LARGE))
  }
}
