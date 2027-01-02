import { SessionTab, Workspace } from '../../backends/orca/services/agent-catalog-service';
import { t } from '../../i18n/harmony-i18n';
import { resolveAgentIcon } from '../../mobile/agent-icons';
import { AgentBrandIcon } from '../shared/AgentBrandIcon';
import { BotChatEntry, ChatAgent, HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { AppIcons } from '../../ui/AppIcons';
import { AppGroupedCard, AppIconButton } from '../../ui/AppPrimitives';
import { PodPilotIcon } from '../../ui/icons/PodPilotIcon';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography,
  appScrollBarState,
  appScrollBarWidth
} from '../../ui/AppTheme';
import { BotItemsSheet } from '../bots/BotItemsSheet';
import { BotAutomationsSheet, BotChatsHistorySheet } from '../bots/BotSessionSheets';
import { HistoryScope, QuickCommandDraft, TerminalPanelKind, TerminalPanels } from '../terminal/TerminalPanels';
import { WorkspaceHubSheet } from '../terminal/WorkspaceHubSheet';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct UnifiedPanelSheetView {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param panelIndex: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Param activeBot: HomeRow | null = null;
  @Param terminalPanelKind: TerminalPanelKind = 'quick';
  @Param historyBusy: boolean = false;
  @Param historyError: string = '';
  @Param historyRows: Record<string, Object>[] = [];
  @Param quickCommandBusy: boolean = false;
  @Param quickCommandError: string = '';
  @Param quickCommandRows: Record<string, Object>[] = [];
  @Param paneWidth: number = 360;
  @Param historyScopePaths: string[] = [];
  @Param creatingTerminal: boolean = false;
  @Param availableBots: HomeRow[] = [];
  @Param canOpenSourceControl: boolean = false;
  @Param finishedTabCount: number = 0;

  @Param panelSwiper: SwiperController = new SwiperController();

  @Event onSelectTab: (idx: number) => void = () => {};
  @Event onStepPanel: (delta: number) => void = () => {};
  @Event onPanelSwiped: (idx: number) => void = () => {};
  @Event onClose: () => void = () => {};

  @Event onOpenBotLinkedChat: (chatId: string) => void = () => {};
  @Event onStartNewBotHomeChat: () => void = () => {};
  @Event onStartNewBotSideChat: () => void = () => {};
  @Event onStartNewBotSideChatFor: (peerBotId: string) => void = () => {};
  @Event onCreateNewAgentChatById: (agentId: string) => void = () => {};
  @Event onOpenNewAgentSheet: () => void = () => {};
  @Event onCreateNewTerminal: () => void = () => {};
  @Event onCreateNewBrowserTab: () => void = () => {};
  @Event onCreateNewMarkdownNote: () => void = () => {};
  @Event onSelectSession: (tab: SessionTab) => void = () => {};
  @Event onCloseSessionTab: (tab: SessionTab) => void = () => {};
  @Event onCloseBotChat: (chat: BotChatEntry) => void = () => {};
  @Event onOpenFiles: () => void = () => {};
  @Event onOpenSourceControl: () => void = () => {};
  @Event onCloseFinishedTabs: () => void = () => {};
  @Event onSelectWorkspace: (ws: Workspace) => void = () => {};

  @Event onHistoryScopeChange: (scope: HistoryScope) => void = () => {};
  @Event onRenameSave: (newName: string) => void = () => {};
  @Event onSelectLayout: (layout: string) => void = () => {};
  @Event onClearSplit: () => void = () => {};
  @Event onLaunchQuickCommand: (row: Record<string, Object>) => void = () => {};
  @Event onSaveQuickCommand: (draft: QuickCommandDraft) => void = () => {};
  @Event onDeleteQuickCommand: (row: Record<string, Object>) => void = () => {};
  @Event onResumeHistory: (row: Record<string, Object>) => void = () => {};
  @Event onSwitchTerminalPanelKind: (kind: TerminalPanelKind) => void = () => {};
  @Event onTerminalPanelError: (kind: TerminalPanelKind, msg: string) => void = () => {};

  private panelLabels(): string[] {
    if (this.activeBot) {
      return [
        t('session.screen.panelItems'),
        t('session.screen.panelHistory'),
        t('session.screen.panelAuto'),
        t('session.screen.panelTabs')
      ];
    }
    return [
      t('session.screen.panelHistory'),
      t('session.screen.panelTabs'),
      t('session.screen.panelQuick')
    ];
  }

  private panelCount(): number {
    return this.activeBot ? 4 : 3;
  }

  @Builder
  private embeddedWorkspaceHubView() {
    WorkspaceHubSheet({
      embedded: true,
      currentWorkspaceId: this.store.selectedWorkspace,
      currentSessionId: this.store.currentSession?.id ?? '',
      currentProviderId: this.store.currentSession?.providerId ?? '',
      sessions: this.store.openSessionTabs(),
      workspaces: this.store.filterWorkspacesForDemo(this.store.workspaces),
      hostName: this.store.displayHostName(this.store.currentHost?.id ?? '', this.store.currentHost?.name ?? ''),
      isBotSession: this.activeBot !== null,
      activeBot: this.activeBot,
      botChats: this.store.activeBotChats(),
      availableBots: this.availableBots,
      availableAgents: this.store.enabledAgentsForHost(this.store.currentHost?.id ?? ''),
      creatingTerminal: this.creatingTerminal,
      canOpenSourceControl: this.canOpenSourceControl,
      finishedTabCount: this.finishedTabCount,
      onOpenFiles: () => {
        this.onClose();
        this.onOpenFiles();
      },
      onOpenSourceControl: () => {
        this.onClose();
        this.onOpenSourceControl();
      },
      onCloseFinishedTabs: () => {
        this.onClose();
        this.onCloseFinishedTabs();
      },
      onSelectWorkspace: (ws: Workspace) => {
        this.onClose();
        this.onSelectWorkspace(ws);
      },
      onSelectBotChat: (chat: BotChatEntry) => {
        this.onClose();
        if (chat.id) {
          this.onOpenBotLinkedChat(chat.id);
        }
      },
      onNewBotChat: () => {
        this.onClose();
        this.onStartNewBotSideChat();
      },
      onNewBotHomeChat: () => {
        this.onClose();
        this.onStartNewBotHomeChat();
      },
      onNewBotSideChat: (peerBotId: string) => {
        this.onClose();
        this.onStartNewBotSideChatFor(peerBotId);
      },
      onNewAgentChat: (agentId?: string) => {
        this.onClose();
        if (agentId) {
          this.onCreateNewAgentChatById(agentId);
        } else {
          this.onOpenNewAgentSheet();
        }
      },
      onNewTerminal: () => {
        this.onClose();
        this.onCreateNewTerminal();
      },
      onNewBrowser: () => {
        this.onClose();
        this.onCreateNewBrowserTab();
      },
      onNewMarkdownNote: () => {
        this.onClose();
        this.onCreateNewMarkdownNote();
      },
      onSelectSession: (tab: SessionTab) => {
        this.onClose();
        this.onSelectSession(tab);
      },
      onCloseSession: (tab: SessionTab) => this.onCloseSessionTab(tab),
      onCloseBotChat: (chat: BotChatEntry) => this.onCloseBotChat(chat),
      onClose: () => this.onClose(),
      onHapticTap: () => {
        this.store.kits?.haptics.impact('selection');
      }
    })
  }

  @Builder
  private embeddedTerminalPanelView(kind: TerminalPanelKind) {
    TerminalPanels({
      embedded: true,
      panelKind: this.terminalPanelKind === 'editQuick' && kind === 'quick' ? 'editQuick' : kind,
      busy: kind === 'history' ? this.historyBusy : this.quickCommandBusy,
      errorMessage: kind === 'history' ? this.historyError : this.quickCommandError,
      initialName: this.store.currentSession?.title ?? '',
      rows: kind === 'history' ? this.historyRows : this.quickCommandRows,
      paneWidth: this.paneWidth,
      currentSplitLayout: this.store.splitLayout,
      currentWorkspacePath: this.store.workspaces.find((w: Workspace) => w.id === this.store.selectedWorkspace)?.path ?? '',
      historyScopePaths: this.historyScopePaths,
      onHistoryScopeChange: (scope: HistoryScope) => this.onHistoryScopeChange(scope),
      onRenameSave: (newName: string) => this.onRenameSave(newName),
      onSelectLayout: (layout: string) => {
        this.onSelectLayout(layout);
        this.onClose();
      },
      onClearSplit: () => {
        this.onClearSplit();
        this.onClose();
      },
      onLaunchQuickCommand: (row: Record<string, Object>) => {
        this.onClose();
        this.onLaunchQuickCommand(row);
      },
      onSaveQuickCommand: (draft: QuickCommandDraft) => this.onSaveQuickCommand(draft),
      onDeleteQuickCommand: (row: Record<string, Object>) => this.onDeleteQuickCommand(row),
      onResumeHistory: (row: Record<string, Object>) => {
        this.onClose();
        this.onResumeHistory(row);
      },
      onSwitchPanel: (nextKind: TerminalPanelKind) => this.onSwitchTerminalPanelKind(nextKind),
      onError: (msg: string) => this.onTerminalPanelError(kind, msg)
    })
  }

  build() {
    Column() {
      Row({ space: AppSpacing.SM }) {
        Scroll() {
          Row({ space: AppSpacing.XSM }) {
            ForEach(this.panelLabels(), (label: string, idx: number) => {
              Button(label, { type: ButtonType.Capsule })
                .height(34)
                .padding({ left: 14, right: 14 })
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(this.panelIndex === idx ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(
                  this.panelIndex === idx
                    ? $r('app.color.orca_button_primary_fg')
                    : $r('app.color.orca_muted')
                )
                .backgroundColor(
                  this.panelIndex === idx
                    ? appAccent.primaryBg
                    : $r('app.color.orca_composer_control')
                )
                .responseRegion({ x: 0, y: -5, width: '100%', height: AppTouch.ICON_BUTTON })
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                .stateEffect(false)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .hoverEffect(HoverEffect.Highlight)
                .onClick(() => this.onSelectTab(idx))
            }, (label: string, idx: number) => `${idx}:${label}`)
          }
          .alignItems(VerticalAlign.Center)
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .fadingEdge(true)
        .layoutWeight(1)
          .edgeEffect(EdgeEffect.Spring)

        AppIconButton({
          symbol: AppIcons.CLOSE,
          iconSize: AppIconSize.MD,
          buttonSize: 38,
          glass: true,
          a11yLabel: t('session.screen.close'),
          onTap: () => this.onClose()
        })
          .responseRegion({ x: -3, y: -3, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
      }
      .width('100%')
      .padding({ left: AppSpacing.LG, right: AppSpacing.MD, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)

      Row() {
        if (this.breakpoint !== 'sm') {
          Column() {
            if (this.panelCount() > 1) {
              AppIconButton({
                symbol: $r('sys.symbol.chevron_backward'),
                iconSize: AppIconSize.MD,
                buttonSize: 38,
                glass: true,
                a11yLabel: t('session.screen.previousPanel'),
                onTap: () => this.onStepPanel(-1)
              })
            }
          }
          .width(42)
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }

        Swiper(this.panelSwiper) {
          if (this.activeBot) {
            Column() {
              BotItemsSheet({
                store: this.store,
                rev: this.rev,
                hostId: this.store.currentHost?.id ?? '',
                botId: this.activeBot?.botId || this.store.activeBotId,
                botName: this.activeBot?.title || this.store.currentSession?.title || 'Bot',
                activeBot: this.activeBot,
                embedded: true,
                onOpenChat: (chatId: string) => {
                  this.onClose();
                  this.onOpenBotLinkedChat(chatId);
                },
                onClose: () => this.onClose()
              })
            }
            .width('100%')
            .height('100%')

            Column() {
              BotChatsHistorySheet({
                store: this.store,
                rev: this.rev,
                hostId: this.store.currentHost?.id ?? '',
                botId: this.activeBot?.botId || this.store.activeBotId,
                botName: this.activeBot?.title || this.store.currentSession?.title || 'Bot',
                activeBot: this.activeBot,
                currentSessionId: this.store.currentSession?.providerId || this.store.currentSession?.id || '',
                embedded: true,
                onSelectChat: (chat: BotChatEntry) => {
                  this.onClose();
                  this.onOpenBotLinkedChat(chat.id);
                },
                onNewChat: () => {
                  this.onClose();
                  this.onStartNewBotSideChat();
                },
                onClose: () => this.onClose()
              })
            }
            .width('100%')
            .height('100%')

            Column() {
              BotAutomationsSheet({
                store: this.store,
                rev: this.rev,
                hostId: this.store.currentHost?.id ?? '',
                botId: this.activeBot?.botId || this.store.activeBotId,
                botName: this.activeBot?.title || this.store.currentSession?.title || 'Bot',
                activeBot: this.activeBot,
                embedded: true,
                onClose: () => this.onClose()
              })
            }
            .width('100%')
            .height('100%')

            Column() {
              this.embeddedWorkspaceHubView()
            }
            .width('100%')
            .height('100%')
          } else {
            Column() {
              this.embeddedTerminalPanelView('history')
            }
            .width('100%')
            .height('100%')

            Column() {
              this.embeddedWorkspaceHubView()
            }
            .width('100%')
            .height('100%')

            Column() {
              this.embeddedTerminalPanelView('quick')
            }
            .width('100%')
            .height('100%')
          }
        }
        .index(this.panelIndex)
        .loop(true)
        .indicator(false)
        .layoutWeight(1)
        .height('100%')
        .onChange((idx: number) => this.onPanelSwiped(idx))

        if (this.breakpoint !== 'sm') {
          Column() {
            if (this.panelCount() > 1) {
              AppIconButton({
                symbol: $r('sys.symbol.chevron_forward'),
                iconSize: AppIconSize.MD,
                buttonSize: 38,
                glass: true,
                a11yLabel: t('session.screen.nextPanel'),
                onTap: () => this.onStepPanel(1)
              })
            }
          }
          .width(42)
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }
      }
      .layoutWeight(1)
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
  }
}

@ComponentV2
export struct NewAgentChatSheetView {
  @Param agents: ChatAgent[] = [];
  @Param defaultAgentId: string = '';

  @Event onSelectAgent: (agentId: string) => void = () => {};
  @Event onClose: () => void = () => {};

  build() {
    Column({ space: 10 }) {
      Column() {
        Row({ space: AppSpacing.SM }) {
          Text(t('session.screen.chooseNewAgentTitle'))
            .layoutWeight(1)
            .constraintSize({ minWidth: 0 })
            .fontSize($r('app.float.orca_navtitle_size'))
            .lineHeight($r('app.float.orca_navtitle_line'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          AppIconButton({
            symbol: AppIcons.CLOSE,
            iconSize: AppIconSize.MD,
            buttonSize: 38,
            glass: true,
            a11yLabel: t('session.screen.close'),
            onTap: () => this.onClose()
          })
            .responseRegion({ x: -3, y: -3, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
        }
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.MD, top: 10, bottom: 10 })
        .alignItems(VerticalAlign.Center)

        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)
      }
      .width('100%')

      Scroll() {
        AppGroupedCard({ cardRadius: AppRadius.SURFACE }) {
          ForEach(this.agents, (agent: ChatAgent, idx: number) => {
            Column() {
              if (idx > 0) {
                Divider()
                  .color($r('app.color.orca_separator'))
                  .strokeWidth(0.5)
                  .margin({ left: 52 })
              }
              Row({ space: AppSpacing.MD }) {
                if (resolveAgentIcon(agent.id) !== undefined) {
                  AgentBrandIcon({ agentId: agent.id, iconSize: AppIconSize.XXL, iconRadius: AppRadius.MARK })
                } else {
                  PodPilotIcon({
                    iconId: 'agent_working',
                    iconSize: AppIconSize.XL,
                    iconColor: $r('app.color.orca_muted')
                  })
                }
                Text(agent.label)
                  .fontSize($r('app.float.orca_rowtitle_size'))
                  .fontWeight(agent.id === this.defaultAgentId ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor($r('app.color.orca_foreground'))
                  .layoutWeight(1)
                if (agent.id === this.defaultAgentId) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(AppIconSize.MD)
                    .fontColor([appAccent.accent])
                }
              }
              .width('100%')
              .constraintSize({ minHeight: 50 })
              .padding({ left: 14, right: 14, top: AppSpacing.SM, bottom: AppSpacing.SM })
              .backgroundColor(Color.Transparent)
              .stateStyles({
                normal: { .backgroundColor(Color.Transparent) },
                pressed: { .backgroundColor($r('app.color.orca_pressed')) }
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .onClick(() => {
                this.onClose();
                this.onSelectAgent(agent.id);
              })
            }
            .width('100%')
          }, (agent: ChatAgent) => agent.id)
        }
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
      .padding({ left: AppSpacing.LG, right: AppSpacing.LG, bottom: AppSpacing.XL })
      .scrollBar(appScrollBarState(getWindowMetrics().windowBreakpoint, getWindowMetrics().is2in1))
      .scrollBarWidth(appScrollBarWidth(getWindowMetrics().windowBreakpoint, getWindowMetrics().is2in1))
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .height('100%')
  }
}
