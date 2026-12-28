import { loadBotWorkspaceTarget } from '../../application/bot-management-service';
import { SessionTab } from '../../application/agent-catalog-service';
import { t } from '../../i18n/harmony-i18n';
import { BotChatEntry, HomeRow } from '../../mobile/orca-mobile';
import { systemKits } from '../../platform/system-kits-facade';
import { AppStore } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { TerminalLinkResolveOutcome } from './preview-cache-service';
import { normalizeWorktreeSelector, stripWorktreeSelectorPrefix } from './preview-types';

export interface NonFileLinkResult {
  handled: boolean;
  bannerMessage: string;
  isError: boolean;
  shouldClosePreview: boolean;
}

function findMatchingBotRow(
  store: AppStore,
  hostId: string,
  botId: string,
  activeBotRow: HomeRow | null
): HomeRow | null {
  if (!botId) {
    return activeBotRow;
  }
  const hostBots = hostId ? (store.hostBotsByHost.get(hostId) ?? []) : [];
  for (let i = 0; i < hostBots.length; i++) {
    if (hostBots[i].botId === botId && normalizeWorktreeSelector(hostBots[i].workspace)) {
      return hostBots[i];
    }
  }
  for (let i = 0; i < store.feedBots.length; i++) {
    const b = store.feedBots[i];
    if (b.botId === botId && (!hostId || !b.hostId || b.hostId === hostId) && normalizeWorktreeSelector(b.workspace)) {
      return b;
    }
  }
  if (activeBotRow && activeBotRow.botId === botId) {
    return activeBotRow;
  }
  return hostBots.find((b: HomeRow) => b.botId === botId) ?? null;
}

export function resolveWorktreeAnchorForHost(
  store: AppStore,
  hostId: string,
  primaryWorkspaceId: string,
  routeWorkspaceId: string,
  botId: string,
  activeBotRow: HomeRow | null,
  allowHostFallback: boolean
): string {
  const fromPrimary = normalizeWorktreeSelector(primaryWorkspaceId);
  if (fromPrimary) {
    return fromPrimary;
  }
  const fromRoute = normalizeWorktreeSelector(routeWorkspaceId);
  if (fromRoute) {
    return fromRoute;
  }
  const resolvedBotId = botId ||
    (primaryWorkspaceId.startsWith('bot:') ? primaryWorkspaceId.slice(4) : '') ||
    (activeBotRow?.botId ?? '') ||
    store.activeBotId;
  const matchedBot = findMatchingBotRow(store, hostId, resolvedBotId, activeBotRow);
  const fromMatchedBot = normalizeWorktreeSelector(matchedBot?.workspace ?? '');
  if (fromMatchedBot) {
    return fromMatchedBot;
  }
  const fromActiveBot = normalizeWorktreeSelector(activeBotRow?.workspace ?? '');
  if (fromActiveBot) {
    return fromActiveBot;
  }
  if (allowHostFallback) {
    const hostWorkspaces = hostId ? (store.hostCatalogs.get(hostId) ?? store.workspaces) : store.workspaces;
    for (let i = 0; i < hostWorkspaces.length; i++) {
      const candidate = normalizeWorktreeSelector(hostWorkspaces[i].id);
      if (candidate) {
        return candidate;
      }
    }
  }
  return '';
}

export async function resolveWorktreeAnchorForHostAsync(
  store: AppStore,
  hostId: string,
  primaryWorkspaceId: string,
  routeWorkspaceId: string,
  botId: string,
  activeBotRow: HomeRow | null,
  allowHostFallback: boolean
): Promise<string> {
  const syncSelector = resolveWorktreeAnchorForHost(
    store,
    hostId,
    primaryWorkspaceId,
    routeWorkspaceId,
    botId,
    activeBotRow,
    false
  );
  if (syncSelector) {
    return syncSelector;
  }
  const resolvedBotId = botId ||
    (primaryWorkspaceId.startsWith('bot:') ? primaryWorkspaceId.slice(4) : '') ||
    (activeBotRow?.botId ?? '') ||
    store.activeBotId;
  if (resolvedBotId && hostId && store.service) {
    try {
      const execHost = activeBotRow?.executionHostId || store.botDetailStore.activeBotExecutionHost || store.selectedExecutionHost;
      const client = store.service.scopedClient(hostId, execHost);
      const target = await loadBotWorkspaceTarget(client, resolvedBotId);
      if (target && target.workspaceKey) {
        const normalized = normalizeWorktreeSelector(target.workspaceKey);
        if (normalized) {
          if (activeBotRow && activeBotRow.botId === resolvedBotId && !normalizeWorktreeSelector(activeBotRow.workspace)) {
            activeBotRow.workspace = target.workspaceKey;
          }
          return normalized;
        }
      }
    } catch {
      // Fall through to host workspace anchor below
    }
  }
  if (allowHostFallback) {
    return resolveWorktreeAnchorForHost(
      store,
      hostId,
      primaryWorkspaceId,
      routeWorkspaceId,
      botId,
      activeBotRow,
      true
    );
  }
  return '';
}

