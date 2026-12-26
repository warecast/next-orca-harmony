import { formatTimeAgo } from '../../mobile/src/worktree/agent-lineage/agent-row-display'
import { translate } from '../../mobile/src/i18n/mobile-i18n'

export function botChatsFromReply(raw: unknown) {
  const now = Date.now()
  if (!raw || typeof raw !== 'object') {
    return []
  }
  const obj = raw as Record<string, unknown>
  const chats = Array.isArray(obj.chats) ? obj.chats : []
  return chats
    .filter((chat): chat is Record<string, unknown> => !!chat && typeof chat === 'object')
    .map((chat) => {
      const id = typeof chat.id === 'string' ? chat.id : ''
      const title = typeof chat.title === 'string' ? chat.title : ''
      const rawLastActivityAt = typeof chat.lastActivityAt === 'number' ? chat.lastActivityAt : 0
      const createdAt = typeof chat.createdAt === 'number' ? chat.createdAt : 0
      // Keep the chat start time when no worker record has updated lastActivityAt (#84017).
      const lastActivityAt = rawLastActivityAt > 0 ? rawLastActivityAt : createdAt
      const home = chat.home === true
      return {
        id,
        title: title || (home ? translate('bots.chat.home', 'Home Chat') : id),
        lastActivityAt,
        age: lastActivityAt > 0 ? formatTimeAgo(lastActivityAt, now, translate) : '',
        lastAsked: typeof chat.lastAsked === 'string' ? chat.lastAsked : '',
        lastSaid: typeof chat.lastSaid === 'string' ? chat.lastSaid : '',
        home,
        closed: chat.closed === true
      }
    })
    .filter((chat) => !!chat.id)
}
