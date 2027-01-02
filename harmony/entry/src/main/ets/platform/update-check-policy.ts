export const PASSIVE_UPDATE_CHECK_INTERVAL_MS: number = 24 * 60 * 60 * 1000
export const PASSIVE_UPDATE_CHECK_DELAY_MS: number = 4000

export type PassiveUpdateStatus = 'update_available' | 'up_to_date' | 'unavailable'

export type PassiveUpdateResolution = {
  hasAvailableUpdate: boolean
  shouldRecordTimestamp: boolean
  shouldShowDialog: boolean
}

export function shouldRunPassiveUpdateCheck(
  lastCheckedAtMs: number,
  nowMs: number,
  intervalMs: number = PASSIVE_UPDATE_CHECK_INTERVAL_MS
): boolean {
  if (typeof nowMs !== 'number' || !Number.isFinite(nowMs) || nowMs <= 0) {
    return false
  }
  if (
    typeof lastCheckedAtMs !== 'number' ||
    !Number.isFinite(lastCheckedAtMs) ||
    lastCheckedAtMs <= 0
  ) {
    return true
  }
  // Re-check when clock jumped backwards so a skewed future timestamp self-heals.
  if (lastCheckedAtMs > nowMs) {
    return true
  }
  const effectiveInterval =
    typeof intervalMs === 'number' && Number.isFinite(intervalMs) && intervalMs > 0
      ? intervalMs
      : PASSIVE_UPDATE_CHECK_INTERVAL_MS
  return nowMs - lastCheckedAtMs >= effectiveInterval
}

export function resolvePassiveUpdateState(
  status: PassiveUpdateStatus,
  currentHasUpdate: boolean
): PassiveUpdateResolution {
  const existing = currentHasUpdate === true
  if (status === 'update_available') {
    return {
      hasAvailableUpdate: true,
      shouldRecordTimestamp: true,
      shouldShowDialog: false
    }
  }
  if (status === 'up_to_date') {
    return {
      hasAvailableUpdate: false,
      shouldRecordTimestamp: true,
      shouldShowDialog: false
    }
  }
  // Keep previous availability state on unavailable/error results so transient failures do not corrupt UI.
  return {
    hasAvailableUpdate: existing,
    shouldRecordTimestamp: true,
    shouldShowDialog: false
  }
}
