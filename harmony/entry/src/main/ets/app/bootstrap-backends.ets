import { common } from '@kit.AbilityKit';
import { BackendAttentionEvent } from '../backends/core/backend-plugin';
import { BACKEND_ORCA } from '../backends/core/backend-types';
import { ProtocolExtensionContribution } from '../backends/core/protocol-extension';
import { ROUTE_SETTINGS_BOTS } from '../navigation/Routes';
import { herdrBackendPlugin } from '../backends/herdr/herdr-backend-plugin';
import { OrcaBackendPlugin } from '../backends/orca/orca-backend-plugin';
import { OrcaBackendStore } from '../backends/orca/orca-backend-store';
import { rexBackendPlugin } from '../backends/rex/rex-backend-plugin';
import { sshPtyBackendPlugin } from '../backends/ssh/ssh-pty-backend-plugin';
import { tmuxBackendPlugin } from '../backends/tmux/tmux-backend-plugin';
import { NativeReminderSink } from '../application/native-reminder-publisher';
import { ExternalAttentionNotificationInput } from '../notifications/local-notification-controller';
import { NativeReminderSummary } from '../application/native-reminder-summary';
import { SystemKitsFacade } from '../platform/contracts';
import {
  registerWidgetCancelTurnHandler,
  ShellChromeBridge,
  ShellSettingsBridge,
  ShellStore
} from '../state/ShellStore';

export interface BootstrappedApp {
  shell: ShellStore;
  orca: OrcaBackendStore;
  orcaPlugin: OrcaBackendPlugin;
}

class OrcaShellSettingsBridge implements ShellSettingsBridge {
  private readonly orca: OrcaBackendStore;

  constructor(orca: OrcaBackendStore) {
    this.orca = orca;
  }

  getThemeIndex(): number {
    return this.orca.themeIndex;
  }

  getThemeName(index: number): string {
    return this.orca.themeName(index);
  }

  getLanguagePreference(): string {
    return this.orca.languagePreference;
  }

  getBiometricGuardEnabled(): boolean {
    return this.orca.biometricGuardEnabled;
  }

  getWindowPrivacyModeEnabled(): boolean {
    return this.orca.windowPrivacyModeEnabled;
  }

  getNotificationsEnabled(): boolean {
    return this.orca.notificationsEnabled;
  }

  getDemoSessionFilter(): string {
    return this.orca.demoSessionFilter;
  }

  displayIp(ip: string): string {
    return this.orca.displayIp(ip);
  }

  displayTailnet(name: string): string {
    return this.orca.displayTailnet(name);
  }

  setThemeIndex(index: number): void {
    this.orca.setThemeIndex(index);
  }

  async changeLanguage(language: string): Promise<void> {
    await this.orca.changeLanguage(language);
  }

  setDemoModeEnabled(enabled: boolean): void {
    this.orca.setDemoModeEnabled(enabled);
  }

  setDemoSessionFilter(value: string): void {
    this.orca.setDemoSessionFilter(value);
  }

  setBiometricGuardEnabled(enabled: boolean): void {
    this.orca.setBiometricGuardEnabled(enabled);
  }

  setWindowPrivacyModeEnabled(enabled: boolean): void {
    this.orca.setWindowPrivacyModeEnabled(enabled);
  }

  setBanner(message: string, isError?: boolean): void {
    this.orca.setBanner(message, isError);
  }

  notify(): void {
    this.orca.notify();
  }

  async refreshAllHosts(): Promise<void> {
    await this.orca.refreshAllHosts();
  }
}

class OrcaShellChromeBridge implements ShellChromeBridge {
  private readonly orca: OrcaBackendStore;

  constructor(orca: OrcaBackendStore) {
    this.orca = orca;
  }

  getActiveTab(): number {
    return this.orca.activeTab;
  }

  getDeviceSidebarOpen(): boolean {
    return this.orca.deviceSidebarOpen;
  }

  setDeviceSidebarOpen(open: boolean): void {
    this.orca.setDeviceSidebarOpen(open);
  }

  toggleDeviceSidebar(): void {
    this.orca.toggleDeviceSidebar();
  }

  setNavDepth(depth: number): void {
    this.orca.setNavDepth(depth);
  }

