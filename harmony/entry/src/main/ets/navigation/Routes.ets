import type { BackendKind } from '../backends/core/backend-types';
import type { UnifiedRouteTarget } from '../backends/core/backend-plugin';

export const ROUTE_ONBOARDING: string = 'onboarding';
export const ROUTE_HOME: string = 'home';
export const ROUTE_DETAIL_HOME: string = 'detail-home';
export const ROUTE_HOST: string = 'host';
export const ROUTE_SESSION: string = 'session';
export const ROUTE_PAIR: string = 'pair';
export const ROUTE_CONFIRM: string = 'confirm';
export const ROUTE_TASKS: string = 'tasks';
export const ROUTE_BOT_DETAIL: string = 'bot-detail';
export const ROUTE_BOT_GROUP: string = 'bot-group';
export const ROUTE_SOURCE_CONTROL: string = 'source-control';
export const ROUTE_FILES: string = 'files';
export const ROUTE_MCP: string = 'mcp';
export const ROUTE_BROWSER: string = 'browser';
export const ROUTE_SETTINGS: string = 'settings';
export const ROUTE_SETTINGS_DEFAULT_AGENT_VIEW: string = 'settings/default-agent-view';
export const ROUTE_SETTINGS_APPEARANCE: string = 'settings/appearance';
export const ROUTE_SETTINGS_APPEARANCE_THEME: string = 'settings/appearance/theme';
export const ROUTE_SETTINGS_APPEARANCE_TEXT: string = 'settings/appearance/text';
export const ROUTE_SETTINGS_APPEARANCE_CARD_META: string = 'settings/appearance/card-meta';
export const ROUTE_SETTINGS_APPEARANCE_LANGUAGE: string = 'settings/appearance/language';
export const ROUTE_SETTINGS_CHAT: string = 'settings/chat';
export const ROUTE_SETTINGS_NOTIFICATIONS: string = 'settings/notifications';
export const ROUTE_SETTINGS_TERMINAL: string = 'settings/terminal';
export const ROUTE_SETTINGS_TERMINAL_THEME: string = 'settings/terminal/theme';
export const ROUTE_SETTINGS_TERMINAL_KEYS: string = 'settings/terminal/keys';
export const ROUTE_SETTINGS_TERMINAL_COMPOSER: string = 'settings/terminal/composer';
export const ROUTE_SETTINGS_SECURITY: string = 'settings/security';
export const ROUTE_SETTINGS_DIAGNOSTICS: string = 'settings/diagnostics';
export const ROUTE_SETTINGS_ABOUT: string = 'settings/about';
export const ROUTE_SETTINGS_TAILSCALE: string = 'settings-tailscale';
export const ROUTE_SETTINGS_DEMO_MODE: string = 'settings/demo-mode';
export const ROUTE_SETTINGS_DEVICES: string = 'settings/devices';
export const ROUTE_SETTINGS_WORKSPACES: string = 'settings/workspaces';
export const ROUTE_SETTINGS_USAGE: string = 'settings/usage';
export const ROUTE_SETTINGS_BOTS: string = 'settings/bots';
export const ROUTE_SETTINGS_PROTOCOLS: string = 'settings/protocols';
export const ROUTE_SETTINGS_PROTOCOL_DETAIL: string = 'settings/protocols/detail';
export const ROUTE_SETTINGS_ORCA: string = 'settings/orca';
export const ROUTE_PROTOCOL_PAIR: string = 'protocol-pair';
export const ROUTE_PROTOCOL_HOST: string = 'protocol-host';
export const ROUTE_PROTOCOL_TERMINAL: string = 'protocol-terminal';
export const ROUTE_PROTOCOL_SOURCE_CONTROL: string = 'protocol-source-control';
export const ROUTE_CODE_HOST: string = 'code-host';
export const ROUTE_SETTINGS_CODE_HOST: string = 'settings/code-host';

export interface HostRouteCommand {
  kind: 'host';
  hostId: string;
}

export interface SessionRouteCommand {
  kind: 'session';
  hostId: string;
  worktreeId: string;
  sessionKey: string;
  paneIntent?: string;
}

export interface SimpleRouteCommand {
  kind: 'pair' | 'confirm' | 'mcp';
}

export interface TasksRouteCommand {
  kind: 'tasks';
  hostId: string;
}

export interface BotDetailRouteCommand {
  kind: 'bot-detail';
  hostId: string;
  botId: string;
}

export interface BotGroupRouteCommand {
  kind: 'bot-group';
  hostId: string;
  groupId: string;
  executionHostId?: string;
  threadId?: string;
}

export interface WorkspaceToolRouteCommand {
  kind: 'files' | 'source-control';
  hostId: string;
  workspaceId: string;
  workspaceName: string;
  workspacePath: string;
}

export interface BrowserRouteCommand {
  kind: 'browser';
  initialUrl: string;
  title?: string;
}

export interface SettingsRouteCommand {
  kind: 'settings';
  route?: string;
  replaceRoot?: boolean;
}

export interface ProtocolPairRouteCommand {
  kind: 'protocol-pair';
  backend: BackendKind;
  hostId?: string;
}

export interface ProtocolHostRouteCommand {
  kind: 'protocol-host';
  backend: BackendKind;
  hostId: string;
  initialNewCwd?: string;
}

export interface ProtocolTerminalRouteCommand {
  kind: 'protocol-terminal';
  backend: BackendKind;
  hostId: string;
  targetId: string;
}

export interface ProtocolSourceControlRouteCommand {
  kind: 'protocol-source-control';
  backend: BackendKind;
  hostId: string;
  targetId: string;
  title?: string;
}

