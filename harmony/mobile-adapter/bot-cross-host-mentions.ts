import { botClientMentionToken, botMentionToken } from '../../src/shared/bots/bot-mention-context'

export type CrossHostBotEntry = {
  botId: string
  botName: string
  hostId: string
  hostName: string
  installationId?: string
  paused?: boolean
  offline?: boolean
}

export type CrossHostBotMentionCandidate = {
  botId: string
  botName: string
  hostId: string
  hostName: string
  isRemote: boolean
  token: string
  label: string
}

export function buildCrossHostBotMentionCandidates(
  currentHostId: string,
  entries: readonly CrossHostBotEntry[],
  selfBotId: string = ''
): CrossHostBotMentionCandidate[] {
  const seen = new Set<string>()
  const valid: CrossHostBotEntry[] = []

  for (const entry of entries) {
    const botId = entry.botId.trim()
    const botName = entry.botName.trim()
    const hostId = entry.hostId.trim()
    if (!botId || !botName || !hostId || entry.offline) {
      continue
    }
    const isRemote = Boolean(currentHostId && hostId !== currentHostId)
    const installationId = (entry.installationId ?? '').trim()
    // Remote mentions require the peer host's installationId; never emit an unroutable local id.
    if (isRemote && !installationId) {
      continue
    }
    if (!isRemote && selfBotId && botId === selfBotId) {
      continue
    }
    const key = `${hostId}\u0000${botId}`
    if (seen.has(key)) {
      continue
    }
    seen.add(key)
    valid.push({
      botId,
      botName,
      hostId,
      hostName: entry.hostName.trim(),
      installationId,
      paused: entry.paused === true,
      offline: false
    })
  }

  valid.sort((a, b) => {
    const aRemote = currentHostId && a.hostId !== currentHostId ? 1 : 0
    const bRemote = currentHostId && b.hostId !== currentHostId ? 1 : 0
    if (aRemote !== bRemote) {
      return aRemote - bRemote
    }
    const nameDiff = a.botName.localeCompare(b.botName)
    if (nameDiff !== 0) {
      return nameDiff
    }
    return a.hostName.localeCompare(b.hostName)
  })

  return valid.map((entry) => {
    const isRemote = Boolean(currentHostId && entry.hostId !== currentHostId)
    const token = isRemote
      ? botClientMentionToken({ id: entry.botId, name: entry.botName }, entry.installationId ?? '')
      : botMentionToken({ id: entry.botId, name: entry.botName })
    const hostSuffix = isRemote && entry.hostName ? ` (${entry.hostName})` : ''
    return {
      botId: entry.botId,
      botName: entry.botName,
      hostId: entry.hostId,
      hostName: entry.hostName,
      isRemote,
      token,
      label: `@${entry.botName}${hostSuffix}`
    }
  })
}
