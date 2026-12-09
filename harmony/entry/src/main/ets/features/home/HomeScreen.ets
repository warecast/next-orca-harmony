import { deviceInfo } from '@kit.BasicServicesKit';
import { motion } from '@kit.MultimodalAwarenessKit';
import { DividerMode, HdsTabs, HdsTabsAttribute, HdsTabsController, hdsMaterial } from '@kit.UIDesignKit';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { AppStore } from '../../state/AppStore';
import { OrcaMotion } from '../../ui/OrcaMotion';
import { orcaSheetOptions } from '../../ui/OrcaSheet';
import { OrcaIconSize, OrcaShadow, OrcaTypography } from '../../ui/OrcaTheme';
import { NewBotSheet } from '../bots/NewBotSheet';
import { MeTabView } from '../hosts/MeTabView';
import { AgentsFilterSheet } from './AgentsFilterSheet';
import { AgentsTabView } from './AgentsTabView';
import { BotsFilterSheet } from './BotsFilterSheet';
import { BotsTabView } from './BotsTabView';
import { FeedFilterSheet } from './FeedFilterSheet';
import { FeedTabView } from './FeedTabView';
import {
  HOME_TABS,
  HOME_TAB_AGENTS,
  HOME_TAB_BOTS,
  HOME_TAB_FEED,
  HOME_TAB_ME,
  HOME_TAB_WORKSPACES,
  HomeTabItem
} from './HomeTabConfig';
import { HomeTopBar } from './HomeTopBar';
import { NewAgentSessionSheet } from './NewAgentSessionSheet';
import { NewWorkspaceSheet } from './NewWorkspaceSheet';
import { WorkspacesFilterSheet } from './WorkspacesFilterSheet';
import { WorkspacesTabView } from './WorkspacesTabView';

class HomeTabsFloatingModifier implements AttributeModifier<HdsTabsAttribute> {
  private readonly narrow: boolean;
  private readonly bottomMargin: number;
  private readonly adaptToHandedness: boolean;

  constructor(narrow: boolean, bottomMargin: number, adaptToHandedness: boolean) {
    this.narrow = narrow;
    this.bottomMargin = bottomMargin;
    this.adaptToHandedness = adaptToHandedness;
  }

  applyNormalAttribute(instance: HdsTabsAttribute): void {
    if (deviceInfo.sdkApiVersion >= 23) {
      instance.barFloatingStyle({
        barWidth: this.narrow
          ? { smallWidth: 304, mediumWidth: 304, largeWidth: 340 }
          : { smallWidth: 340, mediumWidth: 400, largeWidth: 440 },
        barBottomMargin: this.bottomMargin,
        adaptToHandedness: this.adaptToHandedness,
        systemMaterialEffect: {
          materialType: hdsMaterial.MaterialType.IMMERSIVE,
          materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
        }
      });
    } else {
      instance.barBackgroundBlurStyle(BlurStyle.COMPONENT_THICK);
    }
  }
}

@Component
export struct HomeScreen {
  store: AppStore = new AppStore();
  @Watch('syncFromStore') @Prop rev: number = 0;
  @Watch('updateTabsModifier') @Prop breakpoint: BreakpointType = 'sm';
  @Prop navDepth: number = 0;
  onOpenSettings: () => void = () => {};
  onOpenPair: () => void = () => {};
  onScanPair: () => void = () => {};
  onOpenHost: (host: PairedHost) => void = () => {};
  onOpenSession: () => void = () => {};
  onOpenTasks: () => void = () => {};

  private readonly tabsController: HdsTabsController = new HdsTabsController();

  @State private activeTab: number = 0;
  @State private hostCount: number = 0;
  @State private connectedCount: number = 0;
  @State private botsBadge: number = 0;
  @State private agentsBadge: number = 0;
  @State private deviceSidebarOpen: boolean = false;
  @State private showFeedFilterSheet: boolean = false;
  @State private showBotsFilterSheet: boolean = false;
  @State private showAgentsFilterSheet: boolean = false;
  @State private showWorkspacesFilterSheet: boolean = false;
  @State private newBotOpen: boolean = false;
  @State private showNewWorkspaceSheet: boolean = false;
  @State private showNewAgentSheet: boolean = false;
  @State private createTargetHostId: string = '';
  @State private fabBounce: number = 0;
  @State private searchTrigger: number = 0;
  @State private leftHandHeld: boolean = false;
  @State private localWidthVp: number = 0;
  @StorageProp('navIndicatorHeightVp') @Watch('updateTabsModifier') private navIndicatorHeightVp: number = 0;
  @State private tabsModifier: HomeTabsFloatingModifier = new HomeTabsFloatingModifier(false, 8, true);

