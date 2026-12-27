export type HostDisconnectSnapshot = {
  id: string
  userDisconnected?: boolean
}

export function extractUserDisconnectedHostIds(hosts: readonly HostDisconnectSnapshot[]): string[] {
  const ids: string[] = []
  for (let i = 0; i < hosts.length; i++) {
    const host = hosts[i]
    if (host.id && host.userDisconnected === true) {
      ids.push(host.id)
    }
  }
  return ids
}

export function applyUserDisconnectedFlag<T extends HostDisconnectSnapshot>(
  hosts: T[],
  hostId: string,
  disconnected: boolean
): boolean {
  let changed = false
  for (let i = 0; i < hosts.length; i++) {
    const host = hosts[i]
    if (host.id !== hostId) {
      continue
    }
    const current = host.userDisconnected === true
    if (current === disconnected) {
      continue
    }
    host.userDisconnected = disconnected ? true : undefined
    changed = true
  }
  return changed
}

export function filterRemovedHostNoticeKeys(keys: string[], removedHostId: string): string[] {
  if (!removedHostId || keys.length === 0) {
    return keys.slice()
  }
  const prefix = `${removedHostId}::`
  return keys.filter((key: string) => !key.startsWith(prefix))
}