function rowMatchesConversationId(row: HomeRow, targetId: string): boolean {
  if (!targetId) {
    return false;
  }
  if (row.botSession === targetId || row.pane === targetId || row.pane === `chat:${targetId}`) {
    return true;
  }
  if (row.key && (row.key === targetId || row.key.endsWith(`:${targetId}`))) {
    return true;
  }
  return false;
}

function findMatchingRowRecursive(rows: HomeRow[], targetId: string): HomeRow | null {
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    if (rowMatchesConversationId(row, targetId)) {
      return row;
    }
    if (row.workers && row.workers.length > 0) {
      const nested = findMatchingRowRecursive(row.workers, targetId);
      if (nested) {
        return nested;
      }
    }
  }
  return null;
}

export function tryOpenConversationLink(
  store: AppStore,
  hostId: string,
  targetId: string,
  onOpenBotChatId?: (chatId: string) => void
): NonFileLinkResult {
  const cleanId = (targetId || '').trim();
  if (!cleanId) {
    return {
      handled: true,
      bannerMessage: t('files.harmony.unsupportedLinkScheme'),
      isError: false,
      shouldClosePreview: false
    };
  }
  const botChat = store.botDetailChats.find((c: BotChatEntry) => c.id === cleanId);
  if (botChat && onOpenBotChatId) {
    onOpenBotChatId(botChat.id);
    return { handled: true, bannerMessage: '', isError: false, shouldClosePreview: true };
  }
  const openTab = store.sessions.find((tab: SessionTab) =>
    tab.providerId === cleanId || tab.id === cleanId || tab.paneKey === cleanId || tab.paneKey === `chat:${cleanId}`
  );
  if (openTab) {
    store.prepareSession(openTab);
    return { handled: true, bannerMessage: '', isError: false, shouldClosePreview: true };
  }
  const catalogRows = store.catalogStore.agentCatalog(hostId || undefined);
  const matchedCatalog = findMatchingRowRecursive(catalogRows, cleanId)
    ?? findMatchingRowRecursive(store.feedStore.feedAgents, cleanId)
    ?? findMatchingRowRecursive(store.feedBots, cleanId);
  if (matchedCatalog) {
    void store.openCatalogRow(matchedCatalog, true);
    return { handled: true, bannerMessage: '', isError: false, shouldClosePreview: true };
  }
  void store.kits?.pasteboard.copyText(cleanId);
  const shortId = cleanId.length > 16 ? `${cleanId.slice(0, 12)}...` : cleanId;
  return {
    handled: true,
    bannerMessage: t('files.harmony.subSessionNotFound', buildI18nParams('id', shortId)),
    isError: false,
    shouldClosePreview: false
  };
}

export function tryOpenOrcaDeepLink(store: AppStore, url: string): NonFileLinkResult {
  const parsed = systemKits.appLinking.parseDeepLink(url);
  if (parsed) {
    void store.handleDeepLink(parsed);
    return { handled: true, bannerMessage: '', isError: false, shouldClosePreview: true };
  }
  return {
    handled: true,
    bannerMessage: t('files.harmony.unsupportedLinkScheme'),
    isError: false,
    shouldClosePreview: false
  };
}

export function tryOpenBotProtocolLink(store: AppStore, hostId: string, botId: string): NonFileLinkResult {
  const cleanBotId = (botId || '').trim();
  const resolvedHostId = hostId || store.currentHost?.id || '';
  if (cleanBotId && resolvedHostId) {
    void store.openBotDetail(resolvedHostId, cleanBotId);
    store.openRoute({ kind: 'bot-detail', hostId: resolvedHostId, botId: cleanBotId });
    return { handled: true, bannerMessage: '', isError: false, shouldClosePreview: true };
  }
  return {
    handled: true,
    bannerMessage: t('files.harmony.unsupportedLinkScheme'),
    isError: false,
    shouldClosePreview: false
  };
}

export function openResolvedDirectoryRoute(
  store: AppStore,
  hostId: string,
  outcome: TerminalLinkResolveOutcome
): boolean {
  const workspaceId = stripWorktreeSelectorPrefix(outcome.directoryWorktreeSelector);
  if (!hostId || !workspaceId) {
    return false;
  }
  store.openRoute({
    kind: 'files',
    hostId,
    workspaceId,
    workspaceName: outcome.directoryDisplayName || workspaceId,
    workspacePath: outcome.directoryRelativePath
  });
  return true;
}

export function linkFileNameFromPath(pathText: string): string {
  const clean = (pathText || '').replace(/\\/g, '/').replace(/\/+$/, '');
  const parts = clean.split('/');
  return parts[parts.length - 1] || clean || pathText;
}
