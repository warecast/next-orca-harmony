export type OverviewFilterKind = 'all' | 'agent' | 'terminal'
export type OverviewLiveState = 'needs_you' | 'working' | 'error' | 'completed' | 'idle'

export type OverviewSessionItem = {
  key: string
  kind: 'agent' | 'terminal'
  backend: string
  hostId: string
  hostName: string
  workspaceId: string
  workspaceName: string
  targetId: string
  title: string
  subtitle: string
  agentType: string
  liveState: OverviewLiveState
  statusLabel: string
  isActive: boolean
  previewLines: string[]
  activityAt: number
}

export type OverviewCounts = {
  all: number
  agent: number
  terminal: number
}

const LIVE_STATE_RANK: Record<OverviewLiveState, number> = {
  needs_you: 0,
  working: 1,
  error: 2,
  completed: 3,
  idle: 4
}

export function countOverviewItems(items: readonly OverviewSessionItem[]): OverviewCounts {
  let agent = 0
  let terminal = 0
  for (let i = 0; i < items.length; i++) {
    if (items[i].kind === 'agent') {
      agent++
    } else {
      terminal++
    }
  }
  return {
    all: items.length,
    agent,
    terminal
  }
}

export function filterAndSortOverviewItems(
  items: readonly OverviewSessionItem[],
  filter: OverviewFilterKind
): OverviewSessionItem[] {
  const filtered: OverviewSessionItem[] = []
  for (let i = 0; i < items.length; i++) {
    const item = items[i]
    if (filter === 'all' || item.kind === filter) {
      filtered.push(item)
    }
  }
  filtered.sort((a: OverviewSessionItem, b: OverviewSessionItem): number => {
    if (a.isActive !== b.isActive) {
      return a.isActive ? -1 : 1
    }
    const rankDiff = LIVE_STATE_RANK[a.liveState] - LIVE_STATE_RANK[b.liveState]
    if (rankDiff !== 0) {
      return rankDiff
    }
    if (b.activityAt !== a.activityAt) {
      return b.activityAt - a.activityAt
    }
    return a.key < b.key ? -1 : a.key > b.key ? 1 : 0
  })
  return filtered
}

export class BoundedLruCache<T> {
  private readonly maxEntries: number
  private readonly onEvict: (value: T) => void
  private readonly entries = new Map<string, T>()

  constructor(maxEntries: number, onEvict: (value: T) => void = () => {}) {
    this.maxEntries = Math.max(1, Math.floor(maxEntries))
    this.onEvict = onEvict
  }

  get(key: string): T | undefined {
    const value = this.entries.get(key)
    if (value === undefined) {
      return undefined
    }
    // Refresh recency by moving entry to the end of insertion order.
    this.entries.delete(key)
    this.entries.set(key, value)
    return value
  }

  set(key: string, value: T): void {
    const existing = this.entries.get(key)
    if (existing !== undefined) {
      this.entries.delete(key)
      if (existing !== value) {
        this.onEvict(existing)
      }
    }
    this.entries.set(key, value)
    while (this.entries.size > this.maxEntries) {
      const oldestKey = this.entries.keys().next().value
      if (oldestKey === undefined) {
        break
      }
      const evicted = this.entries.get(oldestKey)
      this.entries.delete(oldestKey)
      if (evicted !== undefined) {
        this.onEvict(evicted)
      }
    }
  }

  has(key: string): boolean {
    return this.entries.has(key)
  }

  size(): number {
    return this.entries.size
  }

  clear(): void {
    this.entries.forEach((value: T) => {
      this.onEvict(value)
    })
    this.entries.clear()
  }
}

export function normalizePreviewTailLines(
  lines: readonly string[],
  maxLines: number = 10
): string[] {
  const cap = Math.max(1, Math.floor(maxLines))
  const clean: string[] = []
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trimEnd()
    if (line.trim().length > 0) {
      clean.push(line.slice(0, 120))
    }
  }
  return clean.length > cap ? clean.slice(clean.length - cap) : clean
}
