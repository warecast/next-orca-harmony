export const MOBILE_PUSH_SOURCES: readonly string[] = [
  'agent-task-complete',
  'terminal-bell',
  'plugin'
]

export const NOTIFICATION_COOLDOWN_MS = 5000
const MAX_RECENT_NOTIFICATION_KEYS = 50

export type MobilePushAgentState = 'needs-input' | 'finished'

export type MobilePushFilter = {
  onlyWhenDesktopAway?: boolean
  onlyWhenAgentNeedsInput?: boolean
  sound?: boolean
  badge?: boolean
  clearBadgeOnOpen?: boolean
}

export type NotificationDeliveryPreferences = {
  onlyWhenDesktopAway: boolean
  onlyWhenAgentNeedsInput: boolean
  sound: boolean
  suppressWhileViewing: boolean
}

export const DEFAULT_NOTIFICATION_DELIVERY: NotificationDeliveryPreferences = {
  onlyWhenDesktopAway: true,
  onlyWhenAgentNeedsInput: false,
  sound: true,
  suppressWhileViewing: true
}

export type AlertEventLike = {
  type: string
  source?: string
  agentState?: string
  desktopAllowed?: boolean
  desktopAway?: boolean
  notificationSeq?: number
  notificationEpoch?: string
  title?: string
  body?: string
}

export type MobilePushAlertContent = {
  source: string
  agentState: MobilePushAgentState | null
  notificationSeq: number
  notificationEpoch: string
  title: string
  body: string
}

export type PhoneAlertLike = {
  attentionKey?: string
  paneKey?: string
  source?: string
  agentState?: string
}

export type PushNotificationIdentity = {
  notificationId: string
  notificationEpoch: string
  notificationSeq: number
}

function sliceAtCodeUnitLimit(value: string, maxLength: number): string {
  if (value.length <= maxLength) {
    return value
  }
  let end = maxLength
  if (end > 0) {
    const code = value.charCodeAt(end - 1)
    // Avoid splitting a UTF-16 surrogate pair.
    if (code >= 0xd800 && code <= 0xdbff) {
      end -= 1
    }
  }
  return value.slice(0, end)
}

function clip(value: string, maxLength: number): string {
  const normalized = value.replace(/\s+/g, ' ').trim()
  return normalized.length <= maxLength
    ? normalized
    : `${sliceAtCodeUnitLimit(normalized, maxLength - 1)}…`
}

export function mapPushAgentState(
  source: string,
  state: string | undefined
): MobilePushAgentState | null | undefined {
  if (source !== 'agent-task-complete') {
    return null
  }
  if (state === 'blocked' || state === 'waiting' || state === 'needs-input') {
    return 'needs-input'
  }
  return state === undefined || state === 'done' || state === 'finished' ? 'finished' : undefined
}

export function isAgentNeedsInputAlert(
  source: string | undefined,
  agentState: string | undefined
): boolean {
  return source === 'agent-task-complete' && mapPushAgentState(source, agentState) === 'needs-input'
}

export function allowsMobilePushAlertKind(
  filter: MobilePushFilter,
  source: string | undefined,
  agentState: string | undefined
): boolean {
  return (
    !filter.onlyWhenAgentNeedsInput ||
    source !== 'agent-task-complete' ||
    isAgentNeedsInputAlert(source, agentState)
  )
}

export function allowsMobilePushDelivery(filter: MobilePushFilter, event: AlertEventLike): boolean {
  return (
    event.type === 'notification' &&
    event.desktopAllowed !== false &&
    (!filter.onlyWhenDesktopAway || event.desktopAway !== false) &&
    allowsMobilePushAlertKind(filter, event.source, event.agentState)
  )
}

export function mobilePushAlertContent(event: AlertEventLike): MobilePushAlertContent | null {
  let source = ''
  for (let i = 0; i < MOBILE_PUSH_SOURCES.length; i++) {
    if (MOBILE_PUSH_SOURCES[i] === event.source) {
      source = MOBILE_PUSH_SOURCES[i]
      break
    }
  }
  if (
    source.length === 0 ||
    event.notificationSeq === undefined ||
    event.notificationEpoch === undefined ||
    typeof event.title !== 'string' ||
    typeof event.body !== 'string'
  ) {
    return null
  }
  const agentState = mapPushAgentState(source, event.agentState)
  if (agentState === undefined) {
    return null
  }
  return {
    source,
    agentState,
    notificationSeq: event.notificationSeq,
    notificationEpoch: event.notificationEpoch,
    title: clip(event.title, 80),
    body: clip(event.body, 180)
  }
}

export function isNotificationCooldownActive(lastSentAt: number | undefined, now: number): boolean {
  return lastSentAt !== undefined && Math.abs(now - lastSentAt) < NOTIFICATION_COOLDOWN_MS
}

function pruneRecentNotifications(
  recentNotifications: Map<string, number>,
  now: number,
  limit: number = MAX_RECENT_NOTIFICATION_KEYS
): void {
  if (recentNotifications.size <= limit) {
    return
  }
  recentNotifications.forEach((ts: number, key: string) => {
    if (!isNotificationCooldownActive(ts, now)) {
      recentNotifications.delete(key)
    }
  })
  while (recentNotifications.size > limit) {
    const oldest = recentNotifications.keys().next()
    if (oldest.done) {
      break
    }
    recentNotifications.delete(oldest.value)
  }
}

function notificationSlotKey(scope: string, subject: string): string {
  return JSON.stringify([scope, subject])
}

/** A question may pass another pane's alert without extending the workspace's window. */
export function reservePhoneAlertCooldown(
  recent: Map<string, number>,
  workspaceKey: string,
  alert: PhoneAlertLike,
  now: number,
  limit: number = 2 * MAX_RECENT_NOTIFICATION_KEYS
): string[] | null {
  const needsInput = isAgentNeedsInputAlert(alert.source, alert.agentState)
  const paneKey =
    !alert.attentionKey && typeof alert.paneKey === 'string' && alert.paneKey.length > 0
      ? alert.paneKey
      : ''
  const key = paneKey.length > 0 ? notificationSlotKey(workspaceKey, paneKey) : ''
  const held = isNotificationCooldownActive(recent.get(workspaceKey), now)
  if (
    (held && !needsInput) ||
    (key.length > 0 && isNotificationCooldownActive(recent.get(key), now))
  ) {
    return null
  }
  const slots: string[] = held ? [] : [workspaceKey]
  if (key.length > 0) {
    slots.push(key)
  }
  for (let i = 0; i < slots.length; i++) {
    const slot = slots[i]
    recent.delete(slot)
    recent.set(slot, now)
  }
  pruneRecentNotifications(recent, now, limit)
  return slots
}

export function readPushNotificationIdentity(
  value: object | null | undefined
): PushNotificationIdentity | null {
  if (!value || typeof value !== 'object') {
    return null
  }
  // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: every field is runtime-validated below before returning.
  const item = value as PushNotificationIdentity
  if (
    typeof item.notificationId === 'string' &&
    item.notificationId.length > 0 &&
    item.notificationId.length <= 2048 &&
    typeof item.notificationEpoch === 'string' &&
    item.notificationEpoch.length > 0 &&
    item.notificationEpoch.length <= 128 &&
    Number.isSafeInteger(item.notificationSeq) &&
    item.notificationSeq >= 0
  ) {
    return {
      notificationId: item.notificationId,
      notificationEpoch: item.notificationEpoch,
      notificationSeq: item.notificationSeq
    }
  }
  return null
}
