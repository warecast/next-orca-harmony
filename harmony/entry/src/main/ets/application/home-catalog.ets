import { fetchBotsListDeduped } from '../backends/orca/services/bot-list-reader';
import {
  BotHostMeta,
  botRows,
  HomeRow
} from '../mobile/orca-mobile';
import { appLog } from '../platform/diagnostic-log-service';
import { readResult } from '../protocol/reply-readers';
import { botAvatarRegistry } from '../state/BotAvatarRegistry';
import { DirectTransport } from '../transport/direct-transport';
import {
  BotAutomationEntry,
  BotAutomationTriggerKind,
  BotDetailSnapshot,
  BotHomeChatOpenResult,
  BotItemActivityEvent,
  BotItemDetailResult,
  BotItemGroup,
  botItemGroupOf,
  BotItemRespondExtra,
  BotNotificationsPatchBase,
  BotSettingsData,
  BotSettingsPatch,
  BotWorkspaceTarget,
  CreateBotInput,
  createHostBot,
  decideBotAccessRequest,
  deleteHostBot,
  filterOpenBotChats,
  filterOpenBotItems,
  isClosedBotItemStatus,
  isOpenBotItemStatus,
  isSnoozedBotItem,
  loadBotAccessRequests,
  loadBotAutomationsList,
  loadBotChats,
  loadBotDetailSnapshot,
  loadBotItems,
  loadBotWorkspaceTarget,
  openBotHomeChat,
  readBotItemDetail,
  readBotItemOpenAsk,
  resetBotHomeChat,
  respondToBotItem,
  setBotAutomationEnabled,
  startBotHomeChat,
  startBotSession,
  triggerBotAutomationNow,
  updateHostBot
} from '../backends/orca/services/bot-management-service';

export {
  BotAutomationEntry,
  BotAutomationTriggerKind,
  BotDetailSnapshot,
  BotHomeChatOpenResult,
  BotItemActivityEvent,
  BotItemDetailResult,
  BotItemGroup,
  botItemGroupOf,
  BotItemRespondExtra,
  BotNotificationsPatchBase,
  BotSettingsData,
  BotSettingsPatch,
  BotWorkspaceTarget,
  CreateBotInput,
  createHostBot,
  decideBotAccessRequest,
  deleteHostBot,
  filterOpenBotChats,
  filterOpenBotItems,
  isClosedBotItemStatus,
  isOpenBotItemStatus,
  isSnoozedBotItem,
  loadBotAccessRequests,
  loadBotAutomationsList,
  loadBotChats,
  loadBotDetailSnapshot,
  loadBotItems,
  loadBotWorkspaceTarget,
  openBotHomeChat,
  readBotItemDetail,
  readBotItemOpenAsk,
  resetBotHomeChat,
  respondToBotItem,
  setBotAutomationEnabled,
  startBotHomeChat,
  startBotSession,
  triggerBotAutomationNow,
  updateHostBot
};

export async function homeRows(
  client: DirectTransport,
  tab: number,
  workspaces?: object[],
  hostMeta?: BotHostMeta
): Promise<HomeRow[]> {
  if (tab !== 1) {
    return [];
  }
  return loadHostBots(client, workspaces, hostMeta);
}

export async function loadHostBots(
  client: DirectTransport,
  workspaces?: object[],
  hostMeta?: BotHostMeta,
  force: boolean = false
): Promise<HomeRow[]> {
  const result = await fetchBotsListDeduped(client, force);
  return botRows(result, workspaces, hostMeta);
}

class BotPicture {
  version: string = '';
  uri: string = '';
}

interface BotPictureTarget {
  botId: string;
  version: string;
  hostId: string;
  executionHostId: string;
}

function pictureScopeKey(botId: string, hostId: string, executionHostId: string): string {
  if (!hostId && !executionHostId) {
    return botId;
  }
  return `${hostId}\u0000${executionHostId}\u0000${botId}`;
}

