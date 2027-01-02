import type { AgentSnapshot } from '../agent-awareness/agent-awareness-types'

export type WorkspaceRef = {
  id: string
  hostId: string
  hostName: string
  backend: string
  path: string
  normalizedPath: string
  displayName: string
  repoName: string
  branch: string
  isWorktree: boolean
  originRemoteUrl: string
  agentCount: number
  needsYouCount: number
  workingCount: number
  errorCount: number
  lastActivityAt: number
  sessionKeys: string[]
}

export type WorkspaceProjectGroup = {
  key: string
  title: string
  repoName: string
  totalAgents: number
  totalNeedsYou: number
  totalWorking: number
  workspaces: WorkspaceRef[]
}

export function normalizeWorkspacePath(raw: string): string {
  const trimmed = raw.trim()
  if (trimmed.length === 0) {
    return ''
  }
  let p = trimmed.replace(/\\/g, '/')
  p = p.replace(/\/{2,}/g, '/')
  if (p.length > 1 && p.endsWith('/')) {
    p = p.slice(0, -1)
  }
  if (/^[A-Za-z]:\//.test(p)) {
    p = p.charAt(0).toLowerCase() + p.slice(1)
  }
  return p
}

export function extractWorkspaceDisplayName(path: string, worktreeName: string = ''): string {
  const wt = worktreeName.trim()
  const norm = normalizeWorkspacePath(path)
  if (norm.length === 0) {
    return wt || 'Workspace'
  }
  const segments = norm.split('/').filter((s: string) => s.length > 0)
  // oxlint-disable-next-line unicorn/prefer-at -- ArkTS target lib < ES2022 lacks Array.prototype.at()
  const last = segments.length > 0 ? segments[segments.length - 1] : norm
  return last || wt || 'Workspace'
}

export function extractRepoHintFromPath(path: string, worktreeName: string = ''): string {
  const norm = normalizeWorkspacePath(path)
  const wtMatch = norm.match(/\/([^/]+)\/\.worktrees\/[^/]+$/)
  if (wtMatch && wtMatch[1]) {
    return wtMatch[1]
  }
  const wtDirMatch = norm.match(/\/([^/]+)-worktrees\/[^/]+$/)
  if (wtDirMatch && wtDirMatch[1]) {
    return wtDirMatch[1]
  }
  const name = extractWorkspaceDisplayName(norm, worktreeName)
  return name
}

export function buildWorkspaceId(backend: string, hostId: string, path: string): string {
  const norm = normalizeWorkspacePath(path) || 'default'
  return `${backend.trim().toLowerCase()}:${hostId.trim()}:${norm}`
}

/**
 * Derive unified WorkspaceRef entries across all protocols directly from
 * AgentSnapshots (plus optional explicit host workspace records), grouping
 * worktrees under their parent project repository.
 */
