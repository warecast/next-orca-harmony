import { common } from '@kit.AbilityKit';
import {
  AgentAttentionCounts,
  AgentSnapshot
} from '../application/agent-awareness/agent-awareness-types';
import {
  countAgentAttention,
  fromUnifiedInboxItem,
  sortAgentSnapshots
} from '../application/agent-awareness/agent-signal-normalizer';
import { NativeReminderPublisher } from '../application/native-reminder-publisher';
import {
  ExternalWidgetContributions,
  ExtraBackendHostStats,
  WidgetFocusItemLike
} from '../application/multi-backend-widget-summary';
import { TerminalStreamDriver } from '../application/terminal-stream-driver';
import { UnifiedInboxItem } from '../application/unified-inbox';
import { ProtocolExtensionRegistry } from '../app/ProtocolExtensionRegistry';
import { ProtocolExtensionContribution } from '../backends/core/protocol-extension';
import {
  BackendAttentionEvent,
  BackendHostStats,
  BackendPluginHooks,
  BackendSshKeyMeta,
  UnifiedHostSummary
} from '../backends/core/backend-plugin';
import { BackendPlugin } from '../backends/core/backend-plugin-runtime';
import {
  BackendRuntimeRegistry,
  resolveNotificationTarget
} from '../backends/core/backend-runtime-registry';
import { BackendCapabilityKey, BackendKind } from '../backends/core/backend-types';
import {
  AppRouteCommand,
  routeCommandForUnifiedTarget
} from '../navigation/Routes';
import { SystemKitsFacade } from '../platform/contracts';
import { SettingsState, StoreBridge, StoreNotifyScope } from './SettingsState';

class NoopStoreBridge implements StoreBridge {
  notify(_scope?: StoreNotifyScope): void {}
  notifyImmediate(_scope?: StoreNotifyScope): void {}
  notifyChatStream(): void {}
  setBanner(_message: string, _isError?: boolean): void {}
  clearBanner(): void {}
  emitToast(_message: string): void {}
  openRoute(_command: AppRouteCommand): void {}
}

export interface ShellSettingsBridge {
  getThemeIndex(): number;
  getThemeName(index: number): string;
  getLanguagePreference(): string;
  getBiometricGuardEnabled(): boolean;
  getWindowPrivacyModeEnabled(): boolean;
  getNotificationsEnabled(): boolean;
  getDemoSessionFilter(): string;
  displayIp(ip: string): string;
  displayTailnet(name: string): string;
  setThemeIndex(index: number): void;
  changeLanguage(language: string): Promise<void>;
  setDemoModeEnabled(enabled: boolean): void;
  setDemoSessionFilter(value: string): void;
  setBiometricGuardEnabled(enabled: boolean): void;
  setWindowPrivacyModeEnabled(enabled: boolean): void;
  setBanner(message: string, isError?: boolean): void;
  notify(): void;
  refreshAllHosts(): Promise<void>;
}

export interface ShellChromeBridge {
  getActiveTab(): number;
  getDeviceSidebarOpen(): boolean;
  setDeviceSidebarOpen(open: boolean): void;
  toggleDeviceSidebar(): void;
  setNavDepth(depth: number): void;
  isSidebarVisibleTab(tabIndex?: number): boolean;
}

export type WidgetCancelTurnHandler = (
  hostId: string,
  worktreeId: string,
  paneKey: string
) => Promise<boolean>;

let activeWidgetCancelHandler: WidgetCancelTurnHandler | null = null;

export function registerWidgetCancelTurnHandler(handler: WidgetCancelTurnHandler | null): void {
  activeWidgetCancelHandler = handler;
}

export async function cancelAgentTurnFromWidget(
  hostId: string,
  worktreeId: string,
  paneKey: string
): Promise<boolean> {
  if (!activeWidgetCancelHandler) {
    return false;
  }
  return await activeWidgetCancelHandler(hostId, worktreeId, paneKey);
}

const SHELL_BUMP_COALESCE_MS = 400;
const SHELL_NOTIFY_COALESCE_MS = 1200;
const SHELL_BUMP_SCROLL_DEFER_MS = 250;

