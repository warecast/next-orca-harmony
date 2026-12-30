import { UnifiedInboxItem } from '../../application/unified-inbox';
import { abbreviateHerdrCwd, HerdrHostRecord } from '../../backends/herdr/herdr-host-config';
import {
  groupHerdrTerminalsByProject,
  HerdrProjectGroup,
  HerdrProjectTerminalInput
} from '../../backends/herdr/herdr-projects';
import {
  classifyHerdrAttention,
  herdrDisplayCwd,
  herdrDisplayTitle,
  HerdrMachineInfo,
  HerdrTemplateInfo,
  HerdrTerminalInfo
} from '../../backends/herdr/herdr-protocol';
import { HerdrConnectionStatus, herdrStore } from '../../backends/herdr/herdr-session-store';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { showToastMessage } from '../../ui/Feedback';
import {
  OrcaFilterChip,
  OrcaGroupedCard,
  OrcaIconButton,
  OrcaPillTone,
  OrcaPrimaryButton,
  OrcaStatusPill,
  OrcaTextField
} from '../../ui/OrcaPrimitives';
import { orcaSheetOptions } from '../../ui/OrcaSheet';
import {
  horizontalInset,
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTypography,
  orcaScrollBarState,
  orcaScrollBarWidth,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { EmptyStateView, PageHeaderBar, StatusDot } from '../../ui/StatusViews';
import { OrcaSwipeActionButton } from '../../ui/SwipeRows';
import { BACKEND_HERDR } from '../../backends/core/backend-types';
import { ShellStore } from '../../state/ShellStore';
import { HerdrAgentRow, HerdrProjectSectionHeader } from './HerdrNativeRows';
import { SshTerminalContent } from '../ssh/SshTerminalScreen';
import { appAccent } from '../../ui/AppAccentTheme';

function statusLabelForHost(status: HerdrConnectionStatus): string {
  if (status === 'ready') {
    return t('herdr.host.statusOnline');
  }
  if (status === 'connecting') {
    return t('herdr.host.statusConnecting');
  }
  if (status === 'reconnecting') {
    return t('herdr.host.statusReconnecting');
  }
  if (status === 'auth-failed') {
    return t('herdr.host.statusAuthFailed');
  }
  if (status === 'hc-missing') {
    return t('herdr.host.statusHcMissing');
  }
  if (status === 'error') {
    return t('herdr.host.statusError');
  }
  return t('herdr.host.statusOffline');
}

function statusDotForHost(status: HerdrConnectionStatus): string {
  if (status === 'ready') {
    return 'ready';
  }
  if (status === 'connecting' || status === 'reconnecting') {
    return 'working';
  }
  if (status === 'auth-failed' || status === 'hc-missing' || status === 'error') {
    return 'waiting';
  }
  return 'inactive';
}

function badgeLabelForTerm(term: HerdrTerminalInfo): string {
  const bucket = classifyHerdrAttention(term);
  if (bucket === 'needs_you') {
    return term.status?.kind
      ? `${t('herdr.host.badgeNeedsYou')} · ${term.status.kind}`
      : t('herdr.host.badgeNeedsYou');
  }
  if (bucket === 'working') {
    return t('herdr.host.badgeWorking');
  }
  if (bucket === 'error') {
    return t('herdr.host.badgeError');
  }
  if (bucket === 'done') {
    return t('herdr.host.badgeDone');
  }
  return t('herdr.host.badgeIdle');
}

function badgeToneForTerm(term: HerdrTerminalInfo): OrcaPillTone {
  const bucket = classifyHerdrAttention(term);
  if (bucket === 'needs_you') {
    return 'question';
  }
  if (bucket === 'working') {
    return 'working';
  }
  if (bucket === 'error') {
    return 'destructive';
  }
  if (bucket === 'done') {
    return 'done';
  }
  return 'muted';
}

function statusDotForTerm(term: HerdrTerminalInfo): string {
  const bucket = classifyHerdrAttention(term);
  if (bucket === 'needs_you' || bucket === 'error') {
    return 'waiting';
  }
  if (bucket === 'working') {
    return 'working';
  }
  if (bucket === 'done') {
    return 'ready';
  }
  return 'inactive';
}

@ComponentV2
export struct HerdrHostScreen {
  @Param shell: ShellStore = new ShellStore();
  @Param hostId: string = '';
  @Param fontSize: number = 13;
  @Param fontFamily: string = 'system';
  @Param lineHeight: number = 1.0;
  @Param fontWeight: number = 400;
  @Param isDark: boolean = true;
  @Param disableInnerSplit: boolean = false;
  @Param initialNewCwd: string = '';
  @Event onBack: () => void = () => {};
  @Event onEditHost: (hostId: string) => void = () => {};
  @Event onOpenTerminal: (hostId: string, address: string) => void = () => {};
  @Event onFontSizeChange: (size: number) => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};

  @Local private showAll: boolean = false;
  @Local private groupMode: 'project' | 'flat' = 'project';
  @Local private collapsedProjects: string[] = [];
  @Local private selectedMachine: string = '';
  @Local private selectedAddress: string = '';
  @Local private refreshing: boolean = false;
  @Local private newSheetOpen: boolean = false;
  @Local private customCommand: string = '';
  @Local private newCwd: string = '';
  @Local private newName: string = '';
  @Local private newTask: string = '';
  @Local private selectedTemplate: string = '';
  @Local private launching: boolean = false;
  @Local private containerWidthVp: number = 0;

  private readonly metrics: WindowMetricsState = getWindowMetrics();

  private get isSplitLayout(): boolean {
    return !this.disableInnerSplit && this.containerWidthVp >= 720;
  }

  private get host(): HerdrHostRecord | undefined {
    const _rev = herdrStore.rev;
    void _rev;
    return herdrStore.getHost(this.hostId);
  }

  private get connStatus(): HerdrConnectionStatus {
    const _rev = herdrStore.rev;
    void _rev;
    return herdrStore.getStatus(this.hostId);
  }

  private get connError(): string {
    const _rev = herdrStore.rev;
    void _rev;
    return herdrStore.getError(this.hostId);
  }

  private get machines(): HerdrMachineInfo[] {
    const _rev = herdrStore.rev;
    void _rev;
    return herdrStore.getMachines(this.hostId);
  }

  private get templates(): HerdrTemplateInfo[] {
    const _rev = herdrStore.rev;
    void _rev;
    return herdrStore.getTemplates(this.hostId);
  }

  private get filteredTerminals(): HerdrTerminalInfo[] {
    const _rev = herdrStore.rev;
    void _rev;
    const all = herdrStore.getInboxTerminals(this.hostId);
    return all.filter((term: HerdrTerminalInfo) => {
      if (!this.showAll && term.isFinished) {
        return false;
      }
      if (this.selectedMachine.length > 0 && term.machineName !== this.selectedMachine) {
        return false;
      }
      return true;
    });
  }

  private get projectGroups(): HerdrProjectGroup[] {
    const _rev = herdrStore.rev;
    void _rev;
    const hostName = this.host?.name ?? this.hostId;
    const terms = this.filteredTerminals;
    const entries: HerdrProjectTerminalInput[] = [];
    for (let i = 0; i < terms.length; i++) {
      entries.push({ hostId: this.hostId, hostName: hostName, term: terms[i] });
    }
    return groupHerdrTerminalsByProject(entries, '', !this.showAll);
  }

  private isProjectCollapsed(key: string): boolean {
    return this.collapsedProjects.indexOf(key) >= 0;
  }

  private toggleProjectCollapsed(key: string): void {
    const idx = this.collapsedProjects.indexOf(key);
    const next = this.collapsedProjects.slice();
    if (idx >= 0) {
      next.splice(idx, 1);
    } else {
      next.push(key);
    }
    this.collapsedProjects = next;
  }

  private openNewInProject(cwd: string): void {
    this.newCwd = cwd;
    this.newSheetOpen = true;
  }

  aboutToAppear(): void {
    if (this.initialNewCwd.trim().length > 0) {
      this.newCwd = this.initialNewCwd.trim();
      this.newSheetOpen = true;
    }
    if (this.hostId.length > 0) {
      void this.ensureConnected();
    }
  }

  private async ensureConnected(): Promise<void> {
    const challenge = await herdrStore.connectHost(this.hostId);
    if (!challenge) {
      return;
    }
    const isMismatch = challenge.errorCode === 'host_key_mismatch';
    const title = isMismatch ? t('herdr.pair.hostKeyMismatchTitle') : t('herdr.pair.hostKeyUnknownTitle');
    const body = isMismatch ? t('herdr.pair.hostKeyMismatchBody') : t('herdr.pair.hostKeyUnknownBody');
    try {
      this.getUIContext().showAlertDialog({
        title,
        message: `${body}\n\n${challenge.keyType}\n${challenge.fingerprint}`,
        autoCancel: true,
        alignment: DialogAlignment.Center,
        primaryButton: { value: t('common.cancel'), action: () => {} },
        secondaryButton: {
          value: t('herdr.pair.trustAndConnect'),
          fontColor: isMismatch ? $r('app.color.orca_destructive') : appAccent.accent,
          action: () => {
            void herdrStore.acceptHostKeyAndReconnect(this.hostId, challenge.fingerprint, challenge.keyType);
          }
        }
      });
    } catch {
      // Ignore dialog error
    }
  }

  private async handleRefresh(): Promise<void> {
    this.refreshing = true;
    try {
      if (this.connStatus !== 'ready') {
        await this.ensureConnected();
      } else {
        await herdrStore.refreshMetadata(this.hostId);
      }
    } finally {
      this.refreshing = false;
    }
  }

  private selectOrOpenTerminal(term: HerdrTerminalInfo): void {
    if (this.isSplitLayout) {
      this.selectedAddress = term.address;
    } else {
      this.onOpenTerminal(this.hostId, term.address);
    }
  }

  private confirmDeleteHost(): void {
    try {
      this.getUIContext().showAlertDialog({
        title: t('herdr.host.deleteConfirmTitle'),
        message: t('herdr.host.deleteConfirmBody'),
        autoCancel: true,
        alignment: DialogAlignment.Center,
        primaryButton: { value: t('common.cancel'), action: () => {} },
        secondaryButton: {
          value: t('herdr.host.actionDelete'),
          fontColor: $r('app.color.orca_destructive'),
          action: () => {
            void herdrStore.removeHost(this.hostId).then(() => {
              this.onBack();
            });
          }
        }
      });
    } catch {
      // Ignore dialog error
    }
  }

  private confirmKillTerm(term: HerdrTerminalInfo): void {
    try {
      this.getUIContext().showAlertDialog({
        title: t('herdr.host.killConfirmTitle'),
        message: `${herdrDisplayTitle(term)} (${term.address})\n\n${t('herdr.host.killConfirmBody')}`,
        autoCancel: true,
        alignment: DialogAlignment.Center,
        primaryButton: { value: t('common.cancel'), action: () => {} },
        secondaryButton: {
          value: t('herdr.host.actionKill'),
          fontColor: $r('app.color.orca_destructive'),
          action: () => {
            void herdrStore.killTerminal(this.hostId, term.address).then(() => {
              if (this.selectedAddress === term.address) {
                this.selectedAddress = '';
              }
              showToastMessage(t('herdr.terminal.killed'), 1600, this.getUIContext());
            }).catch((err: Error) => {
              showToastMessage(err.message, 2000, this.getUIContext());
            });
          }
        }
      });
    } catch {
      // Ignore dialog error
    }
  }

  private async launchNewTerminal(): Promise<void> {
    if (this.launching) {
      return;
    }
    this.launching = true;
    try {
      let argv: string[] = [];
      if (this.selectedTemplate.length > 0) {
        argv.push(this.selectedTemplate);
        if (this.newTask.trim().length > 0) {
          argv.push(this.newTask.trim());
        }
      } else if (this.customCommand.trim().length > 0) {
        argv = this.customCommand.trim().split(/\s+/).filter((s: string) => s.length > 0);
      }
      const created = await herdrStore.runTerminal(this.hostId, {
        argv: argv.length > 0 ? argv : undefined,
        cwd: this.newCwd.trim().length > 0 ? this.newCwd.trim() : undefined,
        name: this.newName.trim().length > 0 ? this.newName.trim() : undefined
      });
      this.newSheetOpen = false;
      this.customCommand = '';
      this.newTask = '';
      this.newName = '';
      this.selectedTemplate = '';
      if (created) {
        this.selectOrOpenTerminal(created);
      }
    } catch (err) {
      showToastMessage(err instanceof Error ? err.message : String(err), 2200, this.getUIContext());
    } finally {
      this.launching = false;
    }
  }

  @Builder
  private headerTrailing() {
    Row({ space: OrcaSpacing.XS }) {
      OrcaIconButton({
        symbol: $r('sys.symbol.plus'),
        iconSize: OrcaIconSize.LG,
        glass: true,
        iconColor: appAccent.accent,
        isEnabled: this.connStatus === 'ready',
        a11yLabel: t('herdr.host.newTerminal'),
        onTap: () => {
          this.newSheetOpen = true;
        }
      })
      OrcaIconButton({
        symbol: $r('sys.symbol.ellipsis_circle'),
        iconSize: OrcaIconSize.LG,
        glass: true,
        a11yLabel: t('common.more'),
        onTap: () => {}
      })
        .bindMenu([
          {
            value: t('herdr.host.actionEdit'),
            action: () => this.onEditHost(this.hostId)
          },
          {
            value: t('hosts.devices.reconnect'),
            action: () => void this.ensureConnected()
          },
          {
            value: t('herdr.host.actionDelete'),
            action: () => this.confirmDeleteHost()
          }
        ])
    }
  }

  @Builder
  private newTerminalSheet() {
    Column({ space: OrcaSpacing.MD }) {
      Text(t('herdr.host.newSheetTitle'))
        .fontSize($r('app.float.orca_navtitle_size'))
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.orca_foreground'))
        .width('100%')

      Scroll() {
        Column({ space: OrcaSpacing.MD }) {
          Flex({ wrap: FlexWrap.Wrap }) {
            OrcaFilterChip({
              label: t('herdr.host.plainShell'),
              selected: this.selectedTemplate.length === 0,
              onTap: () => { this.selectedTemplate = ''; }
            })
              .margin({ right: OrcaSpacing.XS, bottom: OrcaSpacing.XS })
            ForEach(this.templates, (tpl: HerdrTemplateInfo) => {
              OrcaFilterChip({
                label: tpl.name,
                selected: this.selectedTemplate === tpl.name,
                onTap: () => { this.selectedTemplate = tpl.name; }
              })
                .margin({ right: OrcaSpacing.XS, bottom: OrcaSpacing.XS })
            }, (tpl: HerdrTemplateInfo) => tpl.name)
          }
          .width('100%')

          if (this.selectedTemplate.length > 0) {
            OrcaTextField({
              label: t('herdr.host.labelTask'),
              value: this.newTask,
              placeholder: t('herdr.host.placeholderTask'),
              onChange: (val: string) => { this.newTask = val; }
            })
          } else {
            OrcaTextField({
              label: t('herdr.host.customCommand'),
              value: this.customCommand,
              placeholder: t('herdr.host.placeholderCommand'),
              monospace: true,
              onChange: (val: string) => { this.customCommand = val; }
            })
          }

          OrcaTextField({
            label: t('herdr.host.labelTermName'),
            value: this.newName,
            placeholder: t('herdr.host.placeholderTermName'),
            onChange: (val: string) => { this.newName = val; }
          })

          OrcaTextField({
            label: t('herdr.host.labelCwd'),
            value: this.newCwd,
            placeholder: t('herdr.host.placeholderCwd'),
            monospace: true,
            onChange: (val: string) => { this.newCwd = val; }
          })

          OrcaPrimaryButton({
            label: t('herdr.host.launch'),
            loading: this.launching,
            isEnabled: !this.launching,
            onTap: () => void this.launchNewTerminal()
          })
        }
        .width('100%')
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding(OrcaSpacing.LG)
    .backgroundColor($r('app.color.orca_grouped'))
  }

  @Builder
  private termSwipeActions(term: HerdrTerminalInfo) {
    Row({ space: OrcaSpacing.XS }) {
      OrcaSwipeActionButton({
        symbol: $r('sys.symbol.stop_circle'),
        label: t('herdr.host.actionInterrupt'),
        bgColor: appAccent.accent,
        fgColor: $r('app.color.orca_button_primary_fg'),
        a11yLabel: t('herdr.host.actionInterrupt'),
        onTap: () => {
          void herdrStore.interruptTerminal(this.hostId, term.address).catch(() => {});
        }
      })
      OrcaSwipeActionButton({
        symbol: $r('sys.symbol.trash'),
        label: t('herdr.host.actionKill'),
        bgColor: $r('app.color.orca_destructive'),
        fgColor: $r('app.color.orca_on_destructive'),
        a11yLabel: t('herdr.host.actionKill'),
        onTap: () => this.confirmKillTerm(term)
      })
    }
    .height('100%')
    .padding({ left: OrcaSpacing.SM })
  }

  @Builder
  private projectGroupHeader(group: HerdrProjectGroup) {
    HerdrProjectSectionHeader({
      name: group.name,
      showHostName: false,
      count: group.items.length,
      collapsed: this.isProjectCollapsed(group.key),
      onToggle: () => this.toggleProjectCollapsed(group.key),
      onNewInProject: () => this.openNewInProject(group.path)
    })
  }

  @Builder
  private inboxPane() {
    Column({ space: 0 }) {
      // Status banner if error / non-ready
      if (this.connStatus !== 'ready' && this.connError.length > 0) {
        Row({ space: OrcaSpacing.SM }) {
          StatusDot({ state: statusDotForHost(this.connStatus), dotSize: 8 })
          Text(this.connError)
            .fontSize($r('app.float.orca_footnote_size'))
            .fontColor($r('app.color.orca_destructive'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.SM, bottom: OrcaSpacing.SM })
        .backgroundColor($r('app.color.orca_diff_deleted_bg'))
      }

      // Filter chips (Active/All + federated machines)
      Scroll() {
        Row({ space: OrcaSpacing.XS }) {
          OrcaFilterChip({
            label: t('herdr.host.filterActive'),
            selected: !this.showAll,
            onTap: () => { this.showAll = false; }
          })
          OrcaFilterChip({
            label: t('herdr.host.filterAll'),
            selected: this.showAll,
            onTap: () => { this.showAll = true; }
          })
          OrcaFilterChip({
            label: t('herdr.group.byProject'),
            selected: this.groupMode === 'project',
            onTap: () => { this.groupMode = 'project'; }
          })
          OrcaFilterChip({
            label: t('herdr.group.flat'),
            selected: this.groupMode === 'flat',
            onTap: () => { this.groupMode = 'flat'; }
          })
          if (this.machines.length > 0) {
            OrcaFilterChip({
              label: t('herdr.host.filterAllMachines'),
              selected: this.selectedMachine.length === 0,
              onTap: () => { this.selectedMachine = ''; }
            })
            ForEach(this.machines, (m: HerdrMachineInfo) => {
              OrcaFilterChip({
                label: m.name,
                selected: this.selectedMachine === m.name,
                onTap: () => { this.selectedMachine = m.name; }
              })
            }, (m: HerdrMachineInfo) => m.name)
          }
        }
        .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.SM, bottom: OrcaSpacing.SM })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')

      if (this.filteredTerminals.length === 0) {
        Column() {
          EmptyStateView({
            symbolIcon: $r('sys.symbol.desktop'),
            title: this.showAll ? t('herdr.host.emptyAll') : t('herdr.host.emptyActive'),
            subtitle: t('herdr.host.emptySubtitle'),
            actionLabel: this.connStatus === 'ready' ? t('herdr.host.newTerminal') : t('hosts.devices.reconnect'),
            onAction: () => {
              if (this.connStatus === 'ready') {
                this.newSheetOpen = true;
              } else {
                void this.ensureConnected();
              }
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
      } else if (this.groupMode === 'project') {
        Refresh({ refreshing: this.refreshing!! }) {
          List({ space: OrcaSpacing.MD }) {
            ForEach(
              this.projectGroups,
              (group: HerdrProjectGroup) => {
                ListItemGroup({
                  header: this.projectGroupHeader(group)
                }) {
                  if (!this.isProjectCollapsed(group.key)) {
                    ListItem() {
                      OrcaGroupedCard({ cardPadding: 0 }) {
                        ForEach(
                          group.items,
                          (item: UnifiedInboxItem, idx: number) => {
                            Column() {
                              if (idx > 0) {
                                Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 44 })
                              }
                              HerdrAgentRow({
                                item: item,
                                compact: this.isSplitLayout,
                                onOpen: () => {
                                  if (this.isSplitLayout) {
                                    this.selectedAddress = item.terminalAddress;
                                  } else {
                                    this.onOpenTerminal(this.hostId, item.terminalAddress);
                                  }
                                }
                              })
                            }
                            .width('100%')
                          },
                          (item: UnifiedInboxItem) => `${item.key}:${item.attention}:${item.blockedKind}:${item.activityAt}:${item.title}:${this.selectedAddress === item.terminalAddress ? 1 : 0}`
                        )
                      }
                    }
                    .width('100%')
                  }
                }
              },
              (group: HerdrProjectGroup) => `herdr-proj:${group.key}:${group.items.length}:${group.needsYouCount}:${group.workingCount}:${this.isProjectCollapsed(group.key) ? 1 : 0}`
            )
          }
          .width('100%')
          .height('100%')
          .padding({
            left: horizontalInset(this.metrics.windowBreakpoint),
            right: horizontalInset(this.metrics.windowBreakpoint),
            bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, OrcaSpacing.XL)
          })
          .scrollBar(orcaScrollBarState(this.metrics.windowBreakpoint, this.metrics.is2in1))
          .scrollBarWidth(orcaScrollBarWidth(this.metrics.windowBreakpoint, this.metrics.is2in1))
          .edgeEffect(EdgeEffect.Spring)
        }
        .layoutWeight(1)
        .width('100%')
        .onRefreshing(() => void this.handleRefresh())
      } else {
        Refresh({ refreshing: this.refreshing!! }) {
          List({ space: OrcaSpacing.SM }) {
            ForEach(this.filteredTerminals, (term: HerdrTerminalInfo) => {
              ListItem() {
                Column() {
                  OrcaGroupedCard({
                    cardPadding: OrcaSpacing.MD,
                    cardColor: this.isSplitLayout && this.selectedAddress === term.address
                      ? $r('app.color.orca_accent')
                      : $r('app.color.orca_card')
                  }) {
                    Column({ space: OrcaSpacing.XS }) {
                      Row({ space: OrcaSpacing.SM }) {
                        StatusDot({ state: statusDotForTerm(term), dotSize: 8 })
                        Text(herdrDisplayTitle(term))
                          .fontSize($r('app.float.orca_rowtitle_size'))
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('app.color.orca_foreground'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .layoutWeight(1)
                        OrcaStatusPill({
                          label: badgeLabelForTerm(term),
                          tone: badgeToneForTerm(term)
                        })
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)

                      Row({ space: OrcaSpacing.XS }) {
                        Text(term.address)
                          .fontFamily(OrcaTypography.MONO_FAMILY)
                          .fontSize($r('app.float.orca_badge_size'))
                          .fontColor($r('app.color.orca_muted'))
                        if (abbreviateHerdrCwd(herdrDisplayCwd(term)).length > 0) {
                          Text('·')
                            .fontSize($r('app.float.orca_badge_size'))
                            .fontColor($r('app.color.orca_text_tertiary'))
                          Text(abbreviateHerdrCwd(herdrDisplayCwd(term)))
                            .fontFamily(OrcaTypography.MONO_FAMILY)
                            .fontSize($r('app.float.orca_badge_size'))
                            .fontColor($r('app.color.orca_muted'))
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .layoutWeight(1)
                        }
                      }
                      .width('100%')

                      if (term.status?.msg) {
                        Text(term.status.msg)
                          .fontSize($r('app.float.orca_footnote_size'))
                          .fontColor($r('app.color.orca_muted'))
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width('100%')
                      }
                    }
                    .width('100%')
                    .alignItems(HorizontalAlign.Start)
                  }
                }
                .width('100%')
                .onClick(() => this.selectOrOpenTerminal(term))
              }
              .swipeAction({
                end: {
                  builder: () => {
                    this.termSwipeActions(term);
                  }
                },
                edgeEffect: SwipeEdgeEffect.Spring
              })
            }, (term: HerdrTerminalInfo) => `${term.address}:${term.status?.state ?? ''}:${term.statusMs}:${term.isFinished ? 1 : 0}:${this.selectedAddress === term.address ? 1 : 0}`)
          }
          .width('100%')
          .height('100%')
          .padding({
            left: horizontalInset(this.metrics.windowBreakpoint),
            right: horizontalInset(this.metrics.windowBreakpoint),
            bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, OrcaSpacing.XL)
          })
          .scrollBar(orcaScrollBarState(this.metrics.windowBreakpoint, this.metrics.is2in1))
          .scrollBarWidth(orcaScrollBarWidth(this.metrics.windowBreakpoint, this.metrics.is2in1))
          .edgeEffect(EdgeEffect.Spring)
        }
        .layoutWeight(1)
        .width('100%')
        .onRefreshing(() => void this.handleRefresh())
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
  }

  build() {
    Column({ space: 0 }) {
      PageHeaderBar({
        title: this.host?.name ?? 'Herdr',
        subtitle: this.host
          ? `${statusLabelForHost(this.connStatus)} · ${t('herdr.host.terminalsCount', buildI18nParams('count', herdrStore.getAttentionCounts(this.hostId).total))}`
          : statusLabelForHost(this.connStatus),
        showBack: true,
        backA11y: t('common.back'),
        onBack: () => this.onBack(),
        trailing: () => {
          this.headerTrailing();
        }
      })

      if (this.isSplitLayout) {
        Row({ space: 0 }) {
          Column() {
            this.inboxPane()
          }
          .width(340)
          .height('100%')
          .border({ width: { right: 0.5 }, color: $r('app.color.orca_separator') })

          Column() {
            if (this.selectedAddress.length > 0) {
              SshTerminalContent({
                shell: this.shell,
                backend: BACKEND_HERDR,
                hostId: this.hostId,
                targetId: this.selectedAddress,
                fontSize: this.fontSize,
                fontFamily: this.fontFamily,
                lineHeight: this.lineHeight,
                fontWeight: this.fontWeight,
                isDark: this.isDark,
                onFontSizeChange: this.onFontSizeChange,
                onOpenLink: this.onOpenLink,
                onKilled: () => { this.selectedAddress = ''; }
              })
            } else {
              Column() {
                EmptyStateView({
                  symbolIcon: $r('sys.symbol.desktop'),
                  title: t('herdr.host.selectTerminalTitle'),
                  subtitle: t('herdr.host.selectTerminalSubtitle')
                })
              }
              .width('100%')
              .height('100%')
              .justifyContent(FlexAlign.Center)
            }
          }
          .layoutWeight(1)
          .height('100%')
          .backgroundColor($r('app.color.orca_background'))
        }
        .layoutWeight(1)
        .width('100%')
      } else {
        Column() {
          this.inboxPane()
        }
        .layoutWeight(1)
        .width('100%')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
    .onAreaChange((_old: Area, area: Area) => {
      const w = Number(area.width);
      if (w > 0 && Math.abs(w - this.containerWidthVp) >= 8) {
        this.containerWidthVp = w;
      }
    })
    .bindSheet(this.newSheetOpen!!, this.newTerminalSheet(), orcaSheetOptions(this.metrics.windowBreakpoint, SheetSize.MEDIUM))
  }
}
