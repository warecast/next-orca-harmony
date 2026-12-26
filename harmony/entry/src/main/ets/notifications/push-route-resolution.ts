export type PushHostCandidate = {
  readonly id: string
  readonly publicKeyB64: string
  readonly relayHostId?: string
}

const APP_LINK_PREFIXES: readonly string[] = [
  'orca://',
  'https://orca.dev/',
  'https://podpilot.cn/'
]
const APP_LINK_BARE_ORIGINS: readonly string[] = ['https://orca.dev', 'https://podpilot.cn']

export function stripSupportedAppLinkPrefix(uri: string): string | null {
  const trimmed = uri.trim()
  if (!trimmed) {
    return null
  }
  const lower = trimmed.toLowerCase()
  for (let i = 0; i < APP_LINK_PREFIXES.length; i += 1) {
    const prefix = APP_LINK_PREFIXES[i]
    if (lower.startsWith(prefix)) {
      return trimmed.slice(prefix.length)
    }
  }
  for (let i = 0; i < APP_LINK_BARE_ORIGINS.length; i += 1) {
    const origin = APP_LINK_BARE_ORIGINS[i]
    if (lower === origin) {
      return ''
    }
    if (lower.startsWith(`${origin}?`)) {
      return trimmed.slice(origin.length)
    }
  }
  return null
}

export function resolveNotificationHostId(
  hosts: readonly PushHostCandidate[],
  hostId: string,
  hostFingerprint: string,
  deriveFingerprint: (publicKeyB64: string) => string
): string {
  const cleanId = hostId.trim()
  if (cleanId.length > 0) {
    for (let i = 0; i < hosts.length; i += 1) {
      if (hosts[i].id === cleanId) {
        return hosts[i].id
      }
    }
  }
  const cleanFp = hostFingerprint.trim()
  if (!cleanFp) {
    return ''
  }
  for (let i = 0; i < hosts.length; i += 1) {
    const host = hosts[i]
    if (host.relayHostId && host.relayHostId.trim() === cleanFp) {
      return host.id
    }
    if (host.publicKeyB64 && deriveFingerprint(host.publicKeyB64) === cleanFp) {
      return host.id
    }
  }
  return ''
}

export function shouldFocusApprovalForPush(focusApproval: string, agentState: string): boolean {
  return focusApproval.trim() === '1' || agentState.trim().toLowerCase() === 'needs-input'
}
