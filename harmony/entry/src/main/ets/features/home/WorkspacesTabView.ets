import { LengthMetrics, SymbolGlyphModifier } from '@kit.ArkUI';
import { Workspace } from '../../backends/orca/services/agent-catalog-service';
import { abbreviateWorkspacePath } from '../../application/workspace-path-format';
import {
  AtRiskLocalFilesResult,
  buildAtRiskDetailText,
  buildAtRiskSummaryText,
  emptyAtRiskLocalFiles,
  isFolderWorkspaceId
} from '../../backends/orca/services/workspace-actions-service';
import { UnavailableRelayedHostNotice } from '../../application/relayed-host-notice';
import { AppSheetHeader, appSheetOptions } from '../../ui/AppSheet';
import { NewAgentSessionSheet } from './NewAgentSessionSheet';
import { KeyCode } from '@kit.InputKit';
import {
  WorkspaceCardItem,
  WorkspaceHostGroup
} from '../../backends/orca/services/workspace-projection';
import { getHarmonyLocale, t, tDynamic } from '../../i18n/harmony-i18n';
import { resolveAgentIcon } from '../../mobile/agent-icons';
import { AgentBrandIcon } from '../shared/AgentBrandIcon';
import { CardAgent, ComputerCard } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { systemKits } from '../../platform/system-kits-facade';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { showConfirmDialog, showHarmonySnackBar, showToastMessage } from '../../ui/Feedback';
import { AppInlineBanner } from '../../ui/AppFormRows';
import { AppIcons } from '../../ui/AppIcons';
import { PodPilotIcon } from '../../ui/icons/PodPilotIcon';
import { AppMotion, appContextMenuOptions } from '../../ui/AppMotion';
import {
  AppGroupedCard,
  AppPrimaryButton,
  AppSecondaryButton,
  AppStatusPill,
  AppTextField
} from '../../ui/AppPrimitives';
import { normalizeAppLiveState, AppActivityGlyph, AppActivityPill, notifyListScrollStart, notifyListScrollStop } from '../../ui/AppStatusIndicator';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  contentMaxWidth,
  floatingTabBottomClearance,
  horizontalInset,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { isProtocolVisible } from '../../application/protocol-filter';
import {
  filterUnifiedByQuery,
  isVisibleInWorkspacesTab,
  sortUnifiedInbox,
  UnifiedInboxItem
} from '../../application/unified-inbox';
import { BackendKind } from '../../backends/core/backend-types';
import { AggregatedBackendStats, ShellStore } from '../../state/ShellStore';
import { UnifiedHostSectionCard } from './UnifiedInboxRows';
import { EmptyStateView, OfflineBanner, SectionHeaderView, StatusDot } from '../../ui/StatusViews';
import { appAccent } from '../../ui/AppAccentTheme';

const EMPTY_COMPUTER_CARD: ComputerCard = {
  id: '',
  title: '',
  active: false,
  unread: false,
  state: '',
  count: 0,
  pr: '',
  repo: '',
  meta: '',
  host: '',
  compactAgents: false,
  agents: []
};

interface WorkspaceNavEntry {
  hostId: string;
  workspaceId: string;
}

interface WorkspaceScrollLocation {
  groupIdx: number;
  cardIdx: number;
}

const MAX_ACTIVE_SCROLL_RETRIES: number = 6;
const ACTIVE_SCROLL_RETRY_MS: number = 120;

