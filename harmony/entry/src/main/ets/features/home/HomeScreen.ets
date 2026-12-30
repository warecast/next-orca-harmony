import { deviceInfo } from '@kit.BasicServicesKit';
import { DividerMode, HdsTabs, HdsTabsAttribute, HdsTabsController, hdsMaterial } from '@kit.UIDesignKit';
import { BackendKind } from '../../backends/core/backend-types';
import { ShellStore } from '../../state/ShellStore';
import { t } from '../../i18n/harmony-i18n';
import { HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import {
  getWindowStorageString,
  setWindowStorageString,
  WINDOW_STORAGE_KEYS
} from '../../state/WindowStorageKeys';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { AppMotion } from '../../ui/AppMotion';
import { appSheetOptions } from '../../ui/AppSheet';
import { AppIconSize, AppRadius, AppShadow, AppSpacing, AppTypography } from '../../ui/AppTheme';
import { NewBotSheet } from '../bots/NewBotSheet';
import { MeTabView } from '../hosts/MeTabView';
import { AgentsFilterSheet } from './AgentsFilterSheet';
import { AgentsTabView } from './AgentsTabView';
import { BotsFilterSheet } from './BotsFilterSheet';
import { BotsTabView } from './BotsTabView';
import { FeedFilterSheet } from './FeedFilterSheet';
import { FeedStartSheet, FeedStartTarget } from './FeedStartSheet';
import { FeedTabView } from './FeedTabView';
import {
  HOME_TABS,
  HOME_TAB_AGENTS,
  HOME_TAB_BOTS,
  HOME_TAB_FEED,
  HOME_TAB_ME,
  HOME_TAB_USAGE,
  HOME_TAB_WORKSPACES,
  HomeTabItem
} from './HomeTabConfig';
import {
  canonicalTabForSlotIndex,
  resolveVisibleHomeTabIds,
  slotIndexForCanonicalTab
} from './home-tab-order';
import { HomeTopBar } from './HomeTopBar';
import { NewAgentSessionSheet } from './NewAgentSessionSheet';
import { NewWorkspaceSheet } from './NewWorkspaceSheet';
import { UsageTabView } from './UsageTabView';
import { WorkspacesFilterSheet } from './WorkspacesFilterSheet';
import { WorkspacesTabView } from './WorkspacesTabView';
import { appAccent } from '../../ui/AppAccentTheme';

class HomeTabsFloatingModifier implements AttributeModifier<HdsTabsAttribute> {
  private readonly smallWidthVp: number;
  private readonly mediumWidthVp: number;
  private readonly largeWidthVp: number;
  private readonly bottomMargin: number;
  private readonly adaptToHandedness: boolean;

  constructor(
    smallWidthVp: number,
    mediumWidthVp: number,
    largeWidthVp: number,
    bottomMargin: number,
    adaptToHandedness: boolean
  ) {
    this.smallWidthVp = smallWidthVp;
    this.mediumWidthVp = mediumWidthVp;
    this.largeWidthVp = largeWidthVp;
    this.bottomMargin = bottomMargin;
    this.adaptToHandedness = adaptToHandedness;
  }

  applyNormalAttribute(instance: HdsTabsAttribute): void {
    if (deviceInfo.sdkApiVersion >= 23) {
      instance.barFloatingStyle({
        barWidth: {
          smallWidth: this.smallWidthVp,
          mediumWidth: this.mediumWidthVp,
          largeWidth: this.largeWidthVp
        },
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

@ComponentV2
export struct HomeScreen {
  @Param shell: ShellStore = new ShellStore();
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Param navDepth: number = 0;
  @Event onOpenSettings: () => void = () => {};
  @Event onOpenPair: () => void = () => {};
  @Event onScanPair: () => void = () => {};
  @Event onOpenHost: (host: PairedHost) => void = () => {};
  @Event onOpenSession: () => void = () => {};
  @Event onOpenTasks: () => void = () => {};
  @Event onOpenProtocolHost: (backend: BackendKind, hostId: string, initialNewCwd?: string) => void = () => {};
  @Event onOpenProtocolTerminal: (backend: BackendKind, hostId: string, targetId: string) => void = () => {};

  private readonly tabsController: HdsTabsController = new HdsTabsController();
  private readonly metrics: WindowMetricsState = getWindowMetrics();

  @Local private activeTab: number = 0;
  @Local private showFeedFilterSheet: boolean = false;
  @Local private showBotsFilterSheet: boolean = false;
  @Local private showAgentsFilterSheet: boolean = false;
  @Local private showWorkspacesFilterSheet: boolean = false;
  @Local private newBotOpen: boolean = false;
  @Local private showNewWorkspaceSheet: boolean = false;
  @Local private showNewAgentSheet: boolean = false;
  @Local private showFeedStartSheet: boolean = false;
  private pendingFeedStartTarget: '' | FeedStartTarget = '';
  @Local private createTargetHostId: string = '';
  @Local private fabBounce: number = 0;
  @Local private tabBounceTrigger: number = -1;
  @Local private searchTrigger: number = 0;
  @Local private thumbSearchOpen: boolean = false;
  @Local private localWidthVp: number = 0;
  @Local private tabsModifier: HomeTabsFloatingModifier = new HomeTabsFloatingModifier(336, 400, 440, 8, true);

  private cachedTabsSmallWidth: number = 336;
  private cachedTabsMediumWidth: number = 400;
  private cachedTabsLargeWidth: number = 440;
  private cachedTabsBottomMargin: number = -1;
  private cachedTabsPhone: boolean = true;

  @Computed
  private get trackedBreakpoint(): BreakpointType {
    return this.metrics.windowBreakpoint;
  }

  @Computed
  private get trackedNavIndicatorHeight(): number {
    return this.metrics.navIndicatorHeightVp;
  }

  @Computed
  private get storeActiveTab(): number {
    return this.store.catalogStore.activeTab;
  }

  @Computed
  private get homeTabLayoutKey(): string {
    return this.visibleTabIds().join(',');
  }

  private visibleTabIds(): string[] {
    const _rev = this.shell.rev;
    void _rev;
    return resolveVisibleHomeTabIds(
      this.store.settingsState.homeTabOrder,
      this.store.settingsState.hiddenHomeTabs,
      this.store.hosts.length,
      this.shell.nonBackendHostCount('orca')
    );
  }

  private orderedTabs(): HomeTabItem[] {
    const ids = this.visibleTabIds();
    const result: HomeTabItem[] = [];
    for (let i = 0; i < ids.length; i++) {
      const found = HOME_TABS.find((tab: HomeTabItem) => tab.id === ids[i]);
      if (found) {
        result.push(found);
      }
    }
    return result.length > 0 ? result : HOME_TABS;
  }

  private currentSlotIndex(): number {
    return slotIndexForCanonicalTab(this.store.settingsState.homeTabOrder, this.activeTab, this.visibleTabIds());
  }

  @Monitor('homeTabLayoutKey')
  onHomeTabOrderChanged(): void {
    const tabs = this.orderedTabs();
    const stillVisible = tabs.some((tab: HomeTabItem) => tab.index === this.activeTab);
    if (!stillVisible) {
      this.activeTab = HOME_TAB_FEED;
      this.store.setActiveTab(HOME_TAB_FEED);
    }
    this.tabsController.changeIndex(this.currentSlotIndex());
  }

  @Computed
  private get trackedQuickActionSeq(): number {
    return this.metrics.pendingQuickActionSeq;
  }

  @Monitor('trackedQuickActionSeq')
  onPendingQuickActionSignal(): void {
    this.consumePendingQuickAction();
  }

  @Monitor('trackedBreakpoint', 'trackedNavIndicatorHeight')
  onWindowMetricsChanged(): void {
    this.updateTabsModifier();
  }

  @Monitor('storeActiveTab')
  onStoreActiveTabChanged(): void {
    if (this.store.activeTab !== this.activeTab) {
      this.closeFilterSheets();
      this.activeTab = this.store.activeTab;
      this.tabsController.changeIndex(this.currentSlotIndex());
    }
    this.consumePendingQuickAction();
  }

  private consumePendingQuickAction(): void {
    const action = (getWindowStorageString(WINDOW_STORAGE_KEYS.PENDING_QUICK_ACTION) || '').trim().toLowerCase();
    if (!action) {
      return;
    }
    setWindowStorageString(WINDOW_STORAGE_KEYS.PENDING_QUICK_ACTION, '');
    if (action === 'new' || action === 'voice') {
      this.showFeedStartSheet = true;
    } else if (action === 'terminal') {
      this.activeTab = HOME_TAB_AGENTS;
      this.store.setActiveTab(HOME_TAB_AGENTS);
      this.tabsController.changeIndex(this.currentSlotIndex());
    }
  }

  private updateTabsModifier(): void {
    const capWidthVp = this.localWidthVp > 0 ? Math.max(240, Math.floor(this.localWidthVp) - 24) : 0;
    const smallWidthVp = capWidthVp > 0 ? Math.min(372, capWidthVp) : 336;
    const mediumWidthVp = capWidthVp > 0 ? Math.min(400, capWidthVp) : 400;
    const largeWidthVp = capWidthVp > 0 ? Math.min(440, capWidthVp) : 440;
    const bottomMargin = Math.max(8, this.metrics.navIndicatorHeightVp);
    const isPhone = this.metrics.windowBreakpoint === 'sm';
    if (
      this.cachedTabsBottomMargin < 0 ||
      this.cachedTabsSmallWidth !== smallWidthVp ||
      this.cachedTabsMediumWidth !== mediumWidthVp ||
      this.cachedTabsLargeWidth !== largeWidthVp ||
      this.cachedTabsBottomMargin !== bottomMargin ||
      this.cachedTabsPhone !== isPhone
    ) {
      this.cachedTabsSmallWidth = smallWidthVp;
      this.cachedTabsMediumWidth = mediumWidthVp;
      this.cachedTabsLargeWidth = largeWidthVp;
      this.cachedTabsBottomMargin = bottomMargin;
      this.cachedTabsPhone = isPhone;
      this.tabsModifier = new HomeTabsFloatingModifier(
        smallWidthVp,
        mediumWidthVp,
        largeWidthVp,
        bottomMargin,
        isPhone
      );
    }
  }

  aboutToAppear(): void {
    this.activeTab = this.store.activeTab;
    this.updateTabsModifier();
    this.consumePendingQuickAction();
  }

  private isInSplitPane(): boolean {
    if (this.localWidthVp > 0) {
      return this.localWidthVp < 560;
    }
    return this.metrics.windowBreakpoint === 'lg' || this.metrics.windowBreakpoint === 'xl';
  }

  private closeFilterSheets(): void {
    this.showFeedFilterSheet = false;
    this.showBotsFilterSheet = false;
    this.showAgentsFilterSheet = false;
    this.showWorkspacesFilterSheet = false;
  }

  private selectTab(index: number): void {
    if (index < 0 || index >= HOME_TABS.length) {
      return;
    }
    const vis = this.visibleTabIds();
    const targetItem = HOME_TABS.find((tab: HomeTabItem) => tab.index === index);
    if (!targetItem || vis.indexOf(targetItem.id) < 0) {
      return;
    }
    if (index !== this.activeTab) {
      this.closeFilterSheets();
    }
    this.activeTab = index;
    this.tabsController.changeIndex(slotIndexForCanonicalTab(this.store.settingsState.homeTabOrder, index, vis));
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
    const bottomClearance = 68 + Math.max(8, this.metrics.navIndicatorHeightVp);
    return { right: 20, bottom: bottomClearance };
  }

  private shouldShowThumbBar(): boolean {
    const _rev = this.shell.rev;
    void _rev;
    const totalHosts = this.shell.totalHostCount();
    return (
      this.metrics.windowBreakpoint === 'sm' &&
      totalHosts > 0 &&
      (this.activeTab === HOME_TAB_FEED ||
        this.activeTab === HOME_TAB_BOTS ||
        this.activeTab === HOME_TAB_AGENTS ||
        this.activeTab === HOME_TAB_WORKSPACES)
    );
  }

  private thumbBarPlaceholder(): string {
    if (this.activeTab === HOME_TAB_FEED) {
      return t('home.harmony.searchFeed');
    }
    if (this.activeTab === HOME_TAB_BOTS) {
      return t('home.bots.search');
    }
    if (this.activeTab === HOME_TAB_WORKSPACES) {
      return t('home.harmony.searchWorkspaces');
    }
    return t('agents.search.placeholder');
  }

  private triggerThumbPrimaryAction(): void {
    if (this.activeTab === HOME_TAB_FEED) {
      this.pendingFeedStartTarget = '';
      this.showFeedStartSheet = true;
      return;
    }
    this.triggerPrimaryFab();
  }

  private shouldShowTopBarCreateAction(tabIndex: number): boolean {
    if (this.shouldShowThumbBar() && this.activeTab === tabIndex) {
      return false;
    }
    if (tabIndex === HOME_TAB_BOTS) {
      return this.store.hosts.length > 0;
    }
    if (tabIndex === HOME_TAB_AGENTS || tabIndex === HOME_TAB_WORKSPACES) {
      return this.store.connectedIds.length > 0;
    }
    return false;
  }

  private shouldShowPrimaryFab(): boolean {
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
    if (this.store.connectedIds.length === 0) {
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

  private runPendingFeedStartTarget(): void {
    const target = this.pendingFeedStartTarget;
    this.pendingFeedStartTarget = '';
    if (!target) {
      return;
    }
    this.createTargetHostId = this.resolveCreateTargetHostId();
    if (target === 'bot') {
      this.newBotOpen = true;
      return;
    }
    if (this.store.connectedIds.length === 0) {
      this.store.setBanner(t('home.harmony.connectComputerFirst'), false);
      return;
    }
    if (target === 'workspace') {
      this.showNewWorkspaceSheet = true;
    } else if (target === 'agent') {
      this.showNewAgentSheet = true;
    }
  }

  @Builder
  private tabPageHeader(tabIndex: number) {
    HomeTopBar({
      store: this.store,
      rev: this.activeTab === tabIndex ? this.rev : 0,
      breakpoint: this.metrics.windowBreakpoint,
      activeTab: tabIndex,
      title: this.store.tabLabel(tabIndex),
      hostCount: this.shell.totalHostCount(),
      connectedCount: this.shell.totalOnlineHostCount(),
      showSidebarButton: (this.metrics.windowBreakpoint !== 'xl' || this.metrics.isFloatingWindow) &&
        this.store.isSidebarVisibleTab(tabIndex) &&
        (
          this.navDepth === 0 ||
          this.store.deviceSidebarOpen ||
          (!this.metrics.isFloatingWindow && (
            this.metrics.windowBreakpoint === 'lg' ||
            (this.metrics.windowBreakpoint === 'md' && this.metrics.windowWidthVp >= 720)
          ))
        ),
      sidebarButtonOverlay: true,
      sidebarActive: this.store.deviceSidebarOpen,
      searchTrigger: this.activeTab === tabIndex ? this.searchTrigger : 0,
      compactThumbBarActive: this.shouldShowThumbBar() && this.activeTab === tabIndex,
      showPrimaryCreateAction: this.shouldShowTopBarCreateAction(tabIndex),
      onOpenFilter: () => this.openFilterSheetForTab(tabIndex),
      onToggleSidebar: () => this.store.toggleDeviceSidebar(),
      onOpenPairSheet: () => this.store.openPairingSheet(),
      onOpenFeedStart: () => {
        this.pendingFeedStartTarget = '';
        this.showFeedStartSheet = true;
      },
      onTriggerPrimaryCreate: () => this.triggerPrimaryFab()
    })
  }

  private tabBadgeCount(index: number): number {
    if (index === HOME_TAB_BOTS) {
      return this.store.botsNeedsYou;
    }
    if (index === HOME_TAB_AGENTS) {
      const _rev = this.shell.rev;
      void _rev;
      return this.shell.aggregateHostStats().pendingCount;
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
          badgeColor: $r('app.color.orca_destructive'),
          badgeSize: 16,
          fontSize: 10,
          color: $r('app.color.orca_on_destructive')
        }
      }) {
        if (tab.symbolIcon !== undefined) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(this.activeTab === tab.index ? (tab.symbolSelectedIcon ?? tab.symbolIcon) : tab.symbolIcon)
              .fontSize(20)
              .fontWeight(this.activeTab === tab.index ? FontWeight.Medium : FontWeight.Regular)
              .renderingStrategy(
                this.activeTab === tab.index
                  ? SymbolRenderingStrategy.MULTIPLE_OPACITY
                  : SymbolRenderingStrategy.SINGLE
              )
              .fontColor([
                this.activeTab === tab.index ? appAccent.accent : $r('app.color.orca_muted')
              ])
              .symbolEffect(
                new BounceSymbolEffect(EffectScope.LAYER, EffectDirection.UP),
                this.activeTab === tab.index ? this.tabBounceTrigger : -1
              )
          }
          .width(48)
          .height(28)
          .borderRadius(14)
          .backgroundColor(this.activeTab === tab.index ? appAccent.selectedBg : Color.Transparent)
          .animation({ duration: 180, curve: Curve.EaseOut })
        } else {
          Image(this.activeTab === tab.index ? (tab.selectedIcon ?? tab.icon) : tab.icon)
            .width(21)
            .height(21)
        }
      }
      .width(50)
      .height(28)

      Text(this.store.tabLabel(tab.index))
        .fontSize($r('app.float.orca_tablabel_size'))
        .fontWeight(this.activeTab === tab.index ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.activeTab === tab.index ? appAccent.accent : $r('app.color.orca_muted'))
        .padding({ left: 2, right: 2 })
        .textAlign(TextAlign.Center)
        .maxLines(1)
        .maxFontScale(1.15)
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
      rev: this.store.rev,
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
      rev: this.store.rev,
      onClose: () => {
        this.showBotsFilterSheet = false;
      }
    })
  }

  @Builder
  agentsFilterSheetBuilder() {
    AgentsFilterSheet({
      store: this.store,
      rev: this.store.rev,
      onClose: () => {
        this.showAgentsFilterSheet = false;
      }
    })
  }

  @Builder
  feedFilterSheetBuilder() {
    FeedFilterSheet({
      store: this.store,
      rev: this.store.rev,
      onClose: () => {
        this.showFeedFilterSheet = false;
      }
    })
  }

  @Builder
  workspacesFilterSheetBuilder() {
    WorkspacesFilterSheet({
      store: this.store,
      rev: this.store.rev,
      onClose: () => {
        this.showWorkspacesFilterSheet = false;
      }
    })
  }

  @Builder
  feedStartSheetBuilder() {
    FeedStartSheet({
      shell: this.shell,
      store: this.store,
      rev: this.rev,
      breakpoint: this.metrics.windowBreakpoint,
      onClose: () => {
        this.pendingFeedStartTarget = '';
        this.showFeedStartSheet = false;
      },
      onSelectAction: (target: FeedStartTarget) => {
        this.pendingFeedStartTarget = target;
        this.showFeedStartSheet = false;
      },
      onOpenBot: (row: HomeRow) => {
        this.pendingFeedStartTarget = '';
        this.showFeedStartSheet = false;
        if (row.hostId && row.botId) {
          void this.store.openBotDetail(row.hostId, row.botId);
          this.store.openRoute({ kind: 'bot-detail', hostId: row.hostId, botId: row.botId });
        }
      },
      onOpenProtocolHost: (backend: BackendKind, hostId: string) => {
        this.pendingFeedStartTarget = '';
        this.showFeedStartSheet = false;
        this.onOpenProtocolHost(backend, hostId);
      },
      onOpenAddHost: () => {
        this.pendingFeedStartTarget = '';
        this.showFeedStartSheet = false;
        this.store.openPairingSheet();
      }
    })
  }

  @Builder
  newWorkspaceSheetBuilder() {
    NewWorkspaceSheet({
      store: this.store,
      rev: this.store.rev,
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
      rev: this.store.rev,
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

  @Builder
  private tabContentBody(tabIndex: number) {
    if (tabIndex === HOME_TAB_FEED) {
      Column() {
        this.tabPageHeader(HOME_TAB_FEED)
        FeedTabView({
          shell: this.shell,
          store: this.store,
          rev: this.activeTab === HOME_TAB_FEED ? this.rev : 0,
          breakpoint: this.metrics.windowBreakpoint,
          inSplitPane: this.isInSplitPane(),
          onOpenProtocolTerminal: (backend: BackendKind, hostId: string, targetId: string) => {
            this.onOpenProtocolTerminal(backend, hostId, targetId);
          }
        })
          .layoutWeight(1)
          .width('100%')
      }
      .width('100%')
      .height('100%')
    } else if (tabIndex === HOME_TAB_BOTS) {
      Column() {
        this.tabPageHeader(HOME_TAB_BOTS)
        BotsTabView({
          shell: this.shell,
          store: this.store,
          rev: this.activeTab === HOME_TAB_BOTS ? this.rev : 0,
          breakpoint: this.metrics.windowBreakpoint,
          inSplitPane: this.isInSplitPane(),
          onOpenSession: () => this.onOpenSession()
        })
          .layoutWeight(1)
          .width('100%')
      }
      .width('100%')
      .height('100%')
    } else if (tabIndex === HOME_TAB_AGENTS) {
      Column() {
        this.tabPageHeader(HOME_TAB_AGENTS)
        AgentsTabView({
          shell: this.shell,
          store: this.store,
          rev: this.activeTab === HOME_TAB_AGENTS ? this.rev : 0,
          breakpoint: this.metrics.windowBreakpoint,
          inSplitPane: this.isInSplitPane(),
          onOpenSession: () => this.onOpenSession(),
          onOpenProtocolHost: (backend: BackendKind, hostId: string, initialNewCwd?: string) => {
            this.onOpenProtocolHost(backend, hostId, initialNewCwd);
          },
          onOpenProtocolTerminal: (backend: BackendKind, hostId: string, targetId: string) => {
            this.onOpenProtocolTerminal(backend, hostId, targetId);
          }
        })
          .layoutWeight(1)
          .width('100%')
      }
      .width('100%')
      .height('100%')
    } else if (tabIndex === HOME_TAB_WORKSPACES) {
      Column() {
        this.tabPageHeader(HOME_TAB_WORKSPACES)
        WorkspacesTabView({
          shell: this.shell,
          store: this.store,
          rev: this.activeTab === HOME_TAB_WORKSPACES ? this.rev : 0,
          breakpoint: this.metrics.windowBreakpoint,
          embeddedInTab: true,
          onOpenNewWorkspace: () => {
            this.createTargetHostId = this.resolveCreateTargetHostId();
            this.showNewWorkspaceSheet = true;
          },
          onOpenSession: () => this.onOpenSession(),
          onOpenProtocolHost: (backend: BackendKind, hostId: string, initialNewCwd?: string) => {
            this.onOpenProtocolHost(backend, hostId, initialNewCwd);
          },
          onOpenProtocolTerminal: (backend: BackendKind, hostId: string, targetId: string) => {
            this.onOpenProtocolTerminal(backend, hostId, targetId);
          }
        })
          .layoutWeight(1)
          .width('100%')
      }
      .width('100%')
      .height('100%')
    } else if (tabIndex === HOME_TAB_USAGE) {
      Column() {
        this.tabPageHeader(HOME_TAB_USAGE)
        UsageTabView({
          store: this.store,
          rev: this.activeTab === HOME_TAB_USAGE ? this.rev : 0,
          breakpoint: this.metrics.windowBreakpoint,
          inSplitPane: this.isInSplitPane(),
          active: this.activeTab === HOME_TAB_USAGE,
          onOpenPairSheet: () => {
            this.store.openPairingSheet();
          }
        })
          .layoutWeight(1)
          .width('100%')
      }
      .width('100%')
      .height('100%')
    } else {
      Column() {
        this.tabPageHeader(HOME_TAB_ME)
        MeTabView({
          shell: this.shell,
          rev: this.activeTab === HOME_TAB_ME ? this.rev : 0,
          breakpoint: this.metrics.windowBreakpoint,
          inSplitPane: this.isInSplitPane(),
          navDepth: this.navDepth,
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
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.BottomEnd }) {
        HdsTabs({ controller: this.tabsController, index: this.currentSlotIndex(), barPosition: BarPosition.End }) {
          ForEach(this.orderedTabs(), (tab: HomeTabItem) => {
            TabContent() {
              this.tabContentBody(tab.index)
            }
            .tabBar(this.tabBarItem(tab))
          }, (tab: HomeTabItem) => `home-tab:${tab.id}`)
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
            this.tabsController.preloadItems([1, 2, 3, 4]);
          } catch {
            // Ignore on SDKs/environments where preloadItems is unavailable
          }
        })
        .onChange((slotIdx: number) => {
          const vis = this.visibleTabIds();
          if (slotIdx >= 0 && slotIdx < vis.length) {
            const canonicalIdx = canonicalTabForSlotIndex(this.store.settingsState.homeTabOrder, slotIdx, vis);
            if (canonicalIdx !== this.activeTab) {
              this.closeFilterSheets();
              this.tabBounceTrigger = this.tabBounceTrigger < 0 ? 1 : this.tabBounceTrigger + 1;
            }
            this.activeTab = canonicalIdx;
            this.store.setActiveTab(canonicalIdx);
          }
        })
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.orca_grouped'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .bindSheet(
          this.showFeedFilterSheet!!,
          this.feedFilterSheetBuilder(),
          appSheetOptions(this.metrics.windowBreakpoint, SheetSize.FIT_CONTENT)
        )

        if (this.shouldShowThumbBar()) {
          Column({ space: AppSpacing.XS }) {
            if (this.thumbSearchOpen) {
              Row({ space: AppSpacing.XS }) {
                Search({
                  value: this.store.getSearchQueryForTab(this.activeTab),
                  placeholder: this.thumbBarPlaceholder()
                })
                  .cancelButton({ style: CancelButtonStyle.INPUT })
                  .layoutWeight(1)
                  .height(38)
                  .onChange((q: string) => {
                    this.store.setSearchQueryForTab(this.activeTab, q);
                  })

                Button(t('common.cancel'), { type: ButtonType.Capsule })
                  .height(34)
                  .padding({ left: 10, right: 10 })
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontColor($r('app.color.orca_muted'))
                  .backgroundColor(Color.Transparent)
                  .onClick(() => {
                    this.thumbSearchOpen = false;
                  })
              }
              .width('100%')
              .padding({ left: AppSpacing.SM, right: AppSpacing.XS, top: 4, bottom: 4 })
              .borderRadius(AppRadius.FLOATING)
              .backgroundColor($r('app.color.orca_composer_surface'))
              .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
              .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
              .shadow(AppShadow.RAISED)
            }

            Row({ space: AppSpacing.XS }) {
              Badge({
                count: this.store.activeFilterCountForTab(this.activeTab),
                maxCount: 99,
                position: BadgePosition.RightTop,
                style: {
                  badgeColor: appAccent.accent,
                  badgeSize: 14,
                  fontSize: 9,
                  color: $r('app.color.orca_button_primary_fg')
                }
              }) {
                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
                    .fontSize(AppIconSize.LG)
                    .fontColor([$r('app.color.orca_foreground')])
                }
                .width(40)
                .height(40)
                .padding(0)
                .backgroundColor(Color.Transparent)
                .accessibilityText(t('agents.filterSheet.title'))
                .onClick(() => this.openFilterSheetForTab(this.activeTab))
              }
              .width(40)
              .height(40)

              Button({ type: ButtonType.Capsule }) {
                Row({ space: AppSpacing.XS }) {
                  SymbolGlyph($r('sys.symbol.magnifyingglass'))
                    .fontSize(AppIconSize.MD)
                    .fontColor([$r('app.color.orca_muted')])
                  Text(
                    this.store.getSearchQueryForTab(this.activeTab).trim().length > 0
                      ? this.store.getSearchQueryForTab(this.activeTab)
                      : this.thumbBarPlaceholder()
                  )
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontColor(
                      this.store.getSearchQueryForTab(this.activeTab).trim().length > 0
                        ? $r('app.color.orca_foreground')
                        : $r('app.color.orca_muted')
                    )
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
              .height(40)
              .layoutWeight(1)
              .padding({ left: 12, right: 12 })
              .backgroundColor($r('app.color.orca_composer_control'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .onClick(() => {
                this.store.kits?.haptics.impact('selection');
                this.thumbSearchOpen = !this.thumbSearchOpen;
              })

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(AppIconSize.LG)
                  .fontWeight(FontWeight.Medium)
                  .fontColor([$r('app.color.orca_button_primary_fg')])
              }
              .width(40)
              .height(40)
              .padding(0)
              .backgroundColor(Color.Transparent)
              .linearGradient({
                angle: 150,
                colors: [[appAccent.gradientStart, 0.0], [appAccent.gradientEnd, 1.0]]
              })
              .border({ width: 0.5, color: '#26FFFFFF' })
              .shadow({ radius: 8, color: appAccent.glowColor, offsetX: 0, offsetY: 2 })
              .clip(true)
              .accessibilityText(
                this.activeTab === HOME_TAB_BOTS
                  ? t('home.harmony.newBot')
                  : (this.activeTab === HOME_TAB_FEED
                    ? t('home.feed.startAction')
                    : t('home.harmony.newAgentSession'))
              )
              .onClick(() => this.triggerThumbPrimaryAction())
            }
            .width('100%')
            .padding({ left: 6, right: 6, top: 6, bottom: 6 })
            .borderRadius(AppRadius.FLOATING)
            .backgroundColor($r('app.color.orca_composer_surface'))
            .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
            .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
            .shadow(AppShadow.RAISED)
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .padding({ left: 12, right: 12 })
          .margin({ bottom: 64 + Math.max(8, this.metrics.navIndicatorHeightVp) })
        }

        if (this.shouldShowPrimaryFab()) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(AppIconSize.XXL)
              .fontWeight(FontWeight.Medium)
              .fontColor([$r('app.color.orca_button_primary_fg')])
              .symbolEffect(new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP), this.fabBounce)
          }
          .width(56)
          .height(56)
          .margin(this.fabMargin())
          .transition(
            TransitionEffect.OPACITY.animation({ duration: 140, curve: Curve.EaseOut })
              .combine(TransitionEffect.scale({ x: 0.88, y: 0.88 }).animation({ duration: 140, curve: Curve.EaseOut }))
          )
          .stateEffect(false)
          .backgroundColor(Color.Transparent)
          .linearGradient({
            angle: 150,
            colors: [[appAccent.gradientStart, 0.0], [appAccent.gradientEnd, 1.0]]
          })
          .border({ width: 0.5, color: '#26FFFFFF' })
          .clip(true)
          .stateStyles({
            normal: {
              .opacity(1)
            },
            pressed: {
              .opacity(0.86)
            }
          })
          .shadow({ radius: 14, color: appAccent.glowColor, offsetX: 0, offsetY: 5 })
          .accessibilityText(
            this.activeTab === HOME_TAB_BOTS
              ? t('home.harmony.newBot')
              : t('home.harmony.newAgentSession')
          )
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .hoverEffect(HoverEffect.Scale)
          .onClick(() => this.triggerPrimaryFab())
        }

        // Dedicated 0x0 sheet anchors so each bindSheet has its own node
        Column().width(0).height(0)
          .bindSheet(
            this.newBotOpen!!,
            this.newBotSheetBuilder(),
            appSheetOptions(this.metrics.windowBreakpoint, SheetSize.LARGE)
          )
        Column().width(0).height(0)
          .bindSheet(
            this.showBotsFilterSheet!!,
            this.botsFilterSheetBuilder(),
            appSheetOptions(this.metrics.windowBreakpoint, SheetSize.FIT_CONTENT)
          )
        Column().width(0).height(0)
          .bindSheet(
            this.showAgentsFilterSheet!!,
            this.agentsFilterSheetBuilder(),
            appSheetOptions(this.metrics.windowBreakpoint, SheetSize.FIT_CONTENT)
          )
        Column().width(0).height(0)
          .bindSheet(
            this.showWorkspacesFilterSheet!!,
            this.workspacesFilterSheetBuilder(),
            appSheetOptions(this.metrics.windowBreakpoint, SheetSize.FIT_CONTENT)
          )
        Column().width(0).height(0)
          .bindSheet(
            this.showNewWorkspaceSheet!!,
            this.newWorkspaceSheetBuilder(),
            appSheetOptions(this.metrics.windowBreakpoint, SheetSize.LARGE)
          )
        Column().width(0).height(0)
          .bindSheet(
            this.showNewAgentSheet!!,
            this.newAgentSheetBuilder(),
            appSheetOptions(this.metrics.windowBreakpoint, SheetSize.LARGE)
          )
        Column().width(0).height(0)
          .bindSheet(
            this.showFeedStartSheet!!,
            this.feedStartSheetBuilder(),
            appSheetOptions(this.metrics.windowBreakpoint, SheetSize.FIT_CONTENT, () => {
              this.runPendingFeedStartTarget();
            })
          )
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(appAccent.pageBg)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onAreaChange((_old: Area, area: Area) => {
      const rawWidth = Number(area.width);
      if (rawWidth > 0) {
        const bucketWidth = Math.floor(rawWidth / 8) * 8;
        const quantizedWidth = bucketWidth > 0 ? bucketWidth : Math.floor(rawWidth);
        if (quantizedWidth !== this.localWidthVp) {
          this.localWidthVp = quantizedWidth;
          this.updateTabsModifier();
        }
      }
    })
    .keyboardShortcut('1', [ModifierKey.CTRL], () => {
      const vis = this.visibleTabIds();
      if (vis.length >= 1) {
        this.selectTab(canonicalTabForSlotIndex(this.store.settingsState.homeTabOrder, 0, vis));
      }
    })
    .keyboardShortcut('2', [ModifierKey.CTRL], () => {
      const vis = this.visibleTabIds();
      if (vis.length >= 2) {
        this.selectTab(canonicalTabForSlotIndex(this.store.settingsState.homeTabOrder, 1, vis));
      }
    })
    .keyboardShortcut('3', [ModifierKey.CTRL], () => {
      const vis = this.visibleTabIds();
      if (vis.length >= 3) {
        this.selectTab(canonicalTabForSlotIndex(this.store.settingsState.homeTabOrder, 2, vis));
      }
    })
    .keyboardShortcut('4', [ModifierKey.CTRL], () => {
      const vis = this.visibleTabIds();
      if (vis.length >= 4) {
        this.selectTab(canonicalTabForSlotIndex(this.store.settingsState.homeTabOrder, 3, vis));
      }
    })
    .keyboardShortcut('5', [ModifierKey.CTRL], () => {
      const vis = this.visibleTabIds();
      if (vis.length >= 5) {
        this.selectTab(canonicalTabForSlotIndex(this.store.settingsState.homeTabOrder, 4, vis));
      }
    })
    .keyboardShortcut('6', [ModifierKey.CTRL], () => {
      const vis = this.visibleTabIds();
      if (vis.length >= 6) {
        this.selectTab(canonicalTabForSlotIndex(this.store.settingsState.homeTabOrder, 5, vis));
      }
    })
    .keyboardShortcut('k', [ModifierKey.CTRL], () => {
      this.searchTrigger++;
    })
  }
}