export interface AggregatedBackendStats {
  hostCount: number;
  onlineHostCount: number;
  activeCount: number;
  pendingCount: number;
  byBackend: BackendHostStats[];
}

/**
 * Protocol-agnostic shell store coordinating registered BackendPlugins,
 * multi-backend host/inbox/widget aggregation, and shell lifecycle notifications.
 * Must NEVER import orca-mobile, direct-transport, or any concrete backend package.
 */
@ObservedV2
export class ShellStore {
  @Trace rev: number = 0;
  @Trace context: common.UIAbilityContext | null = null;
  @Trace activeTabIndex: number = 0;
  @Trace activeWorkspaceFilterId: string = '';
  @Trace activeBackendFilter: string = 'all';
  kits: SystemKitsFacade | null = null;

  readonly reminderPublisher: NativeReminderPublisher = new NativeReminderPublisher();
  readonly protocolExtensions: ProtocolExtensionRegistry = new ProtocolExtensionRegistry();
  readonly backends: BackendRuntimeRegistry<UnifiedInboxItem, WidgetFocusItemLike, BackendPlugin> =
    new BackendRuntimeRegistry<UnifiedInboxItem, WidgetFocusItemLike, BackendPlugin>();

  onRouteCommand: ((command: AppRouteCommand) => void) | null = null;
  onAttentionEvent: ((event: BackendAttentionEvent) => void) | null = null;
  onAnyBackendStateChanged: (() => void) | null = null;
  onClipboardText: ((text: string) => void) | null = null;
  shouldDeferBump: (() => boolean) | null = null;

  private settings: SettingsState | null = null;
  private settingsBridge: ShellSettingsBridge | null = null;
  private chromeBridge: ShellChromeBridge | null = null;
  private readonly seenInboxItemAt: Map<string, number> = new Map();
  private bumpTimer: number = -1;
  private notifyTimer: number = -1;
  private cachedAllHosts: UnifiedHostSummary[] | null = null;
  private cachedHostStats: AggregatedBackendStats | null = null;
  private cachedAgentSnapshots: AgentSnapshot[] | null = null;
  private readonly cachedUnifiedInboxByExclude: Map<string, UnifiedInboxItem[]> = new Map();
  private readonly cachedNonBackendHostCountByExclude: Map<string, number> = new Map();

  private invalidateCaches(): void {
    this.cachedAllHosts = null;
    this.cachedHostStats = null;
    this.cachedAgentSnapshots = null;
    this.cachedUnifiedInboxByExclude.clear();
    this.cachedNonBackendHostCountByExclude.clear();
  }

  setActiveTabIndex(index: number): void {
    this.activeTabIndex = index;
  }

  setWorkspaceFilter(workspaceId: string): void {
    if (this.activeWorkspaceFilterId === workspaceId) {
      return;
    }
    this.activeWorkspaceFilterId = workspaceId;
    this.bumpImmediate();
  }

  setBackendFilter(backend: string): void {
    const normalized = backend.trim().toLowerCase() || 'all';
    if (this.activeBackendFilter === normalized) {
      return;
    }
    this.activeBackendFilter = normalized;
    this.bumpImmediate();
  }

  peekCollectAgentSnapshots(): AgentSnapshot[] {
    if (this.cachedAgentSnapshots === null) {
      const inbox = this.peekCollectUnifiedInbox();
      const out: AgentSnapshot[] = [];
      for (let i = 0; i < inbox.length; i++) {
        const item = inbox[i];
        const canDirectSubmit = this.supports(item.backend, 'approvals') && item.orcaFeedId.length > 0;
        out.push(fromUnifiedInboxItem(item, canDirectSubmit));
      }
      this.cachedAgentSnapshots = sortAgentSnapshots(out);
    }
    return this.cachedAgentSnapshots;
  }

  collectAgentSnapshots(): AgentSnapshot[] {
    const _rev = this.rev;
    void _rev;
    return this.peekCollectAgentSnapshots();
  }

