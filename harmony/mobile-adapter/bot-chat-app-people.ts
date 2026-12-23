import * as z from 'zod'
import { BOTS_CHAT_APP_PEOPLE_RUNTIME_CAPABILITY } from '../../src/shared/bot-runtime-capabilities'
import { botMemberSource, withoutBotMember, type BotMember } from '../../src/shared/bot-types'
import {
  discordPeopleFound,
  foundAsMember,
  larkPeopleFound,
  telegramPeopleFound,
  type BotPeopleFound,
  type BotPersonFound
} from '../../src/shared/bots/bot-people-found'
import {
  BotDiscordServerSchema,
  BotLarkAppSchema,
  BotMemberSchema,
  BotTelegramBotSchema
} from '../../src/shared/bots/bot-record-schemas'
import {
  ConnectorDiscordPeopleResponse,
  ConnectorDiscordState
} from '../../src/shared/connector-bot-discord-contract'
import type { ConnectorLarkPeopleResult } from '../../src/shared/connector-bot-lark-contract'
import type { ConnectorTelegramPeopleResult } from '../../src/shared/connector-bot-telegram-contract'

const telegramPeopleReplySchema: z.ZodType<ConnectorTelegramPeopleResult> = z.object({
  people: z.array(
    z.object({
      userId: z.string().min(1),
      name: z.string(),
      username: z.string().optional()
    })
  )
})

const larkPeopleReplySchema: z.ZodType<ConnectorLarkPeopleResult> = z.object({
  people: z.array(
    z.object({
      openId: z.string().min(1),
      name: z.string(),
      app: z.literal(true).optional()
    })
  ),
  groups: z
    .array(
      z.object({
        chatId: z.string().min(1),
        name: z.string()
      })
    )
    .optional(),
  complete: z.boolean().optional()
})

export { BOTS_CHAT_APP_PEOPLE_RUNTIME_CAPABILITY }

export type ChatAppKind = 'discord' | 'telegram' | 'lark'

export type ChatAppMemberEntry = {
  id: string
  name: string
  source: ChatAppKind
  workspaceId: string
  avatarUrl: string
  kind: '' | 'app' | 'role' | 'group'
}

export type ChatAppPersonCandidate = {
  id: string
  name: string
  handle: string
  avatarUrl: string
  kind: '' | 'app' | 'role' | 'group'
  color: number
}

export type ChatAppPeoplePage = {
  members: ChatAppPersonCandidate[]
  complete: boolean
}

export type ChatAppConnectorSummary = {
  key: string
  kind: ChatAppKind
  workspaceId: string
  serviceName: string
  title: string
  ownerId: string
  listedMembers: ChatAppMemberEntry[]
}

export type RawBotMemberRecord = {
  id: string
  name: string
  source?: string
  workspaceId?: string
  avatarUrl?: string
  kind?: 'app' | 'role' | 'group'
}

function larkServiceLabel(region: string): string {
  return region === 'feishu' ? 'Feishu' : 'Lark'
}

function normalizeTelegramHandle(username: string): string {
  const clean = username.trim().replace(/^@+/, '')
  return clean ? `@${clean}` : ''
}

function mapMemberEntry(
  member: BotMember,
  source: ChatAppKind,
  workspaceId: string
): ChatAppMemberEntry {
  return {
    id: member.id,
    name: member.name || member.id,
    source,
    workspaceId: member.workspaceId ?? workspaceId,
    avatarUrl: member.avatarUrl ?? '',
    kind: member.kind ?? ''
  }
}

function mapFoundCandidate(person: BotPersonFound): ChatAppPersonCandidate {
  const kind: '' | 'app' | 'role' | 'group' = person.role
    ? 'role'
    : person.group
      ? 'group'
      : person.app
        ? 'app'
        : ''
  return {
    id: person.id,
    name: person.name,
    handle: person.handle ?? '',
    avatarUrl: person.avatarUrl ?? '',
    kind,
    color: person.color ?? 0
  }
}

function mapFoundPage(found: BotPeopleFound): ChatAppPeoplePage {
  return {
    members: found.members.map(mapFoundCandidate),
    complete: found.complete
  }
}

export function parseBotMembers(rawMembers: unknown): RawBotMemberRecord[] {
  if (!Array.isArray(rawMembers)) {
    return []
  }
  const out: RawBotMemberRecord[] = []
  for (const entry of rawMembers) {
    const parsed = BotMemberSchema.safeParse(entry)
    if (parsed.success) {
      out.push(parsed.data)
    }
  }
  return out
}