function pictureRequestKey(botId: string, version: string, hostId: string, executionHostId: string): string {
  if (!hostId && !executionHostId) {
    return `${botId}:${version}`;
  }
  return `${hostId}\u0000${executionHostId}\u0000${botId}\u0000${version}`;
}

const BOT_AVATAR_CACHE_MAX_BYTES = 8 * 1024 * 1024;
const BOT_AVATAR_RETRY_DELAY_MS = 1500;
const pictures: WeakMap<DirectTransport, Map<string, BotPicture>> = new WeakMap();
const inFlightPictures: WeakMap<DirectTransport, Map<string, Promise<string | null>>> = new WeakMap();
const pictureReadChains: WeakMap<DirectTransport, Promise<void>> = new WeakMap();

function getPictureCache(client: DirectTransport): Map<string, BotPicture> {
  let cache = pictures.get(client);
  if (!cache) {
    cache = new Map<string, BotPicture>();
    pictures.set(client, cache);
  }
  return cache;
}

function getInFlightMap(client: DirectTransport): Map<string, Promise<string | null>> {
  let map = inFlightPictures.get(client);
  if (!map) {
    map = new Map<string, Promise<string | null>>();
    inFlightPictures.set(client, map);
  }
  return map;
}

function storePictureInCache(cache: Map<string, BotPicture>, scopeKey: string, version: string, uri: string): void {
  const picture: BotPicture = { version: version, uri: uri };
  cache.delete(scopeKey);
  cache.set(scopeKey, picture);
  let size = 0;
  cache.forEach((entry: BotPicture) => {
    size += entry.uri.length;
  });
  for (const key of cache.keys()) {
    if (size <= BOT_AVATAR_CACHE_MAX_BYTES) {
      break;
    }
    const evicted = cache.get(key);
    if (evicted) {
      size -= evicted.uri.length;
    }
    cache.delete(key);
  }
}

function enqueuePictureRead(
  client: DirectTransport,
  botId: string,
  version: string,
  hostId: string,
  executionHostId: string
): Promise<string | null> {
  const previous = pictureReadChains.get(client) ?? Promise.resolve();
  let resolveResult: (uri: string | null) => void = () => {};
  const resultPromise = new Promise<string | null>((resolve) => {
    resolveResult = resolve;
  });
  const nextChain = previous.then(async (): Promise<void> => {
    for (let attempt = 0; attempt < 2; attempt++) {
      try {
        const params: Record<string, Object> = { 'botId': botId };
        const result = readResult(await client.request('bots.avatar.read', params));
        const png = result['png'];
        if (typeof png === 'string') {
          const cleaned = png.trim();
          if (cleaned.length > 0) {
            const uri = botAvatarRegistry.saveBase64Png(botId, version, cleaned, hostId, executionHostId);
            resolveResult(uri || null);
            return;
          }
        }
        resolveResult(null);
        return;
      } catch (err) {
        if (attempt === 0 && client.isAuthenticated()) {
          appLog.warn('OrcaAvatar', `bots.avatar.read retry botId=${botId} err=${(err as Error).message}`);
          await new Promise<void>((resolve) => {
            setTimeout(resolve, BOT_AVATAR_RETRY_DELAY_MS);
          });
          continue;
        }
        appLog.warn('OrcaAvatar', `bots.avatar.read failed botId=${botId} err=${(err as Error).message}`);
        resolveResult(null);
        return;
      }
    }
    resolveResult(null);
  });
  pictureReadChains.set(client, nextChain.catch(() => {}));
  return resultPromise;
}

