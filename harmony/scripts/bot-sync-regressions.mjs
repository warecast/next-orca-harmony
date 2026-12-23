import assert from 'node:assert/strict'
import {
  BOT_RUNTIME_CAPABILITIES,
  BOTS_CHAT_APP_PEOPLE_RUNTIME_CAPABILITY
} from '../../src/shared/bot-runtime-capabilities.ts'
import {
  addChatAppMemberPatch,
  canFindChatAppPeople,
  chatAppConnectorsFromBot,
  filterSelectableChatAppCandidates,
  parseDiscordOwnerIdsFromState,
  parseDiscordPeopleReply,
  parseLarkPeopleReply,
  parseTelegramPeopleReply,
  removeChatAppMemberPatch
} from '../mobile-adapter/bot-chat-app-people.ts'
import { buildCrossHostBotMentionCandidates } from '../mobile-adapter/bot-cross-host-mentions.ts'

// Host capability guard (#48): exported for client gating, never advertised by this repo's host.
assert.equal(BOTS_CHAT_APP_PEOPLE_RUNTIME_CAPABILITY, 'bots.chat-app-people.v1')
assert.equal(BOT_RUNTIME_CAPABILITIES.includes(BOTS_CHAT_APP_PEOPLE_RUNTIME_CAPABILITY), false)
assert.equal(canFindChatAppPeople([]), false)
assert.equal(canFindChatAppPeople([BOTS_CHAT_APP_PEOPLE_RUNTIME_CAPABILITY]), true)

// #77943 connector extraction & per-workspace member isolation
const guildId = '123456789012345678'
const roleId = '&223456789012345678'
const everyoneId = `&${guildId}`
const bot = {
  discordServers: [{ guildId, guildName: 'Ops Server' }],
  telegramBots: [
    {
      telegramBotId: '987654321',
      botUsername: 'orca_helper_bot',
      ownerTelegramUserId: '111222'
    }
  ],
  larkApps: [
    {
      appId: 'cli_abc123',
      region: 'feishu',
      tenantName: 'Acme CN',
      ownerOpenId: 'ou_owner'
    }
  ],
  members: [
    { id: 'u-slack', name: 'Slack User', source: 'slack', workspaceId: 'T1' },
    { id: '333444555666777888', name: 'Alice', source: 'discord', workspaceId: guildId },
    { id: '111222', name: 'Owner', source: 'telegram', workspaceId: '987654321' },
    { id: 'ou_bob', name: 'Bob', source: 'lark', workspaceId: 'cli_abc123' }
  ]
}
const connectors = chatAppConnectorsFromBot(bot)
assert.equal(connectors.length, 3)
assert.equal(connectors[0].kind, 'discord')
assert.equal(connectors[0].listedMembers.length, 1)
assert.equal(connectors[1].title, '@orca_helper_bot')
assert.equal(connectors[2].serviceName, 'Feishu')

const tgPage = parseTelegramPeopleReply({
  people: [
    { userId: '111222', name: 'Owner', username: 'owner' },
    { userId: '555666', name: 'Charlie', username: '@charlie' }
  ]
})
assert.ok(tgPage)
assert.equal(tgPage.members[1].handle, '@charlie')
const tgSelectable = filterSelectableChatAppCandidates(
  tgPage.members,
  connectors[1].listedMembers,
  [connectors[1].ownerId]
)
assert.deepEqual(
  tgSelectable.map((p) => p.id),
  ['555666']
)

const dcPage = parseDiscordPeopleReply(guildId, {
  roles: [
    { id: everyoneId, name: '@everyone', color: 0, position: 0 },
    { id: roleId, name: 'Engineers', color: 0x3366ff, position: 5 }
  ],
  people: [{ id: '444555666777888999', name: 'Dana', handle: '@dana', lastSeenAt: 1700000000000 }],
  complete: true
})
assert.ok(dcPage)
assert.deepEqual(
  dcPage.members.map((m) => m.id),
  [roleId, '444555666777888999']
)
assert.equal(dcPage.members[0].kind, 'role')

const dcOwners = parseDiscordOwnerIdsFromState({
  allowed: true,
  canInstall: true,
  accounts: [{ userId: '999888777666555444', username: 'owner', displayName: 'Owner' }],
  defaultBotId: null,
  guilds: []
})
assert.deepEqual(dcOwners, ['999888777666555444'])

const larkPage = parseLarkPeopleReply({
  groups: [{ chatId: 'oc_1', name: 'Eng' }],
  people: [{ openId: 'ou_app', name: 'CI Bot', app: true }],
  complete: true
})
assert.ok(larkPage)
assert.equal(larkPage.members[0].kind, 'group')
assert.equal(larkPage.members[1].kind, 'app')

const added = addChatAppMemberPatch(bot.members, tgSelectable[0], 'telegram', '987654321')
assert.equal(added.length, 5)
const addedAgain = addChatAppMemberPatch(added, tgSelectable[0], 'telegram', '987654321')
assert.equal(addedAgain.length, 5)
const removed = removeChatAppMemberPatch(added, '555666', 'telegram', '987654321')
assert.equal(removed.length, 4)
assert.equal(
  removed.some((m) => m.id === 'u-slack' && m.workspaceId === 'T1'),
  true
)

// #77401 cross-host @ bot mentions
const mentions = buildCrossHostBotMentionCandidates(
  'host-a',
  [
    { botId: 'self', botName: 'Self', hostId: 'host-a', hostName: 'Mac A' },
    { botId: 'local-1', botName: 'Ops [v2]', hostId: 'host-a', hostName: 'Mac A' },
    {
      botId: 'remote-1',
      botName: 'Deployer',
      hostId: 'host-b',
      hostName: 'Linux B',
      installationId: 'inst-b'
    },
    {
      botId: 'remote-no-inst',
      botName: 'Unroutable',
      hostId: 'host-c',
      hostName: 'NoInst C'
    },
    {
      botId: 'remote-offline',
      botName: 'Offline',
      hostId: 'host-d',
      hostName: 'Off D',
      installationId: 'inst-d',
      offline: true
    },
    {
      botId: 'remote-1',
      botName: 'Deployer',
      hostId: 'host-b',
      hostName: 'Linux B',
      installationId: 'inst-b'
    }
  ],
  'self'
)
assert.equal(mentions.length, 2)
assert.equal(mentions[0].isRemote, false)
assert.equal(mentions[0].token, '[Bot: Ops \\[v2\\]](bot:local-1)')
assert.equal(mentions[1].isRemote, true)
assert.equal(mentions[1].label, '@Deployer (Linux B)')
assert.equal(mentions[1].token, '[Bot: Deployer](bot:remote-1@client:inst-b)')

console.log('bot-sync regressions OK')
