import type { CloudDatabase as PushDatabase } from '@orca-cloud/cloud-database/cloud-database'

export type HmsQuotaScope = 'alert' | 'non-alert'

export type HmsQuotaCheckResult =
  | { allowed: true }
  | { allowed: false; reason: 'hms_daily_limit_exceeded' | 'hms_global_daily_limit_exceeded' }

export interface HmsDailyQuotaStore {
  reserveQuota(
    dayKey: string,
    tokenHash: string,
    scope: HmsQuotaScope,
    perDeviceLimit: number,
    globalLimit: number,
    nowMs: number
  ): Promise<HmsQuotaCheckResult>
  releaseQuota(dayKey: string, tokenHash: string, scope: HmsQuotaScope, nowMs: number): Promise<void>
}

const RETENTION_DAYS = 7

function globalScopeKey(scope: HmsQuotaScope): string {
  return scope === 'alert' ? 'global:hms' : 'global:hms-nonalert'
}

function deviceScopeKey(tokenHash: string, scope: HmsQuotaScope): string {
  return scope === 'alert' ? `device:${tokenHash}` : `nonalert-device:${tokenHash}`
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

  async reserveQuota(
    dayKey: string,
    tokenHash: string,
    scope: HmsQuotaScope,
    perDeviceLimit: number,
    globalLimit: number
  ): Promise<HmsQuotaCheckResult> {
    this.resetIfDayChanged(dayKey)
    const globKey = globalScopeKey(scope)
    const devKey = deviceScopeKey(tokenHash, scope)
    if (globalLimit > 0 && (this.counts.get(globKey) ?? 0) >= globalLimit) {
      return { allowed: false, reason: 'hms_global_daily_limit_exceeded' }
    }
    if (perDeviceLimit > 0 && (this.counts.get(devKey) ?? 0) >= perDeviceLimit) {
      return { allowed: false, reason: 'hms_daily_limit_exceeded' }
    }
    this.counts.set(devKey, (this.counts.get(devKey) ?? 0) + 1)
    this.counts.set(globKey, (this.counts.get(globKey) ?? 0) + 1)
    return { allowed: true }
  }

  async releaseQuota(dayKey: string, tokenHash: string, scope: HmsQuotaScope): Promise<void> {
    if (dayKey !== this.currentDay) {
      return
    }
    const globKey = globalScopeKey(scope)
    const devKey = deviceScopeKey(tokenHash, scope)
    const devCount = this.counts.get(devKey) ?? 0
    if (devCount > 0) this.counts.set(devKey, devCount - 1)
    const globCount = this.counts.get(globKey) ?? 0
    if (globCount > 0) this.counts.set(globKey, globCount - 1)
  }
}

export class DatabaseHmsDailyQuotaStore implements HmsDailyQuotaStore {
  private lastPrunedDay = ''

  constructor(private readonly database: PushDatabase) {}

  async reserveQuota(
    dayKey: string,
    tokenHash: string,
    scope: HmsQuotaScope,
    perDeviceLimit: number,
    globalLimit: number,
    nowMs: number
  ): Promise<HmsQuotaCheckResult> {
    if (perDeviceLimit <= 0 && globalLimit <= 0) {
      return { allowed: true }
    }
    const globKey = globalScopeKey(scope)
    const devKey = deviceScopeKey(tokenHash, scope)
    return await this.database.transaction<HmsQuotaCheckResult>(async (transaction) => {
      await transaction.lockQuotaScope(`orca-hms-quota:${dayKey}:${scope}`)
      const rows = await transaction.query(
        `SELECT scope_key, sent_count FROM hms_daily_quota
         WHERE day_key = ? AND (scope_key = ? OR scope_key = ?)`,
        [dayKey, devKey, globKey]
      )
      let deviceCount = 0
      let globalCount = 0
      for (const row of rows) {
        const key = String(row.scope_key)
        const count = Number(row.sent_count ?? 0)
        if (key === devKey) deviceCount = count
        else if (key === globKey) globalCount = count
      }
      if (globalLimit > 0 && globalCount >= globalLimit) {
        return { allowed: false, reason: 'hms_global_daily_limit_exceeded' }
      }
      if (perDeviceLimit > 0 && deviceCount >= perDeviceLimit) {
        return { allowed: false, reason: 'hms_daily_limit_exceeded' }
      }
      for (const scopeKey of [devKey, globKey]) {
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
      return { allowed: true }
    })
  }

  async releaseQuota(
    dayKey: string,
    tokenHash: string,
    scope: HmsQuotaScope,
    nowMs: number
  ): Promise<void> {
    const globKey = globalScopeKey(scope)
    const devKey = deviceScopeKey(tokenHash, scope)
    await this.database.transaction(async (transaction) => {
      await transaction.lockQuotaScope(`orca-hms-quota:${dayKey}:${scope}`)
      for (const scopeKey of [devKey, globKey]) {
        await transaction.query(
          `UPDATE hms_daily_quota
           SET sent_count = CASE WHEN sent_count > 0 THEN sent_count - 1 ELSE 0 END,
               updated_at = ?
           WHERE day_key = ? AND scope_key = ?`,
          [nowMs, dayKey, scopeKey]
        )
      }
    })
  }
}
