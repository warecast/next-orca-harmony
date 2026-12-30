import {
  addChatAppMemberPatch,
  canFindChatAppPeople,
  ChatAppConnectorSummary,
  chatAppConnectorsFromBot,
  ChatAppPeoplePage,
  ChatAppPersonCandidate,
  filterSelectableChatAppCandidates,
  parseDiscordOwnerIdsFromState,
  parseDiscordPeopleReply,
  parseLarkPeopleReply,
  parseTelegramPeopleReply,
  removeChatAppMemberPatch
} from '../../../mobile/orca-mobile';
import { readResult } from '../../../protocol/reply-readers';
import { DirectTransport } from '../../../transport/direct-transport';
import { fetchBotsListDeduped } from './bot-list-reader';

export interface BotChatAppSearchResult {
  supported: boolean;
  candidates: ChatAppPersonCandidate[];
  complete: boolean;
  ownerIds: string[];
}

export interface BotChatAppSnapshot {
  connectors: ChatAppConnectorSummary[];
  rawMembers: Object[];
}

export async function loadBotChatAppSnapshot(
  client: DirectTransport,
  botId: string,
  force: boolean = false
): Promise<BotChatAppSnapshot> {
  const raw = await fetchBotsListDeduped(client, force);
  const bots = raw['bots'];
  if (!Array.isArray(bots)) {
    return { connectors: [], rawMembers: [] };
  }
  for (const entry of bots as Object[]) {
    if (!entry || typeof entry !== 'object') {
      continue;
    }
    const rec = entry as Record<string, Object>;
    if (rec['id'] !== botId) {
      continue;
    }
    const rawMembers = Array.isArray(rec['members']) ? (rec['members'] as Object[]) : [];
    return {
      connectors: chatAppConnectorsFromBot(entry),
      rawMembers
    };
  }
  return { connectors: [], rawMembers: [] };
}

export async function searchBotChatAppPeople(
  client: DirectTransport,
  capabilities: string[],
  connector: ChatAppConnectorSummary,
  query: string
): Promise<BotChatAppSearchResult> {
  if (!canFindChatAppPeople(capabilities)) {
    return {
      supported: false,
      candidates: [],
      complete: true,
      ownerIds: connector.ownerId ? [connector.ownerId] : []
    };
  }
  const trimmed = query.trim();
  const ownerIds: string[] = connector.ownerId ? [connector.ownerId] : [];
  let page: ChatAppPeoplePage | null = null;

  if (connector.kind === 'telegram') {
    const params: Record<string, Object> = {
      'telegramBotId': connector.workspaceId,
      'query': trimmed
    };
    const reply = readResult(await client.request('bots.telegram.people', params));
    page = parseTelegramPeopleReply(reply);
  } else if (connector.kind === 'discord') {
    const params: Record<string, Object> = {
      'guildId': connector.workspaceId,
      'query': trimmed
    };
    const reply = readResult(await client.request('bots.discord.people', params));
    page = parseDiscordPeopleReply(connector.workspaceId, reply);
    try {
      const stateReply = readResult(await client.request('bots.discord.state'));
      const stateOwners = parseDiscordOwnerIdsFromState(stateReply);
      for (let i = 0; i < stateOwners.length; i++) {
        if (!ownerIds.includes(stateOwners[i])) {
          ownerIds.push(stateOwners[i]);
        }
      }
    } catch {
      // Optional owner filter enrichment if state read fails.
    }
  } else {
    const params: Record<string, Object> = {
      'appId': connector.workspaceId,
      'query': trimmed
    };
    const reply = readResult(await client.request('bots.lark.people', params));
    page = parseLarkPeopleReply(reply);
  }

  const rawCandidates = page ? page.members : [];
  return {
    supported: true,
    candidates: filterSelectableChatAppCandidates(rawCandidates, connector.listedMembers, ownerIds),
    complete: page ? page.complete : true,
    ownerIds
  };
}

export async function addBotChatAppMember(
  client: DirectTransport,
  botId: string,
  currentMembers: Object[],
  connector: ChatAppConnectorSummary,
  candidate: ChatAppPersonCandidate
): Promise<void> {
  const nextMembers = addChatAppMemberPatch(
    currentMembers,
    candidate,
    connector.kind,
    connector.workspaceId
  );
  const updates: Record<string, Object> = { 'members': nextMembers };
  const params: Record<string, Object> = { 'botId': botId, 'updates': updates };
  readResult(await client.request('bots.update', params));
}

export async function removeBotChatAppMember(
  client: DirectTransport,
  botId: string,
  currentMembers: Object[],
  connector: ChatAppConnectorSummary,
  memberId: string
): Promise<void> {
  const nextMembers = removeChatAppMemberPatch(
    currentMembers,
    memberId,
    connector.kind,
    connector.workspaceId
  );
  const updates: Record<string, Object> = { 'members': nextMembers };
  const params: Record<string, Object> = { 'botId': botId, 'updates': updates };
  readResult(await client.request('bots.update', params));
}