export function cloneHomeRowWithAvatarUri(row: HomeRow, avatarUri: string): HomeRow {
  return {
    key: row.key,
    title: row.title,
    detail: row.detail,
    workspace: row.workspace,
    pane: row.pane,
    age: row.age,
    state: row.state,
    botId: row.botId,
    botSession: row.botSession,
    uploadBotId: row.uploadBotId,
    avatarVersion: row.avatarVersion,
    avatarUri: avatarUri,
    mascot: row.mascot,
    avatarColor: row.avatarColor,
    avatarText: row.avatarText,
    paused: row.paused,
    botAgent: row.botAgent,
    needsYou: row.needsYou,
    groupTitle: row.groupTitle,
    group: row.group,
    place: row.place,
    hostId: row.hostId,
    unread: row.unread,
    agentType: row.agentType,
    stateWord: row.stateWord,
    forked: row.forked,
    clearable: row.clearable,
    parentId: row.parentId,
    depth: row.depth,
    workerCount: row.workerCount,
    workers: row.workers,
    desktopName: row.desktopName,
    executionHost: row.executionHost,
    executionHostId: row.executionHostId,
    asking: row.asking,
    dot: row.dot,
    stale: row.stale,
    offline: row.offline,
    activityAt: row.activityAt
  };
}

export function applyCachedBotPictures(client: DirectTransport, rows: HomeRow[]): boolean {
  const cache = pictures.get(client);
  let applied = false;
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    const id = row.uploadBotId;
    const version = row.avatarVersion;
    if (!id || !version) {
      continue;
    }
    const hostId = row.hostId ?? '';
    const executionHostId = row.executionHostId ?? '';
    const scopeKey = pictureScopeKey(id, hostId, executionHostId);
    const diskUri = botAvatarRegistry.getCachedUri(id, version, hostId, executionHostId);
    if (diskUri) {
      if (cache) {
        storePictureInCache(cache, scopeKey, version, diskUri);
      }
      if (row.avatarUri !== diskUri) {
        row.avatarUri = diskUri;
        applied = true;
      }
      continue;
    }
    if (!cache || cache.size === 0) {
      continue;
    }
    const cached = cache.get(scopeKey);
    if (cached && cached.version === version && row.avatarUri !== cached.uri) {
      row.avatarUri = cached.uri;
      applied = true;
    }
  }
  return applied;
}

export async function loadBotPictures(
  client: DirectTransport,
  rows: HomeRow[],
  onLoaded: (botId: string, version: string, uri: string) => void
): Promise<void> {
  const cache = getPictureCache(client);
  const inFlight = getInFlightMap(client);
  const targets: BotPictureTarget[] = [];
  const seenKeys: Set<string> = new Set();

  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    const id = row.uploadBotId;
    const version = row.avatarVersion;
    if (!id || !version) {
      continue;
    }
    const hostId = row.hostId ?? '';
    const executionHostId = row.executionHostId ?? '';
    const scopeKey = pictureScopeKey(id, hostId, executionHostId);
    const diskUri = botAvatarRegistry.getCachedUri(id, version, hostId, executionHostId);
    if (diskUri) {
      storePictureInCache(cache, scopeKey, version, diskUri);
      if (row.avatarUri !== diskUri) {
        onLoaded(id, version, diskUri);
      }
      continue;
    }
    const cached = cache.get(scopeKey);
    if (cached && cached.version === version) {
      if (row.avatarUri !== cached.uri) {
        onLoaded(id, version, cached.uri);
      }
      continue;
    }
    const key = pictureRequestKey(id, version, hostId, executionHostId);
    if (!seenKeys.has(key)) {
      seenKeys.add(key);
      targets.push({ botId: id, version: version, hostId: hostId, executionHostId: executionHostId });
    }
  }

  await Promise.all(
    targets.map(async (target: BotPictureTarget): Promise<void> => {
      const scopeKey = pictureScopeKey(target.botId, target.hostId, target.executionHostId);
      const key = pictureRequestKey(target.botId, target.version, target.hostId, target.executionHostId);
      let req = inFlight.get(key);
      if (!req) {
        req = enqueuePictureRead(client, target.botId, target.version, target.hostId, target.executionHostId).finally(() => {
          if (inFlight.get(key) === req) {
            inFlight.delete(key);
          }
        });
        inFlight.set(key, req);
      }
      const uri = await req;
      if (!uri) {
        return;
      }
      storePictureInCache(cache, scopeKey, target.version, uri);
      onLoaded(target.botId, target.version, uri);
    })
  );
}