  isSidebarVisibleTab(tabIndex?: number): boolean {
    return this.orca.isSidebarVisibleTab(tabIndex);
  }
}

class AppNativeReminderSink implements NativeReminderSink {
  private readonly orca: OrcaBackendStore;

  constructor(orca: OrcaBackendStore) {
    this.orca = orca;
  }

  syncWidgetAndLiveView(_summary: NativeReminderSummary): void {
    void this.orca.feedStore.syncFormWidgetStatus(false);
    void this.orca.feedStore.syncLiveViewStatus(false);
  }

  publishAttention(input: ExternalAttentionNotificationInput): void {
    const notifications = this.orca.service?.notifications;
    if (notifications) {
      void notifications.publishExternalAttention(input);
    }
  }
}

/**
 * Single composition root wiring concrete backends (Orca, Herdr, tmux) into the
 * protocol-agnostic ShellStore without letting ShellStore or shell views import them.
 */
export function bootstrapBackends(shell: ShellStore, orca: OrcaBackendStore = new OrcaBackendStore()): BootstrappedApp {
  const orcaPlugin = new OrcaBackendPlugin(orca);
  shell.registerPlugin(orcaPlugin);
  orca.setShellStateChangeHook(() => orcaPlugin.notifyStateChanged());
  shell.registerPlugin(herdrBackendPlugin);
  shell.registerPlugin(tmuxBackendPlugin);
  shell.registerPlugin(sshPtyBackendPlugin);
  shell.registerPlugin(rexBackendPlugin);

  shell.protocolExtensions.registerProvider(BACKEND_ORCA, (): ProtocolExtensionContribution[] => {
    const isZh = shell.languagePreference === 'zh-Hans' || shell.language.startsWith('zh');
    return [
      {
        id: 'orca-bots',
        backend: BACKEND_ORCA,
        title: 'Orca Bots',
        subtitle: isZh ? '管理 Orca 桌面端 Bot 与群组' : 'Manage Orca Desktop bots & rooms',
        iconId: 'bot_ext',
        badgeCount: orca.feedStore.botsNeedsYou,
        routeKey: ROUTE_SETTINGS_BOTS
      }
    ];
  });

  orca.setExternalWidgetProvider(() => shell.collectExternalWidgetContributions(BACKEND_ORCA));
  orca.setExternalWidgetRefreshHook(() => shell.refreshAllExternalHosts(BACKEND_ORCA));
  orca.setExternalReconnectAllHook(() => shell.reconnectAll(BACKEND_ORCA));
  orca.setAggregateHostStatsProvider(() => {
    const stats = shell.peekAggregateHostStats();
    return { hostCount: stats.hostCount, onlineHostCount: stats.onlineHostCount };
  });
  orca.setExternalLiveViewProvider(() => shell.collectExternalLiveViewItems(BACKEND_ORCA));
  orca.setDemoModeHook((enabled: boolean, language: string) => {
    shell.setDemoMode(enabled, language);
  });
  shell.attachSettingsState(orca.settingsState);
  shell.attachSettingsBridge(new OrcaShellSettingsBridge(orca));
  shell.attachChromeBridge(new OrcaShellChromeBridge(orca));
  registerWidgetCancelTurnHandler((hostId: string, worktreeId: string, paneKey: string) =>
    orca.cancelAgentTurnForWidget(hostId, worktreeId, paneKey)
  );

  shell.reminderPublisher.attachSink(new AppNativeReminderSink(orca));

  shell.onAnyBackendStateChanged = () => {
    const isZh = (shell.languagePreference === 'zh-Hans' || shell.language.startsWith('zh'));
    shell.reminderPublisher.syncFromSnapshots(
      shell.peekCollectAgentSnapshots(),
      isZh,
      shell.notificationsEnabled
    );
    void orca.feedStore.syncFormWidgetStatus(false);
    void orca.feedStore.syncLiveViewStatus(false);
  };
  shell.onAttentionEvent = (event: BackendAttentionEvent) => {
    shell.reminderPublisher.publishEvent(event);
  };
  shell.onClipboardText = null;

  return { shell, orca, orcaPlugin };
}

export function initBootstrappedBackends(
  shell: ShellStore,
  context: common.UIAbilityContext,
  kits: SystemKitsFacade | null
): void {
  shell.initPlugins(context, kits);
}
