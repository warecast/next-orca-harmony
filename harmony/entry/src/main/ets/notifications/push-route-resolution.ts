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

export const HMS_COMPAT_TOKEN_PREFIX = 'hms:'

export function encodeHmsCompatToken(token: string): string {
  const trimmed = token.trim()
  if (!trimmed || trimmed.startsWith(HMS_COMPAT_TOKEN_PREFIX)) {
    return trimmed
  }
  return `${HMS_COMPAT_TOKEN_PREFIX}${trimmed}`
}

export function shouldFallbackToAndroidHmsRegistration(errorMessage: string): boolean {
  const lower = errorMessage.trim().toLowerCase()
  if (!lower) {
    return false
  }
  if (
    lower.includes('unknown method') ||
    lower.includes('not found') ||
    lower.includes('not_mobile')
  ) {
    return false
  }
  return (
    lower.includes('platform') ||
    lower.includes('invalid_enum') ||
    lower.includes('invalid_value') ||
    lower.includes('invalid option') ||
    lower.includes('invalid_params') ||
    lower.includes('invalid params') ||
    lower.includes('harmony')
  )
}

export type RemoteBackgroundDismiss = {
  readonly notifyId: number
  readonly hostFingerprint: string
  readonly notificationId: string
}

const MAX_HMS_NOTIFY_ID = 0x7fffffff

export function parseRemoteBackgroundDismissFields(
  kind: string,
  notifyIdRaw: string,
  hostFingerprint: string,
  notificationId: string
): RemoteBackgroundDismiss | null {
  if (kind.trim().toLowerCase() !== 'dismiss') {
    return null
  }
  const cleanId = notifyIdRaw.trim()
  if (!/^[1-9][0-9]*$/.test(cleanId)) {
    return null
  }
  const parsedId = Number(cleanId)
  if (!Number.isSafeInteger(parsedId) || parsedId < 1 || parsedId > MAX_HMS_NOTIFY_ID) {
    return null
  }
  return {
    notifyId: parsedId,
    hostFingerprint: hostFingerprint.trim(),
    notificationId: notificationId.trim()
  }
}

export function normalizePushTokenUpdate(
  currentToken: string,
  incomingToken: string
): string | null {
  const next = incomingToken.trim()
  if (!next || next === currentToken.trim()) {
    return null
  }
  return next
}
