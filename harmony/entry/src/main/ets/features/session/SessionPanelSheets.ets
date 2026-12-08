import { SessionTab, Workspace } from '../../application/agent-catalog-service';
import { t } from '../../i18n/harmony-i18n';
import { AGENT_ICONS } from '../../mobile/agent-icons';
import { BotChatEntry, ChatAgent, HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { AppStore } from '../../state/AppStore';
import { OrcaIcons } from '../../ui/OrcaIcons';
import { OrcaGroupedCard, OrcaIconButton } from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader } from '../../ui/OrcaSheet';
import { OrcaIconSize, OrcaRadius, OrcaSpacing, OrcaTypography } from '../../ui/OrcaTheme';
import { BotItemsSheet } from '../bots/BotItemsSheet';
import { BotAutomationsSheet, BotChatsHistorySheet } from '../bots/BotSessionSheets';
import { HistoryScope, QuickCommandDraft, TerminalPanelKind, TerminalPanels } from '../terminal/TerminalPanels';
import { WorkspaceHubSheet } from '../terminal/WorkspaceHubSheet';

@Component
export struct UnifiedPanelSheetView {
  store: AppStore = new AppStore();
  @Prop rev: number = 0;
  @Prop panelIndex: number = 0;
  @Prop breakpoint: BreakpointType = 'sm';
  @Prop activeBot: HomeRow | null = null;
  @Prop terminalPanelKind: TerminalPanelKind = 'quick';
  @Prop historyBusy: boolean = false;
  @Prop historyError: string = '';
  @Prop historyRows: Record<string, Object>[] = [];
  @Prop quickCommandBusy: boolean = false;
  @Prop quickCommandError: string = '';
  @Prop quickCommandRows: Record<string, Object>[] = [];
  @Prop paneWidth: number = 360;
  @Prop historyScopePaths: string[] = [];
  @Prop creatingTerminal: boolean = false;
  @Prop availableBots: HomeRow[] = [];

  panelSwiper: SwiperController = new SwiperController();

  onSelectTab: (idx: number) => void = () => {};
  onStepPanel: (delta: number) => void = () => {};
  onPanelSwiped: (idx: number) => void = () => {};
  onClose: () => void = () => {};

  onOpenBotLinkedChat: (chatId: string) => void = () => {};
  onStartNewBotSideChat: () => void = () => {};
  onStartNewBotSideChatFor: (peerBotId: string) => void = () => {};
  onCreateNewAgentChatById: (agentId: string) => void = () => {};
  onOpenNewAgentSheet: () => void = () => {};
  onCreateNewTerminal: () => void = () => {};
  onCreateNewBrowserTab: () => void = () => {};
  onCreateNewMarkdownNote: () => void = () => {};
  onSelectSession: (tab: SessionTab) => void = () => {};
  onCloseSessionTab: (tab: SessionTab) => void = () => {};
  onCloseBotChat: (chat: BotChatEntry) => void = () => {};

  onHistoryScopeChange: (scope: HistoryScope) => void = () => {};
  onRenameSave: (newName: string) => void = () => {};
  onSelectLayout: (layout: string) => void = () => {};
  onClearSplit: () => void = () => {};
  onLaunchQuickCommand: (row: Record<string, Object>) => void = () => {};
  onSaveQuickCommand: (draft: QuickCommandDraft) => void = () => {};
  onDeleteQuickCommand: (row: Record<string, Object>) => void = () => {};
  onResumeHistory: (row: Record<string, Object>) => void = () => {};
  onSwitchTerminalPanelKind: (kind: TerminalPanelKind) => void = () => {};
  onTerminalPanelError: (kind: TerminalPanelKind, msg: string) => void = () => {};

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
        this.onStartNewBotSideChat();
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
      Row({ space: OrcaSpacing.SM }) {
        Scroll() {
          Row({ space: OrcaSpacing.XSM }) {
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
                    ? $r('app.color.orca_button_primary_bg')
                    : $r('app.color.orca_composer_control')
                )
                .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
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

        OrcaIconButton({
          symbol: OrcaIcons.CLOSE,
          iconSize: OrcaIconSize.MD,
          buttonSize: 38,
          glass: true,
          a11yLabel: t('session.screen.close'),
          onTap: () => this.onClose()
        })
      }
      .width('100%')
      .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.MD, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)

      Row() {
        Column() {
          if (this.panelCount() > 1) {
            OrcaIconButton({
              symbol: $r('sys.symbol.chevron_backward'),
              iconSize: OrcaIconSize.MD,
              buttonSize: this.breakpoint === 'sm' ? 30 : 34,
              glass: true,
              a11yLabel: t('session.screen.previousPanel'),
              onTap: () => this.onStepPanel(-1)
            })
          }
        }
        .width(this.breakpoint === 'sm' ? 34 : 42)
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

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

        Column() {
          if (this.panelCount() > 1) {
            OrcaIconButton({
              symbol: $r('sys.symbol.chevron_forward'),
              iconSize: OrcaIconSize.MD,
              buttonSize: this.breakpoint === 'sm' ? 30 : 34,
              glass: true,
              a11yLabel: t('session.screen.nextPanel'),
              onTap: () => this.onStepPanel(1)
            })
          }
        }
        .width(this.breakpoint === 'sm' ? 34 : 42)
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      }
      .layoutWeight(1)
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
  }
}

@Component
export struct NewAgentChatSheetView {
  @Prop agents: ChatAgent[] = [];
  @Prop defaultAgentId: string = '';

  onSelectAgent: (agentId: string) => void = () => {};
  onClose: () => void = () => {};

  build() {
    Column({ space: 10 }) {
      OrcaSheetHeader({
        title: t('session.screen.chooseNewAgentTitle'),
        cancelLabel: t('session.screen.close'),
        onCancel: () => this.onClose()
      })

      Scroll() {
        OrcaGroupedCard({ cardRadius: OrcaRadius.SURFACE }) {
          ForEach(this.agents, (agent: ChatAgent, idx: number) => {
            Column() {
              if (idx > 0) {
                Divider()
                  .color($r('app.color.orca_separator'))
                  .strokeWidth(0.5)
                  .margin({ left: 52 })
              }
              Row({ space: OrcaSpacing.MD }) {
                if (AGENT_ICONS[agent.id]) {
                  Image(AGENT_ICONS[agent.id])
                    .width(OrcaIconSize.XXL)
                    .height(OrcaIconSize.XXL)
                    .borderRadius(OrcaRadius.MARK)
                } else {
                  Image($r('app.media.orca_chat'))
                    .width(OrcaIconSize.XL)
                    .height(OrcaIconSize.XL)
                }
                Text(agent.label)
                  .fontSize($r('app.float.orca_rowtitle_size'))
                  .fontWeight(agent.id === this.defaultAgentId ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor($r('app.color.orca_foreground'))
                  .layoutWeight(1)
                if (agent.id === this.defaultAgentId) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(OrcaIconSize.MD)
                    .fontColor([$r('app.color.orca_blue')])
                }
              }
              .width('100%')
              .constraintSize({ minHeight: 50 })
              .padding({ left: 14, right: 14, top: OrcaSpacing.SM, bottom: OrcaSpacing.SM })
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
      .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, bottom: OrcaSpacing.XL })
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
  }
}
