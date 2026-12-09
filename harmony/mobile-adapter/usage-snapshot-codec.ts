import * as z from 'zod'
import {
  AccountIdSchema,
  AccountProviderRateLimitsSchema,
  AccountsSnapshotSchema,
  TimestampSchema,
  decodeAccountsSnapshot,
  type AccountsSnapshot
} from '../../mobile/src/accounts/accounts-snapshot'
import { hasRenderableUsage } from '../../mobile/src/accounts/usage/usage-selectors'
import { translate } from '../../mobile/src/i18n/mobile-i18n'
import { formatHomeAgentTime } from '../../mobile/src/stats/home-stats-total'
import {
  applyAccountUsageUpdates,
  readAccountsRosterRevision
} from '../../src/shared/agent-usage/rate-limits/rate-limit-usage-updates'

export type UsageSnapshotParseResult = {
  ok: boolean
  snapshot: object | null
  rosterRevision: number
}

export type UsageStreamEventResult = {
  kind: 'ignore' | 'snapshot' | 'invalid' | 'error'
  snapshot: object | null
  rosterRevision: number
}

export type HomeStatsRowView = {
  totalAgentsSpawned: number
  totalPRsCreated: number
  totalAgentTimeMs: number
  hasData: boolean
}

export type HomeStatsSummaryView = {
  totalAgentsSpawned: number
  totalPRsCreated: number
  totalAgentTimeMs: number
  agentsSpawnedText: string
  agentTimeText: string
  prsCreatedText: string
}

const AccountUsageDeltaSchema = z.object({
  rosterRevision: TimestampSchema,
  updates: z.array(
    z
      .object({
        provider: z.enum(['claude', 'codex']),
        accountId: AccountIdSchema.nullable(),
        rateLimits: AccountProviderRateLimitsSchema,
        isFetching: z.boolean()
      })
      .refine((update) => update.provider === update.rateLimits.provider)
  )
})

const HomeStatsWireSchema = z
  .object({
    totalAgentsSpawned: z.number().finite().optional(),
    totalPRsCreated: z.number().finite().optional(),
    totalAgentTimeMs: z.number().finite().optional()
  })
  .passthrough()

const decodedSnapshots = new WeakMap<object, AccountsSnapshot>()

function rememberSnapshot(snapshot: AccountsSnapshot): object {
  decodedSnapshots.set(snapshot, snapshot)
  return snapshot
}

export function resolveDecodedAccountsSnapshot(value: object | null): AccountsSnapshot | null {
  if (!value) {
    return null
  }
  const cached = decodedSnapshots.get(value)
  if (cached) {
    return cached
  }
  const parsed = AccountsSnapshotSchema.safeParse(value)
  if (!parsed.success) {
    return null
  }
  decodedSnapshots.set(value, parsed.data)
  return parsed.data
}

function readReplySnapshotCandidate(raw: object): unknown {
  if ('snapshot' in raw) {
    return raw.snapshot
  }
  return raw
}

export function parseAccountsSnapshotFromReply(raw: object): UsageSnapshotParseResult {
  const candidate = readReplySnapshotCandidate(raw)
  try {
    const snapshot = decodeAccountsSnapshot(candidate)
    const rev = readAccountsRosterRevision(raw)
    return {
      ok: true,
      snapshot: rememberSnapshot(snapshot),
      rosterRevision: typeof rev === 'number' ? rev : -1
    }
  } catch {
    return { ok: false, snapshot: null, rosterRevision: -1 }
  }
}

export function applyAccountsUsageStreamEvent(
  currentSnapshot: object | null,
  currentRosterRevision: number,
  event: object
): UsageStreamEventResult {
  if (!('type' in event) || typeof event.type !== 'string') {
    return { kind: 'ignore', snapshot: currentSnapshot, rosterRevision: currentRosterRevision }
  }
  if (event.type === 'error') {
    return { kind: 'error', snapshot: null, rosterRevision: -1 }
  }
  if (event.type === 'usageDelta') {
    const base = resolveDecodedAccountsSnapshot(currentSnapshot)
    const delta = AccountUsageDeltaSchema.safeParse(event)
    if (
      !base ||
      !delta.success ||
      currentRosterRevision < 0 ||
      delta.data.rosterRevision !== currentRosterRevision
    ) {
      return { kind: 'invalid', snapshot: null, rosterRevision: -1 }
    }
    const next: AccountsSnapshot = {
      ...base,
      rateLimits: applyAccountUsageUpdates(base.rateLimits, delta.data.updates)
    }
    return {
      kind: 'snapshot',
      snapshot: rememberSnapshot(next),
      rosterRevision: currentRosterRevision
    }
  }
  if (event.type !== 'ready' && event.type !== 'snapshot') {
    return { kind: 'ignore', snapshot: currentSnapshot, rosterRevision: currentRosterRevision }
  }
  const parsed = parseAccountsSnapshotFromReply(event)
  if (!parsed.ok) {
    return { kind: 'invalid', snapshot: null, rosterRevision: -1 }
  }
  return { kind: 'snapshot', snapshot: parsed.snapshot, rosterRevision: parsed.rosterRevision }
}

export function displayedUsageProvidersForRefresh(snapshot: object | null): string[] {
  const snap = resolveDecodedAccountsSnapshot(snapshot)
  if (!snap) {
    return []
  }
  return (['claude', 'codex'] as const).filter((provider) => hasRenderableUsage(snap, provider))
}

export function parseHomeStatsRow(raw: object): HomeStatsRowView {
  const parsed = HomeStatsWireSchema.safeParse(raw)
  if (!parsed.success) {
    return { totalAgentsSpawned: 0, totalPRsCreated: 0, totalAgentTimeMs: 0, hasData: false }
  }
  const agents = parsed.data.totalAgentsSpawned
  const prs = parsed.data.totalPRsCreated
  const time = parsed.data.totalAgentTimeMs
  const hasData = agents !== undefined || prs !== undefined || time !== undefined
  return {
    totalAgentsSpawned: agents ?? 0,
    totalPRsCreated: prs ?? 0,
    totalAgentTimeMs: time ?? 0,
    hasData
  }
}

export function aggregateHomeStats(rows: HomeStatsRowView[]): HomeStatsSummaryView | null {
  let totalAgentsSpawned = 0
  let totalPRsCreated = 0
  let totalAgentTimeMs = 0
  let answered = false
  for (const row of rows) {
    if (!row || !row.hasData) {
      continue
    }
    totalAgentsSpawned += row.totalAgentsSpawned
    totalPRsCreated += row.totalPRsCreated
    totalAgentTimeMs += row.totalAgentTimeMs
    answered = true
  }
  if (!answered) {
    return null
  }
  return {
    totalAgentsSpawned,
    totalPRsCreated,
    totalAgentTimeMs,
    agentsSpawnedText: totalAgentsSpawned.toLocaleString(),
    agentTimeText: formatHomeAgentTime(totalAgentTimeMs, translate),
    prsCreatedText: totalPRsCreated.toLocaleString()
  }
}
