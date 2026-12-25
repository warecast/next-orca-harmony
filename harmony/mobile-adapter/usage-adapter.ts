import type { ProviderRateLimits } from '../../mobile/src/accounts/accounts-snapshot'
import {
  getUsageBarState,
  getWindowResetLabel
} from '../../mobile/src/accounts/usage/usage-selectors'
import { resolveUsageWindowRows } from '../../mobile/src/accounts/usage/usage-window-rows'
import { selectHomeUsageSections } from '../../mobile/src/home/tabs/home-usage-cards'
import { translate } from '../../mobile/src/i18n/mobile-i18n'
import { formatTimeAgo } from '../../mobile/src/worktree/agent-lineage/agent-row-display'
import { getManagedAccountPrimaryLabel } from '../../src/shared/agent-accounts/managed-account-display-names'
import { formatCurrencyAmount } from '../../src/shared/agent-usage/display/currency-format'
import { formatPrepaidBalanceEntry } from '../../src/shared/agent-usage/display/prepaid-balance-format'
import { usageAfterReset } from '../../src/shared/agent-usage/display/usage-after-reset'
import {
  clampUsedPercent,
  getDisplayedUsagePercentage,
  type UsagePercentageDisplay
} from '../../src/shared/agent-usage/display/usage-percentage-display'
import { getProviderDisplayName } from '../../src/shared/agent-usage/display/usage-provider-windows'
import { formatRateLimitUserFacingError } from '../../src/shared/agent-usage/status-copy/rate-limit-user-facing-error'
import {
  getProviderUsageErrorMessage,
  getProviderUsageStatusLabel,
  type UsageStatusCopySource
} from '../../src/shared/agent-usage/status-copy/usage-error-copy'
import { resolveDecodedAccountsSnapshot } from './usage-snapshot-codec'

export {
  aggregateHomeStats,
  applyAccountsUsageStreamEvent,
  displayedUsageProvidersForRefresh,
  parseAccountsSnapshotFromReply,
  parseHomeStatsRow,
  type HomeStatsRowView,
  type HomeStatsSummaryView,
  type UsageSnapshotParseResult,
  type UsageStreamEventResult
} from './usage-snapshot-codec'

export type UsageDisplayMode = UsagePercentageDisplay
export type UsageMeterTone = 'green' | 'amber' | 'red' | 'muted'

export type UsageWindowView = {
  key: string
  label: string
  wide: boolean
  usedPercent: number
  shownPercent: number
  valueLabel: string
  tone: UsageMeterTone
  loading: boolean
  unavailable: boolean
  resetLabel: string
}

export type UsageBalanceRowView = {
  currencyCode: string
  label: string
  totalText: string
  breakdownText: string
}

export type UsageCardView = {
  key: string
  provider: string
  accountId: string
  title: string
  subtitle: string
  managedProvider: boolean
  active: boolean
  fetching: boolean
  metered: boolean
  windows: UsageWindowView[]
  balances: UsageBalanceRowView[]
  balanceNotice: string
  balanceWarning: boolean
  statusLabel: string
  statusMessage: string
}

export type UsageSectionView = {
  id: string
  title: string
  updatedLabel: string
  cards: UsageCardView[]
}

function formatUpdatedLabel(updatedAt: number | null, now: number): string {
  if (updatedAt == null || updatedAt <= 0) {
    return ''
  }
  return now - updatedAt < 60_000
    ? translate('home.usage.updatedJustNow', 'Updated just now')
    : translate('home.usage.updatedAgo', 'Updated {{time}} ago', {
        time: formatTimeAgo(updatedAt, now, translate)
      })
}

function readStatusCopySource(limits: ProviderRateLimits): UsageStatusCopySource {
  const metadata: unknown = limits.usageMetadata
  if (typeof metadata !== 'object' || metadata === null) {
    return { provider: limits.provider, error: limits.error }
  }
  const failureKind =
    'failureKind' in metadata && typeof metadata.failureKind === 'string'
      ? metadata.failureKind
      : undefined
  const credentialSource =
    'credentialSource' in metadata && typeof metadata.credentialSource === 'string'
      ? metadata.credentialSource
      : undefined
  return {
    provider: limits.provider,
    error: limits.error,
    usageMetadata: { failureKind, credentialSource }
  }
}

function resolveMeterTone(usedPercent: number | null, unavailable: boolean): UsageMeterTone {
  if (unavailable || usedPercent == null) {
    return 'muted'
  }
  const used = clampUsedPercent(usedPercent)
  if (used >= 80) {
    return 'red'
  }
  if (used >= 60) {
    return 'amber'
  }
  return 'green'
}

function formatBarValue(shown: number | null, display: UsageDisplayMode): string {
  if (shown == null) {
    return '—'
  }
  return display === 'remaining'
    ? translate('accounts.usage.percentLeft', '{{value}}% left', { value: shown })
    : `${shown}%`
}

