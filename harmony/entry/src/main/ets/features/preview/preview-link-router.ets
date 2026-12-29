import { isBotGroupMemberSession } from '../../application/bot-group-service';
import {
  BotItemDetailResult,
  loadBotChats,
  loadBotWorkspaceTarget
} from '../../application/bot-management-service';
import { SessionTab } from '../../application/agent-catalog-service';
import { t } from '../../i18n/harmony-i18n';
import { BotChatEntry, BotItemEntry, botItemDetailFromShow, HomeRow } from '../../mobile/orca-mobile';
import { systemKits } from '../../platform/system-kits-facade';
import { readResult } from '../../protocol/reply-readers';
import { AppStore } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { TerminalLinkResolveOutcome } from './preview-cache-service';
import {
  normalizeWorktreeSelector,
  parseOrcaBotDeepLink,
  stripWorktreeSelectorPrefix
} from './preview-types';

export interface NonFileLinkResult {
  handled: boolean;
  bannerMessage: string;
  isError: boolean;
  shouldClosePreview: boolean;
}

export interface InAppLinkNavigationOptions {
  activeBotId?: string;
  openSessionRouteOnSwitch?: boolean;
  onOpenBotLinkedChat?: (chatId: string) => void;
  onOpenBotItemsPanel?: () => void;
}

interface ShownBotItemInfo {
  detail: BotItemDetailResult;
  ownerBotId: string;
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
  return hostBots.find((b: HomeRow) => b.botId === botId)
    ?? store.feedBots.find((b: HomeRow) => b.botId === botId && (!hostId || !b.hostId || b.hostId === hostId))
    ?? null;
}

