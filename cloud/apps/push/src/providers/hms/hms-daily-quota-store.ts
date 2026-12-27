import type { CloudDatabase as PushDatabase } from '@orca-cloud/cloud-database/cloud-database'

export type HmsQuotaCheckResult =
  | { allowed: true }
  | { allowed: false; reason: 'hms_daily_limit_exceeded' | 'hms_global_daily_limit_exceeded' }

export interface HmsDailyQuotaStore {
  checkQuota(
    dayKey: string,
    tokenHash: string,
    perDeviceLimit: number,
    globalLimit: number
  ): Promise<HmsQuotaCheckResult>
  recordSent(dayKey: string, tokenHash: string, nowMs: number): Promise<void>
}

const GLOBAL_SCOPE_KEY = 'global:hms'
const RETENTION_DAYS = 7

function deviceScopeKey(tokenHash: string): string {
  return `device:${tokenHash}`
}

function pruneCutoffDay(dayKey: string): string {
  const parsed = Date.parse(`${dayKey}T00:00:00Z`)
  if (!Number.isFinite(parsed)) return dayKey
  return new Date(parsed - RETENTION_DAYS * 24 * 60 * 60 * 1000).toISOString().slice(0, 10)
}

export class InMemoryHmsDailyQuotaStore implements HmsDailyQuotaStore {
  private currentDay = ''
  private readonly counts = new Map<string, number>()

  private resetIfDayChanged(dayKey: string): void {
    if (dayKey !== this.currentDay) {
      this.currentDay = dayKey
      this.counts.clear()
    }
  }

  async checkQuota(
    dayKey: string,
    tokenHash: string,
    perDeviceLimit: number,
    globalLimit: number
  ): Promise<HmsQuotaCheckResult> {
    this.resetIfDayChanged(dayKey)
    if (globalLimit > 0 && (this.counts.get(GLOBAL_SCOPE_KEY) ?? 0) >= globalLimit) {
      return { allowed: false, reason: 'hms_global_daily_limit_exceeded' }
    }
    if (perDeviceLimit > 0 && (this.counts.get(deviceScopeKey(tokenHash)) ?? 0) >= perDeviceLimit) {
      return { allowed: false, reason: 'hms_daily_limit_exceeded' }
    }
    return { allowed: true }
  }

  async recordSent(dayKey: string, tokenHash: string): Promise<void> {
    this.resetIfDayChanged(dayKey)
    const devKey = deviceScopeKey(tokenHash)
    this.counts.set(devKey, (this.counts.get(devKey) ?? 0) + 1)
    this.counts.set(GLOBAL_SCOPE_KEY, (this.counts.get(GLOBAL_SCOPE_KEY) ?? 0) + 1)
  }
}

export class DatabaseHmsDailyQuotaStore implements HmsDailyQuotaStore {
  private lastPrunedDay = ''

  constructor(private readonly database: PushDatabase) {}

  async checkQuota(
    dayKey: string,
    tokenHash: string,
    perDeviceLimit: number,
    globalLimit: number
  ): Promise<HmsQuotaCheckResult> {
    if (perDeviceLimit <= 0 && globalLimit <= 0) {
      return { allowed: true }
    }
    const devKey = deviceScopeKey(tokenHash)
    const rows = await this.database.query(
      `SELECT scope_key, sent_count FROM hms_daily_quota
       WHERE day_key = ? AND (scope_key = ? OR scope_key = ?)`,
      [dayKey, devKey, GLOBAL_SCOPE_KEY]
    )
    let deviceCount = 0
    let globalCount = 0
    for (const row of rows) {
      const scope = String(row.scope_key)
      const count = Number(row.sent_count ?? 0)
      if (scope === devKey) deviceCount = count
      else if (scope === GLOBAL_SCOPE_KEY) globalCount = count
    }
    if (globalLimit > 0 && globalCount >= globalLimit) {
      return { allowed: false, reason: 'hms_global_daily_limit_exceeded' }
    }
    if (perDeviceLimit > 0 && deviceCount >= perDeviceLimit) {
      return { allowed: false, reason: 'hms_daily_limit_exceeded' }
    }
    return { allowed: true }
  }

  async recordSent(dayKey: string, tokenHash: string, nowMs: number): Promise<void> {
    const devKey = deviceScopeKey(tokenHash)
    await this.database.transaction(async (transaction) => {
      for (const scopeKey of [devKey, GLOBAL_SCOPE_KEY]) {
        await transaction.query(
          `INSERT INTO hms_daily_quota(day_key, scope_key, sent_count, updated_at)
           VALUES (?, ?, 1, ?)
           ON CONFLICT(day_key, scope_key) DO UPDATE
           SET sent_count = hms_daily_quota.sent_count + 1, updated_at = excluded.updated_at`,
          [dayKey, scopeKey, nowMs]
        )
      }
      if (this.lastPrunedDay !== dayKey) {
        this.lastPrunedDay = dayKey
        await transaction.query('DELETE FROM hms_daily_quota WHERE day_key < ?', [
          pruneCutoffDay(dayKey)
        ])
      }
    })
  }
}