export function buildWorkspaceRefsFromSnapshots(
  snapshots: readonly AgentSnapshot[],
  extraWorkspaces: readonly WorkspaceRef[] = []
): WorkspaceRef[] {
  const byId = new Map<string, WorkspaceRef>()

  for (let i = 0; i < extraWorkspaces.length; i++) {
    const ws = extraWorkspaces[i]
    const norm = normalizeWorkspacePath(ws.path || ws.normalizedPath)
    const id = ws.id || buildWorkspaceId(ws.backend, ws.hostId, norm)
    byId.set(id, {
      id,
      hostId: ws.hostId,
      hostName: ws.hostName,
      backend: ws.backend,
      path: ws.path || norm,
      normalizedPath: norm,
      displayName: ws.displayName || extractWorkspaceDisplayName(norm, ws.branch),
      repoName: ws.repoName || extractRepoHintFromPath(norm, ws.branch),
      branch: ws.branch,
      isWorktree: ws.isWorktree,
      originRemoteUrl: ws.originRemoteUrl,
      agentCount: ws.agentCount,
      needsYouCount: ws.needsYouCount,
      workingCount: ws.workingCount,
      errorCount: ws.errorCount,
      lastActivityAt: ws.lastActivityAt,
      sessionKeys: ws.sessionKeys.slice()
    })
  }

  for (let i = 0; i < snapshots.length; i++) {
    const s = snapshots[i]
    if (s.isBackgroundCli) {
      continue
    }
    const rawPath = s.workspacePath || s.worktreeName || s.hostName || 'default'
    const norm = normalizeWorkspacePath(rawPath)
    const id = buildWorkspaceId(s.backend, s.hostId, norm)
    const existing = byId.get(id)
    const isWt =
      s.worktreeName.length > 0 || norm.includes('/.worktrees/') || norm.includes('-worktrees/')
    if (!existing) {
      byId.set(id, {
        id,
        hostId: s.hostId,
        hostName: s.hostName,
        backend: s.backend,
        path: rawPath,
        normalizedPath: norm,
        displayName: extractWorkspaceDisplayName(rawPath, s.worktreeName),
        repoName: extractRepoHintFromPath(rawPath, s.worktreeName),
        branch: s.branchName || s.worktreeName,
        isWorktree: isWt,
        originRemoteUrl: '',
        agentCount: 1,
        needsYouCount: s.state === 'needs_you' ? 1 : 0,
        workingCount: s.state === 'working' ? 1 : 0,
        errorCount: s.state === 'error' ? 1 : 0,
        lastActivityAt: s.activityAt,
        sessionKeys: [s.key]
      })
    } else {
      if (!existing.sessionKeys.includes(s.key)) {
        existing.sessionKeys.push(s.key)
        existing.agentCount += 1
        if (s.state === 'needs_you') {
          existing.needsYouCount += 1
        } else if (s.state === 'working') {
          existing.workingCount += 1
        } else if (s.state === 'error') {
          existing.errorCount += 1
        }
      }
      if (s.activityAt > existing.lastActivityAt) {
        existing.lastActivityAt = s.activityAt
      }
      if (!existing.branch && (s.branchName || s.worktreeName)) {
        existing.branch = s.branchName || s.worktreeName
      }
      if (isWt) {
        existing.isWorktree = true
      }
    }
  }

  const out = Array.from(byId.values())
  out.sort((a: WorkspaceRef, b: WorkspaceRef): number => {
    if (b.needsYouCount !== a.needsYouCount) {
      return b.needsYouCount - a.needsYouCount
    }
    if (b.workingCount !== a.workingCount) {
      return b.workingCount - a.workingCount
    }
    if (b.lastActivityAt !== a.lastActivityAt) {
      return b.lastActivityAt - a.lastActivityAt
    }
    return a.displayName.localeCompare(b.displayName)
  })
  return out
}

export function groupWorkspacesByProject(
  workspaces: readonly WorkspaceRef[]
): WorkspaceProjectGroup[] {
  const byRepo = new Map<string, WorkspaceProjectGroup>()
  for (let i = 0; i < workspaces.length; i++) {
    const ws = workspaces[i]
    const key = (ws.repoName || ws.displayName || 'workspace').toLowerCase()
    const existing = byRepo.get(key)
    if (!existing) {
      byRepo.set(key, {
        key,
        title: ws.repoName || ws.displayName,
        repoName: ws.repoName,
        totalAgents: ws.agentCount,
        totalNeedsYou: ws.needsYouCount,
        totalWorking: ws.workingCount,
        workspaces: [ws]
      })
    } else {
      existing.totalAgents += ws.agentCount
      existing.totalNeedsYou += ws.needsYouCount
      existing.totalWorking += ws.workingCount
      existing.workspaces.push(ws)
    }
  }
  const out = Array.from(byRepo.values())
  out.sort((a: WorkspaceProjectGroup, b: WorkspaceProjectGroup): number => {
    if (b.totalNeedsYou !== a.totalNeedsYou) {
      return b.totalNeedsYou - a.totalNeedsYou
    }
    if (b.totalWorking !== a.totalWorking) {
      return b.totalWorking - a.totalWorking
    }
    return a.title.localeCompare(b.title)
  })
  return out
}

export function filterAgentsByWorkspace(
  snapshots: readonly AgentSnapshot[],
  workspaceFilterId: string,
  backendFilter: string = 'all'
): AgentSnapshot[] {
  const normBackend = backendFilter.trim().toLowerCase()
  return snapshots.filter((s: AgentSnapshot): boolean => {
    if (normBackend.length > 0 && normBackend !== 'all' && s.backend !== normBackend) {
      return false
    }
    if (workspaceFilterId.length === 0) {
      return true
    }
    const rawPath = s.workspacePath || s.worktreeName || s.hostName || 'default'
    const id = buildWorkspaceId(s.backend, s.hostId, rawPath)
    return id === workspaceFilterId
  })
}
