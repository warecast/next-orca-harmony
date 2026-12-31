import { parseGitRemoteOriginUrl } from '../../backends/core/git-cli-parser'

export type CodeHostProviderKind = 'github'
export type CodeHostAuthMode = 'pat' | 'host_gh'

export type CodeHostConfig = {
  enabled: boolean
  provider: CodeHostProviderKind
  authMode: CodeHostAuthMode
  apiBaseUrl: string
  webBaseUrl: string
  username: string
  watchedRepos: string[]
  ghBackend: string
  ghHostId: string
  ghHostLabel: string
}

export type CodeHostPullRequestSummary = {
  number: number
  title: string
  state: 'open' | 'closed' | 'merged'
  draft: boolean
  author: string
  headRef: string
  headSha: string
  baseRef: string
  htmlUrl: string
  updatedAt: string
  commentsCount: number
  labels: string[]
  repoFullName: string
}

export type CodeHostPullRequestDetail = CodeHostPullRequestSummary & {
  body: string
  additions: number
  deletions: number
  changedFiles: number
  mergeableState: string
}

export type CodeHostCheckRun = {
  id: number
  name: string
  status: string
  conclusion: string
  htmlUrl: string
}

export type CodeHostChangedFile = {
  filename: string
  status: string
  additions: number
  deletions: number
  patch: string
  previousFilename: string
}

export type CodeHostComment = {
  id: number
  author: string
  body: string
  createdAt: string
  htmlUrl: string
}

export type CodeHostIssueSummary = {
  number: number
  title: string
  state: 'open' | 'closed'
  author: string
  htmlUrl: string
  updatedAt: string
  commentsCount: number
  labels: string[]
  repoFullName: string
}

export type CodeHostIssueDetail = CodeHostIssueSummary & { body: string }

export type CodeHostReviewEvent = 'COMMENT' | 'APPROVE' | 'REQUEST_CHANGES'

export type CodeHostCheckSummary = {
  total: number
  passed: number
  failed: number
  pending: number
  overall: 'pass' | 'fail' | 'pending' | 'none'
}

export type ParsedRepoRef = { owner: string; repo: string; fullName: string }

export const DEFAULT_GITHUB_API_BASE_URL = 'https://api.github.com'
export const DEFAULT_GITHUB_WEB_BASE_URL = 'https://github.com'

export function defaultCodeHostConfig(): CodeHostConfig {
  return {
    enabled: false,
    provider: 'github',
    authMode: 'pat',
    apiBaseUrl: DEFAULT_GITHUB_API_BASE_URL,
    webBaseUrl: DEFAULT_GITHUB_WEB_BASE_URL,
    username: '',
    watchedRepos: [],
    ghBackend: '',
    ghHostId: '',
    ghHostLabel: ''
  }
}

export function normalizeGitHubApiBaseUrl(raw: string): string {
  const trimmed = raw.trim()
  if (!trimmed) {
    return DEFAULT_GITHUB_API_BASE_URL
  }
  if (!trimmed.startsWith('https://')) {
    throw new Error('API Base URL must start with https://')
  }
  if (trimmed.includes('?') || trimmed.includes('#')) {
    throw new Error('API Base URL must not contain query or fragment')
  }
  return trimmed.replace(/\/+$/, '')
}

export function deriveWebBaseUrlFromApi(apiBaseUrl: string): string {
  const norm = normalizeGitHubApiBaseUrl(apiBaseUrl)
  if (norm === DEFAULT_GITHUB_API_BASE_URL) {
    return DEFAULT_GITHUB_WEB_BASE_URL
  }
  return norm.endsWith('/api/v3') ? norm.slice(0, -'/api/v3'.length) : norm
}

export function parseRepoFullName(raw: string): ParsedRepoRef | null {
  const trimmed = raw.trim()
  if (!trimmed) {
    return null
  }
  const simple = /^([A-Za-z0-9_.-]+)\/([A-Za-z0-9_.-]+?)(?:\.git)?$/.exec(trimmed)
  if (simple) {
    return { owner: simple[1], repo: simple[2], fullName: `${simple[1]}/${simple[2]}` }
  }
  const remote = parseGitRemoteOriginUrl(trimmed)
  if (!remote) {
    return null
  }
  return { owner: remote.owner, repo: remote.repo, fullName: `${remote.owner}/${remote.repo}` }
}

export function redactCodeHostSecrets(input: string): string {
  return input
    .replace(/\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{10,}\b/g, '[REDACTED]')
    .replace(/\bgithub_pat_[A-Za-z0-9_]{10,}\b/g, '[REDACTED]')
    .replace(/(Bearer|token)\s+[A-Za-z0-9._-]{10,}/gi, '$1 [REDACTED]')
}

export function summarizeCheckRuns(checks: CodeHostCheckRun[]): CodeHostCheckSummary {
  let passed = 0
  let failed = 0
  let pending = 0
  for (const run of checks) {
    if (run.status !== 'completed') {
      pending += 1
    } else if (
      run.conclusion === 'success' ||
      run.conclusion === 'skipped' ||
      run.conclusion === 'neutral'
    ) {
      passed += 1
    } else {
      failed += 1
    }
  }
  let overall: 'pass' | 'fail' | 'pending' | 'none' = 'none'
  if (checks.length > 0) {
    overall = failed > 0 ? 'fail' : pending > 0 ? 'pending' : 'pass'
  }
  return { total: checks.length, passed, failed, pending, overall }
}