  collectAgentAttentionCounts(): AgentAttentionCounts {
    return countAgentAttention(this.collectAgentSnapshots());
  }

  collectVisibleExtensions(): ProtocolExtensionContribution[] {
    const _rev = this.rev;
    void _rev;
    const counts: Map<string, number> = new Map();
    const byBackend = this.peekAggregateHostStats().byBackend;
    for (let i = 0; i < byBackend.length; i++) {
      const entry = byBackend[i];
      counts.set(entry.backend.trim().toLowerCase(), entry.hostCount);
    }
    return this.protocolExtensions.collectVisible(counts);
  }

  private scheduleBackendStateNotify(): void {
    if (this.notifyTimer !== -1) {
      return;
    }
    this.notifyTimer = setTimeout(() => {
      this.notifyTimer = -1;
      this.onAnyBackendStateChanged?.();
    }, SHELL_NOTIFY_COALESCE_MS);
  }

  markInboxItemSeen(key: string, activityAt: number): void {
    if (!key) {
      return;
    }
    const ts = activityAt > 0 ? activityAt : Date.now();
    const prev = this.seenInboxItemAt.get(key) ?? 0;
    if (ts > prev) {
      this.seenInboxItemAt.set(key, ts);
      this.bumpImmediate();
    }
  }

  getSeenInboxItemMap(): ReadonlyMap<string, number> {
    return this.seenInboxItemAt;
  }

  attachSettingsState(settings: SettingsState): void {
    this.settings = settings;
  }

  attachSettingsBridge(bridge: ShellSettingsBridge): void {
    this.settingsBridge = bridge;
  }

  attachChromeBridge(bridge: ShellChromeBridge): void {
    this.chromeBridge = bridge;
  }

  get settingsState(): SettingsState {
    if (!this.settings) {
      this.settings = new SettingsState(new NoopStoreBridge());
    }
    return this.settings;
  }

  get themeIndex(): number {
    return this.settingsBridge?.getThemeIndex() ?? 0;
  }

  themeName(index: number): string {
    return this.settingsBridge?.getThemeName(index) ?? '';
  }

  get languagePreference(): string {
    return this.settingsBridge?.getLanguagePreference() ?? 'system';
  }

  get biometricGuardEnabled(): boolean {
    return this.settingsBridge?.getBiometricGuardEnabled() ?? false;
  }

  get windowPrivacyModeEnabled(): boolean {
    return this.settingsBridge?.getWindowPrivacyModeEnabled() ?? false;
  }

  get notificationsEnabled(): boolean {
    return this.settingsBridge?.getNotificationsEnabled() ?? false;
  }

  get demoSessionFilter(): string {
    return this.settingsBridge?.getDemoSessionFilter() ?? '';
  }

  displayIp(ip: string): string {
    return this.settingsBridge ? this.settingsBridge.displayIp(ip) : ip;
  }

  displayTailnet(name: string): string {
    return this.settingsBridge ? this.settingsBridge.displayTailnet(name) : name;
  }

  setThemeIndex(index: number): void {
    this.settingsBridge?.setThemeIndex(index);
  }

  async changeLanguage(language: string): Promise<void> {
    if (this.settingsBridge) {
      await this.settingsBridge.changeLanguage(language);
    }
  }

  setDemoModeEnabled(enabled: boolean): void {
    this.settingsBridge?.setDemoModeEnabled(enabled);
  }

  setDemoSessionFilter(value: string): void {
    this.settingsBridge?.setDemoSessionFilter(value);
  }

  setBiometricGuardEnabled(enabled: boolean): void {
    this.settingsBridge?.setBiometricGuardEnabled(enabled);
  }

  setWindowPrivacyModeEnabled(enabled: boolean): void {
    this.settingsBridge?.setWindowPrivacyModeEnabled(enabled);
  }

  setBanner(message: string, isError: boolean = false): void {
    this.settingsBridge?.setBanner(message, isError);
  }

  notify(): void {
    this.settingsBridge?.notify();
  }

  async refreshAllHosts(): Promise<void> {
    if (this.settingsBridge) {
      await this.settingsBridge.refreshAllHosts();
    }
  }