  private readonly holdingHandCallback = (status: number): void => {
    const nextLeft = canIUse('SystemCapability.MultimodalAwareness.Motion')
      ? status === motion.HoldingHandStatus.LEFT_HAND_HELD
      : false;
    try {
      this.getUIContext().animateTo({ curve: OrcaMotion.SPRING_BOUNCY }, () => {
        this.leftHandHeld = nextLeft;
      });
    } catch {
      this.leftHandHeld = nextLeft;
    }
  };

  private cachedTabsNarrow: boolean = false;
  private cachedTabsBottomMargin: number = -1;
  private cachedTabsPhone: boolean = true;

  private updateTabsModifier(): void {
    const narrow = this.localWidthVp > 0 && this.localWidthVp < 420;
    const bottomMargin = Math.max(8, this.navIndicatorHeightVp);
    const isPhone = this.breakpoint === 'sm';
    if (
      this.cachedTabsBottomMargin < 0 ||
      this.cachedTabsNarrow !== narrow ||
      this.cachedTabsBottomMargin !== bottomMargin ||
      this.cachedTabsPhone !== isPhone
    ) {
      this.cachedTabsNarrow = narrow;
      this.cachedTabsBottomMargin = bottomMargin;
      this.cachedTabsPhone = isPhone;
      this.tabsModifier = new HomeTabsFloatingModifier(narrow, bottomMargin, isPhone);
    }
  }

  aboutToAppear(): void {
    this.updateTabsModifier();
    this.syncFromStore();
    if (canIUse('SystemCapability.MultimodalAwareness.Motion')) {
      try {
        motion.on('holdingHandChanged', this.holdingHandCallback);
      } catch {
        // Unsupported device or missing capability; fall back to default right-hand layout
      }
    }
  }

  aboutToDisappear(): void {
    if (canIUse('SystemCapability.MultimodalAwareness.Motion')) {
      try {
        motion.off('holdingHandChanged', this.holdingHandCallback);
      } catch {
        // Ignore if listener was not registered
      }
    }
  }

  private isLeftHanded(): boolean {
    return this.leftHandHeld;
  }

  private isInSplitPane(): boolean {
    if (this.localWidthVp > 0) {
      return this.localWidthVp < 560;
    }
    return this.breakpoint === 'lg';
  }

  private closeFilterSheets(): void {
    this.showFeedFilterSheet = false;
    this.showBotsFilterSheet = false;
    this.showAgentsFilterSheet = false;
    this.showWorkspacesFilterSheet = false;
  }

  private syncFromStore(): void {
    if (this.store.activeTab !== this.activeTab) {
      this.closeFilterSheets();
      this.activeTab = this.store.activeTab;
      this.tabsController.changeIndex(this.activeTab);
    }
    this.hostCount = this.store.hosts.length;
    this.connectedCount = this.store.connectedIds.length;
    this.botsBadge = this.store.botsNeedsYou;
    this.agentsBadge = this.store.agentsNeedsYou;
    this.deviceSidebarOpen = this.store.deviceSidebarOpen;
  }

  private selectTab(index: number): void {
    if (index < 0 || index >= HOME_TABS.length) {
      return;
    }
    if (index !== this.activeTab) {
      this.closeFilterSheets();
    }
    this.activeTab = index;
    this.tabsController.changeIndex(index);
    this.store.setActiveTab(index);
  }

  private resolveCreateTargetHostId(): string {
    if (this.store.catalogHost && this.store.connectedIds.includes(this.store.catalogHost)) {
      return this.store.catalogHost;
    }
    if (this.store.connectedIds.length > 0) {
      return this.store.connectedIds[0];
    }
    return this.store.hosts[0]?.id ?? '';
  }

  private fabMargin(): Margin {
    const bottomClearance = 68 + Math.max(8, this.navIndicatorHeightVp);
    return this.isLeftHanded() ? { left: 20, bottom: bottomClearance } : { right: 20, bottom: bottomClearance };
  }

  private shouldShowPrimaryFab(): boolean {
    if (this.activeTab === HOME_TAB_BOTS) {
      return this.hostCount > 0;
    }
    if (this.activeTab === HOME_TAB_AGENTS || this.activeTab === HOME_TAB_WORKSPACES) {
      return this.connectedCount > 0;
    }
    return false;
  }

