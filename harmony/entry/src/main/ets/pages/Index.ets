import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { KeyboardAvoidMode } from '@kit.ArkUI';
import { AppStore, connectionStateLabel } from '../state/AppStore';
import { getWindowMetrics, WindowMetricsState } from '../state/WindowMetricsState';
import {
  getWindowStorageString,
  setWindowStorageString,
  WINDOW_STORAGE_KEYS
} from '../state/WindowStorageKeys';
import { AppNavigator } from '../navigation/AppNavigator';
import { AppRouteCommand, BotDetailRouteParam, BotGroupRouteParam, BreakpointType, BrowserRouteParam, HerdrHostRouteParam, HerdrPairRouteParam, HerdrTerminalRouteParam, HostRouteParam, ROUTE_BOT_DETAIL, ROUTE_BOT_GROUP, ROUTE_BROWSER, ROUTE_CONFIRM, ROUTE_DETAIL_HOME, ROUTE_FILES, ROUTE_HERDR_HOST, ROUTE_HERDR_PAIR, ROUTE_HERDR_TERMINAL, ROUTE_HOST, ROUTE_MCP, ROUTE_ONBOARDING, ROUTE_PAIR, ROUTE_SESSION, ROUTE_SETTINGS, ROUTE_SETTINGS_ABOUT, ROUTE_SETTINGS_APPEARANCE, ROUTE_SETTINGS_CHAT, ROUTE_SETTINGS_DEFAULT_AGENT_VIEW, ROUTE_SETTINGS_DEMO_MODE, ROUTE_SETTINGS_DEVICES, ROUTE_SETTINGS_DIAGNOSTICS, ROUTE_SETTINGS_NOTIFICATIONS, ROUTE_SETTINGS_ORCA, ROUTE_SETTINGS_PROTOCOLS, ROUTE_SETTINGS_SECURITY, ROUTE_SETTINGS_TAILSCALE, ROUTE_SETTINGS_TERMINAL, ROUTE_SETTINGS_USAGE, ROUTE_SETTINGS_WORKSPACES, ROUTE_SOURCE_CONTROL, ROUTE_TASKS, ROUTE_TMUX_HOST, ROUTE_TMUX_PAIR, ROUTE_TMUX_TERMINAL, SessionRouteParam, TasksRouteParam, TmuxHostRouteParam, TmuxPairRouteParam, TmuxTerminalRouteParam, WorkspaceToolParam } from '../navigation/Routes';
import { t } from '../i18n/harmony-i18n';
import { buildI18nParams } from '../state/SettingsState';
import { PairedHost } from '../persistence/host-store';
import {
  createEmptyLaunchPlace,
  LaunchPlaceRecord,
  loadLaunchPlace,
  saveLaunchPlace
} from '../persistence/launch-place-store';
import { systemKits } from '../platform/system-kits-facade';
import { dismissHarmonySnackBar, showHarmonySnackBar, showToastMessage } from '../ui/Feedback';
import { OrcaMotion } from '../ui/OrcaMotion';
import { OrcaGroupedCard, OrcaIconButton, OrcaPrimaryButton, OrcaSecondaryButton } from '../ui/OrcaPrimitives';
import { appAccent } from '../ui/AppAccentTheme';
import {
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTouch,
  OrcaTypography,
  orcaScrollBarState,
  orcaScrollBarWidth
} from '../ui/OrcaTheme';
import { OrcaActivityGlyph, OrcaLiveState, normalizeOrcaLiveState } from '../ui/OrcaStatusIndicator';
import { StatusDot } from '../ui/StatusViews';
import { OnboardingScreen } from '../features/onboarding/OnboardingScreen';
import { HomeRow, relativePathInsideRoot } from '../mobile/orca-mobile';
import { resolveAgentIcon } from '../mobile/agent-icons';
import { FeedItemModel } from '../application/feed-action-service';
import { Workspace } from '../application/agent-catalog-service';
import { HomeScreen } from '../features/home/HomeScreen';
import { UsageTabView } from '../features/home/UsageTabView';
import { WorkspacesScreen } from '../features/home/WorkspacesScreen';
import { PageHeaderBar } from '../ui/StatusViews';
import { DeviceSidebar } from '../features/home/DeviceSidebar';
import { HostScreen } from '../features/hosts/HostScreen';
import { DevicesTabView } from '../features/hosts/DevicesTabView';
import { SessionScreen } from '../features/session/SessionScreen';
import { PairingScreen } from '../features/pairing/PairingScreen';
import { PairConfirmScreen } from '../features/pairing/PairConfirmScreen';
import { TasksScreen } from '../features/tasks/TasksScreen';
import { BotDetailScreen } from '../features/bots/BotDetailScreen';
import { BotGroupRoomScreen } from '../features/bots/BotGroupRoomScreen';
import { SourceControlScreen } from '../features/source-control/SourceControlScreen';
import { FilesScreen } from '../features/files/FilesScreen';
import { McpServersScreen } from '../features/mcp/McpServersScreen';
import { BrowserScreen } from '../features/browser/BrowserScreen';
import { SettingsScreen } from '../features/settings/SettingsScreen';
import { OrcaSettings } from '../features/settings/OrcaSettings';
import { ProtocolsSettings } from '../features/settings/ProtocolsSettings';
import { DefaultAgentViewSettings } from '../features/settings/DefaultAgentViewSettings';
import { ChatSettings } from '../features/settings/ChatSettings';
import { AppearanceSettings } from '../features/settings/AppearanceSettings';
import { NotificationSettings } from '../features/settings/NotificationSettings';
import { TerminalSettings } from '../features/settings/TerminalSettings';
import { SecuritySettings } from '../features/settings/SecuritySettings';
import { DiagnosticsSettings } from '../features/settings/DiagnosticsSettings';
import { AboutSettings } from '../features/settings/AboutSettings';
import { TailscaleSettings } from '../features/settings/TailscaleSettings';
import { DemoModeSettings } from '../features/settings/DemoModeSettings';
import { herdrStore } from '../backends/herdr/herdr-session-store';
import { HerdrPairScreen } from '../features/herdr/HerdrPairScreen';
import { HerdrHostScreen } from '../features/herdr/HerdrHostScreen';
import { HerdrTerminalScreen } from '../features/herdr/HerdrTerminalScreen';
import { tmuxStore } from '../backends/tmux/tmux-session-store';
import { TmuxPairScreen } from '../features/tmux/TmuxPairScreen';
import { TmuxHostScreen } from '../features/tmux/TmuxHostScreen';
import { TmuxTerminalScreen } from '../features/tmux/TmuxTerminalScreen';

interface QuickResumeEntry {
  key: string;
  title: string;
  subtitle: string;
  age: string;
  liveState: OrcaLiveState;
  needsYou: boolean;
  agentId: string;
  feedItem: FeedItemModel | null;
  catalogRow: HomeRow | null;
}

@Entry
@ComponentV2
struct Index {
  private readonly store: AppStore = new AppStore();
  private readonly nav: AppNavigator = new AppNavigator();
  private readonly metrics: WindowMetricsState = getWindowMetrics();
  private lastShownBannerSeq: number = 0;
  private bannerShowing: boolean = false;
  private bannerAutoClearTimer: number = -1;
  private lastToastSequence: number = 0;
  private lastActiveTab: number = 0;

  @Local private showOnboarding: boolean = false;
  @Local private navDepth: number = 0;
  @Local private sidebarBounce: number = 0;
  @Local private splitSidebarCollapsed: boolean = false;

  private storeInitialized: boolean = false;
  private syncingSplitDetailRoot: boolean = false;
  private restoringLaunchPlace: boolean = false;
  private abilityContext: common.UIAbilityContext | null = null;

  @Computed
  private get breakpoint(): BreakpointType {
    return this.metrics.windowBreakpoint;
  }

  @Computed
  private get is2in1(): boolean {
    return this.metrics.is2in1;
  }

  @Computed
  private get isFloatingWindow(): boolean {
    return this.metrics.isFloatingWindow;
  }

  @Computed
  private get windowWidthVp(): number {
    return this.metrics.windowWidthVp;
  }

  @Computed
  private get statusBarHeightVp(): number {
    return this.metrics.statusBarHeightVp;
  }

  @Computed
  private get navIndicatorHeightVp(): number {
    return this.metrics.navIndicatorHeightVp;
  }

  @Computed
  private get cutoutLeftVp(): number {
    return this.metrics.cutoutLeftVp;
  }

  @Computed
  private get cutoutRightVp(): number {
    return this.metrics.cutoutRightVp;
  }