function findBotByIdOrHandle(store: AppStore, hostId: string, idOrHandle: string): HomeRow | null {
  const key = (idOrHandle || '').trim();
  if (!key) {
    return null;
  }
  const lower = key.toLowerCase();
  const candidates: HomeRow[] = [];
  if (hostId) {
    const hostBots = store.hostBotsByHost.get(hostId) ?? [];
    for (let i = 0; i < hostBots.length; i++) {
      candidates.push(hostBots[i]);
    }
  }
  for (let i = 0; i < store.feedBots.length; i++) {
    candidates.push(store.feedBots[i]);
  }
  if (store.activeBotRow) {
    candidates.push(store.activeBotRow);
  }
  for (let i = 0; i < candidates.length; i++) {
    if (candidates[i].botId === key) {
      return candidates[i];
    }
  }
  for (let i = 0; i < candidates.length; i++) {
    const title = (candidates[i].title || '').trim().toLowerCase();
    if (title && title === lower) {
      return candidates[i];
    }
  }
  return null;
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

async function fetchBotItemShowInfo(
  store: AppStore,
  hostId: string,
  itemRef: string
): Promise<ShownBotItemInfo | null> {
  if (!hostId || !itemRef || !store.service) {
    return null;
  }
  try {
    const execHost = store.botDetailStore.activeBotExecutionHost || store.selectedExecutionHost;
    const client = store.service.scopedClient(hostId, execHost);
    const params: Record<string, Object> = {
      'item': itemRef,
      'newest': true
    };
    const raw = readResult(await client.request('bots.items.owner.show', params));
    const detail = botItemDetailFromShow(raw);
    if (!detail || !detail.item) {
      return null;
    }
    let ownerBotId = '';
    const rawItem = raw['item'] as Record<string, Object> | undefined;
    if (rawItem && typeof rawItem === 'object') {
      const owner = rawItem['owner'] as Record<string, Object> | undefined;
      if (owner && typeof owner['botId'] === 'string') {
        ownerBotId = owner['botId'] as string;
      }
    }
    return { detail, ownerBotId };
  } catch {
    return null;
  }
}

export async function openBotChatLinkAsync(
  store: AppStore,
  hostId: string,
  targetBotId: string,
  targetChatId: string,
  options?: InAppLinkNavigationOptions
): Promise<NonFileLinkResult> {
  const resolvedHostId = hostId || store.currentHost?.id || '';
  const cleanBotId = (targetBotId || '').trim();
  const cleanChatId = (targetChatId || '').trim();
  if (!cleanChatId) {
    if (cleanBotId) {
      return tryOpenBotProtocolLink(store, resolvedHostId, cleanBotId);
    }
    return {
      handled: true,
      bannerMessage: t('files.harmony.unsupportedLinkScheme'),
      isError: false,
      shouldClosePreview: false
    };
  }
  if (isBotGroupMemberSession(cleanChatId) && resolvedHostId) {
    await store.openGroupMemberRoom(resolvedHostId, cleanChatId);
    return { handled: true, bannerMessage: '', isError: false, shouldClosePreview: true };
  }
  const activeBotId = options?.activeBotId || store.activeBotId;
  if (options?.onOpenBotLinkedChat && (!cleanBotId || cleanBotId === activeBotId)) {
    options.onOpenBotLinkedChat(cleanChatId);
    return { handled: true, bannerMessage: '', isError: false, shouldClosePreview: true };
  }
  const matchedBot = cleanBotId ? findBotByIdOrHandle(store, resolvedHostId, cleanBotId) : null;
  const effectiveHostId = matchedBot?.hostId || resolvedHostId;
  const effectiveBotId = matchedBot?.botId || cleanBotId || activeBotId;
  const workspace = matchedBot?.workspace || (effectiveBotId ? `bot:${effectiveBotId}` : '');
  const threadRow: HomeRow = {
    key: matchedBot?.key ?? `bot:${effectiveHostId}:${effectiveBotId}:${cleanChatId}`,
    title: matchedBot?.title || 'Bot',
    detail: matchedBot?.detail ?? '',
    workspace,
    pane: cleanChatId,
    hostId: effectiveHostId,
    executionHostId: matchedBot?.executionHostId ?? store.botDetailStore.activeBotExecutionHost,
    botId: effectiveBotId,
    botSession: cleanChatId,
    botAgent: matchedBot?.botAgent ?? '',
    avatarUri: matchedBot?.avatarUri ?? '',
    mascot: matchedBot?.mascot ?? '',
    avatarColor: matchedBot?.avatarColor ?? '',
    avatarText: matchedBot?.avatarText ?? ''
  };
  await store.openCatalogRow(threadRow, true);
  if (options?.openSessionRouteOnSwitch) {
    store.openRoute({
      kind: 'session',
      hostId: effectiveHostId,
      worktreeId: workspace,
      sessionKey: cleanChatId
    });
  }
  return { handled: true, bannerMessage: '', isError: false, shouldClosePreview: true };
}

export async function openBotItemLinkAsync(
  store: AppStore,
  hostId: string,
  itemNumberText: string,
  options?: InAppLinkNavigationOptions
): Promise<NonFileLinkResult> {
  const resolvedHostId = hostId || store.currentHost?.id || '';
  const num = Number((itemNumberText || '').trim());
  if (!Number.isInteger(num) || num <= 0) {
    return {
      handled: true,
      bannerMessage: t('files.harmony.unsupportedLinkScheme'),
      isError: false,
      shouldClosePreview: false
    };
  }
  const activeBotId = options?.activeBotId || store.activeBotId;
  let matchedItem: BotItemEntry | null = store.botDetailItems.find((it: BotItemEntry) => it.number === num) ?? null;
  let ownerBotId = activeBotId;

  if (!matchedItem || !options?.onOpenBotItemsPanel) {
    const shown = await fetchBotItemShowInfo(store, resolvedHostId, String(num));
    if (shown) {
      matchedItem = shown.detail.item;
      if (shown.ownerBotId) {
        ownerBotId = shown.ownerBotId;
      }
    }
  }

  if (!matchedItem) {
    return {
      handled: true,
      bannerMessage: t('files.harmony.botItemNotFound', buildI18nParams('number', num)),
      isError: false,
      shouldClosePreview: false
    };
  }

  const sameActiveBot = Boolean(activeBotId) && (!ownerBotId || ownerBotId === activeBotId);
  if (options?.onOpenBotItemsPanel && sameActiveBot) {
    if (!store.botDetailItems.some((it: BotItemEntry) => it.uid === matchedItem!.uid)) {
      store.botDetailItems = [matchedItem].concat(store.botDetailItems);
    }
    store.botDetailStore.requestOpenItem(matchedItem.uid);
    options.onOpenBotItemsPanel();
    return { handled: true, bannerMessage: '', isError: false, shouldClosePreview: true };
  }

  // If the item has a linked sub-session chat and we are not in its owning bot's session, open its chat directly.
  if (matchedItem.chatId) {
    return await openBotChatLinkAsync(store, resolvedHostId, ownerBotId, matchedItem.chatId, options);
  }

  // Otherwise open the owning bot's detail screen (Items tab).
  if (ownerBotId && resolvedHostId) {
    store.botDetailStore.requestOpenItem(matchedItem.uid);
    void store.openBotDetail(resolvedHostId, ownerBotId);
    store.openRoute({ kind: 'bot-detail', hostId: resolvedHostId, botId: ownerBotId });
    return { handled: true, bannerMessage: '', isError: false, shouldClosePreview: true };
  }

  return {
    handled: true,
    bannerMessage: t('files.harmony.botItemNotFound', buildI18nParams('number', num)),
    isError: false,
    shouldClosePreview: false
  };
}

export async function openConversationLinkAsync(
  store: AppStore,
  hostId: string,
  targetId: string,
  schemeHint: string = '',
  options?: InAppLinkNavigationOptions
): Promise<NonFileLinkResult> {
  const resolvedHostId = hostId || store.currentHost?.id || '';
  const cleanId = (targetId || '').trim();
  if (!cleanId) {
    return {
      handled: true,
      bannerMessage: t('files.harmony.unsupportedLinkScheme'),
      isError: false,
      shouldClosePreview: false
    };
  }

  if (isBotGroupMemberSession(cleanId) && resolvedHostId) {
    await store.openGroupMemberRoom(resolvedHostId, cleanId);
    return { handled: true, bannerMessage: '', isError: false, shouldClosePreview: true };
  }

  // 1. Check current bot's chats
  const botChat = store.botDetailChats.find((c: BotChatEntry) => c.id === cleanId);
  if (botChat) {
    return await openBotChatLinkAsync(store, resolvedHostId, options?.activeBotId || store.activeBotId, botChat.id, options);
  }

  // 2. Check open tabs in current session
  const openTab = store.sessions.find((tab: SessionTab) =>
    tab.providerId === cleanId || tab.id === cleanId || tab.paneKey === cleanId || tab.paneKey === `chat:${cleanId}`
  );
  if (openTab) {
    store.prepareSession(openTab);
    if (options?.openSessionRouteOnSwitch) {
      store.openRoute({
        kind: 'session',
        hostId: resolvedHostId,
        worktreeId: store.selectedWorkspace,
        sessionKey: openTab.id
      });
    }
    return { handled: true, bannerMessage: '', isError: false, shouldClosePreview: true };
  }

  // 3. Check full agent catalog / feed / workers recursively
  const catalogRows = store.catalogStore.agentCatalog(resolvedHostId || undefined);
  const matchedCatalog = findMatchingRowRecursive(catalogRows, cleanId)
    ?? findMatchingRowRecursive(store.feedStore.feedAgents, cleanId)
    ?? findMatchingRowRecursive(store.feedBots, cleanId);
  if (matchedCatalog) {
    await store.openCatalogRow(matchedCatalog, true);
    if (options?.openSessionRouteOnSwitch) {
      store.openRoute({
        kind: 'session',
        hostId: matchedCatalog.hostId || resolvedHostId,
        worktreeId: matchedCatalog.workspace || '',
        sessionKey: matchedCatalog.botSession || matchedCatalog.pane || ''
      });
    }
    return { handled: true, bannerMessage: '', isError: false, shouldClosePreview: true };
  }

  // 4. Refresh active bot chats from server in case this sub-session was created recently
  const activeBotId = options?.activeBotId || store.activeBotId;
  if (resolvedHostId && activeBotId && store.service) {
    try {
      const execHost = store.botDetailStore.activeBotExecutionHost || store.selectedExecutionHost;
      const client = store.service.scopedClient(resolvedHostId, execHost);
      const liveChats = await loadBotChats(client, activeBotId);
      const foundLive = liveChats.find((c: BotChatEntry) => c.id === cleanId);
      if (foundLive) {
        return await openBotChatLinkAsync(store, resolvedHostId, activeBotId, foundLive.id, options);
      }
    } catch {
      // Best-effort live lookup
    }
  }

  // 5. If scheme was dispatch:/worker:, check bot items whose linked chat matches or open item detail
  if ((schemeHint === 'dispatch' || schemeHint === 'worker') && store.botDetailItems.length > 0) {
    const byChat = store.botDetailItems.find((it: BotItemEntry) => it.chatId === cleanId || it.uid === cleanId);
    if (byChat && byChat.number > 0) {
      return await openBotItemLinkAsync(store, resolvedHostId, String(byChat.number), options);
    }
  }

  // 6. Check if ID matches a known workspace on this host
  const workspaces = resolvedHostId ? (store.hostCatalogs.get(resolvedHostId) ?? store.workspaces) : store.workspaces;
  const matchedWs = workspaces.find((w) => w.id === cleanId);
  if (matchedWs && resolvedHostId) {
    const opened = await store.openCardPane(matchedWs.id, '');
    if (opened && options?.openSessionRouteOnSwitch) {
      store.openRoute({
        kind: 'session',
        hostId: resolvedHostId,
        worktreeId: matchedWs.id,
        sessionKey: store.currentSession?.id ?? ''
      });
    }
    if (opened) {
      return { handled: true, bannerMessage: '', isError: false, shouldClosePreview: true };
    }
  }

  // Never fall through to system openLink — copy ID and show clear in-app notice
  void store.kits?.pasteboard.copyText(cleanId);
  const shortId = cleanId.length > 16 ? `${cleanId.slice(0, 12)}...` : cleanId;
  return {
    handled: true,
    bannerMessage: t('files.harmony.subSessionNotFound', buildI18nParams('id', shortId)),
    isError: false,
    shouldClosePreview: false
  };
}

export async function openOrcaDeepLinkAsync(
  store: AppStore,
  hostId: string,
  url: string,
  options?: InAppLinkNavigationOptions
): Promise<NonFileLinkResult> {
  const resolvedHostId = hostId || store.currentHost?.id || '';
  const botLink = parseOrcaBotDeepLink(url);
  if (botLink) {
    const matchedBot = findBotByIdOrHandle(store, resolvedHostId, botLink.botIdOrHandle);
    const effectiveHostId = matchedBot?.hostId || resolvedHostId;
    const effectiveBotId = matchedBot?.botId || botLink.botIdOrHandle;
    if (botLink.botItemNumber > 0) {
      return await openBotItemLinkAsync(store, effectiveHostId, String(botLink.botItemNumber), {
        activeBotId: options?.activeBotId || store.activeBotId,
        openSessionRouteOnSwitch: options?.openSessionRouteOnSwitch,
        onOpenBotLinkedChat: options?.onOpenBotLinkedChat,
        onOpenBotItemsPanel: options?.onOpenBotItemsPanel
      });
    }
    if (botLink.conversation) {
      return await openBotChatLinkAsync(store, effectiveHostId, effectiveBotId, botLink.conversation, options);
    }
    return tryOpenBotProtocolLink(store, effectiveHostId, effectiveBotId);
  }
  const parsed = systemKits.appLinking.parseDeepLink(url);
  if (parsed) {
    await store.handleDeepLink(parsed);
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
  const matched = findBotByIdOrHandle(store, hostId, cleanBotId);
  const resolvedHostId = matched?.hostId || hostId || store.currentHost?.id || '';
  const resolvedBotId = matched?.botId || cleanBotId;
  if (resolvedBotId && resolvedHostId) {
    void store.openBotDetail(resolvedHostId, resolvedBotId);
    store.openRoute({ kind: 'bot-detail', hostId: resolvedHostId, botId: resolvedBotId });
    return { handled: true, bannerMessage: '', isError: false, shouldClosePreview: true };
  }
  return {
    handled: true,
    bannerMessage: t('files.harmony.unsupportedLinkScheme'),
    isError: false,
    shouldClosePreview: false
  };
}

export function tryOpenWorktreeLink(store: AppStore, hostId: string, worktreeSelector: string): NonFileLinkResult {
  const resolvedHostId = hostId || store.currentHost?.id || '';
  const workspaceId = stripWorktreeSelectorPrefix(worktreeSelector);
  if (resolvedHostId && workspaceId) {
    store.openRoute({
      kind: 'files',
      hostId: resolvedHostId,
      workspaceId,
      workspaceName: workspaceId,
      workspacePath: ''
    });
    return { handled: true, bannerMessage: '', isError: false, shouldClosePreview: true };
  }
  return {
    handled: true,
    bannerMessage: t('files.harmony.missingWorkspace'),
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