@ComponentV2
struct WorkspacesRecentSectionHeader {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param fallbackBreakpoint: BreakpointType = 'sm';

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.fallbackBreakpoint;
  }

  build() {
    Column() {
      Column() {
        SectionHeaderView({
          title: this.store.catalogStore.workspacesFilterState.searchQuery.trim().length > 0
            ? t('home.workspaces.searchResults')
            : t('home.workspaces.recentWorkspaces'),
          countText: String(this.store.catalogStore.recentWorkspaces.length)
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }
}

@ComponentV2
struct WorkspacesDeviceSectionHeader {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param hostId: string = '';
  @Param fallbackHostName: string = '';
  @Param fallbackBreakpoint: BreakpointType = 'sm';
  @Param collapsed: boolean = false;
  @Event onToggle: () => void = () => {};

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.fallbackBreakpoint;
  }

  @Computed
  get isConnected(): boolean {
    return this.store.catalogStore.connectedIds.includes(this.hostId);
  }

  @Computed
  get resolvedHostName(): string {
    const host = this.store.catalogStore.hosts.find((h: PairedHost) => h.id === this.hostId);
    if (host) {
      return this.store.displayHostName(host.id, host.name);
    }
    return this.store.displayHostName(this.hostId, this.fallbackHostName);
  }

  @Computed
  get cardCount(): number {
    const group = this.store.catalogStore.workspaceGroups.find((g: WorkspaceHostGroup) => g.hostId === this.hostId);
    return group ? group.flatCards.length : 0;
  }

  build() {
    Column() {
      Column() {
        SectionHeaderView({
          title: `${this.resolvedHostName} · ${this.cardCount}`,
          countText: this.isConnected
            ? t('home.harmony.online')
            : t('home.harmony.offline'),
          actionLabel: t('hosts.tab.openHost'),
          collapsible: true,
          collapsed: this.collapsed,
          onToggle: () => this.onToggle(),
          onAction: () => {
            this.store.kits?.haptics.impact('selection');
            this.store.openRoute({ kind: 'host', hostId: this.hostId });
          }
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }
}

@ComponentV2
struct WorkspaceCardItemView {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param hostId: string = '';
  @Param hostName: string = '';
  @Param card: ComputerCard = EMPTY_COMPUTER_CARD;
  @Param showDeviceBadge: boolean = false;
  @Param isFocused: boolean = false;
  @Param isMuted: boolean = false;
  @Event onOpenWorkspace: (hostId: string, workspaceId: string, pane: string) => void = () => {};
  @Event onOpenFiles: (hostId: string, workspaceId: string, title: string) => void = () => {};
  @Event onOpenSourceControl: (hostId: string, workspaceId: string, title: string) => void = () => {};
  @Event onArchive: (hostId: string, card: ComputerCard) => void = () => {};
  @Event onTogglePin: (hostId: string, card: ComputerCard) => void = () => {};
  @Event onRename: (hostId: string, card: ComputerCard) => void = () => {};
  @Event onToggleMute: (hostId: string, card: ComputerCard) => void = () => {};
  @Event onDelete: (hostId: string, card: ComputerCard) => void = () => {};

  @Local private hovered: boolean = false;

  private isWorkspaceSelected(): boolean {
    const hasActiveBot = !!(this.store.activeBotRow?.botId || this.store.activeBotId);
    const selectedWorkspaceId = this.store.selectedWorkspace ?? '';
    if (hasActiveBot || !selectedWorkspaceId || selectedWorkspaceId !== this.card.id) {
      return false;
    }
    const selectedHostId = this.store.currentHost?.id ?? '';
    if (selectedHostId && this.hostId && selectedHostId !== this.hostId) {
      return false;
    }
    return true;
  }

  private isWorkspaceAgentSelected(pane: string): boolean {
    const selectedPaneId = this.store.currentSession?.paneKey || this.store.currentSession?.id || '';
    return this.isWorkspaceSelected() && !!pane && pane === selectedPaneId;
  }

  private cardNeedsYouCount(): number {
    let count = 0;
    for (const agent of this.card.agents) {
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

  private cardStatusText(): string {
    const needsYou = this.cardNeedsYouCount();
    if (needsYou > 0) {
      return t('home.workspaces.needsYouCount', buildI18nParams('count', needsYou));
    }
    if (this.card.agents.length > 0) {
      const firstAgent = this.card.agents[0];
      const countText = t('home.workspaces.agentCount_one', buildI18nParams('count', this.card.agents.length));
      return firstAgent.stateLabel ? `${countText} · ${firstAgent.stateLabel}` : countText;
    }
    if (this.card.count > 0) {
      return t('home.workspaces.terminalCount_one', buildI18nParams('count', this.card.count));
    }
    if (this.card.active) {
      return t('home.workspaces.active');
    }
    return '';
  }

  private cardStatusColor(): Resource {
    const needsYou = this.cardNeedsYouCount();
    if (needsYou > 0 || this.card.state === 'blocked' || this.card.state === 'permission' || this.card.state === 'waiting') {
      return $r('app.color.orca_question');
    }
    if (this.card.state === 'failed' || this.card.state === 'error') {
      return $r('app.color.orca_destructive');
    }
    if (this.card.state === 'working' || this.card.state === 'monitoring') {
      return $r('app.color.orca_working');
    }
    if (this.card.active || this.card.state === 'active' || this.card.state === 'done') {
      return $r('app.color.orca_done');
    }
    return $r('app.color.orca_muted');
  }

  private cardPathSubtitle(): string {
    const parts: string[] = [];
    if (this.card.repo) {
      parts.push(this.card.repo);
    }
    if (this.card.path) {
      parts.push(abbreviateWorkspacePath(this.store.maskText(this.card.path)));
    } else if (this.card.meta && this.card.meta !== this.card.branch) {
      parts.push(this.store.maskText(this.card.meta));
    }
    return parts.join(' · ');
  }

  @Builder
  private workspaceMenu() {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier(
          this.card.pinned ? $r('sys.symbol.pin_slash') : $r('sys.symbol.pin')
        ).fontSize(AppIconSize.LG).fontColor([$r('app.color.orca_foreground')]),
        content: this.card.pinned ? t('home.workspaces.unpin') : t('home.workspaces.pin')
      })
        .onClick(() => this.onTogglePin(this.hostId, this.card))

      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.square_and_pencil'))
          .fontSize(AppIconSize.LG)
          .fontColor([$r('app.color.orca_foreground')]),
        content: t('session.screen.rename')
      })
        .onClick(() => this.onRename(this.hostId, this.card))

      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier(
          this.isMuted ? $r('sys.symbol.bell_fill') : $r('sys.symbol.bell_slash')
        ).fontSize(AppIconSize.LG).fontColor([$r('app.color.orca_foreground')]),
        content: this.isMuted
          ? tDynamic(
            'home.workspaces.unmuteNotifications',
            undefined,
            getHarmonyLocale().toLowerCase().startsWith('zh') ? '取消静音通知' : 'Unmute notifications'
          )
          : tDynamic(
            'home.workspaces.muteNotifications',
            undefined,
            getHarmonyLocale().toLowerCase().startsWith('zh') ? '静音通知' : 'Mute notifications'
          )
      })
        .onClick(() => this.onToggleMute(this.hostId, this.card))

      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.folder'))
          .fontSize(AppIconSize.LG)
          .fontColor([$r('app.color.orca_foreground')]),
        content: t('home.workspaces.files')
      })
        .onClick(() => {
          this.onOpenFiles(this.hostId, this.card.id, this.card.title);
        })

      if (!this.card.isFolder && !isFolderWorkspaceId(this.card.id)) {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.arrow_triangle_merge'))
            .fontSize(AppIconSize.LG)
            .fontColor([$r('app.color.orca_foreground')]),
          content: t('sourceControl.harmony.title')
        })
          .onClick(() => {
            this.onOpenSourceControl(this.hostId, this.card.id, this.card.title);
          })
      }

      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.archivebox'))
          .fontSize(AppIconSize.LG)
          .fontColor([$r('app.color.orca_foreground')]),
        content: t('home.workspaces.archive')
      })
        .onClick(() => {
          this.onArchive(this.hostId, this.card);
        })

      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.trash'))
          .fontSize(AppIconSize.LG)
          .fontColor([$r('app.color.orca_destructive')]),
        content: isFolderWorkspaceId(this.card.id) ? t('common.remove') : t('common.delete')
      })
        .contentFontColor($r('app.color.orca_destructive'))
        .onClick(() => {
          this.onDelete(this.hostId, this.card);
        })
    }
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Column({ space: AppSpacing.XS }) {
          StatusDot({
            state: this.card.state || (this.card.active ? 'active' : 'idle'),
            dotSize: 8
          })
          if (this.card.unread) {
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
          Row({ space: AppSpacing.XSM }) {
            Text(this.card.title)
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(this.card.unread ? FontWeight.Bold : FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .constraintSize({ minWidth: 0 })
              .maxLines(getWindowMetrics().windowBreakpoint === 'sm' ? 2 : 1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (getWindowMetrics().windowBreakpoint !== 'sm' && this.card.pinned) {
              AppStatusPill({
                label: t('home.workspaces.pinned'),
                tone: 'accent',
                leadingSymbol: $r('sys.symbol.pin_fill')
              })
            }

            if (getWindowMetrics().windowBreakpoint !== 'sm' && this.card.active && this.cardNeedsYouCount() === 0) {
              AppActivityPill({
                state: normalizeAppLiveState(this.card.state || 'working'),
                label: t('home.workspaces.active'),
                compact: true
              })
            }

            if (this.cardNeedsYouCount() > 0) {
              AppActivityPill({
                state: 'needs_you',
                label: String(this.cardNeedsYouCount()),
                solid: true,
                compact: true
              })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Flex({
            wrap: FlexWrap.Wrap,
            alignItems: ItemAlign.Center,
            space: { main: LengthMetrics.vp(AppSpacing.XSM), cross: LengthMetrics.vp(AppSpacing.XSM) }
          }) {
            if (getWindowMetrics().windowBreakpoint === 'sm' && this.card.pinned) {
              AppStatusPill({
                label: t('home.workspaces.pinned'),
                tone: 'accent',
                leadingSymbol: $r('sys.symbol.pin_fill')
              })
            }

            if (getWindowMetrics().windowBreakpoint === 'sm' && this.card.active && this.cardNeedsYouCount() === 0) {
              AppActivityPill({
                state: normalizeAppLiveState(this.card.state || 'working'),
                label: t('home.workspaces.active'),
                compact: true
              })
            }

            if (this.card.isFolder) {
              Row({ space: AppSpacing.XS }) {
                PodPilotIcon({
                  iconId: 'worktree',
                  iconSize: AppIconSize.XS,
                  iconColor: $r('app.color.orca_foreground')
                })
                Text(t('home.workspaces.folder'))
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor($r('app.color.orca_foreground'))
              }
              .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: 3, bottom: 3 })
              .borderRadius(AppRadius.PILL)
              .backgroundColor($r('app.color.orca_accent'))
            } else if (this.card.branch) {
              Row({ space: AppSpacing.XS }) {
                PodPilotIcon({
                  iconId: 'git_branch',
                  iconSize: AppIconSize.XS,
                  iconColor: $r('app.color.orca_foreground')
                })
                Text(this.card.branch)
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor($r('app.color.orca_foreground'))
                  .flexShrink(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 150 })
              }
              .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: 3, bottom: 3 })
              .borderRadius(AppRadius.PILL)
              .backgroundColor($r('app.color.orca_accent'))
            }

            if (this.card.pr) {
              Row({ space: 3 }) {
                PodPilotIcon({
                  iconId: 'git_pr',
                  iconSize: AppIconSize.XS,
                  iconColor: $r('app.color.orca_foreground')
                })
                Text(this.card.pr)
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor($r('app.color.orca_foreground'))
              }
              .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: 3, bottom: 3 })
              .borderRadius(AppRadius.PILL)
              .backgroundColor($r('app.color.orca_accent'))
            }

            if (this.isMuted) {
              AppStatusPill({
                label: tDynamic('home.workspaces.muted', undefined, 'Muted'),
                tone: 'muted',
                leadingSymbol: $r('sys.symbol.bell_slash')
              })
            }

            if (this.showDeviceBadge && this.store.catalogStore.hosts.length > 1) {
              Row({ space: AppSpacing.XS }) {
                SymbolGlyph($r('sys.symbol.desktop'))
                  .fontSize(AppIconSize.XS)
                  .fontColor([$r('app.color.orca_muted')])
                Text(this.hostName)
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor($r('app.color.orca_muted'))
                  .flexShrink(1)
                  .maxLines(1)
                  .constraintSize({ maxWidth: 110 })
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: 3, bottom: 3 })
              .borderRadius(AppRadius.PILL)
              .backgroundColor(appAccent.panelBg)
              .border({ width: 0.5, color: appAccent.cardBorder })
            }
          }
          .width('100%')

          if (this.cardStatusText()) {
            Text(this.cardStatusText())
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(this.cardNeedsYouCount() > 0 ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.cardStatusColor())
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }

          if (this.card.agents.length > 0) {
            Column({ space: 3 }) {
              Repeat(this.card.agents.slice(0, 2))
                .each((agentItem: RepeatItem<CardAgent>) => {
                  Row({ space: AppSpacing.XSM }) {
                    StatusDot({ state: agentItem.item.state, dotSize: 6 })
                    if (agentItem.item.agent && resolveAgentIcon(agentItem.item.agent) !== undefined) {
                      AgentBrandIcon({
                        agentId: agentItem.item.agent,
                        iconSize: 13,
                        iconRadius: 3
                      })
                    }
                    Text(agentItem.item.title || agentItem.item.agent)
                      .fontSize($r('app.float.orca_meta_size'))
                      .fontColor($r('app.color.orca_foreground'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                    if (agentItem.item.age) {
                      Text(agentItem.item.age)
                        .fontSize($r('app.float.orca_badge_size'))
                        .fontColor($r('app.color.orca_muted'))
                    }
                  }
                  .width('100%')
                  .padding({ left: AppSpacing.XSM, right: AppSpacing.XSM, top: AppSpacing.XS, bottom: AppSpacing.XS })
                  .borderRadius(AppRadius.TILE)
                  .backgroundColor(
                    this.isWorkspaceAgentSelected(agentItem.item.pane)
                      ? appAccent.selectedBg
                      : Color.Transparent
                  )
                  .border({
                    width: this.isWorkspaceAgentSelected(agentItem.item.pane) ? 1 : 0,
                    color: this.isWorkspaceAgentSelected(agentItem.item.pane)
                      ? appAccent.accent
                      : Color.Transparent
                  })
                  .stateStyles({
                    normal: {
                      .backgroundColor(
                        this.isWorkspaceAgentSelected(agentItem.item.pane)
                          ? appAccent.selectedBg
                          : Color.Transparent
                      )
                    },
                    pressed: {
                      .backgroundColor($r('app.color.orca_pressed'))
                    }
                  })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onClick(() => {
                    this.onOpenWorkspace(this.hostId, this.card.id, agentItem.item.pane);
                  })
                })
                .key((agent: CardAgent, idx: number) => `${this.card.id}:agent:${agent.pane || idx}`)

              if (this.card.agents.length > 2) {
                Row({ space: AppSpacing.XS }) {
                  ForEach(this.card.agents.slice(0, 6), (agent: CardAgent) => {
                    Row({ space: 3 }) {
                      AppActivityGlyph({ state: normalizeAppLiveState(agent.state), glyphSize: 10 })
                      if (agent.agent && resolveAgentIcon(agent.agent) !== undefined) {
                        AgentBrandIcon({
                          agentId: agent.agent,
                          iconSize: 12,
                          iconRadius: 3
                        })
                      }
                    }
                    .alignItems(VerticalAlign.Center)
                  }, (agent: CardAgent, idx: number) => `${this.card.id}:strip:${agent.pane || idx}`)
                  if (this.card.agents.length > 6) {
                    Text(`+${this.card.agents.length - 6}`)
                      .fontSize($r('app.float.orca_badge_size'))
                      .fontColor($r('app.color.orca_muted'))
                  }
                }
                .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: 3, bottom: 3 })
                .borderRadius(AppRadius.PILL)
                .backgroundColor($r('app.color.orca_panel'))
                .border({ width: 0.5, color: $r('app.color.orca_border') })
                .margin({ top: 2 })
              }
            }
            .width('100%')
            .padding({ top: AppSpacing.XXS })
          }

          if (this.cardPathSubtitle()) {
            Text(this.cardPathSubtitle())
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
            .fontSize(AppIconSize.LG)
            .fontWeight(FontWeight.Medium)
            .fontColor([$r('app.color.orca_button_secondary_fg')])
        }
          .width(AppTouch.ICON_BUTTON)
          .height(AppTouch.ICON_BUTTON)
          .padding(0)
          .backgroundColor($r('app.color.orca_button_secondary_bg'))
          .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
          .border({ width: 0.5, color: appAccent.cardBorder })
          .responseRegion({ x: -2, y: -2, width: AppTouch.MIN_TARGET, height: AppTouch.MIN_TARGET })
          .accessibilityText(t('home.workspaces.workspaceActions'))
          .bindMenu(this.workspaceMenu())
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({
        left: AppSpacing.LG,
        right: AppSpacing.MD,
        top: 14,
        bottom: 14
      })
    }
    .width('100%')
    .backgroundColor(
      (this.isWorkspaceSelected() || this.isFocused)
        ? appAccent.selectedBg
        : (this.hovered ? $r('app.color.orca_accent') : Color.Transparent)
    )
    .stateStyles({
      normal: {
        .backgroundColor(
          (this.isWorkspaceSelected() || this.isFocused)
            ? appAccent.selectedBg
            : (this.hovered ? $r('app.color.orca_accent') : Color.Transparent)
        )
      },
      pressed: {
        .backgroundColor($r('app.color.orca_pressed'))
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
    .hoverEffect(HoverEffect.Highlight)
    .onHover((isHover: boolean) => {
      this.hovered = isHover;
    })
    .accessibilityGroup(true)
    .accessibilityText(this.card.title)
    .onClick(() => {
      this.onOpenWorkspace(this.hostId, this.card.id, '');
    })
    .bindContextMenu(this.workspaceMenu(), ResponseType.LongPress, appContextMenuOptions())
  }
}

interface ExternalWorkspaceGroup {
  key: string;
  title: string;
  backend: string;
  hostName: string;
  path: string;
  items: UnifiedInboxItem[];
  needsYouCount: number;
  workingCount: number;
  latestActivityAt: number;
}

@ComponentV2
export struct WorkspacesTabView {
  @Param shell: ShellStore = new ShellStore();
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Param inSplitPane: boolean = false;
  @Param embeddedInTab: boolean = true;
  @Param scrollToTopTrigger: number = 0;
  @Event onOpenNewWorkspace: () => void = () => {};
  @Event onOpenSession: () => void = () => {};
  @Event onOpenProtocolHost: (backend: BackendKind, hostId: string, initialNewCwd?: string) => void = () => {};
  @Event onOpenProtocolTerminal: (backend: BackendKind, hostId: string, targetId: string) => void = () => {};

  @Local private refreshing: boolean = false;
  @Local private emptySheetOpen: boolean = false;
  @Local private emptyWorkspace: Workspace | null = null;
  @Local private emptyHostId: string = '';
  @Local private renameSheetOpen: boolean = false;
  @Local private renameHostId: string = '';
  @Local private renameCard: ComputerCard = EMPTY_COMPUTER_CARD;
  @Local private renameInitialName: string = '';
  @Local private renameDraft: string = '';
  @Local private renameSubmitting: boolean = false;
  @Local private renameError: string = '';
  @Local private deleteSheetOpen: boolean = false;
  @Local private deleteHostId: string = '';
  @Local private deleteCard: ComputerCard = EMPTY_COMPUTER_CARD;
  @Local private deleteLossChecking: boolean = false;
  @Local private deleteLoss: AtRiskLocalFilesResult = emptyAtRiskLocalFiles(false, false, true);
  @Local private deleteSubmitting: boolean = false;
  @Local private deleteError: string = '';
  private deleteCheckToken: number = 0;
  private openingWorkspace: boolean = false;
  @Local private focusedIndex: number = -1;
  @Local private collapsedDeviceIds: string[] = [];
  @Local private externalSectionCollapsed: boolean = false;
  @Local private collapsedExternalGroupKeys: string[] = [];

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  private readonly listScroller: ListScroller = new ListScroller();
  private lastScrolledActiveKey: string = '';
  private scrollRetryTimer: number = -1;
  private scrollRetryCount: number = 0;

  aboutToAppear(): void {
    this.store.refreshWorkspacesTab();
    this.maybeScrollToActiveWorkspace();
  }

  @Monitor('scrollToTopTrigger')
  onScrollToTopTrigger(): void {
    if (this.scrollToTopTrigger > 0) {
      try {
        this.listScroller.scrollTo({ xOffset: 0, yOffset: 0, animation: { duration: 220, curve: Curve.EaseOut } });
      } catch {
        // Ignore if scroller is not attached
      }
    }
  }

  aboutToDisappear(): void {
    this.clearScrollRetryTimer();
  }

  @Computed
  get activeWorkspaceKey(): string {
    const hasActiveBot = !!(this.store.activeBotRow?.botId || this.store.activeBotId);
    const workspaceId = this.store.selectedWorkspace ?? '';
    if (hasActiveBot || !workspaceId) {
      return '';
    }
    const hostId = this.store.currentHost?.id ?? '';
    return `${hostId}\0${workspaceId}`;
  }

  @Monitor('activeWorkspaceKey', 'flatNavEntries')
  private onActiveWorkspaceOrListChanged(): void {
    this.maybeScrollToActiveWorkspace();
  }

  private clearScrollRetryTimer(): void {
    if (this.scrollRetryTimer >= 0) {
      clearTimeout(this.scrollRetryTimer);
      this.scrollRetryTimer = -1;
    }
  }

  private cancelActiveScrollRetry(): void {
    this.clearScrollRetryTimer();
  }

  private locateWorkspace(activeKey: string): WorkspaceScrollLocation | null {
    if (!activeKey) {
      return null;
    }
    const sep = activeKey.indexOf('\0');
    const hostId = sep >= 0 ? activeKey.slice(0, sep) : '';
    const workspaceId = sep >= 0 ? activeKey.slice(sep + 1) : activeKey;
    if (this.useFlatRecentList) {
      const recent = this.visibleRecentWorkspaces;
      for (let i = 0; i < recent.length; i++) {
        const entry = recent[i];
        if (entry.card.id === workspaceId && (!hostId || entry.hostId === hostId)) {
          return { groupIdx: 0, cardIdx: i };
        }
      }
      return null;
    }
    const groups = this.visibleGroups;
    for (let g = 0; g < groups.length; g++) {
      const group = groups[g];
      if (this.isDeviceCollapsed(group.hostId)) {
        continue;
      }
      if (hostId && group.hostId !== hostId) {
        continue;
      }
      for (let c = 0; c < group.flatCards.length; c++) {
        if (group.flatCards[c].id === workspaceId) {
          return { groupIdx: g, cardIdx: c };
        }
      }
    }
    return null;
  }

  private scrollActiveWorkspaceToLocation(activeKey: string, loc: WorkspaceScrollLocation): void {
    try {
      this.listScroller.scrollToItemInGroup(loc.groupIdx, loc.cardIdx, true, ScrollAlign.CENTER);
    } catch {
      // Ignore if List is not mounted yet; bounded retry below handles late layout.
    }
    if (this.scrollRetryCount >= MAX_ACTIVE_SCROLL_RETRIES) {
      return;
    }
    let measured = false;
    try {
      const rect = this.listScroller.getItemRectInGroup(loc.groupIdx, loc.cardIdx);
      measured = rect.height > 0;
    } catch {
      measured = false;
    }
    if (measured) {
      return;
    }
    this.scrollRetryCount++;
    this.clearScrollRetryTimer();
    this.scrollRetryTimer = setTimeout(() => {
      this.scrollRetryTimer = -1;
      if (this.activeWorkspaceKey !== activeKey || this.lastScrolledActiveKey !== activeKey) {
        return;
      }
      const nextLoc = this.locateWorkspace(activeKey);
      if (nextLoc) {
        this.scrollActiveWorkspaceToLocation(activeKey, nextLoc);
      }
    }, ACTIVE_SCROLL_RETRY_MS);
  }

  private maybeScrollToActiveWorkspace(): void {
    const activeKey = this.activeWorkspaceKey;
    if (!activeKey) {
      this.lastScrolledActiveKey = '';
      this.clearScrollRetryTimer();
      return;
    }
    if (activeKey === this.lastScrolledActiveKey) {
      return;
    }
    const loc = this.locateWorkspace(activeKey);
    if (!loc) {
      return;
    }
    // Record target before scrolling so re-entrant updates/retries keep the same target.
    this.lastScrolledActiveKey = activeKey;
    this.scrollRetryCount = 0;
    this.clearScrollRetryTimer();
    this.scrollActiveWorkspaceToLocation(activeKey, loc);
  }

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  @Computed
  private get aggregateHostStats(): AggregatedBackendStats {
    const _rev = this.rev;
    void _rev;
    return this.shell.peekAggregateHostStats();
  }

  private reconnectInFlight: boolean = false;

  private handleReconnectAll(): void {
    if (this.reconnectInFlight) {
      return;
    }
    this.reconnectInFlight = true;
    this.store.kits?.haptics.impact('light');
    showToastMessage(t('hosts.tab.reconnecting'), 1800, this.getUIContext());
    this.shell.reconnectAll('orca');
    void Promise.all([
      this.store.refreshAllHosts(),
      this.shell.refreshAllExternalHosts('orca')
    ]).finally(() => {
      this.reconnectInFlight = false;
    });
  }

  private async handleRefresh(): Promise<void> {
    this.refreshing = true;
    try {
      this.shell.onNetworkAvailable('orca');
      await Promise.all([
        this.store.refreshAllHosts(),
        this.shell.refreshAllExternalHosts('orca')
      ]);
      this.store.refreshWorkspacesTab();
    } finally {
      this.refreshing = false;
    }
  }

  private isDeviceCollapsed(hostId: string): boolean {
    return this.collapsedDeviceIds.includes(hostId);
  }

  private toggleDeviceCollapsed(hostId: string): void {
    systemKits.haptics.impact('selection');
    const next = this.isDeviceCollapsed(hostId)
      ? this.collapsedDeviceIds.filter((id: string) => id !== hostId)
      : this.collapsedDeviceIds.concat([hostId]);
    this.getUIContext().animateTo(
      { duration: AppMotion.DURATION_STANDARD, curve: AppMotion.FLUID_CURVE },
      () => {
        this.collapsedDeviceIds = next;
      }
    );
  }

  private toggleExternalSectionCollapsed(): void {
    systemKits.haptics.impact('selection');
    const next = !this.externalSectionCollapsed;
    this.getUIContext().animateTo(
      { duration: AppMotion.DURATION_STANDARD, curve: AppMotion.FLUID_CURVE },
      () => {
        this.externalSectionCollapsed = next;
      }
    );
  }

  private isExternalGroupCollapsed(groupKey: string): boolean {
    return this.collapsedExternalGroupKeys.includes(groupKey);
  }

  private toggleExternalGroupCollapsed(groupKey: string): void {
    systemKits.haptics.impact('selection');
    const next = this.isExternalGroupCollapsed(groupKey)
      ? this.collapsedExternalGroupKeys.filter((k: string) => k !== groupKey)
      : this.collapsedExternalGroupKeys.concat([groupKey]);
    this.getUIContext().animateTo(
      { duration: AppMotion.DURATION_STANDARD, curve: AppMotion.FLUID_CURVE },
      () => {
        this.collapsedExternalGroupKeys = next;
      }
    );
  }

  @Computed
  private get isOrcaProtocolVisible(): boolean {
    return isProtocolVisible('orca', this.store.settingsState.hiddenWorkspaceProtocols);
  }

  @Computed
  private get visibleRecentWorkspaces(): WorkspaceCardItem[] {
    if (!this.isOrcaProtocolVisible) {
      return [];
    }
    return this.store.catalogStore.recentWorkspaces;
  }

  @Computed
  private get cachedExternalWorkspaceGroups(): ExternalWorkspaceGroup[] {
    const _rev = this.rev;
    void _rev;
    if (this.store.catalogStore.catalogHost.length > 0) {
      return [];
    }
    const hiddenProtocols = this.store.settingsState.hiddenWorkspaceProtocols;
    const filterState = this.store.catalogStore.workspacesFilterState;
    const query = filterState.searchQuery.trim();
    const protocolFiltered = this.shell
      .peekCollectUnifiedInbox('orca')
      .filter((item: UnifiedInboxItem) => item.isBackgroundCli !== true && isProtocolVisible(item.backend, hiddenProtocols));
    const filtered = filterUnifiedByQuery(protocolFiltered, filterState.searchQuery);
    const items = query.length > 0
      ? filtered
      : filtered.filter((item: UnifiedInboxItem) => isVisibleInWorkspacesTab(item, filterState.onlyActive));
    const map = new Map<string, ExternalWorkspaceGroup>();
    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      const projectPath = item.workspace || '';
      const rawName = item.groupName || (projectPath.length > 0
        ? (projectPath.split('/').pop() || projectPath)
        : (item.hostName || item.backend));
      const groupId = item.groupKey ? `space:${item.groupKey}` : (projectPath || item.hostName);
      const key = `${item.backend}:${item.hostId}:${groupId}`;
      let grp = map.get(key);
      if (!grp) {
        grp = {
          key,
          title: rawName,
          backend: item.backend,
          hostName: item.hostName,
          path: projectPath,
          items: [],
          needsYouCount: 0,
          workingCount: 0,
          latestActivityAt: 0
        };
        map.set(key, grp);
      }
      grp.items.push(item);
      if (item.attention === 'needs_you') {
        grp.needsYouCount += 1;
      } else if (item.attention === 'working') {
        grp.workingCount += 1;
      }
      if (item.activityAt > grp.latestActivityAt) {
        grp.latestActivityAt = item.activityAt;
      }
    }
    const groups: ExternalWorkspaceGroup[] = [];
    map.forEach((grp: ExternalWorkspaceGroup) => {
      grp.items = sortUnifiedInbox(grp.items);
      groups.push(grp);
    });
    return groups;
  }

  private externalWorkspaceGroups(): ExternalWorkspaceGroup[] {
    return this.cachedExternalWorkspaceGroups;
  }

  @Builder
  private externalProjectsSectionHeader() {
    Column() {
      Column() {
        SectionHeaderView({
          title: t('home.workspaces.multiProtocolSection'),
          countText: String(this.externalWorkspaceGroups().length),
          collapsible: true,
          collapsed: this.externalSectionCollapsed,
          onToggle: () => this.toggleExternalSectionCollapsed()
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Computed
  get useFlatRecentList(): boolean {
    const filterState = this.store.catalogStore.workspacesFilterState;
    return filterState.groupBy === 'recent' || this.hasSearchQuery;
  }

  @Computed
  get visibleGroups(): WorkspaceHostGroup[] {
    if (!this.isOrcaProtocolVisible) {
      return [];
    }
    const groups = this.store.catalogStore.workspaceGroups;
    if (groups.length <= 1) {
      return groups;
    }
    const nonEmpty = groups.filter((g: WorkspaceHostGroup) => g.flatCards.length > 0);
    return nonEmpty.length > 0 ? nonEmpty : groups;
  }

  @Computed
  get hasAnyCards(): boolean {
    if (this.externalWorkspaceGroups().length > 0) {
      return true;
    }
    if (!this.isOrcaProtocolVisible) {
      return false;
    }
    if (this.useFlatRecentList) {
      return this.visibleRecentWorkspaces.length > 0;
    }
    for (const grp of this.visibleGroups) {
      if (grp.flatCards.length > 0) {
        return true;
      }
    }
    return false;
  }

  @Computed
  get hasSearchQuery(): boolean {
    return this.store.catalogStore.workspacesFilterState.searchQuery.trim().length > 0;
  }

  @Computed
  get hasActiveFilters(): boolean {
    const filterState = this.store.catalogStore.workspacesFilterState;
    return filterState.onlyActive ||
      filterState.hideFolders ||
      this.store.settingsState.hiddenWorkspaceProtocols.length > 0 ||
      this.hasSearchQuery;
  }

  @Computed
  get flatNavEntries(): WorkspaceNavEntry[] {
    const entries: WorkspaceNavEntry[] = [];
    if (this.useFlatRecentList) {
      for (const item of this.visibleRecentWorkspaces) {
        entries.push({ hostId: item.hostId, workspaceId: item.card.id });
      }
    } else {
      for (const group of this.visibleGroups) {
        if (this.isDeviceCollapsed(group.hostId)) {
          continue;
        }
        for (const card of group.flatCards) {
          entries.push({ hostId: group.hostId, workspaceId: card.id });
        }
      }
    }
    return entries;
  }

  private isCardFocused(hostId: string, cardId: string): boolean {
    const flat = this.flatNavEntries;
    if (this.focusedIndex < 0 || this.focusedIndex >= flat.length) {
      return false;
    }
    const entry = flat[this.focusedIndex];
    return entry.hostId === hostId && entry.workspaceId === cardId;
  }

  private scrollLocationForFlatIndex(flatIdx: number): WorkspaceScrollLocation | null {
    if (this.useFlatRecentList) {
      return flatIdx >= 0 ? { groupIdx: 0, cardIdx: flatIdx } : null;
    }
    let offset = 0;
    const groups = this.visibleGroups;
    for (let i = 0; i < groups.length; i++) {
      if (this.isDeviceCollapsed(groups[i].hostId)) {
        continue;
      }
      const len = groups[i].flatCards.length;
      if (flatIdx < offset + len) {
        return { groupIdx: i, cardIdx: flatIdx - offset };
      }
      offset += len;
    }
    return null;
  }

  private handleListKeyEvent(event: KeyEvent): void {
    if (event.type !== KeyType.Down) {
      return;
    }
    const flat = this.flatNavEntries;
    if (flat.length === 0) {
      return;
    }
    if (event.keyCode === KeyCode.KEYCODE_DPAD_DOWN) {
      const next = this.focusedIndex < 0 ? 0 : Math.min(flat.length - 1, this.focusedIndex + 1);
      this.focusedIndex = next;
      const loc = this.scrollLocationForFlatIndex(next);
      if (loc) {
        this.listScroller.scrollToItemInGroup(loc.groupIdx, loc.cardIdx, true, ScrollAlign.AUTO);
      }
    } else if (event.keyCode === KeyCode.KEYCODE_DPAD_UP) {
      const next = this.focusedIndex <= 0 ? 0 : this.focusedIndex - 1;
      this.focusedIndex = next;
      const loc = this.scrollLocationForFlatIndex(next);
      if (loc) {
        this.listScroller.scrollToItemInGroup(loc.groupIdx, loc.cardIdx, true, ScrollAlign.AUTO);
      }
    } else if (event.keyCode === KeyCode.KEYCODE_ENTER || event.keyCode === KeyCode.KEYCODE_NUMPAD_ENTER) {
      const targetIdx = this.focusedIndex >= 0 && this.focusedIndex < flat.length ? this.focusedIndex : 0;
      const target = flat[targetIdx];
      void this.openWorkspace(target.hostId, target.workspaceId);
    }
  }

  private async openWorkspace(hostId: string, workspaceId: string, pane: string = ''): Promise<void> {
    if (this.openingWorkspace || this.emptySheetOpen) {
      return;
    }
    this.openingWorkspace = true;
    systemKits.haptics.impact('selection');
    this.store.activeBotRow = null;
    this.store.activeBotId = '';
    this.store.activeBotHostId = '';
    let opened = false;
    try {
      opened = await this.store.openWorkspaceCard(hostId, workspaceId, pane, (workspace: Workspace) => {
        this.emptyHostId = hostId;
        this.emptyWorkspace = workspace;
        this.emptySheetOpen = true;
      });
    } finally {
      this.openingWorkspace = false;
    }
    if (opened) {
      this.store.openRoute({
        kind: 'session',
        hostId: hostId,
        worktreeId: workspaceId,
        sessionKey: this.store.currentSession?.id ?? ''
      });
    } else if (!this.emptySheetOpen && this.store.bannerMessage) {
      showHarmonySnackBar(this.getUIContext(), this.store.bannerMessage, true);
    }
  }

  private prepareWorkspaceContext(hostId: string, workspaceId: string): boolean {
    const host = this.store.catalogStore.hosts.find((h: PairedHost) => h.id === hostId);
    if (!host) {
      return false;
    }
    this.store.currentHost = host;
    this.store.workspaces = this.store.catalogStore.mergedWorkspacesForHost(host.id);
    this.store.selectedWorkspace = workspaceId;
    this.store.selectedExecutionHost =
      this.store.catalogStore.resolveExecutionHostForWorkspace(host.id, workspaceId);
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

  private openWorkspaceSourceControl(hostId: string, workspaceId: string, title: string): void {
    systemKits.haptics.impact('selection');
    if (this.prepareWorkspaceContext(hostId, workspaceId)) {
      this.store.openRoute({
        kind: 'source-control',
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

  private toggleWorkspaceMute(hostId: string, card: ComputerCard): void {
    systemKits.haptics.impact('light');
    const uiContext = this.getUIContext();
    const nextMuted = !this.store.catalogStore.isWorkspaceNotificationMuted(hostId, card.id);
    void this.store.catalogStore.setWorkspaceNotificationMuted(hostId, card.id, nextMuted).then((ok: boolean) => {
      if (ok) {
        showToastMessage(
          nextMuted
            ? tDynamic('home.workspaces.mutedToast', undefined, 'Workspace notifications muted')
            : tDynamic('home.workspaces.unmutedToast', undefined, 'Workspace notifications unmuted'),
          1800,
          uiContext
        );
      } else if (this.store.bannerMessage) {
        showHarmonySnackBar(uiContext, this.store.bannerMessage, true);
      }
    });
  }

  private openRenameSheet(hostId: string, card: ComputerCard): void {
    systemKits.haptics.impact('selection');
    this.renameHostId = hostId;
    this.renameCard = card;
    this.renameInitialName = card.title;
    this.renameDraft = card.title;
    this.renameSubmitting = false;
    this.renameError = '';
    this.renameSheetOpen = true;
  }

  private resetRenameSheetState(): void {
    this.renameSheetOpen = false;
    this.renameSubmitting = false;
    this.renameError = '';
    this.renameHostId = '';
    this.renameCard = EMPTY_COMPUTER_CARD;
    this.renameInitialName = '';
    this.renameDraft = '';
  }

  private async submitRenameWorkspace(): Promise<void> {
    if (this.renameSubmitting || !this.renameHostId || !this.renameCard.id) {
      return;
    }
    const nextName = this.renameDraft.trim();
    if (nextName === this.renameInitialName.trim()) {
      this.resetRenameSheetState();
      return;
    }
    this.renameSubmitting = true;
    this.renameError = '';
    const uiContext = this.getUIContext();
    const ok = await this.store.catalogStore.renameWorkspace(this.renameHostId, this.renameCard.id, nextName);
    this.renameSubmitting = false;
    if (ok) {
      this.resetRenameSheetState();
      showToastMessage(tDynamic('home.workspaces.renamedToast', undefined, 'Workspace renamed'), 1800, uiContext);
    } else {
      this.renameError = this.store.bannerMessage ||
        tDynamic('home.workspaces.renameFailed', undefined, 'Could not rename the workspace.');
    }
  }

  private openDeleteSheet(hostId: string, card: ComputerCard): void {
    systemKits.haptics.impact('medium');
    const token = ++this.deleteCheckToken;
    this.deleteHostId = hostId;
    this.deleteCard = card;
    this.deleteLoss = emptyAtRiskLocalFiles(false, false, true);
    this.deleteSubmitting = false;
    this.deleteError = '';
    this.deleteLossChecking = !isFolderWorkspaceId(card.id);
    this.deleteSheetOpen = true;
    if (isFolderWorkspaceId(card.id)) {
      return;
    }
    void this.store.catalogStore.checkWorkspaceAtRiskFiles(hostId, card.id).then((result: AtRiskLocalFilesResult) => {
      if (token !== this.deleteCheckToken || !this.deleteSheetOpen) {
        return;
      }
      this.deleteLoss = result;
      this.deleteLossChecking = false;
    }).catch(() => {
      if (token !== this.deleteCheckToken || !this.deleteSheetOpen) {
        return;
      }
      this.deleteLoss = emptyAtRiskLocalFiles(false, true, false);
      this.deleteLossChecking = false;
    });
  }

  private resetDeleteSheetState(): void {
    this.deleteCheckToken++;
    this.deleteSheetOpen = false;
    this.deleteLossChecking = false;
    this.deleteSubmitting = false;
    this.deleteError = '';
    this.deleteHostId = '';
    this.deleteCard = EMPTY_COMPUTER_CARD;
    this.deleteLoss = emptyAtRiskLocalFiles(false, false, true);
  }

  private async confirmDeleteWorkspace(): Promise<void> {
    if (this.deleteSubmitting || !this.deleteHostId || !this.deleteCard.id) {
      return;
    }
    const isFolder = isFolderWorkspaceId(this.deleteCard.id);
    this.deleteSubmitting = true;
    this.deleteError = '';
    const uiContext = this.getUIContext();
    const ok = await this.store.catalogStore.deleteWorkspace(this.deleteHostId, this.deleteCard.id);
    this.deleteSubmitting = false;
    if (ok) {
      this.resetDeleteSheetState();
      showToastMessage(
        isFolder
          ? tDynamic('home.workspaces.removedToast', undefined, 'Workspace removed')
          : tDynamic('home.workspaces.deletedToast', undefined, 'Workspace deleted'),
        1800,
        uiContext
      );
    } else {
      this.deleteError = this.store.bannerMessage ||
        tDynamic('home.workspaces.deleteFailed', undefined, 'Could not delete the workspace.');
    }
  }

  private unavailableRelayedNotices(): UnavailableRelayedHostNotice[] {
    if (this.store.demoModeEnabled) {
      return [];
    }
    return this.store.catalogStore.unavailableRelayedHosts('');
  }

  private unavailableNoticeMessage(entry: UnavailableRelayedHostNotice): string {
    const base = this.store.catalogStore.unavailableMessageForExecutionHost(entry.desktopHostId, entry.hostId);
    return entry.hasCachedSnapshot ? `${base}\n${t('hosts.relay.offlineSnapshotHint')}` : base;
  }

  build() {
    Column() {
      OfflineBanner({
        visible: !this.store.demoModeEnabled &&
          this.isOrcaProtocolVisible &&
          this.aggregateHostStats.hostCount > 0 &&
          this.aggregateHostStats.onlineHostCount === 0,
        message: t('home.workspaces.cachedOffline'),
        retryLabel: t('home.harmony.retry'),
        onRetry: () => this.handleReconnectAll()
      })

      if (this.unavailableRelayedNotices().length > 0) {
        Column({ space: AppSpacing.XS }) {
          ForEach(
            this.unavailableRelayedNotices(),
            (entry: UnavailableRelayedHostNotice) => {
              AppInlineBanner({
                title: this.store.maskText(entry.label),
                message: this.unavailableNoticeMessage(entry),
                tone: entry.reason === 'update-needed' ? 'error' : 'warning',
                actionLabel: t('common.retry'),
                dismissible: true,
                onAction: () => {
                  void this.handleRefresh();
                },
                onDismiss: () => {
                  this.store.catalogStore.dismissUnavailableRelayedHost(entry.desktopHostId, entry.hostId);
                }
              })
            },
            (entry: UnavailableRelayedHostNotice) =>
              `ws-unavailable-relay:${entry.desktopHostId}:${entry.hostId}:${entry.reason}`
          )
        }
        .width('100%')
        .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
        .padding({
          left: horizontalInset(this.effectiveBreakpoint()),
          right: horizontalInset(this.effectiveBreakpoint()),
          top: AppSpacing.XS,
          bottom: AppSpacing.XS
        })
      }

      if (!this.hasAnyCards) {
        Column() {
          EmptyStateView({
            iconId: 'workspace',
            title: this.hasActiveFilters
              ? t('home.workspaces.noMatchingTitle')
              : t('home.workspaces.noWorkspacesTitle'),
            subtitle: this.hasActiveFilters
              ? t('home.workspaces.noMatchingSubtitle')
              : (this.store.catalogStore.hosts.length === 0
                ? t('home.workspaces.pairFirstSubtitle')
                : t('home.workspaces.createFirstSubtitle')),
            actionLabel: this.hasSearchQuery
              ? t('hosts.tab.clearSearch')
              : this.hasActiveFilters
                ? t('home.feed.resetFilters')
                : this.store.catalogStore.hosts.length > 0 ? t('home.workspaces.newWorkspace') : '',
            actionSymbol: this.hasActiveFilters ? null : $r('sys.symbol.plus'),
            onAction: () => {
              if (this.hasSearchQuery) {
                this.store.setWorkspacesSearchQuery('');
              } else if (this.hasActiveFilters) {
                this.store.resetWorkspacesFilters();
              } else {
                this.onOpenNewWorkspace();
              }
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({
          left: horizontalInset(this.effectiveBreakpoint()),
          right: horizontalInset(this.effectiveBreakpoint()),
          bottom: this.embeddedInTab
            ? floatingTabBottomClearance(this.windowMetrics.navIndicatorHeightVp)
            : safeBottomInset(this.windowMetrics.navIndicatorHeightVp)
        })
      } else {
        Refresh({ refreshing: this.refreshing!! }) {
          List({ space: AppSpacing.MD, scroller: this.listScroller }) {
            if (this.useFlatRecentList) {
              if (this.visibleRecentWorkspaces.length > 0) {
                ListItemGroup({
                  header: this.recentSectionHeader()
                }) {
                  Repeat(this.visibleRecentWorkspaces)
                    .each((entryItem: RepeatItem<WorkspaceCardItem>) => {
                      ListItem() {
                        Column() {
                          Column() {
                            if (entryItem.index > 0) {
                              Divider()
                                .color($r('app.color.orca_separator'))
                                .strokeWidth(0.5)
                                .margin({ left: 44 })
                            }
                            WorkspaceCardItemView({
                              store: this.store,
                              hostId: entryItem.item.hostId,
                              hostName: entryItem.item.hostName,
                              card: entryItem.item.card,
                              showDeviceBadge: true,
                              isFocused: this.isCardFocused(entryItem.item.hostId, entryItem.item.card.id),
                              isMuted: this.store.catalogStore.isWorkspaceNotificationMuted(
                                entryItem.item.hostId,
                                entryItem.item.card.id
                              ),
                              onOpenWorkspace: (hId: string, wId: string, pane: string) => {
                                void this.openWorkspace(hId, wId, pane);
                              },
                              onOpenFiles: (hId: string, wId: string, title: string) => {
                                this.openWorkspaceFiles(hId, wId, title);
                              },
                              onOpenSourceControl: (hId: string, wId: string, title: string) => {
                                this.openWorkspaceSourceControl(hId, wId, title);
                              },
                              onArchive: (hId: string, c: ComputerCard) => {
                                this.confirmArchiveWorkspace(hId, c);
                              },
                              onTogglePin: (hId: string, c: ComputerCard) => {
                                this.toggleWorkspacePin(hId, c);
                              },
                              onRename: (hId: string, c: ComputerCard) => {
                                this.openRenameSheet(hId, c);
                              },
                              onToggleMute: (hId: string, c: ComputerCard) => {
                                this.toggleWorkspaceMute(hId, c);
                              },
                              onDelete: (hId: string, c: ComputerCard) => {
                                this.openDeleteSheet(hId, c);
                              }
                            })
                          }
                          .width('100%')
                          .backgroundColor(appAccent.cardBg)
                          .border({
                            width: {
                              left: 0.5,
                              right: 0.5,
                              top: entryItem.index === 0 ? 0.5 : 0,
                              bottom: entryItem.index === this.visibleRecentWorkspaces.length - 1 ? 0.5 : 0
                            },
                            color: appAccent.cardBorder,
                            radius: {
                              topLeft: entryItem.index === 0 ? AppRadius.CARD : 0,
                              topRight: entryItem.index === 0 ? AppRadius.CARD : 0,
                              bottomLeft: entryItem.index === this.visibleRecentWorkspaces.length - 1 ? AppRadius.CARD : 0,
                              bottomRight: entryItem.index === this.visibleRecentWorkspaces.length - 1 ? AppRadius.CARD : 0
                            }
                          })
                          .clip(true)
                        }
                        .width('100%')
                        .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                      }
                      .width('100%')
                    })
                    .key((entry: WorkspaceCardItem) => `ws-recent:${entry.hostId}:${entry.card.id}`)
                }
              }
            } else {
              Repeat(this.visibleGroups)
                .each((groupItem: RepeatItem<WorkspaceHostGroup>) => {
                  ListItemGroup({
                    header: this.deviceSectionHeader(groupItem.item.hostId, groupItem.item.hostName)
                  }) {
                    if (!this.isDeviceCollapsed(groupItem.item.hostId)) {
                      if (groupItem.item.flatCards.length === 0) {
                        ListItem() {
                          Column() {
                            AppGroupedCard() {
                              Text(t('home.workspaces.noOnDevice'))
                                .fontSize($r('app.float.orca_footnote_size'))
                                .fontColor($r('app.color.orca_muted'))
                                .width('100%')
                                .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 14, bottom: 14 })
                            }
                          }
                          .width('100%')
                          .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                        }
                        .width('100%')
                        .transition(AppMotion.INLINE_SWAP_TRANSITION)
                      } else {
                        Repeat(groupItem.item.flatCards)
                          .each((cardItem: RepeatItem<ComputerCard>) => {
                            ListItem() {
                              Column() {
                                Column() {
                                  if (cardItem.index > 0) {
                                    Divider()
                                      .color($r('app.color.orca_separator'))
                                      .strokeWidth(0.5)
                                      .margin({ left: 44 })
                                  }
                                  WorkspaceCardItemView({
                                    store: this.store,
                                    hostId: groupItem.item.hostId,
                                    hostName: groupItem.item.hostName,
                                    card: cardItem.item,
                                    showDeviceBadge: false,
                                    isFocused: this.isCardFocused(groupItem.item.hostId, cardItem.item.id),
                                    isMuted: this.store.catalogStore.isWorkspaceNotificationMuted(
                                      groupItem.item.hostId,
                                      cardItem.item.id
                                    ),
                                    onOpenWorkspace: (hId: string, wId: string, pane: string) => {
                                      void this.openWorkspace(hId, wId, pane);
                                    },
                                    onOpenFiles: (hId: string, wId: string, title: string) => {
                                      this.openWorkspaceFiles(hId, wId, title);
                                    },
                                    onOpenSourceControl: (hId: string, wId: string, title: string) => {
                                      this.openWorkspaceSourceControl(hId, wId, title);
                                    },
                                    onArchive: (hId: string, c: ComputerCard) => {
                                      this.confirmArchiveWorkspace(hId, c);
                                    },
                                    onTogglePin: (hId: string, c: ComputerCard) => {
                                      this.toggleWorkspacePin(hId, c);
                                    },
                                    onRename: (hId: string, c: ComputerCard) => {
                                      this.openRenameSheet(hId, c);
                                    },
                                    onToggleMute: (hId: string, c: ComputerCard) => {
                                      this.toggleWorkspaceMute(hId, c);
                                    },
                                    onDelete: (hId: string, c: ComputerCard) => {
                                      this.openDeleteSheet(hId, c);
                                    }
                                  })
                                }
                                .width('100%')
                                .backgroundColor(appAccent.cardBg)
                                .border({
                                  width: {
                                    left: 0.5,
                                    right: 0.5,
                                    top: cardItem.index === 0 ? 0.5 : 0,
                                    bottom: cardItem.index === groupItem.item.flatCards.length - 1 ? 0.5 : 0
                                  },
                                  color: appAccent.cardBorder,
                                  radius: {
                                    topLeft: cardItem.index === 0 ? AppRadius.CARD : 0,
                                    topRight: cardItem.index === 0 ? AppRadius.CARD : 0,
                                    bottomLeft: cardItem.index === groupItem.item.flatCards.length - 1 ? AppRadius.CARD : 0,
                                    bottomRight: cardItem.index === groupItem.item.flatCards.length - 1 ? AppRadius.CARD : 0
                                  }
                                })
                                .clip(true)
                              }
                              .width('100%')
                              .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                            }
                            .width('100%')
                            .transition(AppMotion.INLINE_SWAP_TRANSITION)
                          })
                          .key((card: ComputerCard) => `ws-card:${groupItem.item.hostId}:${card.id}`)
                      }
                    }
                  }
                })
                .key((group: WorkspaceHostGroup) => `ws-group:${group.hostId}:${group.connected ? 1 : 0}`)
            }

            if (this.externalWorkspaceGroups().length > 0) {
              ListItemGroup({
                header: this.externalProjectsSectionHeader(),
                space: AppSpacing.MD
              }) {
                if (!this.externalSectionCollapsed) {
                  Repeat(this.externalWorkspaceGroups())
                    .each((pGroupItem: RepeatItem<ExternalWorkspaceGroup>) => {
                      ListItem() {
                        Column() {
                          UnifiedHostSectionCard({
                            title: pGroupItem.item.title,
                            backend: pGroupItem.item.backend,
                            hostName: pGroupItem.item.hostName,
                            subtitle: abbreviateWorkspacePath(pGroupItem.item.path),
                            needsYouCount: pGroupItem.item.needsYouCount,
                            workingCount: pGroupItem.item.workingCount,
                            items: pGroupItem.item.items,
                            cardMetaSlots: this.shell.settingsState.cardMetaSlots,
                            collapsible: true,
                            collapsed: this.isExternalGroupCollapsed(pGroupItem.item.key),
                            onToggle: () => this.toggleExternalGroupCollapsed(pGroupItem.item.key),
                            onOpenItem: (item: UnifiedInboxItem) => {
                              this.onOpenProtocolTerminal(
                                item.backend,
                                item.hostId,
                                item.terminalAddress || item.pane
                              );
                            }
                          })
                        }
                        .width('100%')
                        .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                      }
                      .width('100%')
                      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
                      .margin({ bottom: AppSpacing.MD })
                      .transition(AppMotion.INLINE_SWAP_TRANSITION)
                    })
                    .key((pGroup: ExternalWorkspaceGroup) => `ws-ext-proj:${pGroup.key}`)
                }
              }
            }
          }
          .cachedCount(6)
          .contentEndOffset(
            this.embeddedInTab
              ? floatingTabBottomClearance(this.windowMetrics.navIndicatorHeightVp)
              : safeBottomInset(this.windowMetrics.navIndicatorHeightVp, AppSpacing.XL)
          )
          .alignListItem(ListItemAlign.Center)
          .width('100%')
          .height('100%')
          .padding({ left: horizontalInset(this.effectiveBreakpoint()), right: horizontalInset(this.effectiveBreakpoint()) })
          .scrollBar(appScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
          .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
          .fadingEdge(false)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .onScrollStart(() => notifyListScrollStart())
          .onScrollStop(() => notifyListScrollStop())
          .expandSafeArea([SafeAreaType.SYSTEM], this.embeddedInTab ? [SafeAreaEdge.BOTTOM] : [])
          .focusable(true)
          .onWillScroll((_offset: number, _state: ScrollState, source: ScrollSource) => {
            if (source === ScrollSource.DRAG || source === ScrollSource.FLING) {
              this.cancelActiveScrollRetry();
            }
          })
          .onKeyEvent((event: KeyEvent) => this.handleListKeyEvent(event))
        }
        .layoutWeight(1)
        .width('100%')
        .onRefreshing(() => void this.handleRefresh())
      }

      Column()
        .width(0)
        .height(0)
        .bindSheet(
          this.renameSheetOpen!!,
          this.renameWorkspaceSheet(),
          appSheetOptions(this.effectiveBreakpoint(), SheetSize.FIT_CONTENT, () => {
            this.resetRenameSheetState();
          })
        )

      Column()
        .width(0)
        .height(0)
        .bindSheet(
          this.deleteSheetOpen!!,
          this.deleteWorkspaceSheet(),
          appSheetOptions(this.effectiveBreakpoint(), SheetSize.FIT_CONTENT, () => {
            this.resetDeleteSheetState();
          })
        )
    }
    .width('100%')
    .height('100%')
    .backgroundColor(appAccent.pageBg)
    .bindSheet(this.emptySheetOpen!!, this.emptySessionSheet(), appSheetOptions(this.effectiveBreakpoint()))
  }

  @Builder
  private renameWorkspaceSheet() {
    Column() {
      AppSheetHeader({
        title: tDynamic('home.workspaces.renameTitle', undefined, 'Rename Workspace'),
        cancelLabel: t('common.cancel'),
        actionLabel: tDynamic('common.save', undefined, 'Save'),
        actionEnabled: !this.renameSubmitting && this.renameDraft.trim() !== this.renameInitialName.trim(),
        onCancel: () => {
          this.resetRenameSheetState();
        },
        onAction: () => {
          void this.submitRenameWorkspace();
        }
      })

      Column({ space: AppSpacing.MD }) {
        AppTextField({
          value: this.renameDraft,
          placeholder: this.renameCard.branch || this.renameInitialName,
          showClearButton: true,
          isEnabled: !this.renameSubmitting,
          onChange: (next: string) => {
            this.renameDraft = next;
          },
          onSubmit: () => {
            void this.submitRenameWorkspace();
          }
        })

        Text(
          isFolderWorkspaceId(this.renameCard.id)
            ? tDynamic('home.workspaces.renameFolderHint', undefined, 'Leave empty to use the folder name.')
            : (this.renameCard.branch
              ? tDynamic('home.workspaces.renameBranchHint', undefined, 'Leave empty to use the branch name.')
              : tDynamic('home.workspaces.renameDefaultHint', undefined, 'Leave empty to use the default name.'))
        )
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontColor($r('app.color.orca_muted'))
          .width('100%')

        if (this.renameError) {
          AppInlineBanner({
            message: this.renameError,
            tone: 'error'
          })
        }

        AppPrimaryButton({
          label: tDynamic('common.save', undefined, 'Save'),
          loading: this.renameSubmitting,
          isEnabled: !this.renameSubmitting && this.renameDraft.trim() !== this.renameInitialName.trim(),
          onTap: () => {
            void this.submitRenameWorkspace();
          }
        })
      }
      .width('100%')
      .padding({
        left: AppSpacing.LGX,
        right: AppSpacing.LGX,
        top: AppSpacing.LG,
        bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, AppSpacing.LGX)
      })
    }
    .width('100%')
  }

  @Builder
  private deleteWorkspaceSheet() {
    Column() {
      AppSheetHeader({
        title: isFolderWorkspaceId(this.deleteCard.id)
          ? tDynamic('home.workspaces.removeTitle', undefined, 'Remove Workspace')
          : tDynamic('home.workspaces.deleteTitle', undefined, 'Delete Workspace'),
        cancelLabel: t('common.cancel'),
        onCancel: () => {
          this.resetDeleteSheetState();
        }
      })

      Column({ space: AppSpacing.MD }) {
        Text(
          isFolderWorkspaceId(this.deleteCard.id)
            ? tDynamic(
              'home.workspaces.removeFolderMessage',
              buildI18nParams('name', this.deleteCard.title),
              `Remove "${this.deleteCard.title}" from Orca? The folder on disk is kept.`
            )
            : (this.deleteCard.branch
              ? tDynamic(
                'home.workspaces.deleteMessageWithBranch',
                buildI18nParams('name', this.deleteCard.title, 'branch', this.deleteCard.branch),
                `Delete "${this.deleteCard.title}" (${this.deleteCard.branch})? Its chats will also be deleted.`
              )
              : tDynamic(
                'home.workspaces.deleteMessage',
                buildI18nParams('name', this.deleteCard.title),
                `Delete "${this.deleteCard.title}"? Its chats will also be deleted.`
              ))
        )
          .fontSize($r('app.float.orca_rowtitle_size'))
          .lineHeight($r('app.float.orca_rowtitle_line'))
          .fontColor($r('app.color.orca_foreground'))
          .width('100%')

        if (!isFolderWorkspaceId(this.deleteCard.id)) {
          if (this.deleteLossChecking) {
            Row({ space: AppSpacing.SM }) {
              LoadingProgress()
                .width(16)
                .height(16)
                .color($r('app.color.orca_muted'))
              Text(tDynamic('home.workspaces.checkingAtRisk', undefined, 'Checking for uncommitted and ignored files…'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          } else if (buildAtRiskSummaryText(this.deleteLoss)) {
            AppInlineBanner({
              title: buildAtRiskSummaryText(this.deleteLoss),
              message: buildAtRiskDetailText(this.deleteLoss),
              tone: this.deleteLoss.uncommittedCount > 0 ? 'error' : 'warning'
            })
          } else if (this.deleteLoss.failed) {
            AppInlineBanner({
              message: tDynamic(
                'home.workspaces.atRiskCheckFailed',
                undefined,
                'Changes could not be fully checked before deleting.'
              ),
              tone: 'warning'
            })
          } else if (this.deleteLoss.unsupported) {
            Text(tDynamic(
              'home.workspaces.atRiskUnsupported',
              undefined,
              'Ignored file scan is unavailable on this desktop version.'
            ))
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_muted'))
              .width('100%')
          } else if (buildAtRiskDetailText(this.deleteLoss)) {
            Text(buildAtRiskDetailText(this.deleteLoss))
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_muted'))
              .width('100%')
          }
        }

        if (this.deleteError) {
          AppInlineBanner({
            message: this.deleteError,
            tone: 'error'
          })
        }

        Column({ space: AppSpacing.SM }) {
          AppPrimaryButton({
            label: isFolderWorkspaceId(this.deleteCard.id) ? t('common.remove') : t('common.delete'),
            destructive: true,
            loading: this.deleteSubmitting,
            isEnabled: !this.deleteSubmitting,
            onTap: () => {
              void this.confirmDeleteWorkspace();
            }
          })
          AppSecondaryButton({
            label: t('common.cancel'),
            isEnabled: !this.deleteSubmitting,
            onTap: () => {
              this.resetDeleteSheetState();
            }
          })
        }
        .width('100%')
      }
      .width('100%')
      .padding({
        left: AppSpacing.LGX,
        right: AppSpacing.LGX,
        top: AppSpacing.LG,
        bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, AppSpacing.LGX)
      })
    }
    .width('100%')
  }

  @Builder
  private emptySessionSheet() {
    NewAgentSessionSheet({
      store: this.store,
      rev: this.store.rev,
      initialHostId: this.emptyHostId,
      targetWorkspace: this.emptyWorkspace,
      onClose: () => { this.emptySheetOpen = false; }
    })
  }

  @Builder
  recentSectionHeader() {
    WorkspacesRecentSectionHeader({
      store: this.store,
      fallbackBreakpoint: this.breakpoint
    })
  }

  @Builder
  deviceSectionHeader(hostId: string, hostName: string) {
    WorkspacesDeviceSectionHeader({
      store: this.store,
      hostId: hostId,
      fallbackHostName: hostName,
      fallbackBreakpoint: this.breakpoint,
      collapsed: this.isDeviceCollapsed(hostId),
      onToggle: () => this.toggleDeviceCollapsed(hostId)
    })
  }
}
