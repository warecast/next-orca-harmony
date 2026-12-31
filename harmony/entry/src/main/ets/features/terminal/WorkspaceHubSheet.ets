import { SessionTab, Workspace } from '../../backends/orca/services/agent-catalog-service';
import { abbreviateWorkspacePath } from '../../application/workspace-path-format';
import { I18nParams, t } from '../../i18n/harmony-i18n';
import { AGENT_ICONS } from '../../mobile/agent-icons';
import { BotChatEntry, ChatAgent, chatAgents, HomeRow } from '../../mobile/orca-mobile';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { AppIcons } from '../../ui/AppIcons';
import { SPRING_SNAPPY } from '../../ui/AppMotion';
import { AppGroupedCard, AppIconButton, AppStatusPill } from '../../ui/AppPrimitives';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { StatusDot } from '../../ui/StatusViews';
import { BotAvatarView } from '../bots/BotAvatarView';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct WorkspaceHubSheet {
  @Param currentWorkspaceId: string = '';
  @Param currentSessionId: string = '';
  @Param currentProviderId: string = '';
  @Param sessions: SessionTab[] = [];
  @Param workspaces: Workspace[] = [];
  @Param hostName: string = '';

  @Param isBotSession: boolean = false;
  @Param activeBot: HomeRow | null = null;
  @Param botChats: BotChatEntry[] = [];
  @Param availableBots: HomeRow[] = [];
  @Param availableAgents: ChatAgent[] = chatAgents;
  @Param creatingTerminal: boolean = false;
  @Param embedded: boolean = false;
  @Param canOpenSourceControl: boolean = false;
  @Param finishedTabCount: number = 0;

  @Event onSelectBotChat: (chat: BotChatEntry) => void = () => {};
  @Event onNewBotChat: () => void = () => {};
  @Param onNewBotHomeChat: (() => void) | undefined = undefined;
  @Event onNewBotSideChat: (botId: string) => void = () => {};
  @Event onNewAgentChat: (agentId?: string) => void = () => {};
  @Event onNewTerminal: () => void = () => {};
  @Event onNewBrowser: () => void = () => {};
  @Event onNewMarkdownNote: () => void = () => {};
  @Event onSelectSession: (tab: SessionTab) => void = () => {};
  @Param onCloseSession: ((tab: SessionTab) => void) | undefined = undefined;
  @Param onCloseBotChat: ((chat: BotChatEntry) => void) | undefined = undefined;
  @Event onClose: () => void = () => {};
  @Event onHapticTap: () => void = () => {};
  @Event onOpenFiles: () => void = () => {};
  @Event onOpenSourceControl: () => void = () => {};
  @Event onCloseFinishedTabs: () => void = () => {};
  @Event onSelectWorkspace: (ws: Workspace) => void = () => {};

  @Local private newTabExpanded: boolean = false;
  @Local private botPickerExpanded: boolean = false;
  @Local private newTabBounceTrigger: number = 0;

  private currentWorkspace(): Workspace | undefined {
    return this.workspaces.find((ws: Workspace) => ws.id === this.currentWorkspaceId);
  }

  private workspaceBranch(ws: Workspace | undefined): string {
    if (!ws) {
      return '';
    }
    const branch = ws.raw['branch'];
    if (typeof branch === 'string' && (branch as string).trim().length > 0) {
      return (branch as string).trim();
    }
    const gitBranch = ws.raw['gitBranch'];
    if (typeof gitBranch === 'string' && (gitBranch as string).trim().length > 0) {
      return (gitBranch as string).trim();
    }
    return ws.repo || '';
  }

  private openSessions(): SessionTab[] {
    return this.sessions.filter((tab: SessionTab) => {
      if (tab.raw['closed'] === true || tab.raw['isClosed'] === true) {
        return false;
      }
      if (tab.status === 'closed' || tab.status === 'archived') {
        return false;
      }
      return true;
    });
  }

  private botTabEntries(): BotChatEntry[] {
    const result: BotChatEntry[] = [];
    const seenIds: string[] = [];
    const openTabs = this.openSessions();
    const openSessionIds: string[] = [];
    for (const tab of openTabs) {
      const sid = tab.providerId || tab.id;
      if (sid && !openSessionIds.includes(sid)) {
        openSessionIds.push(sid);
      }
    }
    for (const chat of this.botChats) {
      if (chat.closed && !this.isBotChatActive(chat)) {
        continue;
      }
      if (openSessionIds.length > 0 && !openSessionIds.includes(chat.id) && !this.isBotChatActive(chat) && !chat.home) {
        continue;
      }
      if (chat.id && !seenIds.includes(chat.id)) {
        seenIds.push(chat.id);
        result.push(chat);
      }
    }
    for (const tab of openTabs) {
      const sid = tab.providerId || tab.id;
      if (sid && !seenIds.includes(sid)) {
        seenIds.push(sid);
        result.push({
          id: sid,
          title: tab.title || t('terminal.hub.chat'),
          lastActivityAt: Date.now(),
          age: '',
          lastAsked: '',
          lastSaid: '',
          home: sid === this.activeBot?.botSession,
          closed: false
        });
      }
    }
    if (result.length === 0 && this.currentProviderId) {
      result.push({
        id: this.currentProviderId,
        title: this.activeBot?.title || t('terminal.hub.homeChat'),
        lastActivityAt: Date.now(),
        age: '',
        lastAsked: '',
        lastSaid: '',
        home: true,
        closed: false
      });
    }
    return result;
  }

  private isBotChatActive(chat: BotChatEntry): boolean {
    if (this.currentProviderId && chat.id === this.currentProviderId) {
      return true;
    }
    if (this.currentSessionId && chat.id === this.currentSessionId) {
      return true;
    }
    return false;
  }

  private sessionModeLabel(tab: SessionTab): string {
    if (tab.agent && tab.terminal) {
      return 'TUI';
    }
    if (tab.providerId && !tab.terminal) {
      return t('home.createSession.modeChat');
    }
    return '';
  }

  private sessionFallbackTitle(tab: SessionTab): string {
    if (tab.agent && tab.terminal) {
      return 'TUI';
    }
    if (tab.providerId && !tab.terminal) {
      return t('home.createSession.modeChat');
    }
    return t('terminal.hub.terminal');
  }

  private selectableAgents(): ChatAgent[] {
    return this.availableAgents.length > 0 ? this.availableAgents : chatAgents;
  }

  private selectableBots(): HomeRow[] {
    if (this.availableBots.length > 0) {
      return this.availableBots;
    }
    if (this.activeBot) {
      return [this.activeBot];
    }
    return [];
  }

  private sideChatsTitle(): string {
    const params: I18nParams = {};
    params['name'] = this.activeBot?.title || 'Bot';
    return t('terminal.hub.sideChatsWith', params);
  }

  private triggerBotHomeChat(): void {
    this.onHapticTap();
    if (this.onNewBotHomeChat) {
      this.onNewBotHomeChat();
    } else {
      this.onNewBotChat();
    }
  }

  private toggleNewTabPicker(): void {
    this.onHapticTap();
    this.newTabBounceTrigger++;
    this.getUIContext().animateTo({ curve: SPRING_SNAPPY }, () => {
      this.newTabExpanded = !this.newTabExpanded;
      if (!this.newTabExpanded) {
        this.botPickerExpanded = false;
      }
    });
  }

  @Builder
  private newTabActionRow(
    label: string,
    symbol: Resource,
    disabled: boolean,
    trailingChevron: boolean,
    onTap: () => void
  ) {
    Row({ space: AppSpacing.MD }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(symbol)
          .fontSize(AppIconSize.MD)
          .fontColor([appAccent.accent])
      }
      .width(30)
      .height(30)
      .borderRadius(8)
      .backgroundColor($r('app.color.orca_composer_control'))

      Text(label)
        .fontSize($r('app.float.orca_rowtitle_size'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.orca_foreground'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      if (trailingChevron) {
        SymbolGlyph(this.botPickerExpanded ? AppIcons.CHEVRON_DOWN : AppIcons.CHEVRON_RIGHT)
          .fontSize(AppIconSize.SM)
          .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
          .fontColor([$r('app.color.orca_muted')])
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 50 })
    .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
    .alignItems(VerticalAlign.Center)
    .enabled(!disabled)
    .opacity(disabled ? 0.45 : 1)
    .stateStyles({
      normal: { .backgroundColor(Color.Transparent) },
      pressed: { .backgroundColor($r('app.color.orca_pressed')) }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityGroup(true)
    .onClick(() => {
      if (disabled) {
        return;
      }
      this.onHapticTap();
      onTap();
    })
  }

  @Builder
  private newTabToggleButton() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 4 }) {
        SymbolGlyph(this.newTabExpanded ? AppIcons.CLOSE : $r('sys.symbol.plus'))
          .fontSize(AppIconSize.XS)
          .fontColor([
            this.newTabExpanded
              ? $r('app.color.orca_foreground')
              : $r('app.color.orca_button_primary_fg')
          ])
          .symbolEffect(
            new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP),
            this.newTabBounceTrigger
          )
        Text(this.newTabExpanded ? t('terminal.hub.closePicker') : t('terminal.hub.newTab'))
          .fontSize($r('app.float.orca_meta_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor(
            this.newTabExpanded
              ? $r('app.color.orca_foreground')
              : $r('app.color.orca_button_primary_fg')
          )
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
      }
      .alignItems(VerticalAlign.Center)
    }
    .height(34)
    .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
    .responseRegion({ x: 0, y: -5, width: '100%', height: AppTouch.ICON_BUTTON })
    .backgroundColor(
      this.newTabExpanded
        ? $r('app.color.orca_composer_control')
        : appAccent.primaryBg
    )
    .border(this.newTabExpanded ? { width: 0.5, color: $r('app.color.orca_border') } : { width: 0 })
    .stateEffect(false)
    .stateStyles({
      normal: { .opacity(1) },
      pressed: { .opacity(0.85) }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .hoverEffect(HoverEffect.Scale)
    .onClick(() => this.toggleNewTabPicker())
  }

  @Builder
  private agentNewTabLauncher() {
    AppGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
      // Agent picker chips
      Column({ space: AppSpacing.SM }) {
        Text(t('terminal.hub.chooseAgent'))
          .fontSize($r('app.float.orca_meta_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_muted'))
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)

        Scroll() {
          Row({ space: AppSpacing.SM }) {
            ForEach(this.selectableAgents(), (agent: ChatAgent) => {
              Button({ type: ButtonType.Capsule }) {
                Row({ space: AppSpacing.XSM }) {
                  if (AGENT_ICONS[agent.id]) {
                    Image(AGENT_ICONS[agent.id])
                      .width(AppIconSize.MD)
                      .height(AppIconSize.MD)
                      .borderRadius(AppRadius.MARK)
                  }
                  Text(agent.label)
                    .fontSize($r('app.float.orca_rowsubtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                }
                .alignItems(VerticalAlign.Center)
              }
              .height(38)
              .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
              .backgroundColor($r('app.color.orca_composer_control'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .hoverEffect(HoverEffect.Scale)
              .onClick(() => {
                this.onHapticTap();
                this.newTabExpanded = false;
                this.onNewAgentChat(agent.id);
              })
            }, (agent: ChatAgent) => `new-agent-${agent.id}`)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .fadingEdge(true)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .width('100%')
      }
      .width('100%')
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.MD, bottom: AppSpacing.MD })
      .alignItems(HorizontalAlign.Start)

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)
        .margin({ left: 54 })

      this.newTabActionRow(
        t('terminal.hub.terminal'),
        AppIcons.TERMINAL,
        this.creatingTerminal,
        false,
        () => {
          this.newTabExpanded = false;
          this.onNewTerminal();
        }
      )

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)
        .margin({ left: 54 })

      this.newTabActionRow(
        t('terminal.hub.browser'),
        AppIcons.BROWSER,
        false,
        false,
        () => {
          this.newTabExpanded = false;
          this.onNewBrowser();
        }
      )

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)
        .margin({ left: 54 })

      this.newTabActionRow(
        t('terminal.hub.mdNote'),
        AppIcons.MD_NOTE,
        false,
        false,
        () => {
          this.newTabExpanded = false;
          this.onNewMarkdownNote();
        }
      )
    }
  }

  @Builder
  private botNewTabLauncher() {
    AppGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
      // Home Chat: starts fresh while keeping soul & memory
      Row({ space: AppSpacing.MD }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(AppIcons.CHAT)
            .fontSize(AppIconSize.MD)
            .fontColor([appAccent.accent])
        }
        .width(30)
        .height(30)
        .borderRadius(8)
        .backgroundColor($r('app.color.orca_composer_control'))

        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text(t('terminal.hub.newHomeChat'))
              .fontSize($r('app.float.orca_footnote_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .flexShrink(1)
              .constraintSize({ minWidth: 0 })
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            AppStatusPill({
              label: t('terminal.hub.startsFresh'),
              tone: 'accent'
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text(t('terminal.hub.freshKeepMemory'))
            .fontSize($r('app.float.orca_badge_size'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .constraintSize({ minHeight: 56 })
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
      .alignItems(VerticalAlign.Center)
      .stateStyles({
        normal: { .backgroundColor(Color.Transparent) },
        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
      .hoverEffect(HoverEffect.Highlight)
      .accessibilityGroup(true)
      .onClick(() => {
        this.newTabExpanded = false;
        this.triggerBotHomeChat();
      })

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)
        .margin({ left: 54 })

      Column({ space: AppSpacing.SM }) {
        Text(this.sideChatsTitle())
          .fontSize($r('app.float.orca_meta_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_muted'))
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)

        Scroll() {
          Row({ space: AppSpacing.SM }) {
            ForEach(this.selectableAgents(), (agent: ChatAgent) => {
              Button({ type: ButtonType.Capsule }) {
                Row({ space: AppSpacing.XSM }) {
                  if (AGENT_ICONS[agent.id]) {
                    Image(AGENT_ICONS[agent.id])
                      .width(AppIconSize.MD)
                      .height(AppIconSize.MD)
                      .borderRadius(AppRadius.MARK)
                  }
                  Text(agent.label)
                    .fontSize($r('app.float.orca_rowsubtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                }
                .alignItems(VerticalAlign.Center)
              }
              .height(38)
              .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
              .backgroundColor($r('app.color.orca_composer_control'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .hoverEffect(HoverEffect.Scale)
              .onClick(() => {
                this.onHapticTap();
                this.newTabExpanded = false;
                this.onNewAgentChat(agent.id);
              })
            }, (agent: ChatAgent) => `bot-side-agent-${agent.id}`)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .fadingEdge(true)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .width('100%')
      }
      .width('100%')
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.MD, bottom: AppSpacing.MD })
      .alignItems(HorizontalAlign.Start)

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)
        .margin({ left: 54 })

      this.newTabActionRow(
        t('terminal.hub.terminal'),
        AppIcons.TERMINAL,
        this.creatingTerminal,
        false,
        () => {
          this.newTabExpanded = false;
          this.onNewTerminal();
        }
      )

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)
        .margin({ left: 54 })

      this.newTabActionRow(
        t('terminal.hub.browser'),
        AppIcons.BROWSER,
        false,
        false,
        () => {
          this.newTabExpanded = false;
          this.onNewBrowser();
        }
      )

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)
        .margin({ left: 54 })

      this.newTabActionRow(
        t('terminal.hub.mdNote'),
        AppIcons.MD_NOTE,
        false,
        false,
        () => {
          this.newTabExpanded = false;
          this.onNewMarkdownNote();
        }
      )
    }
  }

  @Builder
  private botTabsSection() {
    Column({ space: AppSpacing.SM }) {
      Row({ space: AppSpacing.SM }) {
        Text(`${t('terminal.hub.openTabs')} (${this.botTabEntries().length})`)
          .fontSize($r('app.float.orca_meta_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_muted'))
          .layoutWeight(1)

        this.newTabToggleButton()
      }
      .width('100%')
      .padding({ left: AppSpacing.XS, right: AppSpacing.XXS, top: AppSpacing.XS, bottom: AppSpacing.XXS })

      if (this.newTabExpanded) {
        this.botNewTabLauncher()
      }

      AppGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
        ForEach(this.botTabEntries(), (chat: BotChatEntry, idx: number) => {
          Column() {
            if (idx > 0) {
              Divider()
                .color($r('app.color.orca_separator'))
                .strokeWidth(0.5)
                .margin({ left: 44 })
            }
            Row({ space: 10 }) {
              SymbolGlyph(AppIcons.CHAT)
                .fontSize(AppIconSize.MD)
                .fontColor([
                  this.isBotChatActive(chat) ? appAccent.accent : $r('app.color.orca_muted')
                ])

              Row({ space: AppSpacing.XSM }) {
                Text(chat.title || (chat.home ? t('terminal.hub.homeChat') : t('terminal.hub.chat')))
                  .fontSize($r('app.float.orca_footnote_size'))
                  .fontWeight(this.isBotChatActive(chat) ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.isBotChatActive(chat) ? appAccent.accent : $r('app.color.orca_foreground'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                if (chat.home) {
                  AppStatusPill({
                    label: t('terminal.hub.homeBadge'),
                    tone: 'accent'
                  })
                }
                if (chat.age) {
                  Text(chat.age)
                    .fontSize($r('app.float.orca_badge_size'))
                    .fontColor($r('app.color.orca_muted'))
                    .maxLines(1)
                    .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                }
              }
              .layoutWeight(1)
              .alignItems(VerticalAlign.Center)

              if (this.isBotChatActive(chat)) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(AppIconSize.MD)
                  .fontColor([appAccent.accent])
              }

              if (!chat.home && this.onCloseBotChat) {
                AppIconButton({
                  symbol: AppIcons.CLOSE,
                  iconSize: AppIconSize.SM,
                  buttonSize: 32,
                  iconColor: $r('app.color.orca_muted'),
                  a11yLabel: t('terminal.hub.closeTab'),
                  onTap: () => {
                    this.onHapticTap();
                    if (this.onCloseBotChat) {
                      this.onCloseBotChat(chat);
                    }
                  }
                })
              }
            }
            .width('100%')
            .constraintSize({ minHeight: 52 })
            .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
            .stateStyles({
              normal: {
                .backgroundColor(this.isBotChatActive(chat) ? appAccent.selectedBg : Color.Transparent)
              },
              pressed: {
                .backgroundColor($r('app.color.orca_pressed'))
              }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .hoverEffect(HoverEffect.Highlight)
            .accessibilityGroup(true)
            .gesture(
              LongPressGesture({ repeat: false, duration: 450 })
                .onAction(() => {
                  if (!chat.home && this.onCloseBotChat) {
                    this.onHapticTap();
                    this.onCloseBotChat(chat);
                  }
                })
            )
            .onClick(() => {
              this.onHapticTap();
              this.onSelectBotChat(chat);
            })
          }
          .width('100%')
        }, (chat: BotChatEntry) => `${chat.id}:${chat.lastActivityAt}:${chat.title}`)
      }
    }
    .width('100%')
  }

  private otherWorkspaces(): Workspace[] {
    return this.workspaces
      .filter((ws: Workspace) => ws.id !== this.currentWorkspaceId)
      .slice(0, 12);
  }

  private closeFinishedTabsLabel(): string {
    const params: I18nParams = {};
    params['count'] = this.finishedTabCount;
    return t('terminal.hub.closeFinishedTabs', params);
  }

  @Builder
  private workspaceQuickToolsRow() {
    Row({ space: AppSpacing.SM }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: AppSpacing.XS }) {
          SymbolGlyph(AppIcons.FILES)
            .fontSize(AppIconSize.MD)
            .fontColor([appAccent.accent])
          Text(t('session.screen.files'))
            .fontSize($r('app.float.orca_footnote_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)
        .justifyContent(FlexAlign.Center)
      }
      .layoutWeight(1)
      .height(42)
      .borderRadius(AppRadius.CONTROL)
      .backgroundColor($r('app.color.orca_sheet_group'))
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
      .onClick(() => {
        this.onHapticTap();
        this.onOpenFiles();
      })

      if (this.canOpenSourceControl) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: AppSpacing.XS }) {
            SymbolGlyph($r('sys.symbol.arrow_triangle_merge'))
              .fontSize(AppIconSize.MD)
              .fontColor([appAccent.accent])
            Text(t('sourceControl.harmony.title'))
              .fontSize($r('app.float.orca_footnote_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
          }
          .alignItems(VerticalAlign.Center)
          .justifyContent(FlexAlign.Center)
        }
        .layoutWeight(1)
        .height(42)
        .borderRadius(AppRadius.CONTROL)
        .backgroundColor($r('app.color.orca_sheet_group'))
        .border({ width: 0.5, color: $r('app.color.orca_border') })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => {
          this.onHapticTap();
          this.onOpenSourceControl();
        })
      }
    }
    .width('100%')
  }

  @Builder
  private otherWorkspacesSection() {
    Column({ space: AppSpacing.SM }) {
      Text(t('terminal.hub.otherWorkspaces'))
        .fontSize($r('app.float.orca_meta_size'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.orca_muted'))
        .padding({ left: AppSpacing.XS, top: AppSpacing.XS })

      AppGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
        ForEach(this.otherWorkspaces(), (ws: Workspace, idx: number) => {
          Column() {
            if (idx > 0) {
              Divider()
                .color($r('app.color.orca_separator'))
                .strokeWidth(0.5)
                .margin({ left: 42 })
            }
            Row({ space: AppSpacing.SM }) {
              SymbolGlyph(AppIcons.WORKSPACE)
                .fontSize(AppIconSize.MD)
                .fontColor([$r('app.color.orca_muted')])
              Column({ space: 2 }) {
                Text(ws.name)
                  .fontSize($r('app.float.orca_footnote_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_foreground'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                if (ws.path) {
                  Text(abbreviateWorkspacePath(ws.path, 30))
                    .fontSize($r('app.float.orca_badge_size'))
                    .fontColor($r('app.color.orca_muted'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (this.workspaceBranch(ws)) {
                AppStatusPill({
                  label: this.workspaceBranch(ws),
                  tone: 'muted'
                })
              }
            }
            .width('100%')
            .constraintSize({ minHeight: 48 })
            .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.XS, bottom: AppSpacing.XS })
            .alignItems(VerticalAlign.Center)
            .stateStyles({
              normal: { .backgroundColor(Color.Transparent) },
              pressed: { .backgroundColor($r('app.color.orca_pressed')) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              this.onHapticTap();
              this.onSelectWorkspace(ws);
            })
          }
          .width('100%')
        }, (ws: Workspace) => `other-ws:${ws.id}`)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private agentTabsSection() {
    Column({ space: AppSpacing.SM }) {
      if (this.currentWorkspaceId) {
        this.workspaceQuickToolsRow()
      }

      Row({ space: 6 }) {
        Text(`${t('terminal.hub.openTabs')} (${this.openSessions().length})`)
          .fontSize($r('app.float.orca_meta_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_muted'))
          .layoutWeight(1)

        if (this.currentWorkspaceId) {
          this.newTabToggleButton()
        }
      }
      .width('100%')
      .padding({ left: AppSpacing.XS, right: AppSpacing.XXS, top: AppSpacing.XS, bottom: AppSpacing.XXS })

      if (this.newTabExpanded && this.currentWorkspaceId) {
        this.agentNewTabLauncher()
      }

      if (this.openSessions().length === 0) {
        AppGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
          Row() {
            Text(t('terminal.hub.noActiveTabs'))
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontColor($r('app.color.orca_muted'))
          }
          .width('100%')
          .constraintSize({ minHeight: 52 })
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
        }
      } else {
        AppGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
          ForEach(this.openSessions(), (tab: SessionTab, idx: number) => {
            Column() {
              if (idx > 0) {
                Divider()
                  .color($r('app.color.orca_separator'))
                  .strokeWidth(0.5)
                  .margin({ left: 52 })
              }
              Row({ space: 10 }) {
                StatusDot({
                  state: tab.status || (tab.terminal ? 'active' : 'ready'),
                  dotSize: 8
                })

                if (tab.agent && AGENT_ICONS[tab.agent]) {
                  Image(AGENT_ICONS[tab.agent])
                    .width(AppIconSize.XL)
                    .height(AppIconSize.XL)
                    .borderRadius(AppRadius.MARK)
                } else {
                  SymbolGlyph(tab.terminal ? AppIcons.TUI : AppIcons.CHAT)
                    .fontSize(AppIconSize.LG)
                    .fontColor([
                      tab.id === this.currentSessionId
                        ? appAccent.accent
                        : $r('app.color.orca_muted')
                    ])
                }

                Row({ space: AppSpacing.XSM }) {
                  Text(tab.title || this.sessionFallbackTitle(tab))
                    .fontSize($r('app.float.orca_footnote_size'))
                    .fontWeight(tab.id === this.currentSessionId ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(
                      tab.id === this.currentSessionId
                        ? appAccent.accent
                        : $r('app.color.orca_foreground')
                    )
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  if (this.sessionModeLabel(tab)) {
                    AppStatusPill({
                      label: this.sessionModeLabel(tab),
                      tone: tab.terminal ? 'muted' : 'accent'
                    })
                  }
                }
                .layoutWeight(1)
                .alignItems(VerticalAlign.Center)

                if (tab.id === this.currentSessionId) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(AppIconSize.MD)
                    .fontColor([appAccent.accent])
                }

                if (this.onCloseSession) {
                  AppIconButton({
                    symbol: AppIcons.CLOSE,
                    iconSize: AppIconSize.SM,
                    buttonSize: 32,
                    iconColor: $r('app.color.orca_muted'),
                    a11yLabel: t('terminal.hub.closeTab'),
                    onTap: () => {
                      this.onHapticTap();
                      if (this.onCloseSession) {
                        this.onCloseSession(tab);
                      }
                    }
                  })
                }
              }
              .width('100%')
              .constraintSize({ minHeight: 52 })
              .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
              .stateStyles({
                normal: {
                  .backgroundColor(tab.id === this.currentSessionId ? appAccent.selectedBg : Color.Transparent)
                },
                pressed: {
                  .backgroundColor($r('app.color.orca_pressed'))
                }
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .hoverEffect(HoverEffect.Highlight)
              .accessibilityGroup(true)
              .gesture(
                LongPressGesture({ repeat: false, duration: 450 })
                  .onAction(() => {
                    if (this.onCloseSession) {
                      this.onHapticTap();
                      this.onCloseSession(tab);
                    }
                  })
              )
              .onClick(() => {
                this.onHapticTap();
                this.onSelectSession(tab);
              })
            }
            .width('100%')
          }, (tab: SessionTab) => `${tab.id}:${tab.terminal}:${tab.status}:${tab.title}`)
        }
      }

      if (this.finishedTabCount > 0) {
        AppGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
          Row({ space: AppSpacing.SM }) {
            SymbolGlyph(AppIcons.CLOSE)
              .fontSize(AppIconSize.MD)
              .fontColor([$r('app.color.orca_destructive')])
            Text(this.closeFinishedTabsLabel())
              .fontSize($r('app.float.orca_footnote_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_destructive'))
              .layoutWeight(1)
          }
          .width('100%')
          .constraintSize({ minHeight: 46 })
          .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.onHapticTap();
            this.onCloseFinishedTabs();
          })
        }
      }

      if (this.otherWorkspaces().length > 0) {
        this.otherWorkspacesSection()
      }
    }
    .width('100%')
  }

  build() {
    Column() {
      if (!this.embedded) {
        // Sheet header
        Row({ space: 10 }) {
          if (this.isBotSession && this.activeBot) {
            BotAvatarView({
              avatarUri: this.activeBot.avatarUri ?? '',
              mascot: this.activeBot.mascot ?? '',
              avatarColor: this.activeBot.avatarColor ?? '',
              avatarText: this.activeBot.avatarText ?? '',
              avatarSize: 32
            })
          }
          Column({ space: AppSpacing.XXS }) {
            Text(
              this.isBotSession
                ? (this.activeBot?.title || t('terminal.hub.botTabs'))
                : (this.currentWorkspace()?.name ?? t('terminal.hub.openTabs'))
            )
              .fontSize($r('app.float.orca_navtitle_size'))
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(
              this.isBotSession
                ? (this.hostName ? `${this.hostName} · Bot` : 'Bot')
                : (this.workspaceBranch(this.currentWorkspace())
                  ? `${this.hostName ? this.hostName + ' · ' : ''}${this.workspaceBranch(this.currentWorkspace())}`
                  : (this.hostName || t('terminal.hub.currentWorkspace')))
            )
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          AppIconButton({
            symbol: AppIcons.CLOSE,
            iconSize: AppIconSize.MD,
            buttonSize: 40,
            glass: true,
            a11yLabel: t('terminal.hub.close'),
            onTap: () => {
              this.onHapticTap();
              this.onClose();
            }
          })
        }
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 14, bottom: AppSpacing.SM })

        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)
      }

      Scroll() {
        Column({ space: AppSpacing.MD }) {
          if (this.isBotSession) {
            this.botTabsSection()
          } else {
            this.agentTabsSection()
          }
        }
        .width('100%')
        .padding({
          left: AppSpacing.LG,
          right: AppSpacing.LG,
          top: AppSpacing.MD,
          bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.LGX)
        })
        .alignItems(HorizontalAlign.Start)
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
      .scrollBar(appScrollBarState(getWindowMetrics().windowBreakpoint, getWindowMetrics().is2in1))
      .scrollBarWidth(appScrollBarWidth(getWindowMetrics().windowBreakpoint, getWindowMetrics().is2in1))
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.embedded ? Color.Transparent : $r('app.color.orca_sheet_surface'))
    .backgroundBlurStyle(this.embedded ? BlurStyle.NONE : BlurStyle.COMPONENT_ULTRA_THICK)
    .border(this.embedded ? { width: 0 } : { width: { top: 0.5 }, color: $r('app.color.orca_floating_border') })
  }
}