  async refreshAllExternalHosts(excludeBackend?: BackendKind): Promise<void> {
    const normalizedExclude = (excludeBackend ?? '').trim().toLowerCase();
    const plugins = this.backends.listEnabledPlugins();
    const tasks: Promise<void>[] = [];
    for (let i = 0; i < plugins.length; i++) {
      const p = plugins[i];
      if (
        normalizedExclude.length > 0 &&
        p.descriptor.kind.trim().toLowerCase() === normalizedExclude
      ) {
        continue;
      }
      if (p.refreshAllHosts) {
        tasks.push(p.refreshAllHosts());
      }
    }
    await Promise.all(tasks);
  }

  get language(): string {
    return this.settings?.language ?? 'en';
  }

  get terminalFont(): number {
    return this.settings?.terminalFont ?? 13;
  }

  get terminalFontFamily(): string {
    return this.settings?.terminalFontFamily ?? 'monospace';
  }

  get demoModeEnabled(): boolean {
    return this.settings?.demoModeEnabled ?? false;
  }

  get onboardingCompleted(): boolean {
    return this.settings?.onboardingCompleted ?? false;
  }

  get activeTab(): number {
    return this.chromeBridge?.getActiveTab() ?? 0;
  }

  get deviceSidebarOpen(): boolean {
    return this.chromeBridge?.getDeviceSidebarOpen() ?? false;
  }

  setTerminalFont(size: number): void {
    this.settings?.setTerminalFont(size);
  }

  completeOnboarding(): void {
    this.settings?.completeOnboarding();
  }

  setDeviceSidebarOpen(open: boolean): void {
    this.chromeBridge?.setDeviceSidebarOpen(open);
  }

  toggleDeviceSidebar(): void {
    this.chromeBridge?.toggleDeviceSidebar();
  }

  setNavDepth(depth: number): void {
    this.chromeBridge?.setNavDepth(depth);
  }

  isSidebarVisibleTab(tabIndex?: number): boolean {
    return this.chromeBridge ? this.chromeBridge.isSidebarVisibleTab(tabIndex) : true;
  }

  bump(): void {
    this.invalidateCaches();
    if (this.bumpTimer !== -1) {
      return;
    }
    const flush = (): void => {
      if (this.shouldDeferBump?.()) {
        this.bumpTimer = setTimeout(flush, SHELL_BUMP_SCROLL_DEFER_MS);
        return;
      }
      this.bumpTimer = -1;
      this.rev += 1;
      this.scheduleBackendStateNotify();
    };
    this.bumpTimer = setTimeout(flush, SHELL_BUMP_COALESCE_MS);
  }

  bumpImmediate(): void {
    if (this.bumpTimer !== -1) {
      clearTimeout(this.bumpTimer);
      this.bumpTimer = -1;
    }
    this.invalidateCaches();
    this.rev += 1;
    this.scheduleBackendStateNotify();
  }

  registerPlugin(plugin: BackendPlugin): void {
    this.backends.register(plugin);
    this.bumpImmediate();
  }

  getPlugin(kind: BackendKind): BackendPlugin | undefined {
    return this.backends.get(kind);
  }

  listPlugins(): BackendPlugin[] {
    return this.backends.listPlugins();
  }

  listEnabledPlugins(): BackendPlugin[] {
    return this.backends.listEnabledPlugins();
  }

  supports(kind: BackendKind, capability: BackendCapabilityKey): boolean {
    return this.backends.supports(kind, capability);
  }

  initPlugins(context: common.UIAbilityContext, kits: SystemKitsFacade | null): void {
    this.context = context;
    this.kits = kits;
    const hooks: BackendPluginHooks = {
      onStateChanged: () => {
        this.bump();
      },
      onAttention: (event: BackendAttentionEvent) => {
        this.onAttentionEvent?.(event);
      }
    };
    const list = this.backends.listEnabledPlugins();
    for (let i = 0; i < list.length; i++) {
      const plugin = list[i];
      plugin.init(context, hooks);
      if (plugin.setClipboardListener) {
        plugin.setClipboardListener((text: string) => {
          this.onClipboardText?.(text);
        });
      }
    }
    this.bumpImmediate();
  }