  @Computed
  private get isAppForeground(): boolean {
    return this.metrics.appForeground;
  }

  @Computed
  private get hostCount(): number {
    return this.store.catalogStore.hosts.length;
  }

  @Computed
  private get activeTab(): number {
    return this.store.catalogStore.activeTab;
  }

  @Computed
  private get deviceSidebarOpen(): boolean {
    return this.store.catalogStore.deviceSidebarOpen;
  }

  private isXlSplit(): boolean {
    return !this.isFloatingWindow && this.breakpoint === 'xl';
  }

  private isSplitEligible(): boolean {
    if (this.isFloatingWindow) {
      return false;
    }
    if (this.breakpoint === 'xl' || this.breakpoint === 'lg') {
      return true;
    }
    return this.breakpoint === 'md' && this.windowWidthVp >= 720;
  }

  private setSplitSidebarCollapsed(collapsed: boolean): void {
    if (this.splitSidebarCollapsed === collapsed) {
      return;
    }
    this.store.kits?.haptics.impact('selection');
    try {
      this.getUIContext().animateTo({ curve: OrcaMotion.SPRING_SMOOTH }, () => {
        this.splitSidebarCollapsed = collapsed;
      });
    } catch {
      this.splitSidebarCollapsed = collapsed;
    }
  }

  private showEmbeddedXlSidebar(): boolean {
    return this.isXlSplit() && !this.splitSidebarCollapsed;
  }

  private shouldShowFloatingSidebarButton(): boolean {
    return !this.isXlSplit() &&
      !this.splitSidebarCollapsed &&
      this.store.isSidebarVisibleTab(this.activeTab) &&
      (this.navDepth === 0 || this.deviceSidebarOpen || this.isSplitEligible());
  }

  @Computed
  private get storeToastSequence(): number {
    return this.store.toastSequence;
  }

  @Computed
  private get trackedBannerSeq(): number {
    return this.store.bannerSeq;
  }

  @Computed
  private get trackedBannerMessage(): string {
    return this.store.settingsState.demoModeEnabled ? '' : this.store.bannerMessage;
  }

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.abilityContext = context;
    try {
      this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    } catch {
      // Ignore if keyboard avoid mode is unavailable
    }

    this.nav.setListener(() => {
      const prevDepth = this.navDepth;
      this.navDepth = this.nav.depth();
      this.store.setNavDepth(this.navDepth);
      if (this.navDepth === 0 || this.nav.currentRoute() !== ROUTE_SESSION) {
        this.splitSidebarCollapsed = false;
      }
      if (this.navDepth > prevDepth && !this.isSplitEligible() && this.store.deviceSidebarOpen) {
        this.store.setDeviceSidebarOpen(false);
      }
      if (!this.syncingSplitDetailRoot && this.isXlSplit() && !this.showOnboarding && this.navDepth === 0) {
        this.ensureSplitDetailRoot();
      }
      if (this.storeInitialized && !this.syncingSplitDetailRoot && !this.restoringLaunchPlace) {
        this.persistCurrentLaunchPlace();
      }
    });

    this.lastToastSequence = this.store.toastSequence;
    this.store.onToastMessage = (message: string) => {
      this.lastToastSequence = this.store.toastSequence;
      if (this.store.demoModeEnabled) {
        return;
      }
      try {
        showToastMessage(message, 2200, this.getUIContext());
      } catch {
        // Ignore if UI context is not attached yet
      }
    };

    this.store.onRouteCommand = (command: AppRouteCommand) => {
      this.dispatchRouteCommand(command);
    };

    this.store.onOpenRouteCallback = (route: string) => {
      if (route === 'host') {
        this.dispatchRouteCommand({ kind: 'host', hostId: this.store.currentHost?.id ?? '' });
      } else if (route === 'session') {
        this.dispatchRouteCommand({
          kind: 'session',
          hostId: this.store.currentHost?.id ?? '',
          worktreeId: this.store.selectedWorkspace,
          sessionKey: this.store.currentSession?.id ?? ''
        });
      } else if (route === 'pair' || route === 'confirm' || route === 'mcp') {
        this.dispatchRouteCommand({ kind: route });
      } else if (route === 'tasks') {
        this.dispatchRouteCommand({
          kind: 'tasks',
          hostId: this.store.taskHost || this.store.currentHost?.id || ''
        });
      } else if (route === 'bot-detail') {
        this.dispatchRouteCommand({
          kind: 'bot-detail',
          hostId: this.store.activeBotRow?.hostId ?? this.store.activeBotHostId ?? this.store.currentHost?.id ?? '',
          botId: this.store.activeBotRow?.botId ?? this.store.activeBotId ?? ''
        });
      } else if (
        route === 'settings' ||
        route === ROUTE_SETTINGS_DEFAULT_AGENT_VIEW ||
        route === ROUTE_SETTINGS_APPEARANCE ||
        route === ROUTE_SETTINGS_CHAT ||
        route === ROUTE_SETTINGS_NOTIFICATIONS ||
        route === ROUTE_SETTINGS_TERMINAL ||
        route === ROUTE_SETTINGS_SECURITY ||
        route === ROUTE_SETTINGS_DIAGNOSTICS ||
        route === ROUTE_SETTINGS_ABOUT ||
        route === ROUTE_SETTINGS_TAILSCALE ||
        route === ROUTE_SETTINGS_DEMO_MODE ||
        route === ROUTE_SETTINGS_DEVICES ||
        route === ROUTE_SETTINGS_PROTOCOLS ||
        route === ROUTE_SETTINGS_ORCA ||
        route === ROUTE_SETTINGS_WORKSPACES ||
        route === ROUTE_SETTINGS_USAGE
      ) {
        this.dispatchRouteCommand({ kind: 'settings', route: route });
      } else if (route === 'source-control' || route === ROUTE_SOURCE_CONTROL) {
        this.dispatchRouteCommand({
          kind: 'source-control',
          hostId: this.store.currentHost?.id ?? '',
          workspaceId: this.store.selectedWorkspace,
          workspaceName: '',
          workspacePath: ''
        });
      } else if (route === 'files' || route === ROUTE_FILES) {
        this.dispatchRouteCommand({
          kind: 'files',
          hostId: this.store.currentHost?.id ?? '',
          workspaceId: this.store.selectedWorkspace,
          workspaceName: '',
          workspacePath: ''
        });
      }
    };

    herdrStore.init(context);
    herdrStore.setClipboardListener((_text: string) => {
      showToastMessage(t('tmux.terminal.copySuccess'), 1800, this.getUIContext());
    });
    herdrStore.setExternalHooks({
      onStateChanged: () => {
        if (this.storeInitialized) {
          void this.store.feedStore.syncFormWidgetStatus(false);
        }
      },
      onAttention: (hostId: string, hostName: string, terminalAddress: string, title: string, detail: string) => {
        void this.store.service?.notifications.publishExternalAttention({
          key: `herdr:${hostId}:${terminalAddress}`,
          backend: 'herdr',
          hostId,
          hostName,
          targetId: terminalAddress,
          title,
          body: detail
        });
      }
    });
    herdrStore.connectAllIdleHosts();

    tmuxStore.init(context);
    tmuxStore.setClipboardListener((_text: string) => {
      showToastMessage(t('tmux.terminal.copySuccess'), 1800, this.getUIContext());
    });
    tmuxStore.setExternalHooks({
      onStateChanged: () => {
        if (this.storeInitialized) {
          void this.store.feedStore.syncFormWidgetStatus(false);
        }
      },
      onAttention: (hostId: string, hostName: string, paneId: string, title: string, detail: string) => {
        void this.store.service?.notifications.publishExternalAttention({
          key: `tmux:${hostId}:${paneId}`,
          backend: 'tmux',
          hostId,
          hostName,
          targetId: paneId,
          title,
          body: detail
        });
      }
    });
    tmuxStore.connectAllIdleHosts();

