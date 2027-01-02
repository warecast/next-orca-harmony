import type { WorkspaceRef } from '../workspace/workspace-registry'

export type DiscoveredGitHubRepo = {
  fullName: string
  owner: string
  repo: string
  source: 'workspace_origin' | 'user_repos' | 'pinned'
}

/**
 * Parse SSH (`git@github.com:owner/repo.git`, `ssh://git@host/owner/repo.git`)
 * and HTTPS (`https://github.com/owner/repo(.git)`) remote URLs into `owner/repo`.
 * Accepts optional `allowedHost` (defaults to `github.com`, supports GHES).
 */
export function parseGitHubRepoFromRemoteUrl(
  rawUrl: string,
  allowedHost: string = 'github.com'
): string | null {
  const url = rawUrl.trim()
  if (url.length === 0) {
    return null
  }
  const targetHost =
    allowedHost
      .trim()
      .toLowerCase()
      .replace(/^https?:\/\//, '')
      .split('/')[0] || 'github.com'

  // SCP-style SSH: git@github.com:owner/repo.git
  const scpMatch = url.match(
    /^(?:[^@\s]+@)?([^:/\s]+):([A-Za-z0-9_.-]+)\/([A-Za-z0-9_.-]+?)(?:\.git)?\/?$/
  )
  if (scpMatch) {
    const host = scpMatch[1].toLowerCase()
    if (host === targetHost) {
      return `${scpMatch[2]}/${scpMatch[3]}`
    }
    return null
  }

  // Standard URL: https://github.com/owner/repo(.git) or ssh://git@github.com/owner/repo.git
  const urlMatch = url.match(
    /^(?:https?|ssh|git):\/\/(?:[^@/\s]+@)?([^:/\s]+)(?::\d+)?\/([A-Za-z0-9_.-]+)\/([A-Za-z0-9_.-]+?)(?:\.git)?\/?$/i
  )
  if (urlMatch) {
    const host = urlMatch[1].toLowerCase()
    if (host === targetHost) {
      return `${urlMatch[2]}/${urlMatch[3]}`
    }
  }
  return null
}

export function discoverReposFromWorkspaces(
  workspaces: readonly WorkspaceRef[],
  apiBaseUrl: string = 'https://api.github.com'
): DiscoveredGitHubRepo[] {
  let allowedHost = 'github.com'
  const baseLower = apiBaseUrl.trim().toLowerCase()
  if (baseLower.length > 0 && !baseLower.includes('api.github.com')) {
    const m = baseLower.match(/^https?:\/\/([^/]+)/)
    if (m && m[1]) {
      allowedHost = m[1].replace(/^api\./, '')
    }
  }
  const seen = new Set<string>()
  const out: DiscoveredGitHubRepo[] = []
  for (let i = 0; i < workspaces.length; i++) {
    const url = workspaces[i].originRemoteUrl
    if (!url) {
      continue
    }
    const fullName = parseGitHubRepoFromRemoteUrl(url, allowedHost)
    if (!fullName) {
      continue
    }
    const key = fullName.toLowerCase()
    if (seen.has(key)) {
      continue
    }
    seen.add(key)
    const parts = fullName.split('/')
    out.push({
      fullName,
      owner: parts[0],
      repo: parts[1],
      source: 'workspace_origin'
    })
  }
  return out
}

export type GitHubSearchScope = 'all' | 'review_requested' | 'authored' | 'repo'

/**
 * Build GitHub `/search/issues` query string for zero-manual-repo-pick aggregation.
 */
export function buildGitHubAutoSearchQuery(
  kind: 'pr' | 'issue',
  state: 'open' | 'closed',
  scope: GitHubSearchScope,
  selectedRepo: string = ''
): string {
  const parts: string[] = [kind === 'pr' ? 'is:pr' : 'is:issue', `is:${state}`]
  const repo = selectedRepo.trim()
  if (scope === 'repo' && /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(repo)) {
    parts.push(`repo:${repo}`)
  } else if (scope === 'review_requested' && kind === 'pr') {
    parts.push('review-requested:@me')
  } else if (scope === 'authored') {
    parts.push('author:@me')
  } else {
    parts.push('involves:@me')
  }
  return parts.join(' ')
}