export function chatAppConnectorsFromBot(rawBot: unknown): ChatAppConnectorSummary[] {
  if (!rawBot || typeof rawBot !== 'object') {
    return []
  }
  const bot = rawBot as Record<string, unknown>
  const allMembers = parseBotMembers(bot.members)
  const result: ChatAppConnectorSummary[] = []

  if (Array.isArray(bot.discordServers)) {
    for (const item of bot.discordServers) {
      const parsed = BotDiscordServerSchema.safeParse(item)
      if (!parsed.success) {
        continue
      }
      const server = parsed.data
      const ownerId =
        item &&
        typeof item === 'object' &&
        typeof (item as Record<string, unknown>).ownerUserId === 'string'
          ? ((item as Record<string, unknown>).ownerUserId as string)
          : ''
      const listed = allMembers
        .filter((m) => botMemberSource(m) === 'discord' && m.workspaceId === server.guildId)
        .map((m) => mapMemberEntry(m, 'discord', server.guildId))
      result.push({
        key: `discord:${server.guildId}`,
        kind: 'discord',
        workspaceId: server.guildId,
        serviceName: 'Discord',
        title: server.guildName || server.guildId,
        ownerId,
        listedMembers: listed
      })
    }
  }

  if (Array.isArray(bot.telegramBots)) {
    for (const item of bot.telegramBots) {
      const parsed = BotTelegramBotSchema.safeParse(item)
      if (!parsed.success) {
        continue
      }
      const tg = parsed.data
      const handle = normalizeTelegramHandle(tg.botUsername)
      const listed = allMembers
        .filter((m) => botMemberSource(m) === 'telegram' && m.workspaceId === tg.telegramBotId)
        .map((m) => mapMemberEntry(m, 'telegram', tg.telegramBotId))
      result.push({
        key: `telegram:${tg.telegramBotId}`,
        kind: 'telegram',
        workspaceId: tg.telegramBotId,
        serviceName: 'Telegram',
        title: handle || tg.botName || tg.telegramBotId,
        ownerId: tg.ownerTelegramUserId ?? '',
        listedMembers: listed
      })
    }
  }

  if (Array.isArray(bot.larkApps)) {
    for (const item of bot.larkApps) {
      const parsed = BotLarkAppSchema.safeParse(item)
      if (!parsed.success) {
        continue
      }
      const app = parsed.data
      const serviceName = larkServiceLabel(app.region)
      const listed = allMembers
        .filter((m) => botMemberSource(m) === 'lark' && m.workspaceId === app.appId)
        .map((m) => mapMemberEntry(m, 'lark', app.appId))
      result.push({
        key: `lark:${app.appId}`,
        kind: 'lark',
        workspaceId: app.appId,
        serviceName,
        title: app.tenantName || app.botName || serviceName,
        ownerId: app.ownerOpenId ?? '',
        listedMembers: listed
      })
    }
  }

  return result
}

export function canFindChatAppPeople(capabilities: readonly string[]): boolean {
  return capabilities.includes(BOTS_CHAT_APP_PEOPLE_RUNTIME_CAPABILITY)
}

export function parseTelegramPeopleReply(raw: unknown): ChatAppPeoplePage | null {
  const parsed = telegramPeopleReplySchema.safeParse(raw)
  return parsed.success ? mapFoundPage(telegramPeopleFound(parsed.data)) : null
}

export function parseDiscordPeopleReply(guildId: string, raw: unknown): ChatAppPeoplePage | null {
  const parsed = ConnectorDiscordPeopleResponse.safeParse(raw)
  return parsed.success ? mapFoundPage(discordPeopleFound(guildId, parsed.data)) : null
}

export function parseDiscordOwnerIdsFromState(raw: unknown): string[] {
  const parsed = ConnectorDiscordState.safeParse(raw)
  if (!parsed.success) {
    return []
  }
  const ownerIds = new Set<string>()
  for (const account of parsed.data.accounts) {
    if (account.userId) {
      ownerIds.add(account.userId)
    }
  }
  return Array.from(ownerIds)
}

export function parseLarkPeopleReply(raw: unknown): ChatAppPeoplePage | null {
  const parsed = larkPeopleReplySchema.safeParse(raw)
  return parsed.success ? mapFoundPage(larkPeopleFound(parsed.data)) : null
}

export function filterSelectableChatAppCandidates(
  candidates: readonly ChatAppPersonCandidate[],
  listedMembers: readonly ChatAppMemberEntry[],
  ownerIds: readonly string[]
): ChatAppPersonCandidate[] {
  const existing = new Set(listedMembers.map((member) => member.id))
  const owners = new Set(ownerIds.filter((id) => id.length > 0))
  return candidates.filter((candidate) => !existing.has(candidate.id) && !owners.has(candidate.id))
}

export function addChatAppMemberPatch(
  rawMembers: unknown,
  candidate: ChatAppPersonCandidate,
  source: ChatAppKind,
  workspaceId: string
): RawBotMemberRecord[] {
  const current = parseBotMembers(rawMembers)
  if (
    current.some(
      (member) =>
        member.id === candidate.id &&
        botMemberSource(member) === source &&
        member.workspaceId === workspaceId
    )
  ) {
    return current
  }
  const found: BotPersonFound = {
    id: candidate.id,
    name: candidate.name,
    ...(candidate.handle ? { handle: candidate.handle } : {}),
    ...(candidate.avatarUrl ? { avatarUrl: candidate.avatarUrl } : {}),
    ...(candidate.kind === 'app' ? { app: true as const } : {}),
    ...(candidate.kind === 'role' ? { role: true as const } : {}),
    ...(candidate.kind === 'group' ? { group: true as const } : {})
  }
  return [...current, foundAsMember(found, { source, workspaceId })]
}

export function removeChatAppMemberPatch(
  rawMembers: unknown,
  memberId: string,
  source: ChatAppKind,
  workspaceId: string
): RawBotMemberRecord[] {
  const current = parseBotMembers(rawMembers)
  return withoutBotMember(current, { id: memberId, source, workspaceId })
}
