import {
  agentRows,
  HomeRow,
  RepoCatalogOption,
  repoCatalogOptions,
  sessionTabPaneKey,
  SmartKey,
  smartKeys,
  terminalKeyProfile,
  WorktreeCatalogSnapshotClient
} from '../../../mobile/orca-mobile';
import { DirectTransport } from '../../../transport/direct-transport';
import { ExecutionHostScopedTransport } from '../../../transport/execution-host-router';
import { LogicalRpcTransport } from '../../../transport/logical-transport';
import { toRpcClientPort } from '../../../transport/rpc-client-port-adapter';
import { isRuntimeExecutionHostId, RpcEnvelopeFields } from '../../../transport/transport-types';
import { TerminalSplitTab } from '../../../application/terminal-surface-adapter';
import { t } from '../../../i18n/harmony-i18n';
import { readResult, readSessions } from '../../../protocol/reply-readers';

export interface HostViewMetadata {
  ui: Record<string, Object>;
  settings: Record<string, Object>;
  platform: Record<string, Object>;
  repos: RepoCatalogOption[];
  detectedAgents: string[] | null;
  disabledAgents: string[];
  defaultAgent: string;
  chatCapableAgents: string[] | null;
  botAgents: string[] | null;
  botDefaultAgent: string;
}

interface InstalledAgentsRead {
  agents: string[] | null;
  disabledAgents: string[];
  defaultAgent: string;
}

interface BotAgentChoicesRead {
  agents: string[] | null;
  defaultAgent: string;
}

function readStringArray(raw: Object | undefined): string[] {
  if (!Array.isArray(raw)) {
    return [];
  }
  return (raw as Object[])
    .filter((item: Object): boolean => typeof item === 'string' && (item as string).trim().length > 0)
    .map((item: Object): string => (item as string).trim());
}

export class Workspace {
  readonly id: string;
  readonly name: string;
  readonly repo: string;
  readonly path: string;
  readonly status: string;

  readonly raw: Record<string, Object>;
  readonly agents: HomeRow[];

  constructor(id: string, name: string, repo: string, path: string, status: string, agents: HomeRow[], raw: Record<string, Object>) {
    this.raw = raw;
    this.agents = agents;
    this.id = id;
    this.name = name;
    this.repo = repo;
    this.path = path;
    this.status = status;
  }
}

export class SessionTab implements TerminalSplitTab {
  readonly id: string;
  readonly title: string;
  readonly terminal: string;
  readonly status: string;

  readonly keys: SmartKey[];
  readonly keyProfile: string;
  readonly isActive: boolean;
  readonly raw: Record<string,Object>;
  readonly isPinned:boolean;
  readonly isDirty:boolean;
  readonly type: string;
  readonly parentTabId: string;
  readonly leafId: string;
  readonly parentActiveLeafId: string;
  readonly terminalTheme?: Record<string,Object>;
  readonly paneKey: string;
  readonly agent: string;
  readonly providerId: string;
  readonly transcriptPath: string;

  constructor(id: string, title: string, terminal: string, status: string, agent: string, providerId: string, transcriptPath: string, paneKey: string, keys: SmartKey[] = [], isActive: boolean = false, terminalTheme?: Record<string,Object>,raw:Record<string,Object>={}, keyProfile: string = '') {
    this.keyProfile = keyProfile;
    this.raw=raw;this.isPinned=raw['isPinned']===true;this.isDirty=raw['isDirty']===true;
    this.type = stringField(raw, 'type');
    this.parentTabId = stringField(raw, 'parentTabId');
    this.leafId = stringField(raw, 'leafId');
    const parentLayout = raw['parentLayout'];
    this.parentActiveLeafId = parentLayout && typeof parentLayout === 'object' && !Array.isArray(parentLayout)
      ? stringField(parentLayout as Record<string, Object>, 'activeLeafId')
      : '';
    this.terminalTheme = terminalTheme;
    this.isActive = isActive;
    this.keys = keys;
    this.paneKey = paneKey;
    this.agent = agent;
    this.providerId = providerId;
    this.transcriptPath = transcriptPath;
    this.id = id;
    this.title = title;
    this.terminal = terminal;
    this.status = status;
  }
}

interface SessionTabsParams {
  worktree: string;
}