  peekListAllHosts(): UnifiedHostSummary[] {
    if (this.cachedAllHosts === null) {
      this.cachedAllHosts = this.backends.collectAllHosts();
    }
    return this.cachedAllHosts;
  }

  listAllHosts(): UnifiedHostSummary[] {
    const _rev = this.rev;
    void _rev;
    return this.peekListAllHosts();
  }

  listHostsForBackend(kind: BackendKind): UnifiedHostSummary[] {
    const _rev = this.rev;
    void _rev;
    return this.backends.listHostsForBackend(kind);
  }

  peekAggregateHostStats(): AggregatedBackendStats {
    if (this.cachedHostStats === null) {
      this.cachedHostStats = this.backends.aggregateHostStats();
    }
    return this.cachedHostStats;
  }

  aggregateHostStats(): AggregatedBackendStats {
    const _rev = this.rev;
    void _rev;
    return this.peekAggregateHostStats();
  }

  totalHostCount(): number {
    return this.aggregateHostStats().hostCount;
  }

  totalOnlineHostCount(): number {
    return this.aggregateHostStats().onlineHostCount;
  }

  peekNonBackendHostCount(excludeBackend: BackendKind): number {
    const normalizedExclude = excludeBackend.trim().toLowerCase();
    const cached = this.cachedNonBackendHostCountByExclude.get(normalizedExclude);
    if (cached !== undefined) {
      return cached;
    }
    const plugins = this.backends.listEnabledPlugins();
    let count = 0;
    for (let i = 0; i < plugins.length; i++) {
      const p = plugins[i];
      if (p.descriptor.kind.trim().toLowerCase() === normalizedExclude) {
        continue;
      }
      count += p.getHostStats().hostCount;
    }
    this.cachedNonBackendHostCountByExclude.set(normalizedExclude, count);
    return count;
  }

  nonBackendHostCount(excludeBackend: BackendKind): number {
    const _rev = this.rev;
    void _rev;
    return this.peekNonBackendHostCount(excludeBackend);
  }

  peekCollectUnifiedInbox(excludeBackend?: BackendKind): UnifiedInboxItem[] {
    const normalizedExclude = (excludeBackend ?? '').trim().toLowerCase();
    const cached = this.cachedUnifiedInboxByExclude.get(normalizedExclude);
    if (cached !== undefined) {
      return cached;
    }
    const plugins = this.backends.listEnabledPlugins();
    const out: UnifiedInboxItem[] = [];
    for (let i = 0; i < plugins.length; i++) {
      const p = plugins[i];
      if (
        normalizedExclude.length > 0 &&
        p.descriptor.kind.trim().toLowerCase() === normalizedExclude
      ) {
        continue;
      }
      const items = p.collectInboxItems();
      for (let j = 0; j < items.length; j++) {
        out.push(items[j]);
      }
    }
    this.cachedUnifiedInboxByExclude.set(normalizedExclude, out);
    return out;
  }

  collectUnifiedInbox(excludeBackend?: BackendKind): UnifiedInboxItem[] {
    const _rev = this.rev;
    void _rev;
    return this.peekCollectUnifiedInbox(excludeBackend);
  }

  collectExternalLiveViewItems(excludeBackend: BackendKind): UnifiedInboxItem[] {
    return this.collectUnifiedInbox(excludeBackend);
  }

