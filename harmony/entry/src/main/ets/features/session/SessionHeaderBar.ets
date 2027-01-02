import { SymbolGlyphModifier } from '@kit.ArkUI';
import { t } from '../../i18n/harmony-i18n';
import { resolveAgentIcon } from '../../mobile/agent-icons';
import { AgentBrandIcon } from '../shared/AgentBrandIcon';
import { HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { AppIcons } from '../../ui/AppIcons';
import { CONTROL_SWAP_TRANSITION, SPRING_SNAPPY } from '../../ui/AppMotion';
import { AppBadgeIconButton, AppIconButton } from '../../ui/AppPrimitives';
import { AppActivityGlyph, AppLiveState } from '../../ui/AppStatusIndicator';
import { AppIconSize, AppSpacing, AppTouch, AppTypography } from '../../ui/AppTheme';
import { BotAvatarView } from '../bots/BotAvatarView';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct SessionHeaderBar {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param liveState: AppLiveState = 'idle';
  @Param chatMode: boolean = false;
  @Param activeBot: HomeRow | null = null;
  @Param agentId: string = '';
  @Param breakpoint: BreakpointType = 'sm';
  @Param paneCompact: boolean = false;
  @Param botPendingCount: number = 0;
  @Param hasHost: boolean = false;
  @Param tabCount: number = 0;

  @Param showSessionMenu: boolean = false;
  @Param isTerminalSession: boolean = false;
  @Param hasProviderId: boolean = false;
  @Param chatAction: string = '';
  @Param terminalMode: string = 'auto';
  @Param workerKept: boolean = false;
  @Param hasPairedTab: boolean = false;
  @Event onSwitchSurface: () => void = () => {};
  @Param canContinueInTerminal: boolean = false;
  @Param canRenameChatSession: boolean = false;
  @Param workspaceMenuAllowed: boolean = false;
  @Param supportsAiVault: boolean = false;
  @Param hasMultipleTerminalOrSplit: boolean = false;
  @Param canCloseCurrentTab: boolean = false;
  @Param hasOtherClosableTabs: boolean = false;
  @Param canOpenSourceControl: boolean = false;
  @Param menuEnabled: boolean = true;
  @Param alwaysShowFullMessages: boolean = false;
  @Param canStop: boolean = false;
  @Param stoppingTurn: boolean = false;
  @Param showSidebarToggle: boolean = false;
  @Param sidebarCollapsed: boolean = false;
  @Param hostDisconnected: boolean = false;
  @Param hostAuthFailed: boolean = false;
  @Param hostReconnecting: boolean = false;
  @Param hostStatusText: string = '';

  @Local private backBounceTrigger: number = 0;
  @Local private titleSwipeOffsetX: number = 0;

  @Event onBackTap: () => void = () => {};
  @Event onSwipeTab: (delta: number) => void = (_delta: number) => {};
  @Event onToggleSidebar: () => void = () => {};
  @Event onCloseHub: () => void = () => {};
  @Event onOpenBotItems: () => void = () => {};
  @Event onOpenBotChats: () => void = () => {};
  @Event onOpenBotFiles: () => void = () => {};
  @Event onOpenBotAutomations: () => void = () => {};
  @Event onOpenHistory: () => void = () => {};
  @Event onOpenFiles: () => void = () => {};
  @Event onOpenSourceControl: () => void = () => {};
  @Event onToggleHub: () => void = () => {};

  @Event onToggleChatMode: () => void = () => {};
  @Event onContinueInChat: () => void = () => {};
  @Event onContinueInTerminal: () => void = () => {};
  @Event onToggleDisplayMode: () => void = () => {};
  @Event onRename: () => void = () => {};
  @Event onClearTerminal: () => void = () => {};
  @Event onAllowWorkerAutoClose: () => void = () => {};
  @Event onOpenQuickCommands: () => void = () => {};
  @Event onOpenLayout: () => void = () => {};
  @Event onCloseCurrentTab: () => void = () => {};
  @Event onCloseOtherTabs: () => void = () => {};
  @Event onToggleAlwaysShowFullMessages: () => void = () => {};
  @Event onStopTurn: () => void = () => {};

  @Builder
  private sessionMenu() {
    Menu() {
      if (this.isTerminalSession) {
        MenuItemGroup() {
          if (this.chatAction === 'toggle' && this.hasProviderId) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier(this.chatMode ? AppIcons.TUI : AppIcons.CHAT),
              content: this.chatMode ? t('session.screen.switchToTui') : t('session.screen.switchToChat')
            })
              .onClick(() => this.onToggleChatMode())
          }
          if (this.chatAction === 'continue') {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier(AppIcons.CHAT),
              content: t('session.screen.continueInChat')
            })
              .onClick(() => this.onContinueInChat())
          }
          MenuItem({
            symbolStartIcon: new SymbolGlyphModifier(
              this.terminalMode === 'desktop' ? $r('sys.symbol.phone') : $r('sys.symbol.desktop')
            ),
            content: this.terminalMode === 'desktop'
              ? t('session.screen.switchToPhone')
              : t('session.screen.switchToDesktop')
          })
            .onClick(() => this.onToggleDisplayMode())
          MenuItem({
            symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.square_and_pencil')),
            content: t('session.screen.rename')
          })
            .onClick(() => this.onRename())
          MenuItem({
            symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.eraser_line')),
            content: t('session.screen.clearTerminal')
          })
            .onClick(() => this.onClearTerminal())
          if (this.workerKept) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier(AppIcons.AUTOMATIONS),
              content: t('session.screen.allowAutoClose')
            })
              .onClick(() => this.onAllowWorkerAutoClose())
          }
        }
      } else if (this.hasProviderId && (this.canContinueInTerminal || this.canRenameChatSession)) {
        MenuItemGroup() {
          if (this.canContinueInTerminal) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier(AppIcons.TUI),
              content: t('session.screen.continueInTui')
            })
              .onClick(() => this.onContinueInTerminal())
          }
          if (this.canRenameChatSession) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.square_and_pencil')),
              content: t('session.screen.rename')
            })
              .onClick(() => this.onRename())
          }
        }
      }

      if (
        (this.workspaceMenuAllowed && this.supportsAiVault) ||
        this.workspaceMenuAllowed ||
        this.hasMultipleTerminalOrSplit ||
        (this.isCompactPane() && !this.activeBot)
      ) {
        MenuItemGroup() {
          if ((this.workspaceMenuAllowed && this.supportsAiVault) || (this.isCompactPane() && !this.activeBot)) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier(AppIcons.HISTORY),
              content: t('session.screen.agentHistory')
            })
              .onClick(() => this.onOpenHistory())
          }
          if (this.isCompactPane() && !this.activeBot) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier(AppIcons.FILES),
              content: t('session.screen.files')
            })
              .onClick(() => this.onOpenFiles())
          }
          if (this.canOpenSourceControl && !this.activeBot) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.arrow_triangle_merge')),
              content: t('sourceControl.harmony.title')
            })
              .onClick(() => this.onOpenSourceControl())
          }
          if (this.workspaceMenuAllowed) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier(AppIcons.QUICK_COMMANDS),
              content: t('session.screen.quickCommands')
            })
              .onClick(() => this.onOpenQuickCommands())
          }
          if (this.hasMultipleTerminalOrSplit) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.rectangle_split_3x1')),
              content: t('session.screen.terminalLayout')
            })
              .onClick(() => this.onOpenLayout())
          }
        }
      }

      if (this.chatMode) {
        MenuItemGroup() {
          if (this.canStop) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier(AppIcons.VOICE_STOP)
                .fontColor([$r('app.color.orca_destructive')]),
              content: this.stoppingTurn ? t('chat.stopButton.stoppingState') : t('session.screen.stopTurn')
            })
              .contentFontColor($r('app.color.orca_destructive'))
              .enabled(!this.stoppingTurn)
              .onClick(() => {
                if (!this.stoppingTurn) {
                  this.onStopTurn();
                }
              })
          }
          MenuItem({
            symbolStartIcon: new SymbolGlyphModifier(
              this.alwaysShowFullMessages ? $r('sys.symbol.checkmark_circle_fill') : AppIcons.PLAN
            ).fontColor([
              this.alwaysShowFullMessages ? appAccent.accent : $r('app.color.orca_foreground')
            ]),
            content: t('session.screen.alwaysShowFullMessages')
          })
            .onClick(() => this.onToggleAlwaysShowFullMessages())
        }
      }

      if (this.canCloseCurrentTab) {
        MenuItemGroup() {
          MenuItem({
            symbolStartIcon: new SymbolGlyphModifier(AppIcons.CLOSE)
              .fontColor([$r('app.color.orca_destructive')]),
            content: t('session.screen.closeTab')
          })
            .contentFontColor($r('app.color.orca_destructive'))
            .onClick(() => this.onCloseCurrentTab())
          if (this.hasOtherClosableTabs) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.xmark_circle'))
                .fontColor([$r('app.color.orca_destructive')]),
              content: t('session.screen.closeOtherTabs')
            })
              .contentFontColor($r('app.color.orca_destructive'))
              .onClick(() => this.onCloseOtherTabs())
          }
        }
      }
    }
    .enabled(this.menuEnabled)
  }

  @Builder
  private botSecondaryMenu() {
    Menu() {
      if (this.canStop) {
        MenuItemGroup() {
          MenuItem({
            symbolStartIcon: new SymbolGlyphModifier(AppIcons.VOICE_STOP)
              .fontColor([$r('app.color.orca_destructive')]),
            content: this.stoppingTurn ? t('chat.stopButton.stoppingState') : t('session.screen.stopTurn')
          })
            .contentFontColor($r('app.color.orca_destructive'))
            .enabled(!this.stoppingTurn)
            .onClick(() => {
              if (!this.stoppingTurn) {
                this.onStopTurn();
              }
            })
        }
      }
      MenuItemGroup() {
        if (this.canRenameChatSession) {
          MenuItem({
            symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.square_and_pencil')),
            content: t('session.screen.rename')
          })
            .onClick(() => this.onRename())
        }
        if (this.isCompactPane()) {
          if (this.botPendingCount === 0) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier(AppIcons.ITEMS),
              content: t('session.screen.botItems')
            })
              .onClick(() => this.onOpenBotItems())
          }
          MenuItem({
            symbolStartIcon: new SymbolGlyphModifier(AppIcons.HISTORY),
            content: t('session.screen.chatsHistory')
          })
            .onClick(() => this.onOpenBotChats())
          MenuItem({
            symbolStartIcon: new SymbolGlyphModifier(AppIcons.FILES),
            content: t('session.screen.files')
          })
            .onClick(() => this.onOpenBotFiles())
          MenuItem({
            symbolStartIcon: new SymbolGlyphModifier(AppIcons.AUTOMATIONS),
            content: t('session.screen.automations')
          })
            .onClick(() => this.onOpenBotAutomations())
        }
      }
      if (this.chatMode) {
        MenuItemGroup() {
          MenuItem({
            symbolStartIcon: new SymbolGlyphModifier(
              this.alwaysShowFullMessages ? $r('sys.symbol.checkmark_circle_fill') : AppIcons.PLAN
            ).fontColor([
              this.alwaysShowFullMessages ? appAccent.accent : $r('app.color.orca_foreground')
            ]),
            content: t('session.screen.alwaysShowFullMessages')
          })
            .onClick(() => this.onToggleAlwaysShowFullMessages())
        }
      }
    }
  }

  private surfaceTargetsTerminal(): boolean {
    return this.hasPairedTab ? !this.isTerminalSession : this.canContinueInTerminal || this.chatMode;
  }

  private surfaceButtonText(): string {
    if (this.hasPairedTab) {
      return this.isTerminalSession ? t('session.screen.originalChat') : t('session.screen.tuiBranch');
    }
    return this.canContinueInTerminal ? t('session.screen.continueInTui') :
      (this.surfaceTargetsTerminal() ? 'TUI' : t('terminal.hub.chat'));
  }

  private surfaceLabel(): string {
    if (this.hasPairedTab) {
      return this.surfaceButtonText();
    }
    if (!this.hasPairedTab && this.canContinueInTerminal) {
      return t('session.screen.continueInTui');
    }
    return this.surfaceTargetsTerminal() ? t('session.screen.switchToTui') : t('session.screen.switchToChat');
  }

  private isCompactPane(): boolean {
    return this.paneCompact || this.breakpoint === 'sm';
  }

  private resetTitleSwipeOffset(): void {
    try {
      this.getUIContext().animateTo({ curve: SPRING_SNAPPY }, () => {
        this.titleSwipeOffsetX = 0;
      });
    } catch {
      this.titleSwipeOffsetX = 0;
    }
  }

  build() {
    Row({ space: this.isCompactPane() ? AppSpacing.XS : AppSpacing.SM }) {
      if (this.showSidebarToggle) {
        AppIconButton({
          symbol: this.sidebarCollapsed
            ? $r('sys.symbol.arrow_down_right_and_arrow_up_left')
            : $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
          iconSize: AppIconSize.XL,
          buttonSize: this.isCompactPane() ? 36 : 40,
          glass: true,
          a11yLabel: this.sidebarCollapsed
            ? t('session.screen.restoreSplitView')
            : t('home.sidebar.closeSidebar'),
          onTap: () => {
            this.onCloseHub();
            this.onToggleSidebar();
          }
        })
          .transition(CONTROL_SWAP_TRANSITION)
      }

      AppIconButton({
        symbol: $r('sys.symbol.chevron_backward'),
        iconSize: AppIconSize.XL,
        buttonSize: this.isCompactPane() ? 36 : 40,
        glass: false,
        bounceTrigger: this.backBounceTrigger,
        a11yLabel: t('session.screen.back'),
        onTap: () => {
          this.onCloseHub();
          this.backBounceTrigger++;
          this.onBackTap();
        }
      })

      if (this.activeBot) {
        BotAvatarView({
          avatarUri: this.activeBot.avatarUri ?? '',
          mascot: this.activeBot.mascot ?? '',
          avatarColor: this.activeBot.avatarColor ?? '',
          avatarText: this.activeBot.avatarText ?? '',
          avatarSize: 28
        })
      } else if (this.agentId && resolveAgentIcon(this.agentId) !== undefined) {
        AgentBrandIcon({
          agentId: this.agentId,
          iconSize: AppIconSize.LG,
          iconRadius: 4
        })
      }

      Column({ space: 1 }) {
        Text(this.title || t('session.screen.terminal'))
          .fontSize($r('app.float.orca_rowtitle_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (!getWindowMetrics().windowHeightCompact) {
          Row({ space: 5 }) {
            if (this.hostDisconnected) {
              SymbolGlyph(
                this.hostReconnecting
                  ? $r('sys.symbol.arrow_clockwise')
                  : $r('sys.symbol.exclamationmark_triangle_fill')
              )
                .fontSize(AppIconSize.XS)
                .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                .fontColor([
                  this.hostAuthFailed
                    ? $r('app.color.orca_destructive')
                    : $r('app.color.orca_question')
                ])
            } else if (this.liveState === 'working' || this.liveState === 'monitoring' || this.liveState === 'needs_you') {
              AppActivityGlyph({
                state: this.liveState,
                glyphSize: 11
              })
            }
            Text(this.hostDisconnected && this.hostStatusText ? this.hostStatusText : this.subtitle)
              .fontSize($r('app.float.orca_badge_size'))
              .fontColor(
                this.hostDisconnected
                  ? (this.hostAuthFailed ? $r('app.color.orca_destructive') : $r('app.color.orca_question'))
                  : $r('app.color.orca_muted')
              )
              .maxLines(1)
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(HorizontalAlign.Start)
      .translate({ x: this.titleSwipeOffsetX })
      .onTouch(() => {
        this.onCloseHub();
      })
      .gesture(
        PanGesture({ direction: PanDirection.Horizontal, distance: 40 })
          .onActionUpdate((event: GestureEvent) => {
            if (this.tabCount <= 1) {
              this.titleSwipeOffsetX = Math.max(-10, Math.min(10, event.offsetX * 0.2));
              return;
            }
            this.titleSwipeOffsetX = Math.max(-28, Math.min(28, event.offsetX * 0.35));
          })
          .onActionEnd((event: GestureEvent) => {
            const offsetX = event.offsetX;
            this.resetTitleSwipeOffset();
            if (this.tabCount <= 1 || Math.abs(offsetX) < 40) {
              return;
            }
            this.onSwipeTab(offsetX > 0 ? -1 : 1);
          })
          .onActionCancel(() => {
            this.resetTitleSwipeOffset();
          })
      )
      .bindMenu(this.sessionMenu())

      if (this.activeBot) {
        if (!this.isCompactPane() || this.botPendingCount > 0) {
          AppBadgeIconButton({
            symbol: AppIcons.ITEMS,
            badgeCount: this.botPendingCount,
            badgeTone: 'question',
            iconSize: AppIconSize.LG,
            buttonSize: this.isCompactPane() ? 36 : 40,
            glass: false,
            iconColor: $r('app.color.orca_button_secondary_fg'),
            a11yLabel: t('session.screen.botItems'),
            onTap: () => this.onOpenBotItems()
          })
        }

        if (!this.isCompactPane()) {
          AppIconButton({
            symbol: AppIcons.HISTORY,
            iconSize: AppIconSize.LG,
            buttonSize: 40,
            glass: false,
            a11yLabel: t('session.screen.chatsHistory'),
            onTap: () => this.onOpenBotChats()
          })

          AppIconButton({
            symbol: AppIcons.FILES,
            iconSize: AppIconSize.LG,
            buttonSize: 40,
            glass: false,
            a11yLabel: t('session.screen.files'),
            onTap: () => this.onOpenBotFiles()
          })

          AppIconButton({
            symbol: AppIcons.AUTOMATIONS,
            iconSize: AppIconSize.LG,
            buttonSize: 40,
            glass: false,
            a11yLabel: t('session.screen.automations'),
            onTap: () => this.onOpenBotAutomations()
          })
        }

        if (this.isCompactPane() || this.canRenameChatSession || this.canStop || this.chatMode) {
          Button({ type: ButtonType.Circle }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.ellipsis_circle'))
                .fontSize(AppIconSize.LG)
                .fontColor([$r('app.color.orca_foreground')])
            }
            .width('100%')
            .height('100%')
          }
          .width(this.isCompactPane() ? 36 : 40)
          .height(this.isCompactPane() ? 36 : 40)
          .padding(0)
          .responseRegion({ x: -4, y: -4, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
          .accessibilityText(t('session.screen.botTools'))
          .backgroundColor(Color.Transparent)
          .stateEffect(false)
          .stateStyles({
            normal: { .backgroundColor(Color.Transparent) },
            pressed: { .backgroundColor($r('app.color.orca_pressed')) }
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onTouch(() => this.onCloseHub())
          .bindMenu(this.botSecondaryMenu())
        }
      } else {
        if (this.hasPairedTab || this.canContinueInTerminal ||
          (this.isTerminalSession && this.chatAction === 'toggle' && this.hasProviderId)) {
          if (!this.isCompactPane()) {
            Button({ type: ButtonType.Capsule }) {
              Row({ space: 5 }) {
                SymbolGlyph(this.surfaceTargetsTerminal() ? AppIcons.TUI : AppIcons.CHAT)
                  .fontSize(AppIconSize.MD)
                  .fontColor([$r('app.color.orca_button_secondary_fg')])
                Text(this.surfaceButtonText())
                  .fontSize($r('app.float.orca_buttoncompact_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_button_secondary_fg'))
                  .maxLines(1)
                  .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              }
              .alignItems(VerticalAlign.Center)
              .justifyContent(FlexAlign.Center)
            }
            .height(40)
            .padding({ left: 10, right: 10 })
            .responseRegion({ x: -2, y: -2, width: '106%', height: AppTouch.ICON_BUTTON })
            .backgroundColor($r('app.color.orca_button_secondary_bg'))
            .border({ width: 0.5, color: $r('app.color.orca_border') })
            .enabled(this.menuEnabled)
            .opacity(this.menuEnabled ? 1 : 0.45)
            .stateEffect(false)
            .stateStyles({
              normal: { .backgroundColor($r('app.color.orca_button_secondary_bg')) },
              pressed: { .backgroundColor($r('app.color.orca_pressed')) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .hoverEffect(HoverEffect.Scale)
            .accessibilityText(this.surfaceLabel())
            .onClick(() => {
              this.onCloseHub();
              this.onSwitchSurface();
            })
          } else {
            AppIconButton({
              symbol: this.surfaceTargetsTerminal() ? AppIcons.TUI : AppIcons.CHAT,
              iconSize: AppIconSize.LG,
              buttonSize: 36,
              glass: false,
              isEnabled: this.menuEnabled,
              a11yLabel: this.surfaceLabel(),
              onTap: () => {
                this.onCloseHub();
                this.onSwitchSurface();
              }
            })
          }
        }

        if (this.showSessionMenu || this.isCompactPane()) {
          Button({ type: ButtonType.Circle }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.ellipsis_circle'))
                .fontSize(AppIconSize.LG)
                .fontColor([$r('app.color.orca_foreground')])
            }
            .width('100%')
            .height('100%')
          }
          .width(this.isCompactPane() ? 36 : 40)
          .height(this.isCompactPane() ? 36 : 40)
          .padding(0)
          .responseRegion({ x: -4, y: -4, width: AppTouch.ICON_BUTTON, height: AppTouch.ICON_BUTTON })
          .accessibilityText(t('common.more'))
          .backgroundColor(Color.Transparent)
          .stateEffect(false)
          .stateStyles({
            normal: { .backgroundColor(Color.Transparent) },
            pressed: { .backgroundColor($r('app.color.orca_pressed')) }
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onTouch(() => this.onCloseHub())
          .bindMenu(this.sessionMenu())
        }

        if (!this.isCompactPane()) {
          AppIconButton({
            symbol: AppIcons.HISTORY,
            iconSize: AppIconSize.LG,
            buttonSize: 40,
            glass: false,
            a11yLabel: t('session.screen.agentHistory'),
            onTap: () => {
              this.onCloseHub();
              this.onOpenHistory();
            }
          })

          AppIconButton({
            symbol: AppIcons.FILES,
            iconSize: AppIconSize.LG,
            buttonSize: 40,
            glass: false,
            a11yLabel: t('session.screen.files'),
            onTap: () => this.onOpenFiles()
          })

          if (this.canOpenSourceControl && !this.activeBot) {
            AppIconButton({
              symbol: $r('sys.symbol.arrow_triangle_merge'),
              iconSize: AppIconSize.LG,
              buttonSize: 40,
              glass: false,
              a11yLabel: t('sourceControl.harmony.title'),
              onTap: () => this.onOpenSourceControl()
            })
          }
        }
      }

      if (this.hasHost) {
        Button({ type: ButtonType.Capsule }) {
          Row({ space: this.isCompactPane() ? 4 : 5 }) {
            SymbolGlyph(AppIcons.TABS)
              .fontSize(AppIconSize.MD)
              .fontColor([$r('app.color.orca_button_secondary_fg')])
            Text(String(this.tabCount))
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.orca_button_secondary_fg'))
          }
          .alignItems(VerticalAlign.Center)
          .justifyContent(FlexAlign.Center)
        }
        .constraintSize({ minWidth: this.isCompactPane() ? 42 : 52 })
        .height(this.isCompactPane() ? 36 : 40)
        .padding({ left: this.isCompactPane() ? 7 : 10, right: this.isCompactPane() ? 7 : 10 })
        .responseRegion({ x: -2, y: -4, width: '108%', height: AppTouch.ICON_BUTTON })
        .backgroundColor($r('app.color.orca_button_secondary_bg'))
        .border({ width: 0.5, color: $r('app.color.orca_border') })
        .stateEffect(false)
        .stateStyles({
          normal: { .backgroundColor($r('app.color.orca_button_secondary_bg')) },
          pressed: { .backgroundColor($r('app.color.orca_pressed')) }
        })
        .accessibilityText(t('session.screen.tabsAndWorkspaces'))
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .hoverEffect(HoverEffect.Scale)
        .onClick(() => this.onToggleHub())
      }
    }
    .width('100%')
    .height((getWindowMetrics().windowHeightCompact ? 46 : 56) + getWindowMetrics().statusBarHeightVp)
    .padding({
      left: AppSpacing.SM + getWindowMetrics().cutoutLeftVp,
      right: AppSpacing.SM + getWindowMetrics().cutoutRightVp,
      top: getWindowMetrics().statusBarHeightVp
    })
    .backgroundColor(this.chatMode ? $r('app.color.orca_chat_canvas') : $r('app.color.orca_background'))
    .border({ width: { bottom: 0.5 }, color: $r('app.color.orca_separator') })
  }
}
