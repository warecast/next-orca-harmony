import { sortUnifiedInbox, type UnifiedInboxItem } from '../../application/unified-inbox'
import { extractHerdrSpaceKey, extractHerdrSpaceName } from './herdr-space-filter'
import {
  herdrDisplayCwd,
  type HerdrTerminalInfo,
  projectHerdrTerminalToUnified
} from './herdr-state'

export type HerdrProjectTerminalInput = {
  hostId: string
  hostName: string
  term: HerdrTerminalInfo
}

export type HerdrProjectIdentity = {
  name: string
  path: string
}

export type HerdrProjectGroup = {
  key: string
  name: string
  path: string
  hostId: string
  hostName: string
  items: UnifiedInboxItem[]
  needsYouCount: number
  workingCount: number
  activeCount: number
  latestActivityAt: number
}

function normalizeProjectPath(raw: string): string {
  const trimmed = raw.trim()
  if (trimmed === '/' || trimmed === '\\') {
    return '/'
  }
  return trimmed.replace(/[\\/]+$/, '')
}

function basenameOfPath(normalized: string): string {
  if (normalized.length === 0 || normalized === '~' || normalized === '/') {
    return normalized
  }
  const parts = normalized.split(/[\\/]/)
  for (let i = parts.length - 1; i >= 0; i--) {
    if (parts[i].length > 0) {
      return parts[i]
    }
  }
  return normalized
}

export function deriveHerdrProjectIdentity(term: HerdrTerminalInfo): HerdrProjectIdentity {
  const rawPath = normalizeProjectPath(herdrDisplayCwd(term))
  const projectLabel = (term.labels?.['project'] ?? '').trim()
  const workspaceLabel = (term.labels?.['workspace'] ?? '').trim()
  const spaceLabel = extractHerdrSpaceName(term.labels ?? {})
  const labelName =
    projectLabel.length > 0 ? projectLabel : workspaceLabel.length > 0 ? workspaceLabel : spaceLabel
  if (labelName.length > 0) {
    return { name: labelName, path: rawPath }
  }
  if (rawPath.length === 0 || rawPath === '~' || rawPath === '/') {
    return { name: rawPath.length > 0 ? rawPath : 'Shell', path: rawPath }
  }
  const base = basenameOfPath(rawPath)
  return { name: base.length > 0 ? base : rawPath, path: rawPath }
}

export function groupHerdrTerminalsByProject(
  entries: readonly HerdrProjectTerminalInput[],
  query: string,
  activeOnlyWhenQueryEmpty: boolean
): HerdrProjectGroup[] {
  const q = query.trim().toLowerCase()
  const groupMap = new Map<string, HerdrProjectGroup>()

  for (let i = 0; i < entries.length; i++) {
    const entry = entries[i]
    const item = projectHerdrTerminalToUnified(entry.hostId, entry.hostName, entry.term)
    const identity = deriveHerdrProjectIdentity(entry.term)
    if (activeOnlyWhenQueryEmpty && q.length === 0 && item.isFinished) {
      continue
    }
    if (q.length > 0) {
      const matched =
        identity.name.toLowerCase().includes(q) ||
        identity.path.toLowerCase().includes(q) ||
        item.title.toLowerCase().includes(q) ||
        item.subtitle.toLowerCase().includes(q) ||
        item.preview.toLowerCase().includes(q) ||
        item.hostName.toLowerCase().includes(q)
      if (!matched) {
        continue
      }
    }

    const spaceKey = extractHerdrSpaceKey(entry.term.labels ?? {})
    const groupIdPart =
      spaceKey.length > 0
        ? `space:${spaceKey}`
        : identity.path.length > 0
          ? identity.path
          : identity.name
    const key = `${entry.hostId}::${groupIdPart}`
    let group = groupMap.get(key)
    if (!group) {
      group = {
        key,
        name: identity.name,
        path: identity.path,
        hostId: entry.hostId,
        hostName: entry.hostName,
        items: [],
        needsYouCount: 0,
        workingCount: 0,
        activeCount: 0,
        latestActivityAt: 0
      }
      groupMap.set(key, group)
    }
    group.items.push(item)
    if (item.attention === 'needs_you') {
      group.needsYouCount += 1
    } else if (item.attention === 'working') {
      group.workingCount += 1
    }
    if (!item.isFinished) {
      group.activeCount += 1
    }
    if (item.activityAt > group.latestActivityAt) {
      group.latestActivityAt = item.activityAt
    }
  }

  const groups: HerdrProjectGroup[] = []
  groupMap.forEach((group: HerdrProjectGroup) => {
    group.items = sortUnifiedInbox(group.items)
    groups.push(group)
  })

  groups.sort((a: HerdrProjectGroup, b: HerdrProjectGroup): number => {
    const aNeeds = a.needsYouCount > 0 ? 0 : 1
    const bNeeds = b.needsYouCount > 0 ? 0 : 1
    if (aNeeds !== bNeeds) {
      return aNeeds - bNeeds
    }
    const aWorking = a.workingCount > 0 ? 0 : 1
    const bWorking = b.workingCount > 0 ? 0 : 1
    if (aWorking !== bWorking) {
      return aWorking - bWorking
    }
    if (b.latestActivityAt !== a.latestActivityAt) {
      return b.latestActivityAt - a.latestActivityAt
    }
    if (a.name < b.name) {
      return -1
    }
    if (a.name > b.name) {
      return 1
    }
    if (a.key < b.key) {
      return -1
    }
    if (a.key > b.key) {
      return 1
    }
    return 0
  })

  return groups
}
