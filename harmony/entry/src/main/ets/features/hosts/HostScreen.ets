import { LengthMetrics } from '@kit.ArkUI';
import { unifiedDataChannel } from '@kit.ArkData';
import { image } from '@kit.ImageKit';
import { SessionTab, Workspace } from '../../backends/orca/services/agent-catalog-service';
import { isFolderWorkspaceId } from '../../backends/orca/services/workspace-actions-service';
import { t } from '../../i18n/harmony-i18n';
import { resolveAgentIcon } from '../../mobile/agent-icons';
import { AgentBrandIcon } from '../shared/AgentBrandIcon';
import { CardAgent, ChatAgent, ComputerCard, ComputerSection, HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { connectionPathLabel } from '../../transport/transport-types';
import { NewAgentSessionSheet } from '../home/NewAgentSessionSheet';
import { showConfirmDialog, showHarmonySnackBar } from '../../ui/Feedback';
import { appContextMenuOptions } from '../../ui/AppMotion';
import { AppFilterChip, AppIconButton, AppPrimaryButton } from '../../ui/AppPrimitives';
import { AppSheetHeader, appSheetOptions } from '../../ui/AppSheet';
import {
  AppActivityGlyph,
  AppActivityPill,
  normalizeAppLiveState
} from '../../ui/AppStatusIndicator';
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
import { EmptyStateView, OfflineBanner, PageHeaderBar } from '../../ui/StatusViews';
import { PodPilotIcon } from '../../ui/icons/PodPilotIcon';
import { BotAvatarView } from '../bots/BotAvatarView';
import { HostNetworkSheet } from './HostNetworkSheet';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct HostScreen {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param routeHostId: string = '';
  @Event onBack: () => void = () => {};
  @Event onOpenSession: () => void = () => {};
  @Event onOpenSourceControl: (workspaceId: string, workspaceName: string) => void = () => {};
  @Event onOpenFiles: (workspaceId: string, workspaceName: string, rootPath: string) => void = () => {};
  @Event onOpenMcp: () => void = () => {};
  @Event onOpenBrowser: (url: string) => void = () => {};
  @Event onOpenTasks: () => void = () => {};

  private readonly listScroller: Scroller = new Scroller();

  @Local private refreshing: boolean = false;
  private openingWorkspace: boolean = false;
  @Local private emptySheetOpen: boolean = false;
  @Local private emptyWorkspace: Workspace | null = null;
  @Local private emptyHostId: string = '';
  @Local private createSheet: boolean = false;
  @Local private createWorkspaceId: string = '';
  @Local private createAgentId: string = '';
  @Local private qrSheetOpen: boolean = false;
  @Local private qrPixelMap: image.PixelMap | null = null;
  @Local private qrDeepLink: string = '';
  @Local private networkSheetOpen: boolean = false;

  private refreshTimer: number = -1;
  private computerRefreshing: boolean = false;

  aboutToAppear(): void {
    if (this.routeHostId && this.store.currentHost?.id !== this.routeHostId) {
      const target = this.store.hosts.find((item) => item.id === this.routeHostId);
      if (target) {
        void this.store.openHost(target);
      }
    }
  }

  aboutToDisappear(): void {
    clearInterval(this.refreshTimer);
  }

  private activeWorkspace(): Workspace | undefined {
    return this.store.workspaces.find((w: Workspace) => w.raw['isActive'] === true) ?? this.store.workspaces[0];
  }

  private async handleRefresh(): Promise<void> {
    this.refreshing = true;
    try {
      await this.store.refreshCurrentHost();
    } finally {
      this.refreshing = false;
    }
  }

  private async refreshVisibleComputer(): Promise<void> {
    const id = this.store.currentHost?.id;
    if (!id || this.computerRefreshing || this.store.busy || !this.store.connectedIds.includes(id)) {
      return;
    }
    this.computerRefreshing = true;
    try {
      await this.store.service?.refresh(id);
    } catch {
      // Connection state already displays reachability
    } finally {
      this.computerRefreshing = false;
    }
  }

  private async openShareQr(): Promise<void> {
    const host = this.store.currentHost;
    if (!host || !this.store.kits) {
      return;
    }
    this.qrDeepLink = this.store.kits.appLinking.buildHostDeepLink(host.id);
    const res = await this.store.kits.scan.generateQrPixelMap(this.qrDeepLink, 320);
    this.qrPixelMap = res.pixelMap;
    this.qrSheetOpen = true;
  }

  private confirmRemoveHost(): void {
    const host = this.store.currentHost;
    if (!host) {
      return;
    }
    const displayName = this.store.displayHostName(host.id, host.name);
    showConfirmDialog({
      title: t('home.screen.removeComputerTitle'),
      message: `${t('home.screen.removeComputerTitle')} · ${displayName}`,
      confirmLabel: t('common.remove'),
      cancelLabel: t('common.cancel'),
      destructive: true,
      onConfirm: () => {
        void this.store.removeHost(host).then((removed: boolean) => {
          if (removed) {
            this.onBack();
          }
        });
      }
    }, this.getUIContext());
  }

  @Builder
  networkSheet() {
    HostNetworkSheet({
      store: this.store,
      rev: this.rev,
      hostId: this.store.currentHost?.id ?? '',
      onClose: () => {
        this.networkSheetOpen = false;
      }
    })
  }

  @Builder
  shareQrSheet() {
    Column({ space: 0 }) {
      AppSheetHeader({
        title: t('hosts.detail.shareQrTitle'),
        actionLabel: t('home.harmony.done'),
        onAction: () => {
          this.qrSheetOpen = false;
        }
      })

      Column({ space: 14 }) {
        if (this.qrPixelMap) {
          Image(this.qrPixelMap)
            .width(200)
            .height(200)
            .borderRadius(AppRadius.SURFACE)
            .border({ width: 0.5, color: $r('app.color.orca_border') })
        }
        Text(this.store.maskText(this.qrDeepLink))
          .fontSize($r('app.float.orca_meta_size'))
          .fontFamily(AppTypography.MONO_FAMILY)
          .fontColor($r('app.color.orca_muted'))
          .textAlign(TextAlign.Center)
          .copyOption(CopyOptions.LocalDevice)
          .wordBreak(WordBreak.BREAK_ALL)
          .draggable(true)
          .onDragStart((event: DragEvent) => {
            const data = new unifiedDataChannel.UnifiedData();
            const record = new unifiedDataChannel.PlainText();
            record.textContent = this.qrDeepLink;
            data.addRecord(record);
            event.setData(data);
            return {};
          })
        if (this.store.kits) {
          AppPrimaryButton({
            label: t('common.share'),
            leadingSymbol: $r('sys.symbol.share'),
            onTap: () => {
              void this.store.kits?.share.shareText({
                title: this.store.displayHostName(this.store.currentHost?.id ?? '', this.store.currentHost?.name ?? 'Orca Host'),
                text: this.qrDeepLink
              });
            }
          })
        }
      }
      .padding({
        left: AppSpacing.XL,
        right: AppSpacing.XL,
        top: AppSpacing.LGX,
        bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.XL)
      })
      .width('100%')
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
  }

  private enabledAgents(): ChatAgent[] {
    return this.store.enabledAgentsForHost(this.store.currentHost?.id ?? this.routeHostId);
  }

  private selectedCreateAgent(): ChatAgent | undefined {
    const agents = this.enabledAgents();
    return agents.find((agent: ChatAgent) => agent.id === this.createAgentId) ?? agents[0];
  }

  @Builder
  newChatSheet() {
    Column({ space: 0 }) {
      AppSheetHeader({
        title: t('hosts.detail.newChatTitle'),
        cancelLabel: t('common.cancel'),
        onCancel: () => {
          this.createSheet = false;
        }
      })

      Column({ space: AppSpacing.LG }) {
        Select(this.store.chatWorkspaces().map((w: Workspace): SelectOption => ({ value: w.name })))
          .selected(Math.max(0, this.store.chatWorkspaces().findIndex((w: Workspace) => w.id === this.createWorkspaceId)))
          .value(this.store.chatWorkspaces().find((w: Workspace) => w.id === this.createWorkspaceId)?.name ?? '')
          .width('100%')
          .onSelect((index: number) => {
            this.createWorkspaceId = this.store.chatWorkspaces()[index]?.id ?? '';
          })

        Select(this.enabledAgents().map((agent: ChatAgent): SelectOption => ({ value: agent.label })))
          .selected(Math.max(0, this.enabledAgents().findIndex((agent: ChatAgent) => agent.id === (this.selectedCreateAgent()?.id ?? ''))))
          .value(this.selectedCreateAgent()?.label ?? '')
          .width('100%')
          .onSelect((index: number) => {
            const picked = this.enabledAgents()[index];
            if (picked) {
              this.createAgentId = picked.id;
            }
          })

        AppPrimaryButton({
          label: this.store.creatingChat
            ? t('hosts.detail.creating')
            : t('hosts.detail.createAndOpen'),
          loading: this.store.creatingChat,
          isEnabled: !!this.createWorkspaceId && !!this.selectedCreateAgent() && !this.store.creatingChat,
          onTap: () => {
            const agentId = this.selectedCreateAgent()?.id ?? '';
            if (!agentId) {
              return;
            }
            this.createSheet = false;
            void this.store.createChatByAgentId(this.createWorkspaceId, agentId).then((opened: boolean) => {
              if (opened) {
                this.onOpenSession();
              }
            });
          }
        })
      }
      .padding({
        left: AppSpacing.XL,
        right: AppSpacing.XL,
        top: AppSpacing.LGX,
        bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.XL)
      })
      .width('100%')
    }
    .width('100%')
  }

  private sectionTitle(key: string): string {
    if (key === 'bots') {
      return this.store.tabLabel(1);
    }
    return this.store.computerGroups.find((section: ComputerSection) => section.key === key)?.title ?? '';
  }

  private sectionCount(key: string): number {
    if (key === 'bots') {
      return this.store.hostBots().length;
    }
    return this.store.computerGroups.find((section: ComputerSection) => section.key === key)?.cards.length ?? 0;
  }

  @Builder
  computerHeading(key: string) {
    Row({ space: AppSpacing.XSM }) {
      if (key === 'pinned') {
        SymbolGlyph($r('sys.symbol.pin_fill'))
          .fontSize(AppIconSize.XS)
          .fontColor([$r('app.color.orca_muted')])
      }
      Text(this.sectionTitle(key)).fontSize($r('app.float.orca_sectionheader_size')).fontColor($r('app.color.orca_muted'))
      Text(String(this.sectionCount(key))).fontSize($r('app.float.orca_meta_size')).fontColor($r('app.color.orca_muted'))
      Blank()
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(AppIconSize.SM)
        .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
        .fontColor([$r('app.color.orca_muted')])
        .rotate({ angle: this.store.foldedSections.includes(key) ? 0 : 90 })
    }
    .width('100%')
    .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 14, bottom: AppSpacing.SM })
    .borderRadius(AppRadius.CONTROL)
    .stateStyles({
      normal: {
        .backgroundColor(Color.Transparent)
      },
      pressed: {
        .backgroundColor($r('app.color.orca_pressed'))
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityGroup(true)
    .onClick(() => {
      this.store.foldedSections = this.store.foldedSections.includes(key)
        ? this.store.foldedSections.filter((v: string) => v !== key)
        : this.store.foldedSections.concat(key);
      this.store.notify();
    })
  }

  @Builder
  worktreeCard(card: ComputerCard) {
    Row({ space: AppSpacing.SM }) {
      Column({ space: AppSpacing.XS }) {
        AppActivityGlyph({ state: normalizeAppLiveState(card.state), glyphSize: 13 })
        if (card.unread) {
          SymbolGlyph($r('sys.symbol.bell_fill'))
            .fontSize(AppIconSize.XS)
            .fontColor([$r('app.color.orca_question')])
        }
      }
      .width(20)
      .padding({ top: 5 })

      Column({ space: 3 }) {
        Row({ space: 5 }) {
          Text(card.title)
            .fontSize($r('app.float.orca_code_size'))
            .fontWeight(card.unread ? FontWeight.Bold : FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
          if (card.pr) {
            Row({ space: AppSpacing.XXS }) {
              PodPilotIcon({
                iconId: 'git_pr',
                iconSize: AppIconSize.XS,
                iconColor: $r('app.color.orca_foreground')
              })
              Text(card.pr)
                .fontSize(AppTypography.BADGE)
                .lineHeight(AppTypography.BADGE_LINE)
                .fontColor($r('app.color.orca_foreground'))
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            }
            .backgroundColor($r('app.color.orca_accent'))
            .borderRadius(AppRadius.PILL)
            .padding({ left: AppSpacing.XSM, right: AppSpacing.XSM, top: 1, bottom: 1 })
          }
          Blank()
          if (card.count > 0) {
            Text(String(card.count)).fontSize($r('app.float.orca_meta_size')).fontColor($r('app.color.orca_muted'))
          }
        }
        .width('100%')

        if (card.host || card.repo || card.meta) {
          Row({ space: AppSpacing.XS }) {
            if (card.host) {
              PodPilotIcon({
                iconId: 'devices',
                iconSize: AppIconSize.XS,
                iconColor: $r('app.color.orca_muted')
              })
              Text(card.host)
                .fontSize(AppTypography.BADGE)
                .lineHeight(AppTypography.BADGE_LINE)
                .fontColor($r('app.color.orca_muted'))
                .flexShrink(1)
                .constraintSize({ minWidth: 0 })
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            if (card.repo) {
              PodPilotIcon({
                iconId: 'worktree',
                iconSize: AppIconSize.XS,
                iconColor: $r('app.color.orca_muted')
              })
              Text(card.repo)
                .fontSize($r('app.float.orca_badge_size'))
                .fontColor($r('app.color.orca_muted'))
                .flexShrink(1)
                .constraintSize({ minWidth: 0, maxWidth: 100 })
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            if (card.meta) {
              Text(card.meta).layoutWeight(1).fontColor($r('app.color.orca_muted')).fontSize($r('app.float.orca_badge_size')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }
          .width('100%')
        }

        if (card.compactAgents) {
          Row({ space: AppSpacing.XS }) {
            if (this.store.unfoldedAgents.includes(card.id)) {
              Text(`${card.agents.filter((entry: CardAgent) => entry.depth === 0).length} ${this.store.tabLabel(2)}`)
                .fontSize($r('app.float.orca_badge_size'))
                .fontColor($r('app.color.orca_button_secondary_fg'))
            } else {
              ForEach(card.agents.filter((entry: CardAgent) => entry.depth === 0).slice(0, 3), (entry: CardAgent) => {
                AppActivityGlyph({ state: normalizeAppLiveState(entry.state), glyphSize: 11 })
                if (resolveAgentIcon(entry.agent) !== undefined) {
                  AgentBrandIcon({ agentId: entry.agent, iconSize: 13, iconRadius: 0 })
                }
              }, (entry: CardAgent) => entry.pane)
              if (card.agents.filter((entry: CardAgent) => entry.depth === 0).length > 3) {
                Text('+' + String(card.agents.filter((entry: CardAgent) => entry.depth === 0).length - 3))
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor($r('app.color.orca_button_secondary_fg'))
              }
            }
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(AppIconSize.XS)
              .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
              .fontColor([$r('app.color.orca_muted')])
              .rotate({ angle: this.store.unfoldedAgents.includes(card.id) ? 90 : 0 })
          }
          .constraintSize({ minHeight: 24 })
          .padding({ left: AppSpacing.SM, right: AppSpacing.SM })
          .borderRadius(AppRadius.PILL)
          .backgroundColor($r('app.color.orca_button_secondary_bg'))
          .stateStyles({
            normal: {
              .backgroundColor($r('app.color.orca_button_secondary_bg'))
            },
            pressed: {
              .backgroundColor($r('app.color.orca_pressed'))
            }
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            this.store.unfoldedAgents = this.store.unfoldedAgents.includes(card.id)
              ? this.store.unfoldedAgents.filter((id: string) => id !== card.id)
              : this.store.unfoldedAgents.concat(card.id);
            this.store.notify();
          })
        }

        if (!card.compactAgents || this.store.unfoldedAgents.includes(card.id)) {
          ForEach(card.agents, (agent: CardAgent) => {
            Row({ space: AppSpacing.XS }) {
              AppActivityGlyph({ state: normalizeAppLiveState(agent.state), glyphSize: 11 })
              if (agent.agent && resolveAgentIcon(agent.agent) !== undefined) {
                AgentBrandIcon({ agentId: agent.agent, iconSize: 13, iconRadius: 0 })
              } else if (agent.agent) {
                Text(agent.agent.slice(0, 1).toUpperCase())
                  .fontSize(AppTypography.BADGE)
                  .fontColor($r('app.color.orca_foreground'))
                  .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                  .width(13)
                  .textAlign(TextAlign.Center)
              }
              Text(agent.title)
                .layoutWeight(1)
                .fontSize($r('app.float.orca_badge_size'))
                .fontColor($r('app.color.orca_foreground'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(agent.age)
                .fontSize(AppTypography.BADGE)
                .lineHeight(AppTypography.BADGE_LINE)
                .fontColor($r('app.color.orca_muted'))
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            }
            .width('100%')
            .padding({ left: agent.depth * 12, top: AppSpacing.XXS, bottom: AppSpacing.XXS })
            .borderRadius(8)
            .stateStyles({
              normal: {
                .backgroundColor(Color.Transparent)
              },
              pressed: {
                .backgroundColor($r('app.color.orca_pressed'))
              }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .accessibilityText(`${agent.agent} · ${agent.stateLabel} · ${agent.title}`)
            .onClick(() => {
              void this.store.openCardPane(card.id, agent.pane).then((opened: boolean) => {
                if (opened) {
                  this.onOpenSession();
                }
              });
            })
          }, (agent: CardAgent, idx: number) => `${card.id}:${idx}:${agent.pane}`)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })
    .borderRadius(AppRadius.CARD)
    .border({
      width: card.active ? 1 : 0.5,
      color: card.active ? appAccent.accent : $r('app.color.orca_border')
    })
    .backgroundColor(card.active ? $r('app.color.orca_panel') : $r('app.color.orca_card'))
    .stateStyles({
      normal: {
        .backgroundColor(card.active ? $r('app.color.orca_panel') : $r('app.color.orca_card'))
      },
      pressed: {
        .backgroundColor($r('app.color.orca_pressed'))
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityGroup(true)
    .onClick(() => {
      if (this.openingWorkspace || this.emptySheetOpen) {
        return;
      }
      this.openingWorkspace = true;
      const hostId = this.store.currentHost?.id ?? '';
      void this.store.openCardPane(card.id, '', (workspace: Workspace) => {
        this.emptyHostId = hostId;
        this.emptyWorkspace = workspace;
        this.emptySheetOpen = true;
      }).then((opened: boolean) => {
        if (opened) {
          this.onOpenSession();
        } else if (!this.emptySheetOpen && this.store.bannerMessage) {
          showHarmonySnackBar(this.getUIContext(), this.store.bannerMessage, true);
        }
      }).finally(() => {
        this.openingWorkspace = false;
      });
    })
    .bindContextMenu(this.workspaceContextMenu(card), ResponseType.LongPress, appContextMenuOptions())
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
  workspaceContextMenu(card: ComputerCard) {
    Menu() {
      MenuItem({ content: t('hosts.detail.browseFiles') })
        .onClick(() => {
          const ws = this.store.workspaces.find((w: Workspace) => w.id === card.id);
          this.onOpenFiles(card.id, card.title, ws?.path ?? '');
        })
      if (!card.isFolder && !isFolderWorkspaceId(card.id)) {
        MenuItem({ content: t('sourceControl.harmony.title') })
          .onClick(() => {
            this.onOpenSourceControl(card.id, card.title);
          })
      }
    }
  }

  @Builder
  private headerTrailing() {
    Row({ space: AppSpacing.SM }) {
      AppIconButton({
        symbol: $r('sys.symbol.gearshape'),
        iconSize: AppIconSize.LG,
        glass: true,
        a11yLabel: t('hosts.detail.networkSettingsA11y'),
        onTap: () => {
          this.networkSheetOpen = true;
        }
      })
      // Use native Button directly so .bindMenu is not shadowed by AppIconButton's inner Button.onClick
      Button({ type: ButtonType.Circle }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.ellipsis_circle'))
            .fontSize(AppIconSize.XL)
            .fontWeight(FontWeight.Medium)
            .fontColor([$r('app.color.orca_button_secondary_fg')])
        }
        .width(AppTouch.ICON_BUTTON)
        .height(AppTouch.ICON_BUTTON)
      }
      .width(AppTouch.ICON_BUTTON)
      .height(AppTouch.ICON_BUTTON)
      .padding(0)
      .backgroundColor($r('app.color.orca_button_secondary_bg'))
      .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .responseRegion({ x: -2, y: -2, width: AppTouch.MIN_TARGET, height: AppTouch.MIN_TARGET })
      .stateEffect(false)
      .stateStyles({
        normal: {
          .backgroundColor($r('app.color.orca_button_secondary_bg'))
        },
        pressed: {
          .backgroundColor($r('app.color.orca_pressed'))
        }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .hoverEffect(HoverEffect.Scale)
      .accessibilityText(t('common.more'))
      .bindMenu([
        { value: t('common.refresh'), action: () => void this.handleRefresh() },
        { value: t('hosts.network.title'), action: () => { this.networkSheetOpen = true; } },
        { value: t('hosts.detail.shareHostQr'), action: () => void this.openShareQr() },
        { value: t('home.screen.removeComputerTitle'), action: () => this.confirmRemoveHost() }
      ])
    }
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column() {
      PageHeaderBar({
        title: '',
        showBack: true,
        backA11y: t('common.back'),
        onBack: () => this.onBack(),
        trailing: () => {
          this.headerTrailing();
        }
      })

      OfflineBanner({
        visible: !this.store.demoModeEnabled && !!this.store.currentHost && !this.store.connectedIds.includes(this.store.currentHost.id),
        message: this.store.connectionLabel,
        retryLabel: t('hosts.detail.retry'),
        onRetry: () => void this.handleRefresh()
      })

      Refresh({ refreshing: this.refreshing!! }) {
        List({ scroller: this.listScroller }) {
          ListItem() {
            Column({ space: AppSpacing.XSM }) {
              Text(this.store.displayHostName(this.store.currentHost?.id ?? '', this.store.currentHost?.name ?? ''))
                .fontSize($r('app.float.orca_pagetitle_size'))
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.orca_foreground'))
              Flex({
                wrap: FlexWrap.Wrap,
                alignItems: ItemAlign.Center,
                space: { main: LengthMetrics.vp(AppSpacing.SM), cross: LengthMetrics.vp(AppSpacing.XS) }
              }) {
                AppActivityPill({
                  state: this.store.connectedIds.includes(this.store.currentHost?.id ?? '') ? 'completed' : 'offline',
                  label: this.store.computerPlatform['platform'] === 'darwin' ? 'macOS' :
                    this.store.computerPlatform['platform'] === 'win32' ? 'Windows' :
                    this.store.computerPlatform['platform'] === 'linux' ? 'Linux' : this.store.connectionLabel,
                  compact: true
                })

                if (this.store.currentHost) {
                  Row({ space: AppSpacing.XS }) {
                    Text(connectionPathLabel(this.store.hostPath(this.store.currentHost?.id ?? ''), this.store.language))
                      .fontSize($r('app.float.orca_badge_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor(appAccent.accent)
                      .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                    SymbolGlyph($r('sys.symbol.chevron_right'))
                      .fontSize(AppIconSize.XS)
                      .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                      .fontColor([$r('app.color.orca_muted')])
                  }
                  .constraintSize({ minHeight: 34 })
                  .padding({ left: 10, right: AppSpacing.SM, top: AppSpacing.XS, bottom: AppSpacing.XS })
                  .borderRadius(AppRadius.PILL)
                  .backgroundColor($r('app.color.orca_button_secondary_bg'))
                  .responseRegion({ x: 0, y: -5, width: '100%', height: AppTouch.ICON_BUTTON })
                  .stateStyles({
                    normal: {
                      .backgroundColor($r('app.color.orca_button_secondary_bg'))
                    },
                    pressed: {
                      .backgroundColor($r('app.color.orca_pressed'))
                    }
                  })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .hoverEffect(HoverEffect.Highlight)
                  .accessibilityGroup(true)
                  .onClick(() => {
                    this.networkSheetOpen = true;
                  })
                }
              }

              // Quick workspace tool bar (Files, MCP, Browser, Tasks)
              if (this.store.connectedIds.includes(this.store.currentHost?.id ?? '')) {
                Scroll() {
                  Row({ space: AppSpacing.SM }) {
                    if (this.activeWorkspace()) {
                      AppFilterChip({
                        label: t('hosts.detail.files'),
                        chipHeight: 36,
                        onTap: () => {
                          const ws = this.activeWorkspace();
                          if (ws) {
                            this.onOpenFiles(ws.id, ws.name, ws.path);
                          }
                        }
                      })
                      if (!isFolderWorkspaceId(this.activeWorkspace()!.id)) {
                        AppFilterChip({
                          label: t('sourceControl.harmony.title'),
                          chipHeight: 36,
                          onTap: () => {
                            const ws = this.activeWorkspace();
                            if (ws) {
                              this.onOpenSourceControl(ws.id, ws.name);
                            }
                          }
                        })
                      }
                    }
                    AppFilterChip({
                      label: 'MCP',
                      chipHeight: 36,
                      onTap: () => this.onOpenMcp()
                    })
                    AppFilterChip({
                      label: t('hosts.detail.browser'),
                      chipHeight: 36,
                      onTap: () => this.onOpenBrowser('http://localhost:3000')
                    })
                    AppFilterChip({
                      label: t('home.sections.tasks'),
                      chipHeight: 36,
                      onTap: () => this.onOpenTasks()
                    })
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .fadingEdge(true)
                .width('100%')
                .margin({ top: AppSpacing.SM })
                  .edgeEffect(EdgeEffect.Spring)
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding({ left: AppSpacing.LG, right: AppSpacing.LG, bottom: 14 })
          }

          if (this.store.hostBots().length > 0) {
            ListItem() {
              this.computerHeading('bots')
            }
            if (!this.store.foldedSections.includes('bots')) {
              ForEach(this.store.hostBots().slice(0, this.store.allHostBots ? undefined : 3), (bot: HomeRow) => {
                ListItem() {
                  Row({ space: AppSpacing.MD }) {
                    BotAvatarView({
                      avatarUri: bot.avatarUri ?? '',
                      mascot: bot.mascot ?? '',
                      avatarColor: bot.avatarColor ?? '',
                      avatarText: bot.avatarText ?? ''
                    })
                    Column({ space: 3 }) {
                      Text(bot.title)
                        .fontSize($r('app.float.orca_rowtitle_size'))
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('app.color.orca_foreground'))
                      if (bot.detail) {
                        Text(bot.detail)
                          .fontSize($r('app.float.orca_rowsubtitle_size'))
                          .fontColor($r('app.color.orca_muted'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: AppSpacing.MD, bottom: AppSpacing.MD })
                  .backgroundColor($r('app.color.orca_card'))
                  .borderRadius(AppRadius.CARD)
                  .border({ width: 0.5, color: $r('app.color.orca_border') })
                  .stateStyles({
                    normal: {
                      .backgroundColor($r('app.color.orca_card'))
                    },
                    pressed: {
                      .backgroundColor($r('app.color.orca_pressed'))
                    }
                  })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .hoverEffect(HoverEffect.Highlight)
                  .accessibilityGroup(true)
                  .onClick(() => {
                    if (bot.botSession) {
                      this.store.sessions = [];
                      this.store.selectedWorkspace = bot.workspace;
                      this.store.selectedExecutionHost = bot.executionHostId ||
                        this.store.catalogStore.resolveExecutionHostForWorkspace(this.store.currentHost?.id ?? '', bot.workspace);
                      this.store.prepareSession(new SessionTab(bot.pane, bot.title, '', '', bot.botAgent ?? '', bot.botSession, '', bot.pane));
                      this.onOpenSession();
                    } else {
                      void this.store.openCardPane(bot.workspace, '').then((opened: boolean) => {
                        if (opened) {
                          this.onOpenSession();
                        }
                      });
                    }
                  })
                }
                .padding({ left: AppSpacing.LG, right: AppSpacing.LG, bottom: AppSpacing.SM })
              }, (bot: HomeRow, idx: number) => `bot:${idx}:${bot.workspace}:${bot.pane}`)
              if (this.store.hostBots().length > 3) {
                ListItem() {
                  Row() {
                    Button(this.store.allHostBots
                      ? t('hosts.detail.collapse')
                      : t('bots.section.showMore', buildI18nParams('count', this.store.hostBots().length - 3)),
                      { type: ButtonType.Capsule }
                    )
                      .height(34)
                      .fontSize($r('app.float.orca_buttoncompact_size'))
                      .fontColor(appAccent.accent)
                      .backgroundColor($r('app.color.orca_button_secondary_bg'))
                      .padding({ left: 14, right: 14 })
                      .responseRegion({ x: 0, y: -5, width: '100%', height: AppTouch.ICON_BUTTON })
                      .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                      .stateEffect(false)
                      .stateStyles({
                        normal: {
                          .backgroundColor($r('app.color.orca_button_secondary_bg'))
                        },
                        pressed: {
                          .backgroundColor($r('app.color.orca_pressed'))
                        }
                      })
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                      .hoverEffect(HoverEffect.Highlight)
                      .onClick(() => {
                        this.store.allHostBots = !this.store.allHostBots;
                        this.store.notify();
                      })
                  }
                  .width('100%')
                  .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.XXS, bottom: AppSpacing.SM })
                }
              }
            }
          }

          ForEach(this.store.computerGroups, (section: ComputerSection) => {
            ListItemGroup({ header: this.computerHeading(section.key) }) {
              if (!this.store.foldedSections.includes(section.key)) {
                ForEach(section.cards, (card: ComputerCard) => {
                  ListItem() {
                    this.worktreeCard(card)
                  }
                  .padding({ left: AppSpacing.LG, right: AppSpacing.LG, bottom: AppSpacing.SM })
                }, (card: ComputerCard) => card.id)
              }
            }
          }, (section: ComputerSection) => section.key)

          if (!this.store.busy && this.store.workspaces.length === 0) {
            ListItem() {
              EmptyStateView({
                iconId: 'workspace',
                title: t('hosts.detail.noWorkspaces'),
                subtitle: t('hosts.detail.pullToRefresh')
              })
            }
          }
        }
        .width('100%')
        .height('100%')
        .cachedCount(6)
        .fadingEdge(false)
        .scrollBar(appScrollBarState(getWindowMetrics().windowBreakpoint, getWindowMetrics().is2in1))
        .scrollBarWidth(appScrollBarWidth(getWindowMetrics().windowBreakpoint, getWindowMetrics().is2in1))
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .onVisibleAreaChange([0], (visible: boolean) => {
          clearInterval(this.refreshTimer);
          if (visible) {
            this.refreshTimer = setInterval(() => void this.refreshVisibleComputer(), 15000);
          }
        })
      }
      .layoutWeight(1)
      .width('100%')
      .onRefreshing(() => void this.handleRefresh())

      Row({ space: AppSpacing.SM }) {
        Search({
          value: this.store.workspaceSearch,
          placeholder: t('hostScreen.hostBottomBar.search')
        })
          .layoutWeight(1)
          .cancelButton({ style: CancelButtonStyle.INPUT })
          .onChange((value: string) => {
            this.store.workspaceSearch = value;
            this.store.updateComputerCards();
            this.store.notify();
          })

        AppIconButton({
          symbol: $r('sys.symbol.plus'),
          iconSize: AppIconSize.LG,
          buttonSize: AppTouch.ICON_BUTTON,
          active: true,
          iconColor: $r('app.color.orca_button_primary_fg'),
          isEnabled: this.store.chatWorkspaces().length > 0 && !this.store.creatingChat,
          a11yLabel: t('hosts.detail.newSession'),
          onTap: () => {
            const choices = this.store.chatWorkspaces();
            this.createWorkspaceId = choices.find((w: Workspace) => w.raw['isActive'] === true)?.id ?? choices[0]?.id ?? '';
            this.createAgentId = this.store.defaultAgentForHost(this.store.currentHost?.id ?? this.routeHostId);
            this.createSheet = true;
          }
        })
          .backgroundColor(appAccent.primaryBg)
          .borderRadius(AppRadius.PILL)
          .bindSheet(this.createSheet!!, this.newChatSheet(), appSheetOptions(getWindowMetrics().windowBreakpoint, SheetSize.FIT_CONTENT))
      }
      .width('100%')
      .padding({
        left: AppSpacing.LG,
        right: AppSpacing.LG,
        top: AppSpacing.SM,
        bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.MD)
      })

      Column().width(0).height(0)
        .bindSheet(this.emptySheetOpen!!, this.emptySessionSheet(), appSheetOptions(getWindowMetrics().windowBreakpoint))
      Column().width(0).height(0)
        .bindSheet(this.qrSheetOpen!!, this.shareQrSheet(), appSheetOptions(getWindowMetrics().windowBreakpoint, SheetSize.FIT_CONTENT))
      Column().width(0).height(0)
        .bindSheet(this.networkSheetOpen!!, this.networkSheet(), appSheetOptions(getWindowMetrics().windowBreakpoint, SheetSize.LARGE))
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
  }
}