  collectExternalWidgetContributions(excludeBackend: BackendKind): ExternalWidgetContributions {
    const normalizedExclude = excludeBackend.trim().toLowerCase();
    const plugins = this.backends.listEnabledPlugins();
    const extras: ExtraBackendHostStats[] = [];
    const items: WidgetFocusItemLike[] = [];
    for (let i = 0; i < plugins.length; i++) {
      const p = plugins[i];
      if (p.descriptor.kind.trim().toLowerCase() === normalizedExclude) {
        continue;
      }
      const stats = p.getHostStats();
      const pluginHosts = p.listHosts().map((h: UnifiedHostSummary) => h.name);
      const inbox = p.collectInboxItems();
      let completedCount = 0;
      for (let j = 0; j < inbox.length; j++) {
        if (inbox[j].attention === 'done') {
          completedCount += 1;
        }
      }
      extras.push({
        hostCount: stats.hostCount,
        onlineHostCount: stats.onlineHostCount,
        activeCount: stats.activeCount,
        pendingCount: stats.pendingCount,
        completedCount,
        hostNames: pluginHosts
      });
      const focus = p.collectWidgetFocusItems(4);
      for (let j = 0; j < focus.length && items.length < 8; j++) {
        items.push(focus[j]);
      }
    }
    return { extras, items };
  }

  getTerminalDriver(kind: BackendKind, hostId: string): TerminalStreamDriver | null {
    const plugin = this.backends.get(kind);
    if (!plugin || !plugin.descriptor.enabled || !plugin.getTerminalDriver) {
      return null;
    }
    return plugin.getTerminalDriver(hostId);
  }

  readDeviceKeyMeta(kind: BackendKind): BackendSshKeyMeta | null {
    const plugin = this.backends.get(kind);
    if (!plugin || !plugin.readDeviceKeyMeta) {
      return null;
    }
    return plugin.readDeviceKeyMeta();
  }

  async ensureDeviceKeypair(kind: BackendKind): Promise<BackendSshKeyMeta> {
    const plugin = this.backends.get(kind);
    if (!plugin || !plugin.ensureDeviceKeypair) {
      throw new Error(`Backend ${kind} does not support SSH device keys.`);
    }
    const meta = await plugin.ensureDeviceKeypair();
    this.bumpImmediate();
    return meta;
  }

  async connectHost(kind: BackendKind, hostId: string): Promise<void> {
    const plugin = this.backends.get(kind);
    if (!plugin) {
      return;
    }
    await plugin.connectHost(hostId);
  }

  disconnectHost(kind: BackendKind, hostId: string): void {
    const plugin = this.backends.get(kind);
    plugin?.disconnectHost(hostId);
  }

  async removeHost(kind: BackendKind, hostId: string): Promise<void> {
    const plugin = this.backends.get(kind);
    if (!plugin) {
      return;
    }
    await plugin.removeHost(hostId);
  }

  reconnectAll(excludeBackend?: BackendKind): void {
    const normalizedExclude = (excludeBackend ?? '').trim().toLowerCase();
    const plugins = this.backends.listEnabledPlugins();
    for (let i = 0; i < plugins.length; i++) {
      const p = plugins[i];
      if (
        normalizedExclude.length > 0 &&
        p.descriptor.kind.trim().toLowerCase() === normalizedExclude
      ) {
        continue;
      }
      p.reconnectAll?.();
    }
  }

  onNetworkAvailable(excludeBackend?: BackendKind): void {
    const normalizedExclude = (excludeBackend ?? '').trim().toLowerCase();
    const plugins = this.backends.listEnabledPlugins();
    for (let i = 0; i < plugins.length; i++) {
      const p = plugins[i];
      if (
        normalizedExclude.length > 0 &&
        p.descriptor.kind.trim().toLowerCase() === normalizedExclude
      ) {
        continue;
      }
      p.onNetworkAvailable?.();
    }
  }

  setDemoMode(enabled: boolean, language: string): void {
    const plugins = this.backends.listEnabledPlugins();
    for (let i = 0; i < plugins.length; i++) {
      plugins[i].setDemoMode?.(enabled, language);
    }
    this.bumpImmediate();
  }

  openRoute(command: AppRouteCommand): void {
    this.onRouteCommand?.(command);
  }

  openTargetFromNotification(
    backend: string | undefined,
    hostId: string,
    worktreeId: string,
    paneKey: string
  ): boolean {
    const target = resolveNotificationTarget({
      backend,
      hostId,
      worktreeId,
      paneKey
    });
    if (!target) {
      return false;
    }
    const command = routeCommandForUnifiedTarget(target);
    if (!command) {
      return false;
    }
    this.openRoute(command);
    return true;
  }
}