export interface CodeHostRouteCommand {
  kind: 'code-host';
  repoFullName?: string;
  initialPrNumber?: number;
}

export type AppRouteCommand =
  | HostRouteCommand
  | SessionRouteCommand
  | SimpleRouteCommand
  | TasksRouteCommand
  | BotDetailRouteCommand
  | BotGroupRouteCommand
  | WorkspaceToolRouteCommand
  | BrowserRouteCommand
  | SettingsRouteCommand
  | ProtocolPairRouteCommand
  | ProtocolHostRouteCommand
  | ProtocolTerminalRouteCommand
  | ProtocolSourceControlRouteCommand
  | CodeHostRouteCommand;

export function legacyRouteNameForCommand(command: AppRouteCommand): string {
  if (command.kind === 'settings') {
    return command.route || ROUTE_SETTINGS;
  }
  return command.kind;
}

export class HostRouteParam {
  hostId: string;

  constructor(hostId: string) {
    this.hostId = hostId;
  }
}

export class SessionRouteParam {
  hostId: string;
  worktreeId: string;
  sessionKey: string;
  paneIntent: string;

  constructor(hostId: string, worktreeId: string = '', sessionKey: string = '', paneIntent: string = '') {
    this.hostId = hostId;
    this.worktreeId = worktreeId;
    this.sessionKey = sessionKey;
    this.paneIntent = paneIntent;
  }
}

export class TasksRouteParam {
  hostId: string;

  constructor(hostId: string = '') {
    this.hostId = hostId;
  }
}

export class BotDetailRouteParam {
  hostId: string;
  botId: string;

  constructor(hostId: string, botId: string) {
    this.hostId = hostId;
    this.botId = botId;
  }
}

export class BotGroupRouteParam {
  hostId: string;
  groupId: string;
  executionHostId: string;
  threadId: string;

  constructor(hostId: string, groupId: string, executionHostId: string = '', threadId: string = '') {
    this.hostId = hostId;
    this.groupId = groupId;
    this.executionHostId = executionHostId;
    this.threadId = threadId;
  }
}

export class WorkspaceToolParam {
  hostId: string;
  workspaceId: string;
  workspaceName: string;
  workspacePath: string;

  constructor(hostId: string, workspaceId: string, workspaceName: string = '', workspacePath: string = '') {
    this.hostId = hostId;
    this.workspaceId = workspaceId;
    this.workspaceName = workspaceName;
    this.workspacePath = workspacePath;
  }
}

export class BrowserRouteParam {
  initialUrl: string;
  title: string;

  constructor(initialUrl: string = 'http://localhost:3000', title: string = '') {
    this.initialUrl = initialUrl;
    this.title = title;
  }
}

export function routeCommandForUnifiedTarget(target: UnifiedRouteTarget): AppRouteCommand | null {
  if (target.targetType === 'pair') {
    return { kind: 'protocol-pair', backend: target.backend, hostId: target.hostId };
  }
  if (!target.hostId) {
    return null;
  }
  if (target.backend === 'orca') {
    if (target.targetType === 'session') {
      return {
        kind: 'session',
        hostId: target.hostId,
        worktreeId: target.extraId ?? '',
        sessionKey: target.targetId ?? ''
      };
    }
    return { kind: 'host', hostId: target.hostId };
  }
  if (target.targetType === 'terminal' && target.targetId && target.targetId.length > 0) {
    return {
      kind: 'protocol-terminal',
      backend: target.backend,
      hostId: target.hostId,
      targetId: target.targetId
    };
  }
  return {
    kind: 'protocol-host',
    backend: target.backend,
    hostId: target.hostId,
    initialNewCwd: target.extraId
  };
}

export class ProtocolDetailRouteParam {
  backend: BackendKind;

  constructor(backend: BackendKind) {
    this.backend = backend;
  }
}

export class ProtocolPairRouteParam {
  backend: BackendKind;
  hostId: string;

  constructor(backend: BackendKind, hostId: string = '') {
    this.backend = backend;
    this.hostId = hostId;
  }
}

export class ProtocolHostRouteParam {
  backend: BackendKind;
  hostId: string;
  initialNewCwd: string;

  constructor(backend: BackendKind, hostId: string, initialNewCwd: string = '') {
    this.backend = backend;
    this.hostId = hostId;
    this.initialNewCwd = initialNewCwd;
  }
}

export class ProtocolTerminalRouteParam {
  backend: BackendKind;
  hostId: string;
  targetId: string;

  constructor(backend: BackendKind, hostId: string, targetId: string) {
    this.backend = backend;
    this.hostId = hostId;
    this.targetId = targetId;
  }
}

export class ProtocolSourceControlRouteParam {
  backend: BackendKind;
  hostId: string;
  targetId: string;
  title: string;

  constructor(backend: BackendKind, hostId: string, targetId: string, title: string = '') {
    this.backend = backend;
    this.hostId = hostId;
    this.targetId = targetId;
    this.title = title;
  }
}

export class CodeHostRouteParam {
  repoFullName: string;
  initialPrNumber: number;

  constructor(repoFullName: string = '', initialPrNumber: number = 0) {
    this.repoFullName = repoFullName;
    this.initialPrNumber = initialPrNumber;
  }
}

export type BreakpointType = 'sm' | 'md' | 'lg' | 'xl';

export function computeBreakpoint(widthVp: number): BreakpointType {
  if (widthVp >= 1200) {
    return 'xl';
  }
  if (widthVp >= 840) {
    return 'lg';
  }
  if (widthVp >= 600) {
    return 'md';
  }
  return 'sm';
}
