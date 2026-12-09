import {
  BotHostMeta,
  botRows,
  HomeRow
} from '../mobile/orca-mobile';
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

const pictures: WeakMap<DirectTransport, Map<string, BotPicture>> = new WeakMap();

export async function loadBotPictures(client: DirectTransport, rows: HomeRow[], changed: () => void): Promise<void> {
  const cache = pictures.get(client) ?? new Map<string, BotPicture>();
  pictures.set(client, cache);
  const toFetch: HomeRow[] = [];
  for (const row of rows) {
    const id = row.uploadBotId;
    const version = row.avatarVersion;
    if (!id || !version) { continue; }
    const cached = cache.get(id);
    if (cached && cached.version === version) {
      row.avatarUri = cached.uri;
    } else {
      toFetch.push(row);
    }
  }
  if (toFetch.length < rows.length) {
    changed();
  }
  await Promise.all(
    toFetch.map(async (row: HomeRow): Promise<void> => {
      const id = row.uploadBotId ?? '';
      const version = row.avatarVersion ?? '';
      if (!id || !version) {
        return;
      }
      try {
        const params: Record<string, Object> = { 'botId': id };
        const result = readResult(await client.request('bots.avatar.read', params));
        const png = result['png'];
        if (typeof png !== 'string' || !png) {
          return;
        }
        const picture: BotPicture = { version: version, uri: 'data:image/png;base64,' + png };
        cache.set(id, picture);
        let size = 0;
        cache.forEach((entry: BotPicture) => { size += entry.uri.length; });
        for (const key of cache.keys()) {
          if (size <= 8 * 1024 * 1024) { break; }
          size -= cache.get(key)!.uri.length;
          cache.delete(key);
        }
        row.avatarUri = picture.uri;
        changed();
      } catch {
        // Ignore avatar load failures per row
      }
    })
  );
}
