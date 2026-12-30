import { common } from '@kit.AbilityKit';
import {
  ExternalWidgetContributions,
  ExtraBackendHostStats,
  WidgetFocusItemLike
} from '../application/multi-backend-widget-summary';
import { TerminalStreamDriver } from '../application/terminal-stream-driver';
import { UnifiedInboxItem } from '../application/unified-inbox';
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
import { SettingsState } from './SettingsState';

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
  kits: SystemKitsFacade | null = null;

  readonly backends: BackendRuntimeRegistry<UnifiedInboxItem, WidgetFocusItemLike, BackendPlugin> =
    new BackendRuntimeRegistry<UnifiedInboxItem, WidgetFocusItemLike, BackendPlugin>();

  onRouteCommand: ((command: AppRouteCommand) => void) | null = null;
  onAttentionEvent: ((event: BackendAttentionEvent) => void) | null = null;
  onAnyBackendStateChanged: (() => void) | null = null;
  onClipboardText: ((text: string) => void) | null = null;

  private settings: SettingsState | null = null;
  private chromeBridge: ShellChromeBridge | null = null;

  attachSettingsState(settings: SettingsState): void {
    this.settings = settings;
  }

  attachChromeBridge(bridge: ShellChromeBridge): void {
    this.chromeBridge = bridge;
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
    this.rev += 1;
    this.onAnyBackendStateChanged?.();
  }

  registerPlugin(plugin: BackendPlugin): void {
    this.backends.register(plugin);
    this.bump();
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
    this.bump();
  }

  listAllHosts(): UnifiedHostSummary[] {
    const _rev = this.rev;
    void _rev;
    return this.backends.collectAllHosts();
  }

  listHostsForBackend(kind: BackendKind): UnifiedHostSummary[] {
    const _rev = this.rev;
    void _rev;
    return this.backends.listHostsForBackend(kind);
  }

  aggregateHostStats(): AggregatedBackendStats {
    const _rev = this.rev;
    void _rev;
    return this.backends.aggregateHostStats();
  }

  totalHostCount(): number {
    return this.aggregateHostStats().hostCount;
  }

  totalOnlineHostCount(): number {
    return this.aggregateHostStats().onlineHostCount;
  }

  nonBackendHostCount(excludeBackend: BackendKind): number {
    const _rev = this.rev;
    void _rev;
    const normalizedExclude = excludeBackend.trim().toLowerCase();
    const plugins = this.backends.listEnabledPlugins();
    let count = 0;
    for (let i = 0; i < plugins.length; i++) {
      const p = plugins[i];
      if (p.descriptor.kind.trim().toLowerCase() === normalizedExclude) {
        continue;
      }
      count += p.getHostStats().hostCount;
    }
    return count;
  }

  collectUnifiedInbox(excludeBackend?: BackendKind): UnifiedInboxItem[] {
    const _rev = this.rev;
    void _rev;
    const normalizedExclude = (excludeBackend ?? '').trim().toLowerCase();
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
    return out;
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
      extras.push({
        hostCount: stats.hostCount,
        onlineHostCount: stats.onlineHostCount,
        activeCount: stats.activeCount,
        pendingCount: stats.pendingCount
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
    this.bump();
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
    this.bump();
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
