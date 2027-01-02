import { Workspace } from '../backends/orca/services/agent-catalog-service';
import { BackendKind } from '../backends/core/backend-types';
import { CodeHostRouteParam, ROUTE_CODE_HOST } from '../navigation/Routes';
import { OrcaBackendStore } from '../backends/orca/orca-backend-store';
import { OrcaSourceControlAdapter } from '../backends/orca/orca-source-control-adapter';
import { BotDetailScreen } from '../features/bots/BotDetailScreen';
import { BotGroupRoomScreen } from '../features/bots/BotGroupRoomScreen';
import { FilesScreen } from '../features/files/FilesScreen';
import { BotsTabView } from '../features/home/BotsTabView';
import { UsageTabView } from '../features/home/UsageTabView';
import { WorkspacesScreen } from '../features/home/WorkspacesScreen';
import { DevicesTabView } from '../features/hosts/DevicesTabView';
import { HostScreen } from '../features/hosts/HostScreen';
import { McpServersScreen } from '../features/mcp/McpServersScreen';
import { PairConfirmScreen } from '../features/pairing/PairConfirmScreen';
import { SessionScreen } from '../features/session/SessionScreen';
import { ChatSettings } from '../features/settings/ChatSettings';
import { DefaultAgentViewSettings } from '../features/settings/DefaultAgentViewSettings';
import { DiagnosticsSettings } from '../features/settings/DiagnosticsSettings';
import { NotificationSettings } from '../features/settings/NotificationSettings';
import { OrcaSettings } from '../features/settings/OrcaSettings';
import { SourceControlScreen } from '../features/source-control/SourceControlScreen';
import { TasksScreen } from '../features/tasks/TasksScreen';
import { t } from '../i18n/harmony-i18n';
import { relativePathInsideRoot } from '../mobile/orca-mobile';
import { AppNavigator } from '../navigation/AppNavigator';
import {
  BotDetailRouteParam,
  BotGroupRouteParam,
  BreakpointType,
  BrowserRouteParam,
  HostRouteParam,
  ProtocolHostRouteParam,
  ProtocolPairRouteParam,
  ProtocolTerminalRouteParam,
  ROUTE_BOT_DETAIL,
  ROUTE_BOT_GROUP,
  ROUTE_BROWSER,
  ROUTE_CONFIRM,
  ROUTE_FILES,
  ROUTE_HOST,
  ROUTE_MCP,
  ROUTE_PROTOCOL_HOST,
  ROUTE_PROTOCOL_PAIR,
  ROUTE_PROTOCOL_TERMINAL,
  ROUTE_SESSION,
  ROUTE_SETTINGS_CHAT,
  ROUTE_SETTINGS_DEFAULT_AGENT_VIEW,
  ROUTE_SETTINGS_DEVICES,
  ROUTE_SETTINGS_DIAGNOSTICS,
  ROUTE_SETTINGS_NOTIFICATIONS,
  ROUTE_SETTINGS_ORCA,
  ROUTE_SETTINGS_BOTS,
  ROUTE_SETTINGS_USAGE,
  ROUTE_SETTINGS_WORKSPACES,
  ROUTE_SOURCE_CONTROL,
  ROUTE_TASKS,
  SessionRouteParam,
  TasksRouteParam,
  WorkspaceToolParam
} from '../navigation/Routes';
import { ShellStore } from '../state/ShellStore';
import { appAccent } from '../ui/AppAccentTheme';
import { PageHeaderBar } from '../ui/StatusViews';

export function isOrcaManagedRoute(name: string): boolean {
  return (
    name === ROUTE_HOST ||
    name === ROUTE_SESSION ||
    name === ROUTE_CONFIRM ||
    name === ROUTE_TASKS ||
    name === ROUTE_BOT_DETAIL ||
    name === ROUTE_BOT_GROUP ||
    name === ROUTE_SOURCE_CONTROL ||
    name === ROUTE_FILES ||
    name === ROUTE_MCP ||
    name === ROUTE_SETTINGS_DEFAULT_AGENT_VIEW ||
    name === ROUTE_SETTINGS_CHAT ||
    name === ROUTE_SETTINGS_NOTIFICATIONS ||
    name === ROUTE_SETTINGS_DIAGNOSTICS ||
    name === ROUTE_SETTINGS_DEVICES ||
    name === ROUTE_SETTINGS_ORCA ||
    name === ROUTE_SETTINGS_WORKSPACES ||
    name === ROUTE_SETTINGS_BOTS ||
    name === ROUTE_SETTINGS_USAGE
  );
}

