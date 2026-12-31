import { common } from '@kit.AbilityKit';
import { BackendAttentionEvent } from '../backends/core/backend-plugin';
import { BACKEND_ORCA } from '../backends/core/backend-types';
import { herdrBackendPlugin } from '../backends/herdr/herdr-backend-plugin';
import { OrcaBackendPlugin } from '../backends/orca/orca-backend-plugin';
import { OrcaBackendStore } from '../backends/orca/orca-backend-store';
import { rexBackendPlugin } from '../backends/rex/rex-backend-plugin';
import { sshPtyBackendPlugin } from '../backends/ssh/ssh-pty-backend-plugin';
import { tmuxBackendPlugin } from '../backends/tmux/tmux-backend-plugin';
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

  orca.setExternalWidgetProvider(() => shell.collectExternalWidgetContributions(BACKEND_ORCA));
  orca.setExternalWidgetRefreshHook(() => shell.refreshAllExternalHosts(BACKEND_ORCA));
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

  shell.onAnyBackendStateChanged = () => {
    void orca.feedStore.syncFormWidgetStatus(false);
    void orca.feedStore.syncLiveViewStatus(false);
  };
  shell.onAttentionEvent = (event: BackendAttentionEvent) => {
    const notifications = orca.service?.notifications;
    if (!notifications) {
      return;
    }
    void notifications.publishExternalAttention({
      backend: event.backend,
      key: `${event.backend}:${event.hostId}:${event.targetId}`,
      hostId: event.hostId,
      hostName: event.hostName,
      targetId: event.targetId,
      title: event.title,
      body: event.detail,
      agentType: event.agentType,
      cwd: event.cwd,
      blockedKind: event.blockedKind,
      options: event.options
    });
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
