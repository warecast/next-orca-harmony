import { SymbolGlyphModifier } from '@kit.ArkUI';
import {
  WorkspaceCardItem,
  WorkspaceHostGroup
} from '../../application/workspace-create-service';
import { t } from '../../i18n/harmony-i18n';
import { resolveAgentIcon } from '../../mobile/agent-icons';
import { CardAgent, ComputerCard } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { WorkspacesFilterState } from '../../platform/contracts';
import { systemKits } from '../../platform/system-kits-facade';
import { AppStore } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { showConfirmDialog, showHarmonySnackBar, showToastMessage } from '../../ui/Feedback';
import { orcaContextMenuOptions } from '../../ui/OrcaMotion';
import { OrcaGroupedCard, OrcaIconButton, OrcaStatusPill } from '../../ui/OrcaPrimitives';
import { normalizeOrcaLiveState, OrcaActivityPill } from '../../ui/OrcaStatusIndicator';
import {
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTouch,
  contentMaxWidth,
  floatingTabBottomClearance,
  horizontalInset,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { EmptyStateView, OfflineBanner, SectionHeaderView, StatusDot } from '../../ui/StatusViews';

@Component
export struct WorkspacesTabView {
  store: AppStore = new AppStore();
  @Prop @Watch('syncFromStore') rev: number = 0;
  @Prop breakpoint: BreakpointType = 'sm';
  @Prop inSplitPane: boolean = false;
  @Prop embeddedInTab: boolean = true;
  onOpenNewWorkspace: () => void = () => {};

  @State private hosts: PairedHost[] = [];
  @State private connectedCount: number = 0;
  @State private filterState: WorkspacesFilterState = {
    groupBy: 'desktop',
    onlyActive: false,
    hideFolders: false,
    searchQuery: ''
  };
  @State private groups: WorkspaceHostGroup[] = [];
  @State private recentItems: WorkspaceCardItem[] = [];
  @State private refreshing: boolean = false;
  @State private selectedHostId: string = '';
  @State private selectedWorkspaceId: string = '';
  @State private selectedPaneId: string = '';
  @State private hasActiveBot: boolean = false;
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;

  aboutToAppear(): void {
    this.store.refreshWorkspacesTab();
    this.syncFromStore();
  }

  private syncFromStore(): void {
    this.hosts = this.store.hosts.slice();
    this.connectedCount = this.store.connectedIds.length;
    this.filterState = this.store.workspacesFilterState;
    this.groups = this.store.workspaceGroups.slice();
    this.recentItems = this.store.recentWorkspaces.slice();
    this.selectedHostId = this.store.currentHost?.id ?? '';
    this.selectedWorkspaceId = this.store.selectedWorkspace ?? '';
    this.selectedPaneId = this.store.currentSession?.paneKey || this.store.currentSession?.id || '';
    this.hasActiveBot = !!(this.store.activeBotRow?.botId || this.store.activeBotId);
  }

  private isWorkspaceSelected(hostId: string, cardId: string): boolean {
    if (this.hasActiveBot || !this.selectedWorkspaceId) {
      return false;
    }
    if (this.selectedWorkspaceId !== cardId) {
      return false;
    }
    if (this.selectedHostId && hostId && this.selectedHostId !== hostId) {
      return false;
    }
    return true;
  }

  private isWorkspaceAgentSelected(hostId: string, cardId: string, pane: string): boolean {
    return this.isWorkspaceSelected(hostId, cardId) && !!pane && pane === this.selectedPaneId;
  }

  private async handleRefresh(): Promise<void> {
    this.refreshing = true;
    try {
      await this.store.refreshAllHosts();
      this.store.refreshWorkspacesTab();
    } finally {
      this.refreshing = false;
    }
  }

  private useFlatRecentList(): boolean {
    return this.filterState.groupBy === 'recent' || this.filterState.searchQuery.trim().length > 0;
  }

  private visibleGroups(): WorkspaceHostGroup[] {
    if (this.groups.length <= 1) {
      return this.groups;
    }
    const nonEmpty = this.groups.filter((g: WorkspaceHostGroup) => g.flatCards.length > 0);
    return nonEmpty.length > 0 ? nonEmpty : this.groups;
  }

  private hasAnyCards(): boolean {
    if (this.useFlatRecentList()) {
      return this.recentItems.length > 0;
    }
    for (const grp of this.groups) {
      if (grp.flatCards.length > 0) {
        return true;
      }
    }
    return false;
  }

  private hasActiveFilters(): boolean {
    return this.filterState.onlyActive ||
      this.filterState.hideFolders ||
      this.filterState.searchQuery.trim().length > 0;
  }

  private cardNeedsYouCount(card: ComputerCard): number {
    let count = 0;
    for (const agent of card.agents) {
      if (
        agent.state === 'waiting' ||
        agent.state === 'blocked' ||
        agent.state === 'permission' ||
        agent.state === 'needs-you'
      ) {
        count++;
      }
    }
    return count;
  }

  private cardStatusText(card: ComputerCard): string {
    const needsYou = this.cardNeedsYouCount(card);
    if (needsYou > 0) {
      return t('home.workspaces.needsYouCount', buildI18nParams('count', needsYou));
    }
    if (card.agents.length > 0) {
      const firstAgent = card.agents[0];
      const countText = t('home.workspaces.agentCount_one', buildI18nParams('count', card.agents.length));
      return firstAgent.stateLabel ? `${countText} · ${firstAgent.stateLabel}` : countText;
    }
    if (card.count > 0) {
      return t('home.workspaces.terminalCount_one', buildI18nParams('count', card.count));
    }
    if (card.active) {
      return t('home.workspaces.active');
    }
    return '';
  }

  private cardStatusColor(card: ComputerCard): Resource {
    const needsYou = this.cardNeedsYouCount(card);
    if (needsYou > 0 || card.state === 'blocked' || card.state === 'permission' || card.state === 'waiting') {
      return $r('app.color.orca_question');
    }
    if (card.state === 'failed' || card.state === 'error') {
      return $r('app.color.orca_destructive');
    }
    if (card.state === 'working' || card.state === 'monitoring') {
      return $r('app.color.orca_working');
    }
    if (card.active || card.state === 'active' || card.state === 'done') {
      return $r('app.color.orca_done');
    }
    return $r('app.color.orca_muted');
  }

  private cardPathSubtitle(card: ComputerCard): string {
    const parts: string[] = [];
    if (card.repo) {
      parts.push(card.repo);
    }
    if (card.path) {
      parts.push(this.store.maskText(card.path));
    } else if (card.meta && card.meta !== card.branch) {
      parts.push(this.store.maskText(card.meta));
    }
    return parts.join(' · ');
  }

  private cardKey(hostId: string, card: ComputerCard): string {
    const sel = this.isWorkspaceSelected(hostId, card.id) ? 1 : 0;
    const paneSig = sel ? this.selectedPaneId : '';
    return `${hostId}:${card.id}:${sel}:${paneSig}:${card.title}:${card.pinned ? 1 : 0}:${card.active ? 1 : 0}:${card.unread ? 1 : 0}:${card.state}:${card.count}:${card.agents.length}:${card.branch ?? ''}`;
  }

  private async openWorkspace(hostId: string, workspaceId: string, pane: string = ''): Promise<void> {
    systemKits.haptics.impact('selection');
    this.hasActiveBot = false;
    this.selectedHostId = hostId;
    this.selectedWorkspaceId = workspaceId;
    this.selectedPaneId = pane;
    this.store.activeBotRow = null;
    this.store.activeBotId = '';
    this.store.activeBotHostId = '';
    const opened = await this.store.openWorkspaceCard(hostId, workspaceId, pane);
    if (opened) {
      this.store.openRoute({
        kind: 'session',
        hostId: hostId,
        worktreeId: workspaceId,
        sessionKey: this.store.currentSession?.id ?? ''
      });
    } else if (this.store.bannerMessage) {
      showHarmonySnackBar(this.getUIContext(), this.store.bannerMessage, true);
    }
  }

  private prepareWorkspaceContext(hostId: string, workspaceId: string): boolean {
    const host = this.store.hosts.find((h: PairedHost) => h.id === hostId);
    if (!host) {
      return false;
    }
    this.store.currentHost = host;
    this.store.workspaces = this.store.hostCatalogs.get(host.id) ?? [];
    this.store.selectedWorkspace = workspaceId;
    return true;
  }

  private openWorkspaceFiles(hostId: string, workspaceId: string, title: string): void {
    systemKits.haptics.impact('selection');
    if (this.prepareWorkspaceContext(hostId, workspaceId)) {
      this.store.openRoute({
        kind: 'files',
        hostId: hostId,
        workspaceId: workspaceId,
        workspaceName: title,
        workspacePath: ''
      });
    }
  }

  private confirmArchiveWorkspace(hostId: string, card: ComputerCard): void {
    const uiContext = this.getUIContext();
    showConfirmDialog({
      title: t('home.workspaces.archiveTitle'),
      message: t('home.workspaces.archiveMessage', buildI18nParams('name', card.title)),
      confirmLabel: t('home.workspaces.archive'),
      cancelLabel: t('common.cancel'),
      destructive: true,
      onConfirm: () => {
        void this.store.archiveWorkspace(hostId, card.id).then((ok: boolean) => {
          if (ok) {
            showToastMessage(t('home.workspaces.archivedToast'), 1800, uiContext);
          } else if (this.store.bannerMessage) {
            showHarmonySnackBar(uiContext, this.store.bannerMessage, true);
          }
        });
      }
    }, uiContext);
  }

  private toggleWorkspacePin(hostId: string, card: ComputerCard): void {
    systemKits.haptics.impact('light');
    const uiContext = this.getUIContext();
    const nextPinned = !card.pinned;
    void this.store.setWorkspacePinned(hostId, card.id, nextPinned).then((ok: boolean) => {
      if (ok) {
        showToastMessage(
          nextPinned
            ? t('home.workspaces.pinnedToast')
            : t('home.workspaces.unpinnedToast'),
          1800,
          uiContext
        );
      } else if (this.store.bannerMessage) {
        showHarmonySnackBar(uiContext, this.store.bannerMessage, true);
      }
    });
  }

  @Builder
  workspaceMenu(hostId: string, card: ComputerCard) {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier(
          card.pinned ? $r('sys.symbol.pin_slash') : $r('sys.symbol.pin')
        ).fontSize(OrcaIconSize.LG).fontColor([$r('app.color.orca_foreground')]),
        content: card.pinned ? t('home.workspaces.unpin') : t('home.workspaces.pin')
      })
        .onClick(() => this.toggleWorkspacePin(hostId, card))

      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.folder'))
          .fontSize(OrcaIconSize.LG)
          .fontColor([$r('app.color.orca_foreground')]),
        content: t('home.workspaces.files')
      })
        .onClick(() => {
          this.openWorkspaceFiles(hostId, card.id, card.title);
        })

      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.archivebox'))
          .fontSize(OrcaIconSize.LG)
          .fontColor([$r('app.color.orca_destructive')]),
        content: t('home.workspaces.archive')
      })
        .contentFontColor($r('app.color.orca_destructive'))
        .onClick(() => {
          this.confirmArchiveWorkspace(hostId, card);
        })
    }
  }

  @Builder
  workspaceCardView(
    hostId: string,
    hostName: string,
    card: ComputerCard,
    showDeviceBadge: boolean
  ) {
    Column() {
      Row({ space: 10 }) {
        Column({ space: OrcaSpacing.XS }) {
          StatusDot({
            state: card.state || (card.active ? 'active' : 'idle'),
            dotSize: 8
          })
          if (card.unread) {
            Row()
              .width(6)
              .height(6)
              .borderRadius(99)
              .backgroundColor($r('app.color.orca_question'))
          }
        }
        .width(18)
        .padding({ top: 5 })
        .alignItems(HorizontalAlign.Center)

        Column({ space: 5 }) {
          Row({ space: OrcaSpacing.XSM }) {
            Text(card.title)
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(card.unread ? FontWeight.Bold : FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (card.pinned) {
              OrcaStatusPill({
                label: t('home.workspaces.pinned'),
                tone: 'accent',
                leadingSymbol: $r('sys.symbol.pin_fill')
              })
            }

            if (card.active && this.cardNeedsYouCount(card) === 0) {
              OrcaActivityPill({
                state: normalizeOrcaLiveState(card.state || 'working'),
                label: t('home.workspaces.active'),
                compact: true
              })
            }

            if (this.cardNeedsYouCount(card) > 0) {
              OrcaActivityPill({
                state: 'needs_you',
                label: String(this.cardNeedsYouCount(card)),
                solid: true,
                compact: true
              })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // Pills row: branch / folder pill + PR + device badge (when flat/recent) + status summary
          Row({ space: OrcaSpacing.XSM }) {
            if (card.isFolder) {
              Row({ space: OrcaSpacing.XS }) {
                Image($r('app.media.orca_folder'))
                  .width(11)
                  .height(11)
                Text(t('home.workspaces.folder'))
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor($r('app.color.orca_foreground'))
              }
              .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM, top: 3, bottom: 3 })
              .borderRadius(OrcaRadius.PILL)
              .backgroundColor($r('app.color.orca_accent'))
            } else if (card.branch) {
              Row({ space: OrcaSpacing.XS }) {
                Image($r('app.media.orca_branch'))
                  .width(11)
                  .height(11)
                Text(card.branch)
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor($r('app.color.orca_foreground'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 150 })
              }
              .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM, top: 3, bottom: 3 })
              .borderRadius(OrcaRadius.PILL)
              .backgroundColor($r('app.color.orca_accent'))
            }

            if (card.pr) {
              Row({ space: 3 }) {
                Image($r('app.media.orca_pr'))
                  .width(10)
                  .height(10)
                Text(card.pr)
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor($r('app.color.orca_foreground'))
              }
              .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM, top: 3, bottom: 3 })
              .borderRadius(OrcaRadius.PILL)
              .backgroundColor($r('app.color.orca_accent'))
            }

            if (showDeviceBadge && this.hosts.length > 1) {
              Row({ space: OrcaSpacing.XS }) {
                Image($r('app.media.orca_laptop'))
                  .width(11)
                  .height(11)
                Text(hostName)
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor($r('app.color.orca_muted'))
                  .maxLines(1)
                  .constraintSize({ maxWidth: 110 })
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM, top: 3, bottom: 3 })
              .borderRadius(OrcaRadius.PILL)
              .backgroundColor($r('app.color.orca_panel'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.cardStatusText(card)) {
            Text(this.cardStatusText(card))
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(this.cardNeedsYouCount(card) > 0 ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.cardStatusColor(card))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }

          if (card.agents.length > 0) {
            Column({ space: 3 }) {
              ForEach(card.agents.slice(0, 2), (agent: CardAgent, idx: number) => {
                Row({ space: OrcaSpacing.XSM }) {
                  StatusDot({ state: agent.state, dotSize: 6 })
                  if (agent.agent && resolveAgentIcon(agent.agent) !== undefined) {
                    Image(resolveAgentIcon(agent.agent) as Resource)
                      .width(13)
                      .height(13)
                      .borderRadius(3)
                  }
                  Text(agent.title || agent.agent)
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontColor($r('app.color.orca_foreground'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  if (agent.age) {
                    Text(agent.age)
                      .fontSize($r('app.float.orca_badge_size'))
                      .fontColor($r('app.color.orca_muted'))
                  }
                }
                .width('100%')
                .padding({ left: OrcaSpacing.XSM, right: OrcaSpacing.XSM, top: OrcaSpacing.XS, bottom: OrcaSpacing.XS })
                .borderRadius(OrcaRadius.TILE)
                .backgroundColor(
                  this.isWorkspaceAgentSelected(hostId, card.id, agent.pane)
                    ? $r('app.color.orca_selected')
                    : Color.Transparent
                )
                .border({
                  width: this.isWorkspaceAgentSelected(hostId, card.id, agent.pane) ? 1 : 0,
                  color: this.isWorkspaceAgentSelected(hostId, card.id, agent.pane)
                    ? $r('app.color.orca_blue')
                    : Color.Transparent
                })
                .stateStyles({
                  normal: {
                    .backgroundColor(
                      this.isWorkspaceAgentSelected(hostId, card.id, agent.pane)
                        ? $r('app.color.orca_selected')
                        : Color.Transparent
                    )
                  },
                  pressed: {
                    .backgroundColor($r('app.color.orca_pressed'))
                  }
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                .onClick(() => {
                  void this.openWorkspace(hostId, card.id, agent.pane);
                })
              }, (agent: CardAgent, idx: number) => `${card.id}:${idx}:${agent.pane}:${this.isWorkspaceAgentSelected(hostId, card.id, agent.pane) ? 1 : 0}:${agent.state}:${agent.age}`)
            }
            .width('100%')
            .padding({ top: OrcaSpacing.XXS })
          }

          if (this.cardPathSubtitle(card)) {
            Text(this.cardPathSubtitle(card))
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        OrcaIconButton({
          symbol: $r('sys.symbol.dot_grid_1x2'),
          iconSize: OrcaIconSize.LG,
          buttonSize: OrcaTouch.ICON_BUTTON,
          glass: true,
          iconColor: $r('app.color.orca_button_secondary_fg'),
          a11yLabel: t('home.workspaces.workspaceActions')
        })
          .bindMenu(this.workspaceMenu(hostId, card))
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({ left: this.isWorkspaceSelected(hostId, card.id) ? 13 : OrcaSpacing.LG, right: OrcaSpacing.MD, top: 14, bottom: 14 })
    }
    .width('100%')
    .backgroundColor(this.isWorkspaceSelected(hostId, card.id) ? $r('app.color.orca_selected') : Color.Transparent)
    .borderWidth({
      left: this.isWorkspaceSelected(hostId, card.id) ? 3 : 0,
      right: 0,
      top: 0,
      bottom: 0
    })
    .borderColor(this.isWorkspaceSelected(hostId, card.id) ? $r('app.color.orca_blue') : Color.Transparent)
    .stateStyles({
      normal: {
        .backgroundColor(this.isWorkspaceSelected(hostId, card.id) ? $r('app.color.orca_selected') : Color.Transparent)
      },
      pressed: {
        .backgroundColor($r('app.color.orca_pressed'))
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityGroup(true)
    .accessibilityText(card.title)
    .onClick(() => {
      void this.openWorkspace(hostId, card.id);
    })
    .bindContextMenu(this.workspaceMenu(hostId, card), ResponseType.LongPress, orcaContextMenuOptions())
  }

  build() {
    Column() {
      OfflineBanner({
        visible: !this.store.demoModeEnabled && this.hosts.length > 0 && this.connectedCount === 0,
        message: t('home.workspaces.cachedOffline'),
        retryLabel: t('home.harmony.retry'),
        onRetry: () => void this.handleRefresh()
      })

      if (!this.hasAnyCards()) {
        Column() {
          EmptyStateView({
            icon: $r('app.media.orca_folder'),
            title: this.hasActiveFilters()
              ? t('home.workspaces.noMatchingTitle')
              : t('home.workspaces.noWorkspacesTitle'),
            subtitle: this.hasActiveFilters()
              ? t('home.workspaces.noMatchingSubtitle')
              : (this.hosts.length === 0
                ? t('home.workspaces.pairFirstSubtitle')
                : t('home.workspaces.createFirstSubtitle')),
            actionLabel: this.hosts.length > 0
              ? t('home.workspaces.newWorkspace')
              : '',
            secondaryLabel: this.hasActiveFilters()
              ? t('home.feed.resetFilters')
              : '',
            actionSymbol: $r('sys.symbol.plus'),
            onAction: () => {
              this.onOpenNewWorkspace();
            },
            onSecondary: () => {
              this.store.setWorkspacesSearchQuery('');
              this.store.resetWorkspacesFilters();
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({
          left: horizontalInset(this.breakpoint),
          right: horizontalInset(this.breakpoint),
          bottom: this.embeddedInTab
            ? floatingTabBottomClearance(this.navIndicatorHeightVp)
            : safeBottomInset(this.navIndicatorHeightVp)
        })
      } else {
        Refresh({ refreshing: $$this.refreshing }) {
          List({ space: OrcaSpacing.MD }) {
            if (this.useFlatRecentList()) {
              ListItemGroup({
                header: this.recentSectionHeader()
              }) {
                ListItem() {
                  Column() {
                    OrcaGroupedCard() {
                      ForEach(this.recentItems, (entry: WorkspaceCardItem, idx: number) => {
                        if (idx > 0) {
                          Divider()
                            .color($r('app.color.orca_separator'))
                            .strokeWidth(0.5)
                            .margin({ left: 44 })
                        }
                        this.workspaceCardView(
                          entry.hostId,
                          entry.hostName,
                          entry.card,
                          true
                        )
                      }, (entry: WorkspaceCardItem, idx: number) => `${idx}:${this.cardKey(entry.hostId, entry.card)}`)
                    }
                  }
                  .width('100%')
                  .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
                }
                .width('100%')
              }
            } else {
              ForEach(this.visibleGroups(), (group: WorkspaceHostGroup) => {
                ListItemGroup({
                  header: this.deviceSectionHeader(group)
                }) {
                  ListItem() {
                    Column() {
                      if (group.flatCards.length === 0) {
                        OrcaGroupedCard() {
                          Text(t('home.workspaces.noOnDevice'))
                            .fontSize($r('app.float.orca_footnote_size'))
                            .fontColor($r('app.color.orca_muted'))
                            .width('100%')
                            .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: 14, bottom: 14 })
                        }
                      } else {
                        OrcaGroupedCard() {
                          ForEach(group.flatCards, (card: ComputerCard, idx: number) => {
                            if (idx > 0) {
                              Divider()
                                .color($r('app.color.orca_separator'))
                                .strokeWidth(0.5)
                                .margin({ left: 44 })
                            }
                            this.workspaceCardView(
                              group.hostId,
                              group.hostName,
                              card,
                              false
                            )
                          }, (card: ComputerCard, idx: number) => `${idx}:${this.cardKey(group.hostId, card)}`)
                        }
                      }
                    }
                    .width('100%')
                    .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
                  }
                  .width('100%')
                }
              }, (group: WorkspaceHostGroup) => `${group.hostId}:${group.connected ? 1 : 0}:${group.flatCards.length}:${!this.hasActiveBot && this.selectedHostId === group.hostId ? `${this.selectedWorkspaceId}:${this.selectedPaneId}` : ''}`)
            }
          }
          .cachedCount(6)
          .contentEndOffset(
            this.embeddedInTab
              ? floatingTabBottomClearance(this.navIndicatorHeightVp) + 48
              : safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.XL)
          )
          .alignListItem(ListItemAlign.Center)
          .chainAnimation(true)
          .width('100%')
          .height('100%')
          .padding({ left: horizontalInset(this.breakpoint), right: horizontalInset(this.breakpoint) })
          .scrollBar(BarState.Auto)
          .scrollBarWidth(3)
          .fadingEdge(true)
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

  @Builder
  recentSectionHeader() {
    Column() {
      Column() {
        SectionHeaderView({
          title: this.filterState.searchQuery.trim().length > 0
            ? t('home.workspaces.searchResults')
            : t('home.workspaces.recentWorkspaces'),
          countText: String(this.recentItems.length)
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  deviceSectionHeader(group: WorkspaceHostGroup) {
    Column() {
      Column() {
        SectionHeaderView({
          title: `${group.hostName} · ${group.flatCards.length}`,
          countText: group.connected
            ? t('home.harmony.online')
            : t('home.harmony.offline')
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }
}