/**
 * Isolated composition dispatcher for Orca-specific NavDestination routes so
 * pages/Index.ets stays focused on protocol-agnostic shell chrome & navigation.
 */
@ComponentV2
export struct OrcaRouteDispatcher {
  @Param name: string = '';
  @Param param: Object | null = null;
  @Param shell: ShellStore = new ShellStore();
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param nav: AppNavigator = new AppNavigator();
  @Param breakpoint: BreakpointType = 'sm';
  @Param splitEligible: boolean = false;
  @Param xlSplit: boolean = false;
  @Param splitSidebarCollapsed: boolean = false;
  @Event onToggleSplitSidebar: () => void = () => {};
  @Event onPaired: (hostId: string) => void = () => {};

  build() {
    if (this.name === ROUTE_HOST) {
      HostScreen({
        store: this.store,
        routeHostId: (this.param as HostRouteParam | null)?.hostId ?? '',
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
    } else if (this.name === ROUTE_SESSION) {
      SessionScreen({
        store: this.store,
        routeHostId: (this.param as SessionRouteParam | null)?.hostId ?? '',
        routeWorktreeId: (this.param as SessionRouteParam | null)?.worktreeId ?? '',
        routeSessionKey: (this.param as SessionRouteParam | null)?.sessionKey ?? '',
        canToggleSplitSidebar: this.splitEligible,
        splitSidebarCollapsed: this.splitSidebarCollapsed,
        onToggleSplitSidebar: () => this.onToggleSplitSidebar(),
        onBack: () => {
          this.nav.pop();
        },
        onOpenBrowser: (url: string) => {
          this.nav.push(ROUTE_BROWSER, new BrowserRouteParam(url));
        }
      })
    } else if (this.name === ROUTE_CONFIRM) {
      PairConfirmScreen({
        store: this.store,
        onBack: () => {
          this.nav.pop();
        },
        onPaired: () => {
          const pairedHostId = this.store.currentHost?.id ?? '';
          this.onPaired(pairedHostId);
        }
      })
    } else if (this.name === ROUTE_TASKS) {
      TasksScreen({
        store: this.store,
        breakpoint: this.breakpoint,
        embeddedInTab: false,
        routeHostId: (this.param as TasksRouteParam | null)?.hostId ?? '',
        onBack: () => {
          this.nav.pop();
        }
      })
    } else if (this.name === ROUTE_BOT_DETAIL) {
      BotDetailScreen({
        store: this.store,
        hostId: (this.param as BotDetailRouteParam | null)?.hostId ?? '',
        botId: (this.param as BotDetailRouteParam | null)?.botId ?? '',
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
    } else if (this.name === ROUTE_BOT_GROUP) {
      BotGroupRoomScreen({
        store: this.store,
        hostId: (this.param as BotGroupRouteParam | null)?.hostId ?? '',
        groupId: (this.param as BotGroupRouteParam | null)?.groupId ?? '',
        executionHostId: (this.param as BotGroupRouteParam | null)?.executionHostId ?? '',
        threadId: (this.param as BotGroupRouteParam | null)?.threadId ?? '',
        onBack: () => {
          this.nav.pop();
        }
      })
    } else if (this.name === ROUTE_SOURCE_CONTROL) {
      SourceControlScreen({
        port: new OrcaSourceControlAdapter(
          this.store,
          (this.param as WorkspaceToolParam | null)?.hostId ?? '',
          (this.param as WorkspaceToolParam | null)?.workspaceId ?? ''
        ),
        workspaceName: (this.param as WorkspaceToolParam | null)?.workspaceName ?? '',
        onBack: () => {
          this.nav.pop();
        },
        onBanner: (message: string, isError: boolean) => {
          this.store.setBanner(message, isError);
        },
        onOpenCodeHostPr: (repoFullName: string, prNumber: number) => {
          this.nav.push(ROUTE_CODE_HOST, new CodeHostRouteParam(repoFullName, prNumber));
        }
      })
    } else if (this.name === ROUTE_FILES) {
      FilesScreen({
        store: this.store,
        hostId: (this.param as WorkspaceToolParam | null)?.hostId ?? '',
        workspaceId: (this.param as WorkspaceToolParam | null)?.workspaceId ?? '',
        workspaceName: (this.param as WorkspaceToolParam | null)?.workspaceName ?? '',
        rootPath: (this.param as WorkspaceToolParam | null)?.workspacePath ?? '',
        onBack: () => {
          this.nav.pop();
        }
      })
    } else if (this.name === ROUTE_MCP) {
      McpServersScreen({
        store: this.store,
        hostId: this.store.currentHost?.id ?? '',
        onBack: () => {
          this.nav.pop();
        }
      })
    } else if (this.name === ROUTE_SETTINGS_DEFAULT_AGENT_VIEW) {
      DefaultAgentViewSettings({
        store: this.store,
        onBack: () => {
          this.nav.pop();
        }
      })
    } else if (this.name === ROUTE_SETTINGS_CHAT) {
      ChatSettings({
        store: this.store,
        onBack: () => {
          this.nav.pop();
        }
      })
    } else if (this.name === ROUTE_SETTINGS_NOTIFICATIONS) {
      NotificationSettings({
        store: this.store,
        onBack: () => {
          this.nav.pop();
        }
      })
    } else if (this.name === ROUTE_SETTINGS_DIAGNOSTICS) {
      DiagnosticsSettings({
        store: this.store,
        onBack: () => {
          this.nav.pop();
        }
      })
    } else if (this.name === ROUTE_SETTINGS_DEVICES) {
      DevicesTabView({
        shell: this.shell,
        store: this.store,
        rev: this.shell.rev,
        breakpoint: this.breakpoint,
        onBack: () => {
          this.nav.pop();
        },
        onOpenPairSheet: () => {
          this.store.openPairingSheet();
        },
        onOpenProtocolHost: (backend: BackendKind, hostId: string) => {
          this.nav.push(ROUTE_PROTOCOL_HOST, new ProtocolHostRouteParam(backend, hostId));
        },
        onOpenProtocolPair: (backend: BackendKind, hostId?: string) => {
          this.nav.push(ROUTE_PROTOCOL_PAIR, new ProtocolPairRouteParam(backend, hostId ?? ''));
        }
      })
    } else if (this.name === ROUTE_SETTINGS_ORCA) {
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
    } else if (this.name === ROUTE_SETTINGS_WORKSPACES) {
      WorkspacesScreen({
        shell: this.shell,
        store: this.store,
        rev: this.shell.rev,
        breakpoint: this.breakpoint,
        onBack: () => {
          this.nav.pop();
        },
        onOpenProtocolHost: (backend: BackendKind, hostId: string, initialNewCwd?: string) => {
          const nextParam = new ProtocolHostRouteParam(backend, hostId, initialNewCwd ?? '');
          if (this.xlSplit && this.nav.depth() > 0) {
            this.nav.replace(ROUTE_PROTOCOL_HOST, nextParam);
          } else {
            this.nav.push(ROUTE_PROTOCOL_HOST, nextParam);
          }
        },
        onOpenProtocolTerminal: (backend: BackendKind, hostId: string, targetId: string) => {
          const nextParam = new ProtocolTerminalRouteParam(backend, hostId, targetId);
          if (this.xlSplit && this.nav.depth() > 0) {
            this.nav.replace(ROUTE_PROTOCOL_TERMINAL, nextParam);
          } else {
            this.nav.push(ROUTE_PROTOCOL_TERMINAL, nextParam);
          }
        }
      })
    } else if (this.name === ROUTE_SETTINGS_BOTS) {
      Column() {
        PageHeaderBar({
          title: 'Orca Bots',
          onBack: () => {
            this.nav.pop();
          }
        })
        BotsTabView({
          shell: this.shell,
          store: this.store,
          rev: this.store.rev,
          breakpoint: this.breakpoint,
          inSplitPane: false,
          onOpenSession: () => {
            this.nav.openSession(
              this.store.currentHost?.id ?? '',
              this.store.selectedWorkspace,
              this.store.currentSession?.id ?? ''
            );
          }
        })
          .layoutWeight(1)
          .width('100%')
      }
      .width('100%')
      .height('100%')
      .backgroundColor(appAccent.pageBg)
    } else if (this.name === ROUTE_SETTINGS_USAGE) {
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
    }
  }
}