    void this.store.init(context, systemKits).then(() => {
      this.store.service?.setNetworkRecoveryHook(() => {
        herdrStore.onNetworkAvailable();
        tmuxStore.onNetworkAvailable();
      });
      this.storeInitialized = true;
      this.lastActiveTab = this.store.activeTab;
      this.showOnboarding = !this.store.onboardingCompleted && this.store.hosts.length === 0 && herdrStore.listHosts().length === 0 && tmuxStore.listHosts().length === 0;
      this.restoreLaunchPlaceIfNeeded();
      this.ensureSplitDetailRoot();
      this.consumePendingTab();
      void this.store.feedStore.syncFormWidgetStatus(false);
    }).catch((err: Error) => {
      this.storeInitialized = true;
      this.store.setBanner(err?.message || 'Initialization failed', true);
    });
  }

  onPageShow(): void {
    if (this.storeInitialized) {
      this.consumePendingTab();
    }
  }

  @Computed
  private get trackedPendingTabSeq(): number {
    return getWindowMetrics().pendingTabSeq;
  }

  @Monitor('trackedPendingTabSeq')
  private onPendingTabSignal(): void {
    if (this.storeInitialized) {
      this.consumePendingTab();
    }
  }

  @Monitor('isAppForeground')
  private onForegroundChanged(): void {
    if (!this.storeInitialized) {
      return;
    }
    if (this.isAppForeground) {
      this.consumePendingTab();
    } else {
      this.persistCurrentLaunchPlace();
    }
  }

  @Monitor('hostCount')
  private onHostCountChanged(): void {
    if (this.hostCount > 0 && this.showOnboarding) {
      this.showOnboarding = false;
    }
  }

  @Monitor('storeToastSequence')
  private onStoreToastSequenceChanged(): void {
    if (this.storeToastSequence !== this.lastToastSequence) {
      this.lastToastSequence = this.storeToastSequence;
      if (this.store.toastMessage && !this.store.demoModeEnabled) {
        try {
          showToastMessage(this.store.toastMessage, 2200, this.getUIContext());
        } catch {
          // Ignore if UI context is not attached yet
        }
      }
    }
  }

  @Monitor('activeTab')
  private onActiveTabChanged(): void {
    if (this.activeTab !== this.lastActiveTab) {
      this.lastActiveTab = this.activeTab;
      this.clearBannerAutoClearTimer();
      if (this.bannerShowing) {
        this.bannerShowing = false;
        try {
          dismissHarmonySnackBar(this.getUIContext());
        } catch {
          // Ignore if UI context is not attached yet
        }
      }
      if (this.storeInitialized && !this.restoringLaunchPlace) {
        this.persistCurrentLaunchPlace();
      }
    }
  }

  @Monitor('trackedBannerSeq', 'trackedBannerMessage')
  private onBannerChanged(): void {
    const msg = this.trackedBannerMessage;
    const err = this.store.bannerIsError;
    const seq = this.trackedBannerSeq;
    const shouldShow = msg.length > 0 && seq !== this.lastShownBannerSeq;
    const shouldDismiss = msg.length === 0 && this.bannerShowing;
    if (shouldShow) {
      this.lastShownBannerSeq = seq;
      this.bannerShowing = true;
      this.clearBannerAutoClearTimer();
      const shownSeq = seq;
      const clearDelayMs = err ? 5200 : 3200;
      this.bannerAutoClearTimer = setTimeout(() => {
        this.bannerAutoClearTimer = -1;
        if (this.lastShownBannerSeq === shownSeq) {
          this.bannerShowing = false;
        }
        this.store.clearBanner(shownSeq);
      }, clearDelayMs);
      try {
        showHarmonySnackBar(
          this.getUIContext(),
          msg,
          err,
          undefined,
          undefined,
          undefined,
          () => {
            this.clearBannerAutoClearTimer();
            if (this.lastShownBannerSeq === shownSeq) {
              this.bannerShowing = false;
            }
            this.store.clearBanner(shownSeq);
          }
        );
      } catch {
        // Ignore if UI context is not attached yet
      }
    } else if (shouldDismiss) {
      this.bannerShowing = false;
      this.clearBannerAutoClearTimer();
      try {
        dismissHarmonySnackBar(this.getUIContext());
      } catch {
        // Ignore if UI context is not attached yet
      }
    }
  }

  private isAtRestorableRoot(): boolean {
    const depth = this.nav.depth();
    return depth === 0 || (depth === 1 && this.nav.currentRoute() === ROUTE_DETAIL_HOME);
  }

  private persistCurrentLaunchPlace(): void {
    if (!this.abilityContext || this.showOnboarding) {
      return;
    }
    const record: LaunchPlaceRecord = createEmptyLaunchPlace(this.store.activeTab);
    const names = this.nav.pathStack.getAllPathName();
    if (names.length > 0) {
      const top = names[names.length - 1];
      const param = this.nav.pathStack.getParamByIndex(names.length - 1) as Object | undefined;
      if (top === ROUTE_HOST && param instanceof HostRouteParam && param.hostId) {
        record.routeKind = 'host';
        record.hostId = param.hostId;
      } else if (top === ROUTE_SESSION && param instanceof SessionRouteParam && param.hostId) {
        record.routeKind = 'session';
        record.hostId = param.hostId;
        record.worktreeId = param.worktreeId;
        record.sessionKey = this.store.currentSession?.paneKey || param.sessionKey;
      } else if (top === ROUTE_TASKS && param instanceof TasksRouteParam) {
        record.routeKind = 'tasks';
        record.hostId = param.hostId;
      } else if (top === ROUTE_BOT_DETAIL && param instanceof BotDetailRouteParam && param.hostId && param.botId) {
        record.routeKind = 'bot-detail';
        record.hostId = param.hostId;
        record.botId = param.botId;
      } else if (top === ROUTE_BOT_GROUP && param instanceof BotGroupRouteParam && param.hostId && param.groupId) {
        record.routeKind = 'bot-group';
        record.hostId = param.hostId;
        record.groupId = param.groupId;
        record.executionHostId = param.executionHostId;
        record.threadId = param.threadId;
      } else if (top !== ROUTE_DETAIL_HOME) {
        // Ignore transient/modal routes (settings, pair, confirm, files, browser, etc.).
        return;
      }
    }
    saveLaunchPlace(record, this.abilityContext);
  }

  private async restoreSessionLaunchPlace(
    host: PairedHost,
    worktreeId: string,
    sessionKey: string
  ): Promise<void> {
    try {
      await this.store.openHost(host);
      if (
        this.showOnboarding ||
        !this.isAtRestorableRoot() ||
        (getWindowStorageString(WINDOW_STORAGE_KEYS.PENDING_TAB) || '').trim().length > 0
      ) {
        return;
      }
      const opened = await this.store.openCardPane(worktreeId, sessionKey);
      if (!opened || this.showOnboarding || !this.isAtRestorableRoot()) {
        return;
      }
      this.restoringLaunchPlace = true;
      try {
        this.nav.openSession(host.id, worktreeId, this.store.currentSession?.id || sessionKey);
      } finally {
        this.restoringLaunchPlace = false;
      }
    } catch {
      // Leave user cleanly on home/detail-home if host or session cannot be hydrated.
    }
  }

  private async restoreBotDetailLaunchPlace(host: PairedHost, botId: string): Promise<void> {
    try {
      await this.store.openHost(host);
      await this.store.openBotDetail(host.id, botId);
      if (this.showOnboarding || !this.isAtRestorableRoot()) {
        return;
      }
      this.restoringLaunchPlace = true;
      try {
        this.nav.openBotDetail(host.id, botId);
      } finally {
        this.restoringLaunchPlace = false;
      }
    } catch {
      // Leave user cleanly on home/detail-home if host or bot cannot be hydrated.
    }
  }

  private async restoreBotGroupLaunchPlace(
    host: PairedHost,
    groupId: string,
    executionHostId: string,
    threadId: string
  ): Promise<void> {
    try {
      await this.store.openHost(host);
      if (this.showOnboarding || !this.isAtRestorableRoot()) {
        return;
      }
      this.restoringLaunchPlace = true;
      try {
        this.nav.openBotGroup(host.id, groupId, executionHostId, threadId);
      } finally {
        this.restoringLaunchPlace = false;
      }
    } catch {
      // Leave user cleanly on home/detail-home if host cannot be hydrated.
    }
  }

  private restoreLaunchPlaceIfNeeded(): void {
    if (!this.abilityContext || this.showOnboarding || this.store.hosts.length === 0 || this.nav.depth() > 0) {
      return;
    }
    if ((getWindowStorageString(WINDOW_STORAGE_KEYS.PENDING_TAB) || '').trim().length > 0) {
      return;
    }
    const saved = loadLaunchPlace(this.abilityContext);
    if (!saved) {
      return;
    }
    this.restoringLaunchPlace = true;
    try {
      if (saved.activeTab >= 0 && saved.activeTab <= 4 && saved.activeTab !== this.store.activeTab) {
        this.store.setActiveTab(saved.activeTab);
        this.lastActiveTab = this.store.activeTab;
      }
      if (!saved.routeKind) {
        return;
      }
      const host = this.store.hosts.find((h: PairedHost) => h.id === saved.hostId);
      if (saved.routeKind === 'host' && host) {
        void this.store.openHost(host);
        this.nav.openHost(host.id);
      } else if (saved.routeKind === 'session' && host && saved.worktreeId) {
        void this.restoreSessionLaunchPlace(host, saved.worktreeId, saved.sessionKey);
      } else if (saved.routeKind === 'tasks' && (!saved.hostId || host)) {
        if (host) {
          void this.store.openHost(host);
        }
        this.nav.openTasks(saved.hostId);
      } else if (saved.routeKind === 'bot-detail' && host && saved.botId) {
        void this.restoreBotDetailLaunchPlace(host, saved.botId);
      } else if (saved.routeKind === 'bot-group' && host && saved.groupId) {
        void this.restoreBotGroupLaunchPlace(host, saved.groupId, saved.executionHostId, saved.threadId);
      }
    } finally {
      this.restoringLaunchPlace = false;
    }
  }

  private consumePendingTab(): void {
    const raw = (getWindowStorageString(WINDOW_STORAGE_KEYS.PENDING_TAB) || '').trim().toLowerCase();
    if (!raw) {
      return;
    }
    setWindowStorageString(WINDOW_STORAGE_KEYS.PENDING_TAB, '');
    const tabIndex = raw === 'bots' ? 1 : (raw === 'agents' ? 2 : (raw === 'feed' ? 0 : -1));
    if (tabIndex < 0) {
      return;
    }
    this.nav.clearToHome(false);
    this.store.setActiveTab(tabIndex);
    this.lastActiveTab = this.store.activeTab;
  }

  private dispatchRouteCommand(command: AppRouteCommand): void {
    if (command.kind === 'files' && !command.workspaceName) {
      const ws = this.store.workspaces.find((item) => item.id === command.workspaceId);
      const matchedBot = !ws && this.store.activeBotRow && this.store.activeBotRow.workspace === command.workspaceId
        ? this.store.activeBotRow
        : null;
      this.nav.dispatch({
        kind: 'files',
        hostId: command.hostId,
        workspaceId: command.workspaceId,
        workspaceName: ws?.name || matchedBot?.title || '',
        workspacePath: command.workspacePath
      });
      return;
    }
    this.nav.dispatch(command);
  }

  @Monitor('breakpoint', 'isFloatingWindow')
  private onBreakpointChange(): void {
    if (!this.isSplitEligible()) {
      this.splitSidebarCollapsed = false;
      if (this.navDepth > 0 && this.store.deviceSidebarOpen) {
        this.store.setDeviceSidebarOpen(false);
      }
    }
    this.ensureSplitDetailRoot();
  }

  private ensureSplitDetailRoot(): void {
    if (this.showOnboarding || this.syncingSplitDetailRoot) {
      return;
    }
    if (this.isXlSplit()) {
      if (this.nav.depth() === 0) {
        this.syncingSplitDetailRoot = true;
        try {
          this.nav.push(ROUTE_DETAIL_HOME, undefined, false);
        } finally {
          this.syncingSplitDetailRoot = false;
        }
      }
    } else if (this.nav.pathStack.getAllPathName().includes(ROUTE_DETAIL_HOME)) {
      this.syncingSplitDetailRoot = true;
      try {
        this.nav.pathStack.removeByName(ROUTE_DETAIL_HOME);
        this.navDepth = this.nav.depth();
        this.store.setNavDepth(this.navDepth);
      } finally {
        this.syncingSplitDetailRoot = false;
      }
    }
  }

  private resetStackToBase(): void {
    this.nav.clearToHome(false);
  }

  private clearBannerAutoClearTimer(): void {
    if (this.bannerAutoClearTimer !== -1) {
      clearTimeout(this.bannerAutoClearTimer);
      this.bannerAutoClearTimer = -1;
    }
  }

  aboutToDisappear(): void {
    this.clearBannerAutoClearTimer();
    this.store.onToastMessage = null;
    this.store.onRouteCommand = null;
    this.store.dispose();
  }

  onBackPress(): boolean {
    if (this.showOnboarding) {
      this.store.completeOnboarding();
      this.showOnboarding = false;
      this.ensureSplitDetailRoot();
      return true;
    }
    if (!this.isXlSplit() && this.deviceSidebarOpen && this.store.isSidebarVisibleTab(this.activeTab)) {
      this.store.setDeviceSidebarOpen(false);
      return true;
    }
    if (this.isXlSplit() && this.navDepth <= 1 && this.nav.currentRoute() === ROUTE_DETAIL_HOME) {
      return false;
    }
    if (this.nav.currentRoute() === ROUTE_SESSION && this.store.onSessionBackRequest) {
      return this.store.onSessionBackRequest();
    }
    return this.nav.pop();
  }

  private async triggerScanPair(): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const res = await systemKits.scan.scanQrCode(ctx);
    if (res.ok && res.text) {
      this.store.pairingCode = res.text;
      if (this.store.acceptPairingCode(res.text)) {
        this.nav.push(ROUTE_CONFIRM);
      }
    } else if (!res.cancelled) {
      this.store.setBanner(res.message || t('home.harmony.scanFailed'), true);
    }
  }

  private quickResumeEntries(): QuickResumeEntry[] {
    const entries: QuickResumeEntry[] = [];
    const seenKeys = new Set<string>();
    const maxItems = 4;

    const feedItems = this.store.feedItems;
    for (let i = 0; i < feedItems.length && entries.length < maxItems; i++) {
      const item = feedItems[i];
      if (item.sourceKind === 'bot-access') {
        continue;
      }
      const dedupeKey = item.botId
        ? `bot:${item.hostId}:${item.botId}`
        : `row:${item.hostId}:${item.workspace}:${item.pane || item.id}`;
      if (seenKeys.has(dedupeKey)) {
        continue;
      }
      seenKeys.add(dedupeKey);
      const hostLabel = item.hostName ? this.store.displayHostName(item.hostId, item.hostName) : '';
      const rawSub = item.subtitle || item.detail || '';
      const subParts: string[] = [];
      if (hostLabel) {
        subParts.push(hostLabel);
      }
      if (rawSub) {
        subParts.push(this.store.maskText(rawSub));
      }
      entries.push({
        key: `feed:${item.id}:${item.state}:${item.needsYou}`,
        title: this.store.maskText(item.title || t('session.screen.terminal')),
        subtitle: subParts.join(' · '),
        age: item.age || '',
        liveState: item.category === 'needs-you' ? 'needs_you' : normalizeOrcaLiveState(item.state),
        needsYou: item.category === 'needs-you' || item.needsYou > 0,
        agentId: item.agentType || item.botAgent || '',
        feedItem: item,
        catalogRow: null
      });
    }

    if (entries.length < maxItems) {
      const catalogRows = this.store.catalogStore.agentCatalog('').slice();
      catalogRows.sort((a: HomeRow, b: HomeRow) => {
        const aOnline = a.hostId && this.store.connectedIds.includes(a.hostId) ? 1 : 0;
        const bOnline = b.hostId && this.store.connectedIds.includes(b.hostId) ? 1 : 0;
        if (aOnline !== bOnline) {
          return bOnline - aOnline;
        }
        return (b.activityAt ?? 0) - (a.activityAt ?? 0);
      });
      for (let i = 0; i < catalogRows.length && entries.length < maxItems; i++) {
        const row = catalogRows[i];
        const hostId = row.hostId ?? '';
        const dedupeKey = row.botId
          ? `bot:${hostId}:${row.botId}`
          : `row:${hostId}:${row.workspace}:${row.pane || row.key || row.title}`;
        if (seenKeys.has(dedupeKey)) {
          continue;
        }
        seenKeys.add(dedupeKey);
        const hostLabel = row.desktopName ? this.store.displayHostName(hostId, row.desktopName) : '';
        const placeOrDetail = row.place || row.detail || '';
        const subParts: string[] = [];
        if (hostLabel) {
          subParts.push(hostLabel);
        }
        if (placeOrDetail) {
          subParts.push(this.store.maskText(placeOrDetail));
        }
        const liveState = normalizeOrcaLiveState(row.state ?? '');
        entries.push({
          key: `cat:${dedupeKey}:${row.state ?? ''}`,
          title: this.store.maskText(row.title || t('session.screen.terminal')),
          subtitle: subParts.join(' · '),
          age: row.age ?? '',
          liveState,
          needsYou: (row.needsYou ?? 0) > 0 || Boolean(row.asking) || liveState === 'needs_you',
          agentId: row.agentType || row.botAgent || '',
          feedItem: null,
          catalogRow: row
        });
      }
    }

    return entries;
  }

  private async openQuickResumeEntry(entry: QuickResumeEntry): Promise<void> {
    systemKits.haptics.impact('selection');
    if (entry.feedItem !== null) {
      await this.store.openFeedItem(entry.feedItem);
      return;
    }
    if (entry.catalogRow !== null) {
      if (!entry.catalogRow.botId) {
        this.store.clearActiveBotState();
      }
      const opened = await this.store.openCatalogRow(entry.catalogRow);
      if (opened) {
        this.nav.openSession(
          this.store.currentHost?.id ?? '',
          this.store.selectedWorkspace,
          this.store.currentSession?.id ?? ''
        );
      }
    }
  }

  @Builder
  tabletDetailHomeView() {
    Scroll() {
      Column() {
        Column({ space: 20 }) {
        Stack() {
          Image($r('app.media.orca_laptop'))
            .width(34)
            .height(34)
            .opacity(0.85)
        }
        .width(72)
        .height(72)
        .borderRadius(OrcaRadius.CARD)
        .backgroundColor(appAccent.cardBg)
        .border({ width: 0.5, color: appAccent.cardBorder })

        Column({ space: OrcaSpacing.XSM }) {
          Text(t('settings.harmony.about.appName'))
            .fontSize($r('app.float.orca_pagetitle_size'))
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.orca_foreground'))
          Text(this.store.hosts.length > 0
            ? t('home.harmony.pairedOnline', buildI18nParams('paired', this.store.hosts.length, 'online', this.store.connectedIds.length))
            : t('home.harmony.selectDesktopHint'))
            .fontSize($r('app.float.orca_body_size'))
            .lineHeight($r('app.float.orca_body_line'))
            .fontColor($r('app.color.orca_muted'))
            .textAlign(TextAlign.Center)
        }
        .alignItems(HorizontalAlign.Center)

        if (this.quickResumeEntries().length > 0) {
          Column({ space: OrcaSpacing.SM }) {
            Row({ space: OrcaSpacing.SM }) {
              Text(
                this.quickResumeEntries().some((item: QuickResumeEntry) => item.needsYou)
                  ? t('home.feed.needsYourAction')
                  : t('home.workspaces.recent')
              )
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_text_tertiary'))
                .maxLines(1)
                .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
                .layoutWeight(1)
              Text(String(this.quickResumeEntries().length))
                .fontSize($r('app.float.orca_badge_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
            }
            .width('100%')
            .padding({ left: OrcaSpacing.XS, right: OrcaSpacing.XS })

            OrcaGroupedCard({ cardRadius: OrcaRadius.CARD }) {
              ForEach(this.quickResumeEntries(), (entry: QuickResumeEntry, idx: number) => {
                if (idx > 0) {
                  Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 48 })
                }
                Row({ space: OrcaSpacing.MD }) {
                  if (entry.agentId && resolveAgentIcon(entry.agentId) !== undefined) {
                    Image(resolveAgentIcon(entry.agentId) as Resource)
                      .width(OrcaIconSize.LG)
                      .height(OrcaIconSize.LG)
                      .accessibilityText(entry.agentId)
                  } else {
                    OrcaActivityGlyph({
                      state: entry.liveState,
                      glyphSize: 14
                    })
                  }
                  Column({ space: OrcaSpacing.XXS }) {
                    Text(entry.title)
                      .fontSize($r('app.float.orca_rowtitle_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.orca_foreground'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (entry.subtitle) {
                      Text(entry.subtitle)
                        .fontSize($r('app.float.orca_meta_size'))
                        .fontColor($r('app.color.orca_muted'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  if (entry.needsYou) {
                    Text(t('home.feed.needsYou'))
                      .fontSize($r('app.float.orca_badge_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.orca_question'))
                      .backgroundColor($r('app.color.orca_question_tint'))
                      .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                      .borderRadius(OrcaRadius.PILL)
                      .maxLines(1)
                      .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
                  } else if (entry.liveState === 'working' || entry.liveState === 'monitoring') {
                    OrcaActivityGlyph({
                      state: entry.liveState,
                      glyphSize: 12
                    })
                  } else if (entry.age) {
                    Text(entry.age)
                      .fontSize($r('app.float.orca_badge_size'))
                      .fontColor($r('app.color.orca_muted'))
                      .maxLines(1)
                      .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
                  }

                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(OrcaIconSize.MD)
                    .fontColor([$r('app.color.orca_muted')])
                }
                .width('100%')
                .constraintSize({ minHeight: 56 })
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: 10, bottom: 10 })
                .alignItems(VerticalAlign.Center)
                .stateStyles({
                  normal: { .backgroundColor(Color.Transparent) },
                  pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                .hoverEffect(HoverEffect.Highlight)
                .accessibilityGroup(true)
                .onClick(() => {
                  void this.openQuickResumeEntry(entry);
                })
              }, (entry: QuickResumeEntry) => entry.key)
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }

        if (this.store.hosts.length > 0) {
          OrcaGroupedCard({ cardRadius: OrcaRadius.CARD }) {
            ForEach(this.store.hosts, (host: PairedHost, idx: number) => {
              if (idx > 0) {
                Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 48 })
              }
              Row({ space: OrcaSpacing.MD }) {
                StatusDot({
                  state: this.store.hostSummary(host).connected
                    ? 'connected'
                    : (this.store.hostSummary(host).state === 'auth-failed' ? 'auth-failed' : 'inactive'),
                  dotSize: 8
                })
                Column({ space: OrcaSpacing.XXS }) {
                  Text(this.store.displayHostName(host.id, host.name))
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(this.store.hostSummary(host).connected
                    ? this.store.hostSummary(host).worktreeSummary
                    : connectionStateLabel(this.store.hostSummary(host).state, this.store.language))
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontColor($r('app.color.orca_muted'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(OrcaIconSize.MD)
                  .fontColor([$r('app.color.orca_muted')])
              }
              .width('100%')
              .constraintSize({ minHeight: 58 })
              .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: 10, bottom: 10 })
              .alignItems(VerticalAlign.Center)
              .stateStyles({
                normal: { .backgroundColor(Color.Transparent) },
                pressed: { .backgroundColor($r('app.color.orca_pressed')) }
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .hoverEffect(HoverEffect.Highlight)
              .accessibilityGroup(true)
              .onClick(() => {
                void this.store.openHost(host);
                this.nav.openHost(host.id);
              })
            }, (host: PairedHost) => `detail-host:${host.id}`)
          }
        }

        Row({ space: OrcaSpacing.MD }) {
          Column() {
            OrcaPrimaryButton({
              label: t('app.pairScan.scanCode'),
              leadingSymbol: $r('sys.symbol.qrcode'),
              onTap: () => void this.triggerScanPair()
            })
          }
          .layoutWeight(1)

          Column() {
            OrcaSecondaryButton({
              label: t('app.pairScan.pasteCode'),
              leadingSymbol: $r('sys.symbol.clipboard_sharing'),
              onTap: () => this.nav.push(ROUTE_PAIR)
            })
          }
          .layoutWeight(1)
        }
        .width('100%')

        Row({ space: OrcaSpacing.MD }) {
          if (this.store.connectedIds.length > 0) {
            Column() {
              OrcaSecondaryButton({
                label: t('home.sections.tasks'),
                onTap: () => {
                  const targetHostId = this.store.connectedIds[0];
                  void this.store.loadTasks(targetHostId, true);
                  this.nav.openTasks(targetHostId);
                }
              })
            }
            .layoutWeight(1)
          }
          Column() {
            OrcaSecondaryButton({
              label: t('common.settings'),
              onTap: () => this.nav.push(ROUTE_SETTINGS)
            })
          }
          .layoutWeight(1)
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxWidth: 440 })
      .padding({
        left: 28 + this.cutoutLeftVp,
        right: 28 + this.cutoutRightVp,
        top: this.statusBarHeightVp + 32,
        bottom: this.navIndicatorHeightVp + 32
      })
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .constraintSize({ minHeight: '100%' })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .scrollBar(orcaScrollBarState(this.breakpoint, this.is2in1))
    .scrollBarWidth(orcaScrollBarWidth(this.breakpoint, this.is2in1))
    .fadingEdge(true)
    .edgeEffect(EdgeEffect.Spring)
    .backgroundColor($r('app.color.orca_background'))
  }

  private isEffectiveDark(): boolean {
    if (this.store.themeIndex === 2) {
      return true;
    }
    if (this.store.themeIndex === 1) {
      return false;
    }
    return this.store.context?.config?.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }

  @Builder
  destinationBuilder(name: string, param: Object | null) {
    NavDestination() {
      if (name === ROUTE_DETAIL_HOME) {
        this.tabletDetailHomeView()
      } else if (name === ROUTE_HOST) {
        HostScreen({
          store: this.store,
          routeHostId: (param as HostRouteParam | null)?.hostId ?? '',
          onBack: () => {
            this.nav.pop();
          },
          onOpenSession: () => {
            this.nav.openSession(
              this.store.currentHost?.id ?? '',
              this.store.selectedWorkspace,
              this.store.currentSession?.id ?? ''
            );
          },
          onOpenSourceControl: (workspaceId: string, workspaceName: string) => {
            this.nav.push(
              ROUTE_SOURCE_CONTROL,
              new WorkspaceToolParam(this.store.currentHost?.id ?? '', workspaceId, workspaceName, '')
            );
          },
          onOpenFiles: (workspaceId: string, workspaceName: string, rootPath: string) => {
            let safeRootPath = '';
            if (rootPath) {
              if (!rootPath.startsWith('/') && !/^[a-zA-Z]:[\\/]/.test(rootPath)) {
                safeRootPath = rootPath;
              } else {
                const ws = this.store.workspaces.find((w: Workspace) => w.id === workspaceId);
                safeRootPath = ws && ws.path ? (relativePathInsideRoot(ws.path, rootPath) ?? '') : '';
              }
            }
            this.nav.push(
              ROUTE_FILES,
              new WorkspaceToolParam(this.store.currentHost?.id ?? '', workspaceId, workspaceName, safeRootPath)
            );
          },
          onOpenMcp: () => {
            this.nav.push(ROUTE_MCP);
          },
          onOpenBrowser: (url: string) => {
            this.nav.push(ROUTE_BROWSER, new BrowserRouteParam(url));
          },
          onOpenTasks: () => {
            const targetHostId = this.store.currentHost?.id ?? '';
            if (targetHostId) {
              void this.store.loadTasks(targetHostId, true);
            }
            this.nav.openTasks(targetHostId);
          }
        })
      } else if (name === ROUTE_SESSION) {
        SessionScreen({
          store: this.store,
          routeHostId: (param as SessionRouteParam | null)?.hostId ?? '',
          routeWorktreeId: (param as SessionRouteParam | null)?.worktreeId ?? '',
          routeSessionKey: (param as SessionRouteParam | null)?.sessionKey ?? '',
          canToggleSplitSidebar: this.isSplitEligible(),
          splitSidebarCollapsed: this.splitSidebarCollapsed,
          onToggleSplitSidebar: () => {
            this.setSplitSidebarCollapsed(!this.splitSidebarCollapsed);
          },
          onBack: () => {
            this.nav.pop();
          },
          onOpenBrowser: (url: string) => {
            this.nav.push(ROUTE_BROWSER, new BrowserRouteParam(url));
          }
        })
      } else if (name === ROUTE_PAIR) {
        PairingScreen({
          store: this.store,
          onBack: () => {
            this.nav.pop();
          },
          onOfferReady: () => {
            this.nav.push(ROUTE_CONFIRM);
          },
          onOpenHerdrPair: () => {
            this.nav.push(ROUTE_HERDR_PAIR, new HerdrPairRouteParam());
          },
          onOpenTmuxPair: () => {
            this.nav.push(ROUTE_TMUX_PAIR, new TmuxPairRouteParam());
          }
        })
      } else if (name === ROUTE_HERDR_PAIR) {
        HerdrPairScreen({
          editHostId: (param as HerdrPairRouteParam | null)?.hostId ?? '',
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          },
          onPaired: (hostId: string) => {
            this.showOnboarding = false;
            this.nav.replace(ROUTE_HERDR_HOST, new HerdrHostRouteParam(hostId));
          }
        })
      } else if (name === ROUTE_HERDR_HOST) {
        HerdrHostScreen({
          hostId: (param as HerdrHostRouteParam | null)?.hostId ?? '',
          fontSize: this.store.terminalFont,
          fontFamily: this.store.terminalFontFamily,
          isDark: this.isEffectiveDark(),
          disableInnerSplit: !this.splitSidebarCollapsed && (this.isXlSplit() || this.isSplitEligible()),
          initialNewCwd: (param as HerdrHostRouteParam | null)?.initialNewCwd ?? '',
          onBack: () => {
            this.nav.pop();
          },
          onEditHost: (hostId: string) => {
            this.nav.push(ROUTE_HERDR_PAIR, new HerdrPairRouteParam(hostId));
          },
          onOpenTerminal: (hostId: string, address: string) => {
            this.nav.push(ROUTE_HERDR_TERMINAL, new HerdrTerminalRouteParam(hostId, address));
          },
          onFontSizeChange: (size: number) => {
            this.store.setTerminalFont(size);
          },
          onOpenLink: (url: string) => {
            this.nav.push(ROUTE_BROWSER, new BrowserRouteParam(url));
          }
        })
      } else if (name === ROUTE_HERDR_TERMINAL) {
        HerdrTerminalScreen({
          hostId: (param as HerdrTerminalRouteParam | null)?.hostId ?? '',
          terminalAddress: (param as HerdrTerminalRouteParam | null)?.terminalAddress ?? '',
          fontSize: this.store.terminalFont,
          fontFamily: this.store.terminalFontFamily,
          isDark: this.isEffectiveDark(),
          onBack: () => {
            this.nav.pop();
          },
          onFontSizeChange: (size: number) => {
            this.store.setTerminalFont(size);
          },
          onOpenLink: (url: string) => {
            this.nav.push(ROUTE_BROWSER, new BrowserRouteParam(url));
          }
        })
      } else if (name === ROUTE_TMUX_PAIR) {
        TmuxPairScreen({
          editHostId: (param as TmuxPairRouteParam | null)?.hostId ?? '',
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          },
          onPaired: (hostId: string) => {
            this.showOnboarding = false;
            this.nav.replace(ROUTE_TMUX_HOST, new TmuxHostRouteParam(hostId));
          }
        })
      } else if (name === ROUTE_TMUX_HOST) {
        TmuxHostScreen({
          hostId: (param as TmuxHostRouteParam | null)?.hostId ?? '',
          fontSize: this.store.terminalFont,
          fontFamily: this.store.terminalFontFamily,
          isDark: this.isEffectiveDark(),
          disableInnerSplit: !this.splitSidebarCollapsed && (this.isXlSplit() || this.isSplitEligible()),
          onBack: () => {
            this.nav.pop();
          },
          onEditHost: (hostId: string) => {
            this.nav.push(ROUTE_TMUX_PAIR, new TmuxPairRouteParam(hostId));
          },
          onOpenTerminal: (hostId: string, paneId: string) => {
            this.nav.push(ROUTE_TMUX_TERMINAL, new TmuxTerminalRouteParam(hostId, paneId));
          },
          onFontSizeChange: (size: number) => {
            this.store.setTerminalFont(size);
          },
          onOpenLink: (url: string) => {
            this.nav.push(ROUTE_BROWSER, new BrowserRouteParam(url));
          }
        })
      } else if (name === ROUTE_TMUX_TERMINAL) {
        TmuxTerminalScreen({
          hostId: (param as TmuxTerminalRouteParam | null)?.hostId ?? '',
          paneId: (param as TmuxTerminalRouteParam | null)?.paneId ?? '',
          fontSize: this.store.terminalFont,
          fontFamily: this.store.terminalFontFamily,
          isDark: this.isEffectiveDark(),
          onBack: () => {
            this.nav.pop();
          },
          onFontSizeChange: (size: number) => {
            this.store.setTerminalFont(size);
          },
          onOpenLink: (url: string) => {
            this.nav.push(ROUTE_BROWSER, new BrowserRouteParam(url));
          }
        })
      } else if (name === ROUTE_CONFIRM) {
        PairConfirmScreen({
          store: this.store,
          onBack: () => {
            this.nav.pop();
          },
          onPaired: () => {
            const pairedHostId = this.store.currentHost?.id ?? '';
            this.showOnboarding = false;
            this.resetStackToBase();
            this.store.pendingOffer = null;
            if (pairedHostId) {
              this.nav.openHost(pairedHostId);
            }
          }
        })
      } else if (name === ROUTE_TASKS) {
        TasksScreen({
          store: this.store,
          breakpoint: this.breakpoint,
          embeddedInTab: false,
          routeHostId: (param as TasksRouteParam | null)?.hostId ?? '',
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_BOT_DETAIL) {
        BotDetailScreen({
          store: this.store,
          hostId: (param as BotDetailRouteParam | null)?.hostId ?? '',
          botId: (param as BotDetailRouteParam | null)?.botId ?? '',
          onBack: () => {
            this.nav.pop();
          },
          onOpenSession: () => {
            this.nav.openSession(
              this.store.currentHost?.id ?? '',
              this.store.selectedWorkspace,
              this.store.currentSession?.id ?? ''
            );
          }
        })
      } else if (name === ROUTE_BOT_GROUP) {
        BotGroupRoomScreen({
          store: this.store,
          hostId: (param as BotGroupRouteParam | null)?.hostId ?? '',
          groupId: (param as BotGroupRouteParam | null)?.groupId ?? '',
          executionHostId: (param as BotGroupRouteParam | null)?.executionHostId ?? '',
          threadId: (param as BotGroupRouteParam | null)?.threadId ?? '',
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SOURCE_CONTROL) {
        SourceControlScreen({
          store: this.store,
          hostId: (param as WorkspaceToolParam | null)?.hostId ?? '',
          workspaceId: (param as WorkspaceToolParam | null)?.workspaceId ?? '',
          workspaceName: (param as WorkspaceToolParam | null)?.workspaceName ?? '',
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_FILES) {
        FilesScreen({
          store: this.store,
          hostId: (param as WorkspaceToolParam | null)?.hostId ?? '',
          workspaceId: (param as WorkspaceToolParam | null)?.workspaceId ?? '',
          workspaceName: (param as WorkspaceToolParam | null)?.workspaceName ?? '',
          rootPath: (param as WorkspaceToolParam | null)?.workspacePath ?? '',
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_MCP) {
        McpServersScreen({
          store: this.store,
          hostId: this.store.currentHost?.id ?? '',
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_BROWSER) {
        BrowserScreen({
          store: this.store,
          initialUrl: (param as BrowserRouteParam | null)?.initialUrl ?? 'http://localhost:3000',
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS) {
        SettingsScreen({
          store: this.store,
          onBack: () => {
            this.nav.pop();
          },
          onNavigate: (route: string) => {
            this.nav.push(route);
          }
        })
      } else if (name === ROUTE_SETTINGS_DEFAULT_AGENT_VIEW) {
        DefaultAgentViewSettings({
          store: this.store,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_APPEARANCE) {
        AppearanceSettings({
          store: this.store,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_CHAT) {
        ChatSettings({
          store: this.store,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_NOTIFICATIONS) {
        NotificationSettings({
          store: this.store,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_TERMINAL) {
        TerminalSettings({
          store: this.store,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_SECURITY) {
        SecuritySettings({
          store: this.store,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_DIAGNOSTICS) {
        DiagnosticsSettings({
          store: this.store,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_ABOUT) {
        AboutSettings({
          store: this.store,
          onBack: () => {
            this.nav.pop();
          },
          onOpenOnboarding: () => {
            this.nav.clearToHome();
            this.showOnboarding = true;
          }
        })
      } else if (name === ROUTE_SETTINGS_TAILSCALE) {
        TailscaleSettings({
          store: this.store,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_DEMO_MODE) {
        DemoModeSettings({
          store: this.store,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_DEVICES) {
        DevicesTabView({
          store: this.store,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          },
          onOpenPairSheet: () => {
            this.store.openPairingSheet();
          },
          onOpenHerdrHost: (hostId: string) => {
            this.nav.push(ROUTE_HERDR_HOST, new HerdrHostRouteParam(hostId));
          },
          onOpenHerdrPair: (hostId?: string) => {
            this.nav.push(ROUTE_HERDR_PAIR, new HerdrPairRouteParam(hostId ?? ''));
          },
          onOpenTmuxHost: (hostId: string) => {
            this.nav.push(ROUTE_TMUX_HOST, new TmuxHostRouteParam(hostId));
          },
          onOpenTmuxPair: (hostId?: string) => {
            this.nav.push(ROUTE_TMUX_PAIR, new TmuxPairRouteParam(hostId ?? ''));
          }
        })
      } else if (name === ROUTE_SETTINGS_PROTOCOLS) {
        ProtocolsSettings({
          store: this.store,
          rev: this.store.rev,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          },
          onNavigate: (route: string) => {
            this.nav.push(route);
          },
          onOpenPairSheet: () => {
            this.store.openPairingSheet();
          },
          onOpenHerdrPair: () => {
            this.nav.push(ROUTE_HERDR_PAIR, new HerdrPairRouteParam());
          },
          onOpenTmuxPair: () => {
            this.nav.push(ROUTE_TMUX_PAIR, new TmuxPairRouteParam());
          }
        })
      } else if (name === ROUTE_SETTINGS_ORCA) {
        OrcaSettings({
          store: this.store,
          rev: this.store.rev,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          },
          onNavigate: (route: string) => {
            this.nav.push(route);
          },
          onOpenPairSheet: () => {
            this.store.openPairingSheet();
          }
        })
      } else if (name === ROUTE_SETTINGS_WORKSPACES) {
        WorkspacesScreen({
          store: this.store,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          },
          onOpenHerdrHost: (hostId: string, initialNewCwd?: string) => {
            const param = new HerdrHostRouteParam(hostId, initialNewCwd ?? '');
            if (this.isXlSplit() && this.nav.depth() > 0) {
              this.nav.replace(ROUTE_HERDR_HOST, param);
            } else {
              this.nav.push(ROUTE_HERDR_HOST, param);
            }
          },
          onOpenHerdrTerminal: (hostId: string, terminalAddress: string) => {
            const param = new HerdrTerminalRouteParam(hostId, terminalAddress);
            if (this.isXlSplit() && this.nav.depth() > 0) {
              this.nav.replace(ROUTE_HERDR_TERMINAL, param);
            } else {
              this.nav.push(ROUTE_HERDR_TERMINAL, param);
            }
          }
        })
      } else if (name === ROUTE_SETTINGS_USAGE) {
        Column() {
          PageHeaderBar({
            title: t('home.tabs.usage'),
            onBack: () => {
              this.nav.pop();
            }
          })
          UsageTabView({
            store: this.store,
            rev: this.store.rev,
            breakpoint: this.breakpoint,
            inSplitPane: false,
            active: true,
            onOpenPairSheet: () => {
              this.store.openPairingSheet();
            }
          })
            .layoutWeight(1)
            .width('100%')
        }
        .width('100%')
        .height('100%')
        .backgroundColor(appAccent.pageBg)
      } else if (name === ROUTE_ONBOARDING) {
        OnboardingScreen({
          store: this.store,
          onFinish: () => {
            this.nav.pop();
          },
          onStartPair: () => {
            this.nav.replace(ROUTE_PAIR);
          }
        })
      }
    }
    .hideTitleBar(true)
    .backgroundColor(appAccent.pageBg)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onBackPressed(() => {
      if (name === ROUTE_SESSION && this.store.onSessionBackRequest) {
        return this.store.onSessionBackRequest();
      }
      return false;
    })
    .onDisAppear(() => {
      this.navDepth = this.nav.depth();
      this.store.setNavDepth(this.navDepth);
      if (this.navDepth === 0 || this.nav.currentRoute() !== ROUTE_SESSION) {
        this.splitSidebarCollapsed = false;
      }
      if (!this.syncingSplitDetailRoot && this.isXlSplit() && !this.showOnboarding && this.navDepth === 0) {
        this.ensureSplitDetailRoot();
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.showOnboarding) {
        Column() {
          OnboardingScreen({
            store: this.store,
            onFinish: () => {
              this.showOnboarding = false;
              this.ensureSplitDetailRoot();
            },
            onStartPair: () => {
              this.showOnboarding = false;
              this.ensureSplitDetailRoot();
              this.nav.push(ROUTE_PAIR);
            }
          })
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.statusBarHeightVp, bottom: this.navIndicatorHeightVp })
      } else {
        Stack({ alignContent: Alignment.TopStart }) {
          Row() {
            Column() {
              if (this.showEmbeddedXlSidebar()) {
                DeviceSidebar({
                  store: this.store,
                  breakpoint: this.breakpoint,
                  embedded: true,
                  onOpenPair: () => {
                    this.nav.push(ROUTE_PAIR);
                  },
                  onScanPair: () => {
                    void this.triggerScanPair();
                  },
                  onOpenHost: (host: PairedHost) => {
                    void this.store.openHost(host);
                    this.nav.openHost(host.id);
                  },
                  onOpenHerdrHost: (hostId: string) => {
                    const param = new HerdrHostRouteParam(hostId);
                    if (this.isXlSplit() && this.nav.depth() > 0) {
                      this.nav.replace(ROUTE_HERDR_HOST, param);
                    } else {
                      this.nav.push(ROUTE_HERDR_HOST, param);
                    }
                  },
                  onOpenHerdrPair: () => {
                    this.nav.push(ROUTE_HERDR_PAIR, new HerdrPairRouteParam());
                  },
                  onOpenTmuxHost: (hostId: string) => {
                    const param = new TmuxHostRouteParam(hostId);
                    if (this.isXlSplit() && this.nav.depth() > 0) {
                      this.nav.replace(ROUTE_TMUX_HOST, param);
                    } else {
                      this.nav.push(ROUTE_TMUX_HOST, param);
                    }
                  },
                  onOpenTmuxPair: () => {
                    this.nav.push(ROUTE_TMUX_PAIR, new TmuxPairRouteParam());
                  }
                })
              }
            }
            .width(this.showEmbeddedXlSidebar() ? 256 : 0)
            .height('100%')
            .clip(true)

            Stack() {
              Navigation(this.nav.pathStack) {
                HomeScreen({
                  store: this.store,
                  breakpoint: this.breakpoint,
                  navDepth: this.navDepth,
                  onOpenSettings: () => {
                    this.nav.push(ROUTE_SETTINGS);
                  },
                  onOpenPair: () => {
                    this.nav.push(ROUTE_PAIR);
                  },
                  onScanPair: () => {
                    void this.triggerScanPair();
                  },
                  onOpenHost: (host: PairedHost) => {
                    void this.store.openHost(host);
                    this.nav.openHost(host.id);
                  },
                  onOpenSession: () => {
                    this.nav.openSession(
                      this.store.currentHost?.id ?? '',
                      this.store.selectedWorkspace,
                      this.store.currentSession?.id ?? ''
                    );
                  },
                  onOpenTasks: () => {
                    const targetHostId = this.store.connectedIds.length > 0 ? this.store.connectedIds[0] : '';
                    if (targetHostId) {
                      void this.store.loadTasks(targetHostId, true);
                    }
                    this.nav.openTasks(targetHostId);
                  },
                  onOpenHerdrHost: (hostId: string, initialNewCwd?: string) => {
                    const param = new HerdrHostRouteParam(hostId, initialNewCwd ?? '');
                    if (this.isXlSplit() && this.nav.depth() > 0) {
                      this.nav.replace(ROUTE_HERDR_HOST, param);
                    } else {
                      this.nav.push(ROUTE_HERDR_HOST, param);
                    }
                  },
                  onOpenHerdrTerminal: (hostId: string, terminalAddress: string) => {
                    const param = new HerdrTerminalRouteParam(hostId, terminalAddress);
                    if (this.isXlSplit() && this.nav.depth() > 0) {
                      this.nav.replace(ROUTE_HERDR_TERMINAL, param);
                    } else {
                      this.nav.push(ROUTE_HERDR_TERMINAL, param);
                    }
                  },
                  onOpenTmuxTerminal: (hostId: string, paneId: string) => {
                    const param = new TmuxTerminalRouteParam(hostId, paneId);
                    if (this.isXlSplit() && this.nav.depth() > 0) {
                      this.nav.replace(ROUTE_TMUX_TERMINAL, param);
                    } else {
                      this.nav.push(ROUTE_TMUX_TERMINAL, param);
                    }
                  }
                })
              }
              .mode(
                !this.splitSidebarCollapsed && (this.isXlSplit() || (this.isSplitEligible() && this.navDepth > 0))
                  ? NavigationMode.Split
                  : NavigationMode.Stack
              )
              .navBarWidth(this.breakpoint === 'xl' ? 360 : (this.breakpoint === 'lg' ? 380 : 280))
              .navBarWidthRange([260, 440])
              .minContentWidth(320)
              .enableDragBar(!this.is2in1)
              .hideTitleBar(true)
              .hideToolBar(true)
              .navDestination(this.destinationBuilder)
              .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
              .width('100%')
              .height('100%')
            }
            .layoutWeight(1)
            .height('100%')
          }
          .width('100%')
          .height('100%')
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

          if (!this.isXlSplit() && this.deviceSidebarOpen && this.store.isSidebarVisibleTab(this.activeTab)) {
            Column()
              .width('100%')
              .height('100%')
              .backgroundColor($r('app.color.orca_scrim'))
              .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
              .transition(TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseOut }))
              .onClick(() => {
                this.store.kits?.haptics.impact('light');
                this.store.setDeviceSidebarOpen(false);
              })

            Column() {
              DeviceSidebar({
                store: this.store,
                breakpoint: this.breakpoint,
                embedded: false,
                onOpenPair: () => {
                  this.nav.push(ROUTE_PAIR);
                },
                onScanPair: () => {
                  void this.triggerScanPair();
                },
                onOpenHost: (host: PairedHost) => {
                  void this.store.openHost(host);
                  this.nav.openHost(host.id);
                },
                onOpenHerdrHost: (hostId: string) => {
                  const param = new HerdrHostRouteParam(hostId);
                  if (this.isXlSplit() && this.nav.depth() > 0) {
                    this.nav.replace(ROUTE_HERDR_HOST, param);
                  } else {
                    this.nav.push(ROUTE_HERDR_HOST, param);
                  }
                },
                onOpenHerdrPair: () => {
                  this.nav.push(ROUTE_HERDR_PAIR, new HerdrPairRouteParam());
                }
              })
            }
            .width(this.breakpoint === 'lg' ? 280 : 268)
            .height('100%')
            .transition(TransitionEffect.move(TransitionEdge.START).animation({ duration: 220, curve: Curve.EaseOut }))
          }

          if (this.shouldShowFloatingSidebarButton()) {
            OrcaIconButton({
              symbol: this.deviceSidebarOpen ? $r('sys.symbol.open_sidebar') : $r('sys.symbol.close_sidebar'),
              iconSize: OrcaIconSize.XL,
              buttonSize: OrcaTouch.ICON_BUTTON,
              active: this.deviceSidebarOpen,
              glass: true,
              bounceTrigger: this.sidebarBounce,
              a11yLabel: this.deviceSidebarOpen ? t('home.sidebar.closeSidebar') : t('home.harmony.toggleSidebar'),
              onTap: () => {
                this.sidebarBounce++;
                this.store.toggleDeviceSidebar();
              }
            })
              .margin({
                top: this.statusBarHeightVp + Math.floor((56 - OrcaTouch.ICON_BUTTON) / 2),
                left: OrcaSpacing.MD + this.cutoutLeftVp
              })
              .zIndex(20)
          }
        }
        .width('100%')
        .height('100%')
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .keyboardShortcut(',', [ModifierKey.CTRL], () => {
      if (!this.showOnboarding && this.nav.currentRoute() !== ROUTE_SETTINGS) {
        this.nav.push(ROUTE_SETTINGS);
      }
    })
    .keyboardShortcut(FunctionKey.ESC, [], () => {
      if (
        !this.showOnboarding &&
        !(
          !this.isXlSplit() &&
          this.deviceSidebarOpen &&
          this.store.isSidebarVisibleTab(this.activeTab)
        ) &&
        this.nav.currentRoute() === ROUTE_SESSION &&
        this.store.onSessionEscapeKey
      ) {
        if (this.store.onSessionEscapeKey()) {
          return;
        }
      }
      this.onBackPress();
    })
    .keyboardShortcut('b', [ModifierKey.CTRL], () => {
      if (!this.showOnboarding && !this.isXlSplit() && this.store.isSidebarVisibleTab(this.activeTab)) {
        this.store.kits?.haptics.impact('light');
        this.store.toggleDeviceSidebar();
      }
    })
    .keyboardShortcut('r', [ModifierKey.CTRL], () => {
      if (this.showOnboarding) {
        return;
      }
      this.store.kits?.haptics.impact('light');
      if (this.nav.currentRoute() === ROUTE_HOST) {
        void this.store.refreshCurrentHost();
      } else {
        this.store.refreshActiveFeed();
        this.store.refreshWorkspacesTab();
        this.store.refreshAgentCatalog();
      }
    })
  }
}
