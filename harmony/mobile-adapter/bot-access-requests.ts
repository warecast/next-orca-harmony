import { formatTimeAgo } from '../../mobile/src/worktree/agent-lineage/agent-row-display'
import { translate } from '../../mobile/src/i18n/mobile-i18n'
import { accessRequestPerson } from '../../src/shared/bots/bot-access-request'
import { CONNECTOR_SOURCE_NAMES } from '../../src/shared/connectors/external-conversation-link'
import { ConnectorAccessRequest } from '../../src/shared/connector-bot-access-contract'

export function botAccessRequestsFromReply(raw: unknown) {
  if (!raw || typeof raw !== 'object') {
    return []
  }
  const obj = raw as Record<string, unknown>
  const rows = Array.isArray(obj.value)
    ? obj.value
    : Array.isArray(obj.requests)
      ? obj.requests
      : []
  const now = Date.now()
  return rows.flatMap((entry) => {
    const parsed = ConnectorAccessRequest.safeParse(entry)
    if (!parsed.success) {
      return []
    }
    const req = parsed.data
    return [
      {
        requestId: req.requestId,
        botId: req.botId,
        botName:
          entry &&
          typeof entry === 'object' &&
          'botName' in entry &&
          typeof (entry as { botName?: unknown }).botName === 'string'
            ? (entry as { botName: string }).botName
            : '',
        source: CONNECTOR_SOURCE_NAMES[req.source] ?? req.source,
        person: accessRequestPerson(req),
        workspaceName: req.workspaceName ?? '',
        createdAt: req.createdAt,
        age: req.createdAt > 0 ? formatTimeAgo(req.createdAt, now, translate) : ''
      }
    ]
  })
}