function projectPrepaidBalance(limits: ProviderRateLimits | null, hasWindows: boolean) {
  const balances: UsageBalanceRowView[] = []
  let balanceNotice = ''
  let balanceWarning = false
  const prepaid = !hasWindows ? limits?.prepaidBalance : undefined
  if (!prepaid) {
    return { balances, balanceNotice, balanceWarning }
  }
  if (prepaid.entries.length === 0) {
    balanceNotice = prepaid.available
      ? translate('accounts.usage.noBalanceReported', 'No balance reported')
      : translate('accounts.usage.insufficientBalance', 'Insufficient balance for API calls')
    balanceWarning = !prepaid.available
    return { balances, balanceNotice, balanceWarning }
  }
  for (const entry of prepaid.entries) {
    balances.push({
      currencyCode: entry.currencyCode,
      label:
        prepaid.entries.length > 1
          ? translate('accounts.usage.currencyBalance', 'Balance ({{currency}})', {
              currency: entry.currencyCode
            })
          : translate('accounts.usage.balance', 'Balance'),
      totalText: formatPrepaidBalanceEntry(entry),
      breakdownText: translate(
        'accounts.usage.balanceBreakdown',
        'Topped up {{toppedUp}} · Granted {{granted}}',
        {
          toppedUp: formatCurrencyAmount(entry.toppedUp, entry.currencyCode),
          granted: formatCurrencyAmount(entry.granted, entry.currencyCode)
        }
      )
    })
  }
  if (!prepaid.available) {
    balanceNotice = translate(
      'accounts.usage.insufficientBalance',
      'Insufficient balance for API calls'
    )
    balanceWarning = true
  }
  return { balances, balanceNotice, balanceWarning }
}

function projectStatusNote(
  limits: ProviderRateLimits | null,
  metered: boolean,
  managedProvider: boolean
) {
  if (!limits?.error || (!metered && managedProvider)) {
    return { statusLabel: '', statusMessage: '' }
  }
  if (limits.status === 'unavailable') {
    return {
      statusLabel: '',
      statusMessage: formatRateLimitUserFacingError(limits.error, translate)
    }
  }
  const source = readStatusCopySource(limits)
  const statusLabel = getProviderUsageStatusLabel(source, translate)
  const msg = getProviderUsageErrorMessage(source, translate)
  return { statusLabel, statusMessage: msg !== statusLabel ? msg : '' }
}

export function projectHomeUsageSections(
  snapshot: object,
  now: number,
  displayMode: UsageDisplayMode
): UsageSectionView[] {
  const snap = resolveDecodedAccountsSnapshot(snapshot)
  if (!snap) {
    return []
  }
  const sections = selectHomeUsageSections(snap)
  return sections.map((section) => {
    const sectionTitle =
      section.id === 'other'
        ? sections.length === 1
          ? translate('home.tabs.agents', 'Agents')
          : translate('accounts.screen.otherAgents', 'Other agents')
        : getProviderDisplayName(section.id)

    const cards: UsageCardView[] = section.cards.map((card) => {
      const title = !card.managedProvider
        ? getProviderDisplayName(card.provider)
        : card.email == null
          ? translate('accounts.screen.default', 'System default')
          : getManagedAccountPrimaryLabel({ email: card.email, displayName: card.displayName })

      const subtitle = !card.managedProvider
        ? formatUpdatedLabel(card.updatedAt, now)
        : card.email == null
          ? translate('accounts.screen.agentLogin', "Use the agent's own login")
          : title === card.email
            ? (card.subtitle ?? '')
            : [card.email, card.subtitle].filter(Boolean).join(' · ')

      const displayedLimits = card.limits ? usageAfterReset(card.limits, now) : null
      const rawWindows = card.metered
        ? resolveUsageWindowRows(displayedLimits, translate, {
            showEmptyWindows: card.managedProvider
          })
        : []

      const windows: UsageWindowView[] = rawWindows.map((windowRow) => {
        const bar = getUsageBarState(displayedLimits, windowRow.window, card.fetching)
        const shown =
          bar.usedPercent == null ? null : getDisplayedUsagePercentage(bar.usedPercent, displayMode)
        const tone = resolveMeterTone(bar.usedPercent, bar.unavailable)
        return {
          key: windowRow.key,
          label: windowRow.label,
          wide: windowRow.wide,
          usedPercent: bar.usedPercent == null ? -1 : clampUsedPercent(bar.usedPercent),
          shownPercent: bar.unavailable || shown == null ? -1 : shown,
          valueLabel: formatBarValue(bar.unavailable ? null : shown, displayMode),
          tone,
          loading: bar.loading,
          unavailable: bar.unavailable,
          resetLabel: getWindowResetLabel(windowRow.window, now) ?? ''
        }
      })

      const balance = projectPrepaidBalance(card.limits, windows.length > 0)
      const note = projectStatusNote(card.limits, card.metered, card.managedProvider)

      return {
        key: card.key,
        provider: card.provider,
        accountId: card.accountId ?? '',
        title,
        subtitle,
        managedProvider: card.managedProvider,
        active: card.active,
        fetching: card.fetching,
        metered: card.metered,
        windows,
        balances: balance.balances,
        balanceNotice: balance.balanceNotice,
        balanceWarning: balance.balanceWarning,
        statusLabel: note.statusLabel,
        statusMessage: note.statusMessage
      }
    })

    return {
      id: section.id,
      title: sectionTitle,
      updatedLabel: formatUpdatedLabel(section.updatedAt, now),
      cards
    }
  })
}
