export type GitActionAvailability = {
  canFetch: boolean
  canPull: boolean
  canFastForward: boolean
  canPush: boolean
  shouldPublish: boolean
  canStageAll: boolean
  canUnstageAll: boolean
}

export type GitHistoryIdCarrier = {
  id: string
}

export type UnifiedDiffLineKind = 'add' | 'del' | 'hunk' | 'context'

export function isFullGitObjectId(oid: string): boolean {
  const trimmed = oid.trim()
  return /^(?:[0-9a-fA-F]{40}|[0-9a-fA-F]{64})$/.test(trimmed)
}

const SAFE_GIT_REF_RE = /^[A-Za-z0-9][A-Za-z0-9/_.\-+]*$/

export function isSafeGitRef(ref: string): boolean {
  const trimmed = ref.trim()
  if (trimmed.length === 0 || trimmed.length > 256) {
    return false
  }
  if (
    trimmed.startsWith('-') ||
    trimmed.startsWith('/') ||
    trimmed.startsWith('.') ||
    trimmed.endsWith('/') ||
    trimmed.endsWith('.') ||
    trimmed.endsWith('.lock') ||
    trimmed.includes('..') ||
    trimmed.includes('//') ||
    trimmed.includes('/.')
  ) {
    return false
  }
  return SAFE_GIT_REF_RE.test(trimmed)
}

export function normalizeGitBaseRef(raw: string): string {
  const trimmed = raw.trim()
  if (!trimmed) {
    return ''
  }
  if (trimmed.startsWith('refs/heads/')) {
    return trimmed.slice('refs/heads/'.length)
  }
  if (trimmed.startsWith('refs/remotes/')) {
    return trimmed.slice('refs/remotes/'.length)
  }
  return trimmed
}

export function formatShortCommitId(id: string, displayId?: string): string {
  const preferred = (displayId ?? '').trim()
  if (preferred.length > 0) {
    return preferred
  }
  const trimmed = id.trim()
  return trimmed.length > 7 ? trimmed.slice(0, 7) : trimmed
}

export function formatRelativeCommitTime(timestampMs: number | null, nowMs: number): string {
  if (timestampMs === null || !Number.isFinite(timestampMs) || timestampMs <= 0) {
    return ''
  }
  const diffSec = Math.floor((nowMs - timestampMs) / 1000)
  if (diffSec < 60) {
    return 'just now'
  }
  const diffMin = Math.floor(diffSec / 60)
  if (diffMin < 60) {
    return `${diffMin}m ago`
  }
  const diffHr = Math.floor(diffMin / 60)
  if (diffHr < 24) {
    return `${diffHr}h ago`
  }
  const diffDay = Math.floor(diffHr / 24)
  if (diffDay < 30) {
    return `${diffDay}d ago`
  }
  const diffMonth = Math.floor(diffDay / 30)
  if (diffMonth < 12) {
    return `${diffMonth}mo ago`
  }
  const diffYear = Math.floor(diffDay / 365)
  return `${diffYear}y ago`
}

export function classifyGitActionAvailability(
  branch: string,
  ahead: number,
  behind: number,
  hasUpstreamKnown: boolean,
  hasUpstream: boolean,
  stagedCount: number,
  unstagedCount: number,
  didHitLimit: boolean,
  busy: boolean
): GitActionAvailability {
  const hasBranch = branch.trim().length > 0
  const shouldPublish = hasBranch && hasUpstreamKnown && !hasUpstream
  const canFetch = !busy && hasBranch
  const canPull = !busy && hasBranch && (!hasUpstreamKnown || hasUpstream)
  const canFastForward = !busy && hasBranch && behind > 0
  const canPush = !busy && hasBranch && (ahead > 0 || shouldPublish || !hasUpstreamKnown)
  const canStageAll = !busy && (unstagedCount > 0 || didHitLimit)
  const canUnstageAll = !busy && stagedCount > 0
  return {
    canFetch,
    canPull,
    canFastForward,
    canPush,
    shouldPublish,
    canStageAll,
    canUnstageAll
  }
}

export function mergeHistoryPageItems<T extends GitHistoryIdCarrier>(
  existing: T[],
  incoming: T[]
): T[] {
  const seen = new Set<string>()
  const merged: T[] = []
  for (let i = 0; i < existing.length; i++) {
    const item = existing[i]
    if (!seen.has(item.id)) {
      seen.add(item.id)
      merged.push(item)
    }
  }
  for (let i = 0; i < incoming.length; i++) {
    const item = incoming[i]
    if (!seen.has(item.id)) {
      seen.add(item.id)
      merged.push(item)
    }
  }
  return merged
}

export function isGitMethodUnsupportedMessage(message: string): boolean {
  const msg = message.trim().toLowerCase()
  return (
    msg.includes('method') ||
    msg.includes('not found') ||
    msg.includes('allowlist') ||
    msg.includes('unsupported') ||
    msg.includes('unknown method')
  )
}

export function isBranchCompareDiffReady(
  status: string,
  headOid: string,
  mergeBase: string
): boolean {
  return status === 'ready' && isFullGitObjectId(headOid) && isFullGitObjectId(mergeBase)
}

export function pickDefaultCompareBaseRef(
  currentBranch: string,
  historyBaseRef: string,
  localBranches: string[]
): string {
  const current = normalizeGitBaseRef(currentBranch)
  const fromHistory = normalizeGitBaseRef(historyBaseRef)
  if (fromHistory && isSafeGitRef(fromHistory) && fromHistory !== current) {
    return fromHistory
  }
  const preferred: string[] = ['main', 'master', 'origin/main', 'origin/master', 'develop']
  for (let i = 0; i < preferred.length; i++) {
    const candidate = preferred[i]
    if (candidate !== current && localBranches.includes(candidate)) {
      return candidate
    }
  }
  for (let i = 0; i < localBranches.length; i++) {
    const candidate = normalizeGitBaseRef(localBranches[i])
    if (candidate && isSafeGitRef(candidate) && candidate !== current) {
      return candidate
    }
  }
  return current === 'main' ? 'master' : 'main'
}

export function resolveUnifiedDiffLineKind(line: string): UnifiedDiffLineKind {
  if (line.startsWith('+') && !line.startsWith('+++')) {
    return 'add'
  }
  if (line.startsWith('-') && !line.startsWith('---')) {
    return 'del'
  }
  if (line.startsWith('@@')) {
    return 'hunk'
  }
  return 'context'
}

export function formatErrorText(err: object | string | null | undefined): string {
  if (err instanceof Error) {
    return err.message || String(err)
  }
  if (typeof err === 'string') {
    return err
  }
  return err === null || err === undefined ? 'Unknown error' : String(err)
}

export function buildGitFileStatsLabel(added: number, removed: number): string {
  const parts: string[] = []
  if (added > 0) {
    parts.push(`+${added}`)
  }
  if (removed > 0) {
    parts.push(`-${removed}`)
  }
  return parts.join(' ')
}
