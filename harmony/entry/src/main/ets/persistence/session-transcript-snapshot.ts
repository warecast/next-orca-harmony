export type CachedTranscriptRow = {
  id: string
  role: string
  category: string
  text: string
  timestamp: string
  at: number
  senderName?: string
  status?: string
  rich?: boolean
}

export type CachedSessionTranscript = {
  key: string
  savedAt: number
  title: string
  workspaceId: string
  hostId: string
  executionHostId: string
  sessionId: string
  rows: CachedTranscriptRow[]
}

export function buildTranscriptCacheKey(
  hostId: string,
  executionHostId: string,
  sessionId: string
): string {
  return `${hostId}::${executionHostId || 'local'}::${sessionId}`
}

export function compactTranscriptRowsForCache<
  T extends {
    id: string
    role: string
    category?: string
    text: string
    timestamp?: string
    at?: number
    senderName?: string
    status?: string
    rich?: boolean
  }
>(rows: T[], maxRows: number = 40, maxTextChars: number = 4000): CachedTranscriptRow[] {
  const limit = maxRows > 0 ? maxRows : 40
  const textCap = maxTextChars > 0 ? maxTextChars : 4000
  const out: CachedTranscriptRow[] = []
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i]
    const text = row.text ?? ''
    if (!text.trim()) {
      continue
    }
    const clipped = text.length > textCap ? `${text.slice(0, textCap - 1)}…` : text
    const compact: CachedTranscriptRow = {
      id: row.id,
      role: row.role,
      category: row.category ?? row.role,
      text: clipped,
      timestamp: row.timestamp ?? '',
      at: typeof row.at === 'number' ? row.at : 0
    }
    if (row.senderName) {
      compact.senderName = row.senderName
    }
    if (row.status) {
      compact.status = row.status
    }
    if (row.rich === true) {
      compact.rich = true
    }
    out.push(compact)
  }
  if (out.length <= limit) {
    return out
  }
  return out.slice(out.length - limit)
}

export function pruneTranscriptSnapshots(
  snapshots: CachedSessionTranscript[],
  maxSessions: number = 16,
  maxTotalBytes: number = 220000
): CachedSessionTranscript[] {
  const cap = maxSessions > 0 ? maxSessions : 16
  const byteLimit = maxTotalBytes > 0 ? maxTotalBytes : 220000
  const sorted = snapshots
    .slice()
    .sort((a: CachedSessionTranscript, b: CachedSessionTranscript) => b.savedAt - a.savedAt)
  const kept = sorted.slice(0, cap)
  while (kept.length > 0 && JSON.stringify(kept).length > byteLimit) {
    kept.pop()
  }
  return kept
}
