import {
  BotHostMeta,
  botRows,
  HomeRow
} from '../mobile/orca-mobile';
import { appLog } from '../platform/diagnostic-log-service';
import { readResult } from '../protocol/reply-readers';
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
  fetchBotsListDeduped,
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
  respondToBotItem,
  setBotAutomationEnabled,
  startBotHomeChat,
  startBotSession,
  triggerBotAutomationNow,
  updateHostBot
} from './bot-management-service';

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

function storePictureInCache(cache: Map<string, BotPicture>, botId: string, version: string, uri: string): void {
  const picture: BotPicture = { version: version, uri: uri };
  cache.delete(botId);
  cache.set(botId, picture);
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

function enqueuePictureRead(client: DirectTransport, botId: string): Promise<string | null> {
  const previous = pictureReadChains.get(client) ?? Promise.resolve();
  let resolveResult: (uri: string | null) => void = () => {};
  const resultPromise = new Promise<string | null>((resolve) => {
    resolveResult = resolve;
  });
  const nextChain = previous.then(async (): Promise<void> => {
    for (let attempt = 0; attempt < 2; attempt++) {
      if (!client.isAuthenticated()) {
        resolveResult(null);
        return;
      }
      try {
        const params: Record<string, Object> = { 'botId': botId };
        const result = readResult(await client.request('bots.avatar.read', params));
        const png = result['png'];
        if (typeof png === 'string' && png.length > 0) {
          resolveResult('data:image/png;base64,' + png);
          return;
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

export function applyCachedBotPictures(client: DirectTransport, rows: HomeRow[]): boolean {
  const cache = pictures.get(client);
  if (!cache || cache.size === 0) {
    return false;
  }
  let applied = false;
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    const id = row.uploadBotId;
    const version = row.avatarVersion;
    if (!id || !version) {
      continue;
    }
    const cached = cache.get(id);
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
    const cached = cache.get(id);
    if (cached && cached.version === version) {
      if (row.avatarUri !== cached.uri) {
        row.avatarUri = cached.uri;
        onLoaded(id, version, cached.uri);
      }
      continue;
    }
    const key = `${id}:${version}`;
    if (!seenKeys.has(key)) {
      seenKeys.add(key);
      targets.push({ botId: id, version: version });
    }
  }

  await Promise.all(
    targets.map(async (target: BotPictureTarget): Promise<void> => {
      const key = `${target.botId}:${target.version}`;
      let req = inFlight.get(key);
      if (!req) {
        req = enqueuePictureRead(client, target.botId).finally(() => {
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
      storePictureInCache(cache, target.botId, target.version, uri);
      for (let i = 0; i < rows.length; i++) {
        const row = rows[i];
        if (row.uploadBotId === target.botId && row.avatarVersion === target.version) {
          row.avatarUri = uri;
        }
      }
      onLoaded(target.botId, target.version, uri);
    })
  );
}
