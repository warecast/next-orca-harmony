import { strict as assert } from 'node:assert'
import { readFileSync } from 'node:fs'
import {
  isFeedContextLong,
  resolveFeedStripContextText
} from '../entry/src/main/ets/application/feed-context-text.ts'
import {
  botChatsCacheKey,
  selectInlineBotChats
} from '../entry/src/main/ets/application/bot-chat-tree.ts'

// Issue #36: background context preservation and deduplication
assert.equal(
  resolveFeedStripContextText('Approve running deploy script?', [
    'git push origin main --tags\npnpm deploy --prod'
  ]),
  'git push origin main --tags\npnpm deploy --prod'
)
assert.equal(
  resolveFeedStripContextText('Choose rollout target', [
    'Choose rollout target',
    'Background: staging tests passed after commit abc1234.'
  ]),
  'Background: staging tests passed after commit abc1234.'
)
assert.equal(
  resolveFeedStripContextText('Run unit tests and lint', ['Run   unit tests\nand lint']),
  ''
)
assert.equal(resolveFeedStripContextText('Run tests', [undefined, null, '   ']), '')
assert.equal(isFeedContextLong('short background'), false)
assert.equal(isFeedContextLong('a\nb\nc\nd\ne'), true)
assert.equal(isFeedContextLong('x'.repeat(141)), true)

// Issue #33: inline bot chat selection & ordering invariants
assert.equal(botChatsCacheKey('host-1', 'bot-9'), 'host-1:bot-9')

const mixedChats = [
  {
    id: 'c-old-open',
    title: 'Old Open',
    lastActivityAt: 100,
    age: '2h',
    lastAsked: '',
    lastSaid: 'hi',
    home: false,
    closed: false
  },
  {
    id: 'c-closed-top',
    title: 'Closed Top',
    lastActivityAt: 500,
    age: '1m',
    lastAsked: '',
    lastSaid: 'done',
    home: false,
    closed: true
  },
  {
    id: 'c-home',
    title: 'Home',
    lastActivityAt: 300,
    age: '10m',
    lastAsked: 'Approve?',
    lastSaid: '',
    home: true,
    closed: false
  },
  {
    id: 'c-new-open',
    title: 'New Open',
    lastActivityAt: 400,
    age: '5m',
    lastAsked: '',
    lastSaid: 'working',
    home: false,
    closed: false
  },
  {
    id: 'c-mid-open',
    title: 'Mid Open',
    lastActivityAt: 200,
    age: '1h',
    lastAsked: '',
    lastSaid: 'ok',
    home: false,
    closed: false
  }
]
const selectedOpen = selectInlineBotChats(mixedChats, 2)
assert.deepEqual(
  selectedOpen.visible.map((c) => c.id),
  ['c-new-open', 'c-home']
)
assert.equal(selectedOpen.hiddenCount, 3)
assert.equal(selectedOpen.hasClosedOnly, false)

const closedOnly = [
  {
    id: 'closed-1',
    title: 'A',
    lastActivityAt: 10,
    age: '2d',
    lastAsked: '',
    lastSaid: '',
    home: false,
    closed: true
  },
  {
    id: 'closed-2',
    title: 'B',
    lastActivityAt: 50,
    age: '1d',
    lastAsked: '',
    lastSaid: '',
    home: false,
    closed: true
  }
]
const selectedClosed = selectInlineBotChats(closedOnly, 5)
assert.deepEqual(
  selectedClosed.visible.map((c) => c.id),
  ['closed-2', 'closed-1']
)
assert.equal(selectedClosed.hiddenCount, 0)
assert.equal(selectedClosed.hasClosedOnly, true)

// Issue #73: explicit bot side chats must not be overwritten by openBotHomeChat
const sessionStoreSrc = readFileSync(
  new URL('../entry/src/main/ets/backends/orca/orca-session-store.ets', import.meta.url),
  'utf8'
)
assert.match(
  sessionStoreSrc,
  /if\s*\(\s*isDirectChatTarget\s*&&\s*hostAlreadyReady\s*&&\s*\(!row\.botId\s*\|\|\s*preserveBotSession\)\s*\)/
)
assert.match(
  sessionStoreSrc,
  /if\s*\(\s*!preserveBotSession\s*\|\|\s*!resolvedBotSession\s*\)\s*\{[\s\S]{0,300}openBotHomeChat\(/
)
const botsTabSrc = readFileSync(
  new URL('../entry/src/main/ets/features/home/BotsTabView.ets', import.meta.url),
  'utf8'
)
assert.match(botsTabSrc, /openCatalogRow\(threadRow,\s*Boolean\(chat\.id\)\)/)

console.log('Feed context and inline bot chats regressions passed')
