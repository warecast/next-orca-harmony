export type FeedSearchEntry = {
  kind: 'workspace' | 'bot' | 'agent'
  id: string
  hostId: string
  hostName: string
  title: string
  subtitle: string
  active: boolean
  offline: boolean
}

export function filterFeedCrossHostSearch(
  query: string,
  entries: FeedSearchEntry[],
  limit: number = 20
): FeedSearchEntry[] {
  const trimmed = query.trim().toLowerCase()
  if (!trimmed) {
    return []
  }
  const tokens = trimmed.split(/\s+/).filter((t: string) => t.length > 0)
  if (tokens.length === 0) {
    return []
  }
  const matches: FeedSearchEntry[] = []
  for (let i = 0; i < entries.length; i++) {
    const entry = entries[i]
    const haystack = `${entry.title} ${entry.subtitle} ${entry.hostName}`.toLowerCase()
    let matchedAll = true
    for (let j = 0; j < tokens.length; j++) {
      if (!haystack.includes(tokens[j])) {
        matchedAll = false
        break
      }
    }
    if (matchedAll) {
      matches.push(entry)
    }
  }
  matches.sort((a: FeedSearchEntry, b: FeedSearchEntry) => {
    if (a.offline !== b.offline) {
      return a.offline ? 1 : -1
    }
    if (a.active !== b.active) {
      return a.active ? -1 : 1
    }
    return a.title.localeCompare(b.title)
  })
  const cap = limit > 0 ? limit : 20
  return matches.slice(0, cap)
}
