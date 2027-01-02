import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { KeyboardAvoidMode } from '@kit.ArkUI';
import { bootstrapBackends } from '../app/bootstrap-backends';
import { ShellStore } from '../state/ShellStore';
import { OrcaBackendStore, connectionStateLabel } from '../backends/orca/orca-backend-store';
import { getWindowMetrics, WindowMetricsState } from '../state/WindowMetricsState';
import {
  getWindowStorageString,
  setWindowStorageString,
  WINDOW_STORAGE_KEYS
} from '../state/WindowStorageKeys';
import { AppNavigator } from '../navigation/AppNavigator';
import { BackendKind } from '../backends/core/backend-types';
import { ProtocolHostDispatcher } from '../app/ProtocolHostDispatcher';
import { isOrcaManagedRoute, OrcaRouteDispatcher } from '../app/OrcaRouteDispatcher';
import { codeHostStore } from '../application/code-host/code-host-store';
import { shouldAppHandleGlobalShortcut } from '../application/terminal-shortcut-policy';
import { AppRouteCommand, BotDetailRouteParam, BotGroupRouteParam, BreakpointType, BrowserRouteParam, CodeHostRouteParam, HostRouteParam, ProtocolDetailRouteParam, ProtocolHostRouteParam, ProtocolPairRouteParam, ProtocolSourceControlRouteParam, ProtocolTerminalRouteParam, ROUTE_BOT_DETAIL, ROUTE_BOT_GROUP, ROUTE_BROWSER, ROUTE_CODE_HOST, ROUTE_CONFIRM, ROUTE_DETAIL_HOME, ROUTE_ONBOARDING, ROUTE_PAIR, ROUTE_PROTOCOL_HOST, ROUTE_PROTOCOL_PAIR, ROUTE_PROTOCOL_SOURCE_CONTROL, ROUTE_PROTOCOL_TERMINAL, ROUTE_SESSION, ROUTE_SETTINGS, ROUTE_SETTINGS_ABOUT, ROUTE_SETTINGS_APPEARANCE, ROUTE_SETTINGS_APPEARANCE_CARD_META, ROUTE_SETTINGS_APPEARANCE_LANGUAGE, ROUTE_SETTINGS_APPEARANCE_TEXT, ROUTE_SETTINGS_APPEARANCE_THEME, ROUTE_SETTINGS_CHAT, ROUTE_SETTINGS_CODE_HOST, ROUTE_SETTINGS_DEFAULT_AGENT_VIEW, ROUTE_SETTINGS_DEMO_MODE, ROUTE_SETTINGS_DEVICES, ROUTE_SETTINGS_DIAGNOSTICS, ROUTE_SETTINGS_NOTIFICATIONS, ROUTE_SETTINGS_ORCA, ROUTE_SETTINGS_PROTOCOLS, ROUTE_SETTINGS_PROTOCOL_DETAIL, ROUTE_SETTINGS_SECURITY, ROUTE_SETTINGS_TAILSCALE, ROUTE_SETTINGS_TERMINAL, ROUTE_SETTINGS_TERMINAL_KEYS, ROUTE_SETTINGS_TERMINAL_THEME, ROUTE_SETTINGS_BOTS, ROUTE_SETTINGS_USAGE, ROUTE_SETTINGS_WORKSPACES, ROUTE_SOURCE_CONTROL, ROUTE_FILES, SessionRouteParam, TasksRouteParam, ROUTE_HOST, ROUTE_TASKS } from '../navigation/Routes';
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
import { AUTO_ENABLE_DEMO_SHOWCASE } from '../protocol/build-info';
import { dismissHarmonySnackBar, showHarmonySnackBar, showToastMessage } from '../ui/Feedback';
import { AppMotion } from '../ui/AppMotion';
import { AppGroupedCard, AppIconButton, AppPrimaryButton, AppSecondaryButton } from '../ui/AppPrimitives';
import { appAccent } from '../ui/AppAccentTheme';
import { PodPilotBrandEmblem } from '../ui/PodPilotGlassIcon';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography,
  appScrollBarState,
  appScrollBarWidth
} from '../ui/AppTheme';
import {
  AppActivityGlyph,
  AppLiveState,
  isListScrolling,
  normalizeAppLiveState
} from '../ui/AppStatusIndicator';
import { StatusDot } from '../ui/StatusViews';
import { OnboardingScreen } from '../features/onboarding/OnboardingScreen';
import { HomeRow } from '../mobile/orca-mobile';
import { resolveAgentIcon } from '../mobile/agent-icons';
import { AgentBrandIcon } from '../features/shared/AgentBrandIcon';
import { FeedItemModel } from '../backends/orca/services/feed-action-service';
import { HomeScreen } from '../features/home/HomeScreen';
import { DeviceSidebar } from '../features/home/DeviceSidebar';
import { PairingScreen } from '../features/pairing/PairingScreen';
import { BrowserScreen } from '../features/browser/BrowserScreen';
import { SourceControlScreen } from '../features/source-control/SourceControlScreen';
import { CodeHostScreen } from '../features/code-host/CodeHostScreen';
import { CodeHostSettingsScreen } from '../features/code-host/CodeHostSettingsScreen';
import { SettingsScreen } from '../features/settings/SettingsScreen';
import { ProtocolsSettings } from '../features/settings/ProtocolsSettings';
import { ProtocolDetailSettings } from '../features/settings/ProtocolDetailSettings';
import {
  AppearanceCardMetaSettings,
  AppearanceLanguageSettings,
  AppearanceSettings,
  AppearanceTextSettings,
  AppearanceThemeSettings
} from '../features/settings/AppearanceSettings';
import { SecuritySettings } from '../features/settings/SecuritySettings';
import { AboutSettings } from '../features/settings/AboutSettings';
import { TailscaleSettings } from '../features/settings/TailscaleSettings';
import { DemoModeSettings } from '../features/settings/DemoModeSettings';
import {
  TerminalKeysSettings,
  TerminalSettings,
  TerminalThemeSettings
} from '../features/settings/TerminalSettings';
import { SshPairScreen } from '../features/ssh/SshPairScreen';
import { SshTerminalScreen } from '../features/ssh/SshTerminalScreen';

