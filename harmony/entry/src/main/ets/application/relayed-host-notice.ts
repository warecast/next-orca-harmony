export type RelayedHostUnavailableReason = 'stopped' | 'update-needed' | 'unavailable'

export type RelayedHostNoticeInput = {
  hostId: string
  label: string
  relay: string
  isWsl: boolean
  wslDistro: string
  stoppedOnDesktop: boolean
  unavailableOnDesktop: boolean
}

export type UnavailableRelayedHostNotice = {
  desktopHostId: string
  desktopHostName: string
  hostId: string
  label: string
  isWsl: boolean
  wslDistro: string
  reason: RelayedHostUnavailableReason
  hasCachedSnapshot: boolean
}

export function classifyRelayedHostUnavailableReason(
  server: RelayedHostNoticeInput
): RelayedHostUnavailableReason | null {
  if (server.stoppedOnDesktop) {
    return 'stopped'
  }
  if (server.relay === 'update-needed') {
    return 'update-needed'
  }
  if (server.relay !== 'ready' || server.unavailableOnDesktop) {
    return 'unavailable'
  }
  return null
}

function reasonPriority(reason: RelayedHostUnavailableReason): number {
  if (reason === 'stopped') {
    return 0
  }
  if (reason === 'update-needed') {
    return 1
  }
  return 2
}

export function relayedHostNoticeKey(desktopHostId: string, hostId: string): string {
  return `${desktopHostId}::${hostId}`
}

export function collectUnavailableRelayedHosts(
  desktopHosts: { id: string; name: string }[],
  connectedIds: string[],
  relayedHostsByHost: Map<string, RelayedHostNoticeInput[]>,
  cachedServerIdsByDesktop: Map<string, Set<string>>,
  hostFilter: string = '',
  dismissedKeys?: Set<string>
): UnavailableRelayedHostNotice[] {
  const notices: UnavailableRelayedHostNotice[] = []
  for (let i = 0; i < desktopHosts.length; i++) {
    const desktop = desktopHosts[i]
    if (hostFilter && desktop.id !== hostFilter) {
      continue
    }
    if (!connectedIds.includes(desktop.id)) {
      continue
    }
    const servers = relayedHostsByHost.get(desktop.id)
    if (!servers || servers.length === 0) {
      continue
    }
    const cachedIds = cachedServerIdsByDesktop.get(desktop.id)
    for (let j = 0; j < servers.length; j++) {
      const server = servers[j]
      const reason = classifyRelayedHostUnavailableReason(server)
      if (reason === null) {
        continue
      }
      if (dismissedKeys && dismissedKeys.has(relayedHostNoticeKey(desktop.id, server.hostId))) {
        continue
      }
      notices.push({
        desktopHostId: desktop.id,
        desktopHostName: desktop.name,
        hostId: server.hostId,
        label: server.label,
        isWsl: server.isWsl,
        wslDistro: server.wslDistro,
        reason,
        hasCachedSnapshot: cachedIds !== undefined && cachedIds.has(server.hostId)
      })
    }
  }
  notices.sort((a: UnavailableRelayedHostNotice, b: UnavailableRelayedHostNotice) => {
    const pDiff = reasonPriority(a.reason) - reasonPriority(b.reason)
    if (pDiff !== 0) {
      return pDiff
    }
    return a.label.localeCompare(b.label)
  })
  return notices
}
