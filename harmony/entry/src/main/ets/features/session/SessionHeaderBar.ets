import { SymbolGlyphModifier } from '@kit.ArkUI';
import { t } from '../../i18n/harmony-i18n';
import { resolveAgentIcon } from '../../mobile/agent-icons';
import { HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { OrcaIcons } from '../../ui/OrcaIcons';
import { OrcaBadgeIconButton, OrcaIconButton } from '../../ui/OrcaPrimitives';
import { OrcaActivityGlyph, OrcaLiveState } from '../../ui/OrcaStatusIndicator';
import { OrcaIconSize, OrcaSpacing, OrcaTypography } from '../../ui/OrcaTheme';
import { BotAvatarView } from '../../ui/StatusViews';

@Component
export struct SessionHeaderBar {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop liveState: OrcaLiveState = 'idle';
  @Prop chatMode: boolean = false;
  @Prop activeBot: HomeRow | null = null;
  @Prop agentId: string = '';
  @Prop breakpoint: BreakpointType = 'sm';
  @Prop botPendingCount: number = 0;
  @Prop hasHost: boolean = false;
  @Prop tabCount: number = 0;

  @Prop showSessionMenu: boolean = false;
  @Prop isTerminalSession: boolean = false;
  @Prop hasProviderId: boolean = false;
  @Prop chatAction: string = '';
  @Prop terminalMode: string = 'auto';
  @Prop workerKept: boolean = false;
  @Prop canContinueInTerminal: boolean = false;
  @Prop canRenameChatSession: boolean = false;
  @Prop workspaceMenuAllowed: boolean = false;
  @Prop supportsAiVault: boolean = false;
  @Prop hasMultipleTerminalOrSplit: boolean = false;
  @Prop canCloseCurrentTab: boolean = false;
  @Prop hasOtherClosableTabs: boolean = false;
  @Prop menuEnabled: boolean = true;

  @StorageProp('statusBarHeightVp') private statusBarHeightVp: number = 0;
  @StorageProp('windowHeightCompact') private heightCompact: boolean = false;
  @State private backBounceTrigger: number = 0;

  onBackTap: () => void = () => {};
  onCloseHub: () => void = () => {};
  onOpenBotItems: () => void = () => {};
  onOpenBotChats: () => void = () => {};
  onOpenBotFiles: () => void = () => {};
  onOpenBotAutomations: () => void = () => {};
  onOpenHistory: () => void = () => {};
  onOpenFiles: () => void = () => {};
  onToggleHub: () => void = () => {};

  onToggleChatMode: () => void = () => {};
  onContinueInChat: () => void = () => {};
  onContinueInTerminal: () => void = () => {};
  onToggleDisplayMode: () => void = () => {};
  onRename: () => void = () => {};
  onClearTerminal: () => void = () => {};
  onAllowWorkerAutoClose: () => void = () => {};
  onOpenQuickCommands: () => void = () => {};
  onOpenLayout: () => void = () => {};
  onCloseCurrentTab: () => void = () => {};
  onCloseOtherTabs: () => void = () => {};

  @Builder
  private sessionMenu() {
    Menu() {
      if (this.isTerminalSession) {
        MenuItemGroup() {
          if (this.chatAction === 'toggle' && this.hasProviderId) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier(this.chatMode ? OrcaIcons.TUI : OrcaIcons.CHAT),
              content: this.chatMode ? t('session.screen.switchToTui') : t('session.screen.switchToChat')
            })
              .onClick(() => this.onToggleChatMode())
          }
          if (this.chatAction === 'continue') {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier(OrcaIcons.CHAT),
              content: t('session.screen.continueInChat')
            })
              .onClick(() => this.onContinueInChat())
          }
          MenuItem({
            startIcon: this.terminalMode === 'desktop' ? $r('app.media.orca_phone') : $r('app.media.orca_desktop'),
            content: this.terminalMode === 'desktop'
              ? t('session.screen.switchToPhone')
              : t('session.screen.switchToDesktop')
          })
            .onClick(() => this.onToggleDisplayMode())
          MenuItem({
            startIcon: $r('app.media.orca_rename'),
            content: t('session.screen.rename')
          })
            .onClick(() => this.onRename())
          MenuItem({
            startIcon: $r('app.media.orca_erase'),
            content: t('session.screen.clearTerminal')
          })
            .onClick(() => this.onClearTerminal())
          if (this.workerKept) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier(OrcaIcons.AUTOMATIONS),
              content: t('session.screen.allowAutoClose')
            })
              .onClick(() => this.onAllowWorkerAutoClose())
          }
        }
      } else if (this.hasProviderId && (this.canContinueInTerminal || this.canRenameChatSession)) {
        MenuItemGroup() {
          if (this.canContinueInTerminal) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier(OrcaIcons.TUI),
              content: t('session.screen.continueInTui')
            })
              .onClick(() => this.onContinueInTerminal())
          }
          if (this.canRenameChatSession) {
            MenuItem({
              startIcon: $r('app.media.orca_rename'),
              content: t('session.screen.rename')
            })
              .onClick(() => this.onRename())
          }
        }
      }

      if (
        (this.workspaceMenuAllowed && this.supportsAiVault) ||
        this.workspaceMenuAllowed ||
        this.hasMultipleTerminalOrSplit
      ) {
        MenuItemGroup() {
          if (this.workspaceMenuAllowed && this.supportsAiVault) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier(OrcaIcons.HISTORY),
              content: t('session.screen.agentHistory')
            })
              .onClick(() => this.onOpenHistory())
          }
          if (this.workspaceMenuAllowed) {
            MenuItem({
              symbolStartIcon: new SymbolGlyphModifier(OrcaIcons.QUICK_COMMANDS),
              content: t('session.screen.quickCommands')
            })
              .onClick(() => this.onOpenQuickCommands())
          }
          if (this.hasMultipleTerminalOrSplit) {
            MenuItem({
              startIcon: $r('app.media.orca_columns'),
              content: t('session.screen.terminalLayout')
            })
              .onClick(() => this.onOpenLayout())
          }
        }
      }

      if (this.canCloseCurrentTab) {
        MenuItemGroup() {
          MenuItem({
            startIcon: $r('app.media.orca_close'),
            content: t('session.screen.closeTab')
          })
            .contentFontColor($r('app.color.orca_destructive'))
            .onClick(() => this.onCloseCurrentTab())
          if (this.hasOtherClosableTabs) {
            MenuItem({
              startIcon: $r('app.media.orca_copyx'),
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
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier(OrcaIcons.HISTORY),
        content: t('session.screen.chatsHistory')
      })
        .onClick(() => this.onOpenBotChats())
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier(OrcaIcons.FILES),
        content: t('session.screen.files')
      })
        .onClick(() => this.onOpenBotFiles())
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier(OrcaIcons.AUTOMATIONS),
        content: t('session.screen.automations')
      })
        .onClick(() => this.onOpenBotAutomations())
    }
  }

  @Builder
  private agentSecondaryMenu() {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier(OrcaIcons.HISTORY),
        content: t('session.screen.agentHistory')
      })
        .onClick(() => this.onOpenHistory())
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier(OrcaIcons.FILES),
        content: t('session.screen.files')
      })
        .onClick(() => this.onOpenFiles())
    }
  }

  build() {
    Row({ space: OrcaSpacing.SM }) {
      OrcaIconButton({
        symbol: $r('sys.symbol.chevron_backward'),
        iconSize: OrcaIconSize.XL,
        buttonSize: 40,
        glass: true,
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
        Image(resolveAgentIcon(this.agentId) as Resource)
          .width(OrcaIconSize.LG)
          .height(OrcaIconSize.LG)
          .accessibilityText(this.agentId)
      }

      Column({ space: 1 }) {
        Text(this.title || t('session.screen.terminal'))
          .fontSize($r('app.float.orca_rowtitle_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (!this.heightCompact) {
          Row({ space: 5 }) {
            if (this.liveState === 'working' || this.liveState === 'monitoring' || this.liveState === 'needs_you') {
              OrcaActivityGlyph({
                state: this.liveState,
                glyphSize: 11
              })
            }
            Text(this.subtitle)
              .fontSize($r('app.float.orca_badge_size'))
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .onTouch(() => {
        this.onCloseHub();
      })
      .bindMenu(this.sessionMenu())

      if (this.activeBot) {
        OrcaBadgeIconButton({
          symbol: OrcaIcons.ITEMS,
          badgeCount: this.botPendingCount,
          badgeTone: 'question',
          iconSize: OrcaIconSize.LG,
          buttonSize: 40,
          glass: true,
          iconColor: $r('app.color.orca_button_secondary_fg'),
          a11yLabel: t('session.screen.botItems'),
          onTap: () => this.onOpenBotItems()
        })

        if (this.breakpoint !== 'sm') {
          OrcaIconButton({
            symbol: OrcaIcons.HISTORY,
            iconSize: OrcaIconSize.LG,
            buttonSize: 40,
            glass: true,
            a11yLabel: t('session.screen.chatsHistory'),
            onTap: () => this.onOpenBotChats()
          })

          OrcaIconButton({
            symbol: OrcaIcons.FILES,
            iconSize: OrcaIconSize.LG,
            buttonSize: 40,
            glass: true,
            a11yLabel: t('session.screen.files'),
            onTap: () => this.onOpenBotFiles()
          })

          OrcaIconButton({
            symbol: OrcaIcons.AUTOMATIONS,
            iconSize: OrcaIconSize.LG,
            buttonSize: 40,
            glass: true,
            a11yLabel: t('session.screen.automations'),
            onTap: () => this.onOpenBotAutomations()
          })
        } else {
          Button({ type: ButtonType.Circle }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.ellipsis_circle'))
                .fontSize(OrcaIconSize.LG)
                .fontColor([$r('app.color.orca_button_secondary_fg')])
            }
            .width('100%')
            .height('100%')
          }
          .width(40)
          .height(40)
          .padding(0)
          .accessibilityText(t('session.screen.botTools'))
          .backgroundColor($r('app.color.orca_button_secondary_bg'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })
          .stateEffect(false)
          .stateStyles({
            normal: { .backgroundColor($r('app.color.orca_button_secondary_bg')) },
            pressed: { .backgroundColor($r('app.color.orca_pressed')) }
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onTouch(() => this.onCloseHub())
          .bindMenu(this.botSecondaryMenu())
        }
      } else {
        if (this.showSessionMenu) {
          Button({ type: ButtonType.Circle }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.ellipsis_circle'))
                .fontSize(OrcaIconSize.LG)
                .fontColor([$r('app.color.orca_button_secondary_fg')])
            }
            .width('100%')
            .height('100%')
          }
          .width(40)
          .height(40)
          .padding(0)
          .accessibilityText(t('common.more'))
          .backgroundColor($r('app.color.orca_button_secondary_bg'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })
          .stateEffect(false)
          .stateStyles({
            normal: { .backgroundColor($r('app.color.orca_button_secondary_bg')) },
            pressed: { .backgroundColor($r('app.color.orca_pressed')) }
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onTouch(() => this.onCloseHub())
          .bindMenu(this.sessionMenu())
        }

        if (this.breakpoint !== 'sm') {
          OrcaIconButton({
            symbol: OrcaIcons.HISTORY,
            iconSize: OrcaIconSize.LG,
            buttonSize: 40,
            glass: true,
            a11yLabel: t('session.screen.agentHistory'),
            onTap: () => {
              this.onCloseHub();
              this.onOpenHistory();
            }
          })

          OrcaIconButton({
            symbol: OrcaIcons.FILES,
            iconSize: OrcaIconSize.LG,
            buttonSize: 40,
            glass: true,
            a11yLabel: t('session.screen.files'),
            onTap: () => this.onOpenFiles()
          })
        } else {
          Button({ type: ButtonType.Circle }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.square_grid_2x2'))
                .fontSize(OrcaIconSize.LG)
                .fontColor([$r('app.color.orca_button_secondary_fg')])
            }
            .width('100%')
            .height('100%')
          }
          .width(40)
          .height(40)
          .padding(0)
          .accessibilityText(t('session.screen.workspaceTools'))
          .backgroundColor($r('app.color.orca_button_secondary_bg'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })
          .stateEffect(false)
          .stateStyles({
            normal: { .backgroundColor($r('app.color.orca_button_secondary_bg')) },
            pressed: { .backgroundColor($r('app.color.orca_pressed')) }
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onTouch(() => this.onCloseHub())
          .bindMenu(this.agentSecondaryMenu())
        }
      }

      if (this.hasHost) {
        Button({ type: ButtonType.Capsule }) {
          Row({ space: 5 }) {
            SymbolGlyph(OrcaIcons.TABS)
              .fontSize(OrcaIconSize.MD)
              .fontColor([$r('app.color.orca_button_secondary_fg')])
            Text(String(this.tabCount))
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.orca_button_secondary_fg'))
          }
          .alignItems(VerticalAlign.Center)
          .justifyContent(FlexAlign.Center)
        }
        .constraintSize({ minWidth: 52 })
        .height(40)
        .padding({ left: 10, right: 10 })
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
    .height((this.heightCompact ? 46 : 56) + this.statusBarHeightVp)
    .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM, top: this.statusBarHeightVp })
    .backgroundColor(this.chatMode ? $r('app.color.orca_chat_canvas') : $r('app.color.orca_background'))
    .border({ width: { bottom: 0.5 }, color: $r('app.color.orca_separator') })
  }
}