  private triggerPrimaryFab(): void {
    this.fabBounce++;
    this.store.kits?.haptics.impact('medium');
    this.createTargetHostId = this.resolveCreateTargetHostId();
    if (this.activeTab === HOME_TAB_BOTS) {
      this.newBotOpen = true;
      return;
    }
    if (this.connectedCount === 0) {
      this.store.setBanner(t('home.harmony.connectComputerFirst'), false);
      return;
    }
    if (this.activeTab === HOME_TAB_AGENTS) {
      this.showNewAgentSheet = true;
    } else if (this.activeTab === HOME_TAB_WORKSPACES) {
      this.showNewWorkspaceSheet = true;
    }
  }

  private openFilterSheetForTab(tabIndex: number): void {
    this.closeFilterSheets();
    if (tabIndex === HOME_TAB_FEED) {
      this.showFeedFilterSheet = true;
    } else if (tabIndex === HOME_TAB_BOTS) {
      this.showBotsFilterSheet = true;
    } else if (tabIndex === HOME_TAB_AGENTS) {
      this.showAgentsFilterSheet = true;
    } else if (tabIndex === HOME_TAB_WORKSPACES) {
      this.showWorkspacesFilterSheet = true;
    }
  }

  @Builder
  private tabPageHeader(tabIndex: number) {
    HomeTopBar({
      store: this.store,
      rev: this.rev,
      breakpoint: this.breakpoint,
      activeTab: tabIndex,
      title: this.store.tabLabel(tabIndex),
      hostCount: this.hostCount,
      connectedCount: this.connectedCount,
      showSidebarButton: this.store.isSidebarVisibleTab(tabIndex) &&
        (this.navDepth === 0 || this.deviceSidebarOpen || this.breakpoint !== 'sm'),
      sidebarActive: this.deviceSidebarOpen,
      searchTrigger: this.activeTab === tabIndex ? this.searchTrigger : 0,
      onOpenFilter: () => this.openFilterSheetForTab(tabIndex),
      onToggleSidebar: () => this.store.toggleDeviceSidebar()
    })
  }

  private tabBadgeCount(index: number): number {
    if (index === HOME_TAB_BOTS) {
      return this.botsBadge;
    }
    if (index === HOME_TAB_AGENTS) {
      return this.agentsBadge;
    }
    return 0;
  }

