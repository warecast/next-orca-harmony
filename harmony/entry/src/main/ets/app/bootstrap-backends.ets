import { common } from '@kit.AbilityKit';
import { BackendAttentionEvent } from '../backends/core/backend-plugin';
import { BACKEND_ORCA } from '../backends/core/backend-types';
import { herdrBackendPlugin } from '../backends/herdr/herdr-backend-plugin';
import { OrcaBackendPlugin } from '../backends/orca/orca-backend-plugin';
import { OrcaBackendStore } from '../backends/orca/orca-backend-store';
import { sshPtyBackendPlugin } from '../backends/ssh/ssh-pty-backend-plugin';
import { tmuxBackendPlugin } from '../backends/tmux/tmux-backend-plugin';
import { SystemKitsFacade } from '../platform/contracts';
import {
  registerWidgetCancelTurnHandler,
  ShellChromeBridge,
  ShellStore
} from '../state/ShellStore';

export interface BootstrappedApp {
  shell: ShellStore;
  orca: OrcaBackendStore;
  orcaPlugin: OrcaBackendPlugin;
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
  shell.registerPlugin(herdrBackendPlugin);
  shell.registerPlugin(tmuxBackendPlugin);
  shell.registerPlugin(sshPtyBackendPlugin);

  orca.setExternalWidgetProvider(() => shell.collectExternalWidgetContributions(BACKEND_ORCA));
  orca.setExternalLiveViewProvider(() => shell.collectExternalLiveViewItems(BACKEND_ORCA));
  orca.setDemoModeHook((enabled: boolean, language: string) => {
    shell.setDemoMode(enabled, language);
  });
  shell.attachSettingsState(orca.settingsState);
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
      body: event.detail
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