interface QuickResumeEntry {
  key: string;
  title: string;
  subtitle: string;
  age: string;
  liveState: AppLiveState;
  needsYou: boolean;
  agentId: string;
  feedItem: FeedItemModel | null;
  catalogRow: HomeRow | null;
}

@Entry
@ComponentV2
struct Index {
  private readonly shell: ShellStore = new ShellStore();
  private readonly store: OrcaBackendStore = new OrcaBackendStore();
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
      this.getUIContext().animateTo({ curve: AppMotion.SPRING_SMOOTH }, () => {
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
      this.shell.isSidebarVisibleTab(this.activeTab) &&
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
      this.shell.setNavDepth(this.navDepth);
      if (this.navDepth === 0 || this.nav.currentRoute() !== ROUTE_SESSION) {
        this.splitSidebarCollapsed = false;
      }
      if (this.navDepth > prevDepth && !this.isSplitEligible() && this.shell.deviceSidebarOpen) {
        this.shell.setDeviceSidebarOpen(false);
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
        route === ROUTE_SETTINGS_APPEARANCE_THEME ||
        route === ROUTE_SETTINGS_APPEARANCE_TEXT ||
        route === ROUTE_SETTINGS_APPEARANCE_CARD_META ||
        route === ROUTE_SETTINGS_APPEARANCE_LANGUAGE ||
        route === ROUTE_SETTINGS_CHAT ||
        route === ROUTE_SETTINGS_NOTIFICATIONS ||
        route === ROUTE_SETTINGS_TERMINAL ||
        route === ROUTE_SETTINGS_TERMINAL_THEME ||
        route === ROUTE_SETTINGS_TERMINAL_KEYS ||
        route === ROUTE_SETTINGS_SECURITY ||
        route === ROUTE_SETTINGS_DIAGNOSTICS ||
        route === ROUTE_SETTINGS_ABOUT ||
        route === ROUTE_SETTINGS_TAILSCALE ||
        route === ROUTE_SETTINGS_DEMO_MODE ||
        route === ROUTE_SETTINGS_DEVICES ||
        route === ROUTE_SETTINGS_PROTOCOLS ||
        route === ROUTE_SETTINGS_PROTOCOL_DETAIL ||
        route === ROUTE_SETTINGS_CODE_HOST ||
        route === ROUTE_SETTINGS_ORCA ||
        route === ROUTE_SETTINGS_WORKSPACES ||
        route === ROUTE_SETTINGS_BOTS ||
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

    bootstrapBackends(this.shell, this.store);
    this.shell.onRouteCommand = (command: AppRouteCommand) => {
      this.dispatchRouteCommand(command);
    };
    this.shell.shouldDeferBump = () => isListScrolling();
    const prevOnStateChanged = this.shell.onAnyBackendStateChanged;
    this.shell.onAnyBackendStateChanged = () => {
      this.store.bumpExternalStatsRev();
      if (this.storeInitialized) {
        if (prevOnStateChanged) {
          prevOnStateChanged();
        } else {
          void this.store.feedStore.syncFormWidgetStatus(false);
        }
      }
    };
    this.shell.onClipboardText = (_text: string) => {
      showToastMessage(t('tmux.terminal.copySuccess'), 1800, this.getUIContext());
    };
    this.shell.initPlugins(context, systemKits);
    this.shell.reconnectAll('orca');

    void this.store.init(context, systemKits).then(() => {
      this.store.service?.setNetworkRecoveryHook(() => {
        this.shell.onNetworkAvailable('orca');
      });
      this.storeInitialized = true;
      this.lastActiveTab = this.shell.activeTab;
      if (AUTO_ENABLE_DEMO_SHOWCASE && this.shell.totalHostCount() === 0) {
        this.shell.completeOnboarding();
        this.shell.setDemoModeEnabled(true);
        this.showOnboarding = false;
      } else {
        this.showOnboarding = !this.shell.onboardingCompleted && this.shell.totalHostCount() === 0;
      }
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
      void this.shell.refreshAllExternalHosts('orca');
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
      if (this.store.toastMessage && !this.shell.demoModeEnabled) {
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
      if (this.navDepth > 0 && this.shell.deviceSidebarOpen) {
        this.shell.setDeviceSidebarOpen(false);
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
        this.shell.setNavDepth(this.navDepth);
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
      this.shell.completeOnboarding();
      this.showOnboarding = false;
      this.ensureSplitDetailRoot();
      return true;
    }
    if (!this.isXlSplit() && this.deviceSidebarOpen && this.shell.isSidebarVisibleTab(this.activeTab)) {
      this.shell.setDeviceSidebarOpen(false);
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
        liveState: item.category === 'needs-you' ? 'needs_you' : normalizeAppLiveState(item.state),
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
        const liveState = normalizeAppLiveState(row.state ?? '');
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
        PodPilotBrandEmblem({ emblemSize: 76 })

        Column({ space: AppSpacing.XSM }) {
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
          Column({ space: AppSpacing.SM }) {
            Row({ space: AppSpacing.SM }) {
              Text(
                this.quickResumeEntries().some((item: QuickResumeEntry) => item.needsYou)
                  ? t('home.feed.needsYourAction')
                  : t('home.workspaces.recent')
              )
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_text_tertiary'))
                .maxLines(1)
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                .layoutWeight(1)
              Text(String(this.quickResumeEntries().length))
                .fontSize($r('app.float.orca_badge_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            }
            .width('100%')
            .padding({ left: AppSpacing.XS, right: AppSpacing.XS })

            AppGroupedCard({ cardRadius: AppRadius.CARD }) {
              ForEach(this.quickResumeEntries(), (entry: QuickResumeEntry, idx: number) => {
                if (idx > 0) {
                  Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 48 })
                }
                Row({ space: AppSpacing.MD }) {
                  if (entry.agentId && resolveAgentIcon(entry.agentId) !== undefined) {
                    AgentBrandIcon({
                      agentId: entry.agentId,
                      iconSize: AppIconSize.LG,
                      iconRadius: 4
                    })
                  } else {
                    AppActivityGlyph({
                      state: entry.liveState,
                      glyphSize: 14
                    })
                  }
                  Column({ space: AppSpacing.XXS }) {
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
                      .borderRadius(AppRadius.PILL)
                      .maxLines(1)
                      .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                  } else if (entry.liveState === 'working' || entry.liveState === 'monitoring') {
                    AppActivityGlyph({
                      state: entry.liveState,
                      glyphSize: 12
                    })
                  } else if (entry.age) {
                    Text(entry.age)
                      .fontSize($r('app.float.orca_badge_size'))
                      .fontColor($r('app.color.orca_muted'))
                      .maxLines(1)
                      .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                  }

                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(AppIconSize.MD)
                    .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                    .fontColor([$r('app.color.orca_muted')])
                }
                .width('100%')
                .constraintSize({ minHeight: 56 })
                .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 10, bottom: 10 })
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
          AppGroupedCard({ cardRadius: AppRadius.CARD }) {
            ForEach(this.store.hosts, (host: PairedHost, idx: number) => {
              if (idx > 0) {
                Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: 48 })
              }
              Row({ space: AppSpacing.MD }) {
                StatusDot({
                  state: this.store.hostSummary(host).connected
                    ? 'connected'
                    : (this.store.hostSummary(host).state === 'auth-failed' ? 'auth-failed' : 'inactive'),
                  dotSize: 8
                })
                Column({ space: AppSpacing.XXS }) {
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
                  .fontSize(AppIconSize.MD)
                  .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                  .fontColor([$r('app.color.orca_muted')])
              }
              .width('100%')
              .constraintSize({ minHeight: 58 })
              .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 10, bottom: 10 })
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

        Row({ space: AppSpacing.MD }) {
          Column() {
            AppPrimaryButton({
              label: t('app.pairScan.scanCode'),
              leadingSymbol: $r('sys.symbol.qrcode'),
              onTap: () => void this.triggerScanPair()
            })
          }
          .layoutWeight(1)

          Column() {
            AppSecondaryButton({
              label: t('app.pairScan.pasteCode'),
              leadingSymbol: $r('sys.symbol.clipboard_sharing'),
              onTap: () => this.nav.push(ROUTE_PAIR)
            })
          }
          .layoutWeight(1)
        }
        .width('100%')

        Row({ space: AppSpacing.MD }) {
          if (this.store.connectedIds.length > 0) {
            Column() {
              AppSecondaryButton({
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
            AppSecondaryButton({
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
    .scrollBar(appScrollBarState(this.breakpoint, this.is2in1))
    .scrollBarWidth(appScrollBarWidth(this.breakpoint, this.is2in1))
    .fadingEdge(false)
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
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
      } else if (isOrcaManagedRoute(name)) {
        OrcaRouteDispatcher({
          name,
          param,
          shell: this.shell,
          store: this.store,
          nav: this.nav,
          breakpoint: this.breakpoint,
          splitEligible: this.isSplitEligible(),
          xlSplit: this.isXlSplit(),
          splitSidebarCollapsed: this.splitSidebarCollapsed,
          onToggleSplitSidebar: () => {
            this.setSplitSidebarCollapsed(!this.splitSidebarCollapsed);
          },
          onPaired: (pairedHostId: string) => {
            this.showOnboarding = false;
            this.resetStackToBase();
            this.store.pendingOffer = null;
            if (pairedHostId) {
              this.nav.openHost(pairedHostId);
            }
          }
        })
      } else if (name === ROUTE_PAIR) {
        PairingScreen({
          shell: this.shell,
          store: this.store,
          onBack: () => {
            this.nav.pop();
          },
          onOfferReady: () => {
            this.nav.push(ROUTE_CONFIRM);
          },
          onOpenProtocolPair: (backend: BackendKind) => {
            this.nav.push(ROUTE_PROTOCOL_PAIR, new ProtocolPairRouteParam(backend));
          }
        })
      } else if (name === ROUTE_PROTOCOL_PAIR) {
        SshPairScreen({
          shell: this.shell,
          backend: (param as ProtocolPairRouteParam | null)?.backend ?? '',
          editHostId: (param as ProtocolPairRouteParam | null)?.hostId ?? '',
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          },
          onPaired: (hostId: string) => {
            const backend = (param as ProtocolPairRouteParam | null)?.backend ?? '';
            this.showOnboarding = false;
            this.nav.replace(ROUTE_PROTOCOL_HOST, new ProtocolHostRouteParam(backend, hostId));
          }
        })
      } else if (name === ROUTE_PROTOCOL_HOST) {
        ProtocolHostDispatcher({
          shell: this.shell,
          backend: (param as ProtocolHostRouteParam | null)?.backend ?? '',
          hostId: (param as ProtocolHostRouteParam | null)?.hostId ?? '',
          fontSize: this.shell.terminalFont,
          fontFamily: this.shell.terminalFontFamily,
          isDark: this.isEffectiveDark(),
          breakpoint: this.breakpoint,
          initialNewCwd: (param as ProtocolHostRouteParam | null)?.initialNewCwd ?? '',
          disableInnerSplit: !this.splitSidebarCollapsed && (this.isXlSplit() || (this.isSplitEligible() && this.navDepth > 0)),
          onBack: () => {
            this.nav.pop();
          },
          onEditHost: (backend: BackendKind, hostId: string) => {
            this.nav.push(ROUTE_PROTOCOL_PAIR, new ProtocolPairRouteParam(backend, hostId));
          },
          onOpenTerminal: (backend: BackendKind, hostId: string, targetId: string) => {
            this.nav.push(ROUTE_PROTOCOL_TERMINAL, new ProtocolTerminalRouteParam(backend, hostId, targetId));
          },
          onFontSizeChange: (size: number) => {
            this.shell.setTerminalFont(size);
          },
          onOpenLink: (url: string) => {
            this.nav.push(ROUTE_BROWSER, new BrowserRouteParam(url));
          }
        })
      } else if (name === ROUTE_PROTOCOL_TERMINAL) {
        SshTerminalScreen({
          shell: this.shell,
          backend: (param as ProtocolTerminalRouteParam | null)?.backend ?? '',
          hostId: (param as ProtocolTerminalRouteParam | null)?.hostId ?? '',
          targetId: (param as ProtocolTerminalRouteParam | null)?.targetId ?? '',
          fontSize: this.shell.terminalFont,
          fontFamily: this.shell.terminalFontFamily,
          isDark: this.isEffectiveDark(),
          onBack: () => {
            if (this.splitSidebarCollapsed) {
              this.setSplitSidebarCollapsed(false);
            }
            this.nav.pop();
          },
          onImmersiveChange: (immersive: boolean) => {
            if (this.isXlSplit()) {
              this.setSplitSidebarCollapsed(immersive);
            }
          },
          onFontSizeChange: (size: number) => {
            this.shell.setTerminalFont(size);
          },
          onOpenLink: (url: string) => {
            this.nav.push(ROUTE_BROWSER, new BrowserRouteParam(url));
          }
        })
      } else if (name === ROUTE_PROTOCOL_SOURCE_CONTROL) {
        SourceControlScreen({
          port: this.shell.getPlugin((param as ProtocolSourceControlRouteParam | null)?.backend ?? '')
            ?.createSourceControlPort?.(
              (param as ProtocolSourceControlRouteParam | null)?.hostId ?? '',
              (param as ProtocolSourceControlRouteParam | null)?.targetId ?? ''
            ) ?? undefined,
          workspaceName: (param as ProtocolSourceControlRouteParam | null)?.title ?? '',
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          },
          onBanner: (message: string, _isError: boolean) => {
            showToastMessage(message, 2200, this.getUIContext());
          },
          onOpenCodeHostPr: (repoFullName: string, prNumber: number) => {
            this.nav.push(ROUTE_CODE_HOST, new CodeHostRouteParam(repoFullName, prNumber));
          }
        })
      } else if (name === ROUTE_CODE_HOST) {
        CodeHostScreen({
          shell: this.shell,
          breakpoint: this.breakpoint,
          initialRepo: (param as CodeHostRouteParam | null)?.repoFullName ?? '',
          initialPrNumber: (param as CodeHostRouteParam | null)?.initialPrNumber ?? 0,
          onBack: () => {
            this.nav.pop();
          },
          onOpenSettings: () => {
            this.nav.push(ROUTE_SETTINGS_CODE_HOST);
          }
        })
      } else if (name === ROUTE_SETTINGS_CODE_HOST) {
        CodeHostSettingsScreen({
          shell: this.shell,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_BROWSER) {
        BrowserScreen({
          shell: this.shell,
          initialUrl: (param as BrowserRouteParam | null)?.initialUrl ?? 'http://localhost:3000',
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS) {
        SettingsScreen({
          shell: this.shell,
          rev: this.shell.rev,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          },
          onNavigate: (route: string) => {
            this.nav.push(route);
          }
        })
      } else if (name === ROUTE_SETTINGS_APPEARANCE) {
        AppearanceSettings({
          shell: this.shell,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          },
          onNavigate: (route: string) => {
            this.nav.push(route);
          }
        })
      } else if (name === ROUTE_SETTINGS_APPEARANCE_THEME) {
        AppearanceThemeSettings({
          shell: this.shell,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_APPEARANCE_TEXT) {
        AppearanceTextSettings({
          shell: this.shell,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_APPEARANCE_CARD_META) {
        AppearanceCardMetaSettings({
          shell: this.shell,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_APPEARANCE_LANGUAGE) {
        AppearanceLanguageSettings({
          shell: this.shell,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_TERMINAL) {
        TerminalSettings({
          shell: this.shell,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          },
          onNavigate: (route: string) => {
            this.nav.push(route);
          }
        })
      } else if (name === ROUTE_SETTINGS_TERMINAL_THEME) {
        TerminalThemeSettings({
          shell: this.shell,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_TERMINAL_KEYS) {
        TerminalKeysSettings({
          shell: this.shell,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_SECURITY) {
        SecuritySettings({
          shell: this.shell,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_ABOUT) {
        AboutSettings({
          shell: this.shell,
          breakpoint: this.breakpoint,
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
          shell: this.shell,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_DEMO_MODE) {
        DemoModeSettings({
          shell: this.shell,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          }
        })
      } else if (name === ROUTE_SETTINGS_PROTOCOLS) {
        ProtocolsSettings({
          shell: this.shell,
          rev: this.shell.rev,
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          },
          onNavigate: (route: string) => {
            this.nav.push(route);
          },
          onOpenProtocolDetail: (backend: BackendKind) => {
            this.nav.push(ROUTE_SETTINGS_PROTOCOL_DETAIL, new ProtocolDetailRouteParam(backend));
          }
        })
      } else if (name === ROUTE_SETTINGS_PROTOCOL_DETAIL) {
        ProtocolDetailSettings({
          shell: this.shell,
          rev: this.shell.rev,
          backend: (param as ProtocolDetailRouteParam | null)?.backend ?? '',
          breakpoint: this.breakpoint,
          onBack: () => {
            this.nav.pop();
          },
          onOpenProtocolPair: (backend: BackendKind, hostId?: string) => {
            this.nav.push(ROUTE_PROTOCOL_PAIR, new ProtocolPairRouteParam(backend, hostId ?? ''));
          },
          onOpenProtocolHost: (backend: BackendKind, hostId: string) => {
            this.nav.push(ROUTE_PROTOCOL_HOST, new ProtocolHostRouteParam(backend, hostId));
          }
        })
      } else if (name === ROUTE_ONBOARDING) {
        OnboardingScreen({
          shell: this.shell,
          onFinish: () => {
            this.nav.pop();
          },
          onStartPair: () => {
            this.nav.replace(ROUTE_SETTINGS_PROTOCOLS);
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

  private dismissOnboardingTransitionDuration(): number {
    if (this.breakpoint === 'xl') {
      return 300;
    }
    if (this.breakpoint === 'lg') {
      return 260;
    }
    return 220;
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.showOnboarding) {
        Column() {
          OnboardingScreen({
            shell: this.shell,
            onFinish: () => {
              this.getUIContext().animateTo(
                { duration: this.dismissOnboardingTransitionDuration(), curve: Curve.EaseOut },
                () => {
                  this.showOnboarding = false;
                }
              );
              this.ensureSplitDetailRoot();
            },
            onStartPair: () => {
              this.getUIContext().animateTo(
                { duration: this.dismissOnboardingTransitionDuration(), curve: Curve.EaseOut },
                () => {
                  this.showOnboarding = false;
                }
              );
              this.ensureSplitDetailRoot();
              this.nav.push(ROUTE_SETTINGS_PROTOCOLS);
            }
          })
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.statusBarHeightVp, bottom: this.navIndicatorHeightVp })
        .transition(TransitionEffect.OPACITY.animation({ duration: this.dismissOnboardingTransitionDuration(), curve: Curve.EaseOut }))
      } else {
        Stack({ alignContent: Alignment.TopStart }) {
          Row() {
            Column() {
              if (this.showEmbeddedXlSidebar()) {
                DeviceSidebar({
                  shell: this.shell,
                  store: this.store,
                  rev: this.shell.rev,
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
                  onOpenProtocolHost: (backend: BackendKind, hostId: string) => {
                    const param = new ProtocolHostRouteParam(backend, hostId);
                    if (this.isXlSplit() && this.nav.depth() > 0) {
                      this.nav.replace(ROUTE_PROTOCOL_HOST, param);
                    } else {
                      this.nav.push(ROUTE_PROTOCOL_HOST, param);
                    }
                  },
                  onOpenProtocolPair: (backend: BackendKind) => {
                    this.nav.push(ROUTE_PROTOCOL_PAIR, new ProtocolPairRouteParam(backend));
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
                  shell: this.shell,
                  store: this.store,
                  rev: this.shell.rev,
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
                  onOpenProtocolHost: (backend: BackendKind, hostId: string, initialNewCwd?: string) => {
                    const param = new ProtocolHostRouteParam(backend, hostId, initialNewCwd ?? '');
                    if (this.isXlSplit() && this.nav.depth() > 0) {
                      this.nav.replace(ROUTE_PROTOCOL_HOST, param);
                    } else {
                      this.nav.push(ROUTE_PROTOCOL_HOST, param);
                    }
                  },
                  onOpenProtocolTerminal: (backend: BackendKind, hostId: string, targetId: string) => {
                    const param = new ProtocolTerminalRouteParam(backend, hostId, targetId);
                    if (this.isXlSplit() && this.nav.depth() > 0) {
                      this.nav.replace(ROUTE_PROTOCOL_TERMINAL, param);
                    } else {
                      this.nav.push(ROUTE_PROTOCOL_TERMINAL, param);
                    }
                  }
                })
              }
              .mode(
                !this.splitSidebarCollapsed && (this.isXlSplit() || (this.isSplitEligible() && this.navDepth > 0))
                  ? NavigationMode.Split
                  : NavigationMode.Stack
              )
              // xl narrows navBar to 360vp so the 256vp embedded sidebar + 320vp minContentWidth fit cleanly.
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

          if (!this.isXlSplit() && this.deviceSidebarOpen && this.shell.isSidebarVisibleTab(this.activeTab)) {
            Column()
              .width('100%')
              .height('100%')
              .backgroundColor($r('app.color.orca_scrim'))
              .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
              .transition(AppMotion.SCRIM_TRANSITION)
              .onClick(() => {
                this.store.kits?.haptics.impact('light');
                this.shell.setDeviceSidebarOpen(false);
              })

            Column() {
              DeviceSidebar({
                shell: this.shell,
                store: this.store,
                rev: this.shell.rev,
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
                onOpenProtocolHost: (backend: BackendKind, hostId: string) => {
                  const param = new ProtocolHostRouteParam(backend, hostId);
                  if (this.isXlSplit() && this.nav.depth() > 0) {
                    this.nav.replace(ROUTE_PROTOCOL_HOST, param);
                  } else {
                    this.nav.push(ROUTE_PROTOCOL_HOST, param);
                  }
                },
                onOpenProtocolPair: (backend: BackendKind) => {
                  this.nav.push(ROUTE_PROTOCOL_PAIR, new ProtocolPairRouteParam(backend));
                }
              })
            }
            .width(this.breakpoint === 'lg' ? 280 : 268)
            .height('100%')
            .transition(AppMotion.START_DRAWER_TRANSITION)
          }

          if (this.shouldShowFloatingSidebarButton()) {
            AppIconButton({
              symbol: this.deviceSidebarOpen ? $r('sys.symbol.open_sidebar') : $r('sys.symbol.close_sidebar'),
              iconSize: AppIconSize.XL,
              buttonSize: AppTouch.ICON_BUTTON,
              active: this.deviceSidebarOpen,
              glass: true,
              bounceTrigger: this.sidebarBounce,
              a11yLabel: this.deviceSidebarOpen ? t('home.sidebar.closeSidebar') : t('home.harmony.toggleSidebar'),
              onTap: () => {
                this.sidebarBounce++;
                this.shell.toggleDeviceSidebar();
              }
            })
              .margin({
                top: this.statusBarHeightVp + Math.floor((56 - AppTouch.ICON_BUTTON) / 2),
                left: AppSpacing.MD + this.cutoutLeftVp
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
          this.shell.isSidebarVisibleTab(this.activeTab)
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
      if (
        !this.showOnboarding &&
        shouldAppHandleGlobalShortcut('b', true, false, false, this.nav.currentRoute()) &&
        !this.isXlSplit() &&
        this.shell.isSidebarVisibleTab(this.activeTab)
      ) {
        this.store.kits?.haptics.impact('light');
        this.shell.toggleDeviceSidebar();
      }
    })
    .keyboardShortcut('r', [ModifierKey.CTRL], () => {
      if (
        this.showOnboarding ||
        !shouldAppHandleGlobalShortcut('r', true, false, false, this.nav.currentRoute())
      ) {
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