  @Builder
  tabBarItem(tab: HomeTabItem) {
    Column({ space: 3 }) {
      Badge({
        count: this.tabBadgeCount(tab.index),
        maxCount: 99,
        position: BadgePosition.RightTop,
        style: {
          badgeColor: $r('app.color.orca_question'),
          badgeSize: 16,
          fontSize: 10,
          color: $r('app.color.orca_on_question')
        }
      }) {
        if (tab.symbolIcon !== undefined) {
          SymbolGlyph(this.activeTab === tab.index ? (tab.symbolSelectedIcon ?? tab.symbolIcon) : tab.symbolIcon)
            .fontSize(21)
            .fontColor([
              this.activeTab === tab.index ? $r('app.color.orca_foreground') : $r('app.color.orca_muted')
            ])
        } else {
          Image(this.activeTab === tab.index ? (tab.selectedIcon ?? tab.icon) : tab.icon)
            .width(21)
            .height(21)
            .opacity(
              tab.index === HOME_TAB_WORKSPACES && this.activeTab !== tab.index
                ? 0.58
                : 1
            )
        }
      }
      .width(22)
      .height(22)

      Text(this.store.tabLabel(tab.index))
        .fontSize($r('app.float.orca_tablabel_size'))
        .fontWeight(this.activeTab === tab.index ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.activeTab === tab.index ? $r('app.color.orca_foreground') : $r('app.color.orca_muted'))
        .textAlign(TextAlign.Center)
        .maxLines(1)
        .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(52)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  newBotSheetBuilder() {
    NewBotSheet({
      store: this.store,
      rev: this.rev,
      initialHostId: this.resolveCreateTargetHostId(),
      onClose: () => {
        this.newBotOpen = false;
      },
      onCreated: (hostId: string, botId: string) => {
        this.newBotOpen = false;
        if (hostId && botId) {
          void this.store.openBotDetail(hostId, botId);
          this.store.openRoute({ kind: 'bot-detail', hostId: hostId, botId: botId });
        }
      }
    })
  }

  @Builder
  botsFilterSheetBuilder() {
    BotsFilterSheet({
      store: this.store,
      rev: this.rev,
      onClose: () => {
        this.showBotsFilterSheet = false;
      }
    })
  }

  @Builder
  agentsFilterSheetBuilder() {
    AgentsFilterSheet({
      store: this.store,
      rev: this.rev,
      onClose: () => {
        this.showAgentsFilterSheet = false;
      }
    })
  }

  @Builder
  feedFilterSheetBuilder() {
    FeedFilterSheet({
      store: this.store,
      rev: this.rev,
      onClose: () => {
        this.showFeedFilterSheet = false;
      }
    })
  }

  @Builder
  workspacesFilterSheetBuilder() {
    WorkspacesFilterSheet({
      store: this.store,
      rev: this.rev,
      onClose: () => {
        this.showWorkspacesFilterSheet = false;
      }
    })
  }

  @Builder
  newWorkspaceSheetBuilder() {
    NewWorkspaceSheet({
      store: this.store,
      rev: this.rev,
      initialHostId: this.createTargetHostId || this.resolveCreateTargetHostId(),
      onClose: () => {
        this.showNewWorkspaceSheet = false;
      }
    })
  }

  @Builder
  newAgentSheetBuilder() {
    NewAgentSessionSheet({
      store: this.store,
      rev: this.rev,
      initialHostId: this.createTargetHostId || this.resolveCreateTargetHostId(),
      onClose: () => {
        this.showNewAgentSheet = false;
      },
      onRequestNewWorkspace: (hostId: string) => {
        this.showNewAgentSheet = false;
        this.createTargetHostId = hostId;
        this.showNewWorkspaceSheet = true;
      }
    })
  }

  build() {
    Column() {
      Stack({ alignContent: this.isLeftHanded() ? Alignment.BottomStart : Alignment.BottomEnd }) {
        HdsTabs({ controller: this.tabsController, index: this.activeTab, barPosition: BarPosition.End }) {
          TabContent() {
            Column() {
              this.tabPageHeader(HOME_TAB_FEED)
              FeedTabView({
                store: this.store,
                rev: this.rev,
                breakpoint: this.breakpoint,
                inSplitPane: this.isInSplitPane()
              })
                .layoutWeight(1)
                .width('100%')
            }
            .width('100%')
            .height('100%')
          }
          .tabBar(this.tabBarItem(HOME_TABS[HOME_TAB_FEED]))

          TabContent() {
            Column() {
              this.tabPageHeader(HOME_TAB_BOTS)
              BotsTabView({
                store: this.store,
                rev: this.rev,
                breakpoint: this.breakpoint,
                onOpenSession: () => this.onOpenSession()
              })
                .layoutWeight(1)
                .width('100%')
            }
            .width('100%')
            .height('100%')
          }
          .tabBar(this.tabBarItem(HOME_TABS[HOME_TAB_BOTS]))

          TabContent() {
            Column() {
              this.tabPageHeader(HOME_TAB_AGENTS)
              AgentsTabView({
                store: this.store,
                rev: this.rev,
                breakpoint: this.breakpoint,
                onOpenSession: () => this.onOpenSession()
              })
                .layoutWeight(1)
                .width('100%')
            }
            .width('100%')
            .height('100%')
          }
          .tabBar(this.tabBarItem(HOME_TABS[HOME_TAB_AGENTS]))

          TabContent() {
            Column() {
              this.tabPageHeader(HOME_TAB_WORKSPACES)
              WorkspacesTabView({
                store: this.store,
                rev: this.rev,
                breakpoint: this.breakpoint,
                inSplitPane: this.isInSplitPane(),
                onOpenNewWorkspace: () => {
                  this.createTargetHostId = this.resolveCreateTargetHostId();
                  this.showNewWorkspaceSheet = true;
                }
              })
                .layoutWeight(1)
                .width('100%')
            }
            .width('100%')
            .height('100%')
          }
          .tabBar(this.tabBarItem(HOME_TABS[HOME_TAB_WORKSPACES]))

          TabContent() {
            Column() {
              this.tabPageHeader(HOME_TAB_ME)
              MeTabView({
                store: this.store,
                rev: this.rev,
                breakpoint: this.breakpoint,
                onOpenPairSheet: () => {
                  this.store.openPairingSheet();
                }
              })
                .layoutWeight(1)
                .width('100%')
            }
            .width('100%')
            .height('100%')
          }
          .tabBar(this.tabBarItem(HOME_TABS[HOME_TAB_ME]))
        }
        .vertical(false)
        .scrollable(false)
        .animationDuration(0)
        .barOverlap(true)
        .barPosition(BarPosition.End)
        .divider({ mode: DividerMode.NONE, style: { strokeWidth: 0, color: Color.Transparent } })
        .attributeModifier(this.tabsModifier)
        .onAppear(() => {
          try {
            this.tabsController.preloadItems([HOME_TAB_BOTS, HOME_TAB_AGENTS, HOME_TAB_WORKSPACES, HOME_TAB_ME]);
          } catch {
            // Ignore on SDKs/environments where preloadItems is unavailable
          }
        })
        .onChange((index: number) => {
          if (index >= 0 && index < HOME_TABS.length) {
            if (index !== this.activeTab) {
              this.closeFilterSheets();
            }
            this.activeTab = index;
            this.store.setActiveTab(index);
          }
        })
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.orca_grouped'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .bindSheet(
          $$this.showFeedFilterSheet,
          this.feedFilterSheetBuilder(),
          orcaSheetOptions(this.breakpoint, SheetSize.FIT_CONTENT)
        )

        if (this.shouldShowPrimaryFab()) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(OrcaIconSize.XXL)
              .fontWeight(FontWeight.Medium)
              .fontColor([$r('app.color.orca_button_primary_fg')])
              .symbolEffect(new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP), this.fabBounce)
          }
          .width(56)
          .height(56)
          .margin(this.fabMargin())
          .animation({ curve: OrcaMotion.SPRING_BOUNCY })
          .transition(
            TransitionEffect.OPACITY.animation({ duration: 140, curve: Curve.EaseOut })
              .combine(TransitionEffect.scale({ x: 0.88, y: 0.88 }).animation({ duration: 140, curve: Curve.EaseOut }))
          )
          .stateEffect(false)
          .backgroundColor($r('app.color.orca_button_primary_bg'))
          .stateStyles({
            normal: {
              .opacity(1)
            },
            pressed: {
              .opacity(0.86)
            }
          })
          .shadow(OrcaShadow.FAB)
          .accessibilityText(
            this.activeTab === HOME_TAB_BOTS
              ? t('home.harmony.newBot')
              : (this.activeTab === HOME_TAB_AGENTS
                ? t('home.harmony.newAgentSession')
                : t('home.harmony.newWorkspace'))
          )
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .hoverEffect(HoverEffect.Scale)
          .onClick(() => this.triggerPrimaryFab())
        }

        // Dedicated 0x0 sheet anchors so each bindSheet has its own node
        Column().width(0).height(0)
          .bindSheet(
            $$this.newBotOpen,
            this.newBotSheetBuilder(),
            orcaSheetOptions(this.breakpoint, SheetSize.LARGE)
          )
        Column().width(0).height(0)
          .bindSheet(
            $$this.showBotsFilterSheet,
            this.botsFilterSheetBuilder(),
            orcaSheetOptions(this.breakpoint, SheetSize.FIT_CONTENT)
          )
        Column().width(0).height(0)
          .bindSheet(
            $$this.showAgentsFilterSheet,
            this.agentsFilterSheetBuilder(),
            orcaSheetOptions(this.breakpoint, SheetSize.FIT_CONTENT)
          )
        Column().width(0).height(0)
          .bindSheet(
            $$this.showWorkspacesFilterSheet,
            this.workspacesFilterSheetBuilder(),
            orcaSheetOptions(this.breakpoint, SheetSize.FIT_CONTENT)
          )
        Column().width(0).height(0)
          .bindSheet(
            $$this.showNewWorkspaceSheet,
            this.newWorkspaceSheetBuilder(),
            orcaSheetOptions(this.breakpoint, SheetSize.LARGE)
          )
        Column().width(0).height(0)
          .bindSheet(
            $$this.showNewAgentSheet,
            this.newAgentSheetBuilder(),
            orcaSheetOptions(this.breakpoint, SheetSize.LARGE)
          )
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onAreaChange((_old: Area, area: Area) => {
      const nextWidth = Number(area.width);
      if (nextWidth > 0 && nextWidth !== this.localWidthVp) {
        this.localWidthVp = nextWidth;
        this.updateTabsModifier();
      }
    })
    .keyboardShortcut('1', [ModifierKey.CTRL], () => {
      this.selectTab(HOME_TAB_FEED);
    })
    .keyboardShortcut('2', [ModifierKey.CTRL], () => {
      this.selectTab(HOME_TAB_BOTS);
    })
    .keyboardShortcut('3', [ModifierKey.CTRL], () => {
      this.selectTab(HOME_TAB_AGENTS);
    })
    .keyboardShortcut('4', [ModifierKey.CTRL], () => {
      this.selectTab(HOME_TAB_WORKSPACES);
    })
    .keyboardShortcut('5', [ModifierKey.CTRL], () => {
      this.selectTab(HOME_TAB_ME);
    })
    .keyboardShortcut('k', [ModifierKey.CTRL], () => {
      this.searchTrigger++;
    })
  }
}