interface TerminalIdentityRecord {
  handle: string;
  agentIdentity?: string;
}

// Unchanged and delta replies preserve the original row objects, even across reorders.
const projectedWorkspaces: WeakMap<Object, Workspace> = new WeakMap();
const snapshotClients: WeakMap<DirectTransport, WorktreeCatalogSnapshotClient> = new WeakMap();

function stringField(row: Record<string, Object>, key: string, fallback: string = ''): string {
  const value = row[key];
  return typeof value === 'string' ? value : fallback;
}

export async function loadWorkspaces(client: DirectTransport, hostId: string = 'default'): Promise<Workspace[]> {
  let snapClient = snapshotClients.get(client);
  if (!snapClient) {
    snapClient = new WorktreeCatalogSnapshotClient();
    snapshotClients.set(client, snapClient);
  }
  const rows = await snapClient.read(toRpcClientPort(client), hostId || 'default');
  if (!rows) {
    throw new Error(t('application.agentCatalog.readWorkspacesFailed'));
  }
  return rows.map((rawRow: Record<string, object>): Workspace => {
    const row = rawRow as Record<string, Object>;
    const cached = projectedWorkspaces.get(row);
    if (cached) {
      return cached;
    }
    const workspace = new Workspace(
      stringField(row, 'worktreeId'),
      stringField(row, 'displayName', stringField(row, 'worktreeId')),
      stringField(row, 'repo'),
      stringField(row, 'path'),
      stringField(row, 'status', 'idle'),
      row['isArchived'] ? [] : agentRows([row]),
      row
    );
    projectedWorkspaces.set(row, workspace);
    return workspace;
  });
}

export async function loadSessions(
  client: DirectTransport,
  worktreeId: string,
  executionHostId?: string
): Promise<SessionTab[]> {
  let resolvedExecutionHost = executionHostId;
  if (!resolvedExecutionHost && client instanceof ExecutionHostScopedTransport) {
    resolvedExecutionHost = client.executionHostId;
  }
  if (!resolvedExecutionHost && client instanceof LogicalRpcTransport) {
    resolvedExecutionHost = client.getExecutionHostRouter().resolveExecutionHostForWorktree(worktreeId);
  }
  const envelope: RpcEnvelopeFields | undefined =
    resolvedExecutionHost && isRuntimeExecutionHostId(resolvedExecutionHost)
      ? { executionHost: resolvedExecutionHost }
      : undefined;
  const params: SessionTabsParams = { worktree: worktreeId };
  const results = await Promise.all([
    client.request('session.tabs.list', params, undefined, undefined, envelope),
    client.request('terminal.list', undefined, undefined, undefined, envelope).catch(() => null)
  ]);
  const response = results[0];
  const terminalReply = results[1];
  const terminals: TerminalIdentityRecord[] = [];
  if (terminalReply && terminalReply.ok && terminalReply.result && typeof terminalReply.result === 'object') {
    const resObj = terminalReply.result as Record<string, Object>;
    const rawList = Array.isArray(resObj['terminals'])
      ? (resObj['terminals'] as Object[])
      : (Array.isArray(resObj['rows']) ? (resObj['rows'] as Object[]) : []);
    for (let i = 0; i < rawList.length; i++) {
      const item = rawList[i] as Record<string, Object>;
      if (item && typeof item['handle'] === 'string') {
        terminals.push({
          handle: item['handle'] as string,
          agentIdentity: typeof item['agentIdentity'] === 'string' ? (item['agentIdentity'] as string) : undefined
        });
      }
    }
  }
  const tabs = readSessions(response)
    .filter((row: Record<string, Object>): boolean =>
      row['closed'] !== true && row['isClosed'] !== true && row['archived'] !== true
    )
    .map((row: Record<string, Object>): SessionTab => {
    const structured = row['type'] === 'agent-session';
    const id = stringField(row, 'sessionId');
    const paneKey = sessionTabPaneKey(row) ?? '';
    const agentStatus = row[structured ? 'chatStatus' : 'agentStatus'] as Record<string, Object>;
    const provider = agentStatus?.['providerSession'] as Record<string, Object>;
    return new SessionTab(
      stringField(row, 'id'),
      stringField(row, 'title', t('application.agentCatalog.terminal')),
      stringField(row, 'terminal'),
      agentStatus ? stringField(agentStatus, 'state', 'ready') : stringField(row, 'status', 'ready'),
      structured ? stringField(row, 'agent') : agentStatus ? stringField(agentStatus, 'agentType') : '',
      structured ? id : provider ? stringField(provider, 'id') : '',
      provider ? stringField(provider, 'transcriptPath') : '',
      agentStatus ? stringField(agentStatus, 'paneKey', paneKey) : paneKey, smartKeys(row, terminals), row['isActive'] === true,
      row['terminalTheme'] as Record<string,Object>,row, terminalKeyProfile(row, terminals)
    );
  });
  const router = client instanceof LogicalRpcTransport
    ? client.getExecutionHostRouter()
    : (client instanceof ExecutionHostScopedTransport ? client.getExecutionHostRouter() : null);
  if (envelope && envelope.executionHost && router) {
    const terminalHandles: string[] = [];
    const sessionIds: string[] = [];
    const paneKeys: string[] = [];
    for (let i = 0; i < tabs.length; i++) {
      const tab = tabs[i];
      if (tab.terminal) {
        terminalHandles.push(tab.terminal);
      }
      if (tab.providerId) {
        sessionIds.push(tab.providerId);
      }
      if (tab.paneKey) {
        paneKeys.push(tab.paneKey);
      }
    }
    router.registerSessionTabs(
      worktreeId,
      envelope.executionHost,
      terminalHandles,
      sessionIds,
      paneKeys
    );
  }
  return tabs;
}

export async function loadHostRepos(client: DirectTransport): Promise<RepoCatalogOption[]> {
  const result = readResult(await client.request('repo.list'));
  return repoCatalogOptions(result);
}

export async function loadHostViewMetadata(client: DirectTransport): Promise<HostViewMetadata> {
  const readSafe = async (method: string): Promise<Record<string, Object>> => {
    try {
      return readResult(await client.request(method));
    } catch {
      return {};
    }
  };
  const readReposSafe = async (): Promise<RepoCatalogOption[]> => {
    try {
      return await loadHostRepos(client);
    } catch {
      return [];
    }
  };
  const readInstalledAgentsSafe = async (): Promise<InstalledAgentsRead> => {
    const empty: InstalledAgentsRead = { agents: null, disabledAgents: [], defaultAgent: '' };
    const parsePayload = (raw: Object | undefined | null): InstalledAgentsRead => {
      if (raw === undefined || raw === null) {
        return empty;
      }
      if (Array.isArray(raw)) {
        return { agents: readStringArray(raw), disabledAgents: [], defaultAgent: '' };
      }
      if (typeof raw === 'object') {
        const rec = raw as Record<string, Object>;
        const agents = Array.isArray(rec['agents']) ? readStringArray(rec['agents']) : null;
        const innerSettings = rec['settings'] as Record<string, Object> | undefined;
        const disabled = innerSettings ? readStringArray(innerSettings['disabledTuiAgents']) : [];
        const def = innerSettings && typeof innerSettings['defaultTuiAgent'] === 'string'
          ? (innerSettings['defaultTuiAgent'] as string).trim()
          : '';
        return { agents, disabledAgents: disabled, defaultAgent: def };
      }
      return empty;
    };
    try {
      const emptyParams: Record<string, Object> = {};
      const resp = await client.request('preflight.installedAgents', emptyParams);
      if (resp.ok && resp.result !== undefined && resp.result !== null) {
        return parsePayload(resp.result);
      }
    } catch {
      // Fall back to legacy preflight.detectAgents on older hosts
    }
    try {
      const legacy = await client.request('preflight.detectAgents');
      if (legacy.ok && legacy.result !== undefined && legacy.result !== null) {
        return parsePayload(legacy.result);
      }
    } catch {
      // Optional RPC
    }
    return empty;
  };
  const readBotAgentChoicesSafe = async (): Promise<BotAgentChoicesRead> => {
    try {
      const emptyParams: Record<string, Object> = {};
      const resp = await client.request('bots.agentChoices', emptyParams);
      if (!resp.ok || resp.result === undefined || resp.result === null || typeof resp.result !== 'object') {
        return { agents: null, defaultAgent: '' };
      }
      const rec = resp.result as Record<string, Object>;
      const agents = Array.isArray(rec['agents']) ? readStringArray(rec['agents']) : null;
      const defaultAgent = typeof rec['defaultAgent'] === 'string' ? (rec['defaultAgent'] as string).trim() : '';
      return { agents, defaultAgent };
    } catch {
      return { agents: null, defaultAgent: '' };
    }
  };
  const readChatAgentsSafe = async (): Promise<string[] | null> => {
    try {
      const emptyParams: Record<string, Object> = {};
      const resp = await client.request('agentSession.agents', emptyParams);
      if (!resp.ok || resp.result === undefined || resp.result === null) {
        return null;
      }
      const raw: Object = resp.result;
      let entries: Object[] | null = null;
      if (Array.isArray(raw)) {
        entries = raw as Object[];
      } else if (typeof raw === 'object') {
        const rec = raw as Record<string, Object>;
        if (Array.isArray(rec['agents'])) {
          entries = rec['agents'] as Object[];
        }
      }
      if (!entries) {
        return null;
      }
      const ids: string[] = [];
      for (let i = 0; i < entries.length; i++) {
        const item = entries[i];
        if (typeof item === 'string' && item.trim().length > 0) {
          ids.push(item.trim());
        } else if (item && typeof item === 'object') {
          const itemRec = item as Record<string, Object>;
          const agentId = typeof itemRec['agent'] === 'string'
            ? (itemRec['agent'] as string).trim()
            : (typeof itemRec['id'] === 'string' ? (itemRec['id'] as string).trim() : '');
          if (agentId.length > 0) {
            ids.push(agentId);
          }
        }
      }
      return ids;
    } catch {
      return null;
    }
  };
  const results = await Promise.all([
    readSafe('ui.get'),
    readSafe('settings.get'),
    readSafe('host.platform'),
    readReposSafe(),
    readInstalledAgentsSafe(),
    readChatAgentsSafe(),
    readSafe('settings.getAgentLaunch'),
    readBotAgentChoicesSafe()
  ]);
  const rawSettings = results[1]['settings'] as Record<string, Object> | undefined;
  const rawAgentLaunch = results[6]['settings'] as Record<string, Object> | undefined;
  const installedInfo = results[4];
  const botChoices = results[7];
  const layout: Record<string, Object> = {};
  let disabledAgents: string[] = [];
  let defaultAgent: string = '';
  if (rawSettings) {
    for (const key of ['compactWorktreeCards', 'experimentalNewWorktreeCardStyle', 'showPinnedWorktreesInGroups']) {
      if (typeof rawSettings[key] === 'boolean') {
        layout[key] = rawSettings[key];
      }
    }
  }
  if (rawAgentLaunch && Array.isArray(rawAgentLaunch['disabledTuiAgents'])) {
    disabledAgents = readStringArray(rawAgentLaunch['disabledTuiAgents']);
  } else if (installedInfo.disabledAgents.length > 0) {
    disabledAgents = installedInfo.disabledAgents;
  } else if (rawSettings && Array.isArray(rawSettings['disabledTuiAgents'])) {
    disabledAgents = readStringArray(rawSettings['disabledTuiAgents']);
  }
  if (rawAgentLaunch && typeof rawAgentLaunch['defaultTuiAgent'] === 'string') {
    defaultAgent = (rawAgentLaunch['defaultTuiAgent'] as string).trim();
  } else if (installedInfo.defaultAgent.length > 0) {
    defaultAgent = installedInfo.defaultAgent;
  } else if (rawSettings && typeof rawSettings['defaultTuiAgent'] === 'string') {
    defaultAgent = (rawSettings['defaultTuiAgent'] as string).trim();
  }
  const settingsEnvelope: Record<string, Object> = { 'settings': layout };
  return {
    ui: results[0],
    settings: settingsEnvelope,
    platform: results[2],
    repos: results[3],
    detectedAgents: installedInfo.agents,
    disabledAgents: disabledAgents,
    defaultAgent: defaultAgent,
    chatCapableAgents: results[5],
    botAgents: botChoices.agents,
    botDefaultAgent: botChoices.defaultAgent
  };
}
