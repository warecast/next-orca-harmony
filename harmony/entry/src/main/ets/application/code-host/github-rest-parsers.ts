import type {
  CodeHostChangedFile,
  CodeHostCheckRun,
  CodeHostComment,
  CodeHostIssueDetail,
  CodeHostIssueSummary,
  CodeHostPullRequestDetail,
  CodeHostPullRequestSummary
} from './code-host-types'

function asRec(val: object | null | undefined): Record<string, object> | null {
  if (!val || typeof val !== 'object' || Array.isArray(val)) {
    return null
  }
  // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: guarded non-null non-array object above
  return val as Record<string, object>
}

function asArray(val: object | null | undefined): object[] | null {
  if (!Array.isArray(val)) {
    return null
  }
  // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: guarded by Array.isArray above
  return val as object[]
}

function str(rec: Record<string, object> | null, key: string): string {
  const val = rec ? rec[key] : undefined
  return typeof val === 'string' ? val : ''
}

function num(rec: Record<string, object> | null, key: string): number {
  const val = rec ? rec[key] : undefined
  return typeof val === 'number' && Number.isFinite(val) ? val : 0
}

function parseLabels(raw: object | undefined): string[] {
  const items = asArray(raw)
  if (!items) {
    return []
  }
  const out: string[] = []
  for (const item of items) {
    const label = str(asRec(item), 'name')
    if (label) {
      out.push(label)
    }
  }
  return out
}

export function parseGitHubUserLogin(raw: object): string {
  return str(asRec(raw), 'login')
}

export function extractRepoFullNameFromApiUrl(rawUrl: string): string {
  const m = rawUrl.trim().match(/\/repos\/([A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+)(?:\/|$)/)
  return m && m[1] ? m[1] : ''
}

export function parseGitHubRepoList(raw: object): string[] {
  const list = asArray(raw)
  if (!list) {
    return []
  }
  const out: string[] = []
  const seen = new Set<string>()
  for (const item of list) {
    const fullName = str(asRec(item), 'full_name')
    if (fullName && !seen.has(fullName.toLowerCase())) {
      seen.add(fullName.toLowerCase())
      out.push(fullName)
    }
  }
  return out
}

export function parseGitHubSearchPullRequests(raw: object): CodeHostPullRequestSummary[] {
  const rec = asRec(raw)
  const items = asArray(rec ? rec['items'] : undefined)
  if (!items) {
    return []
  }
  const out: CodeHostPullRequestSummary[] = []
  for (const item of items) {
    const r = asRec(item)
    if (!r || !r['pull_request']) {
      continue
    }
    const number = num(r, 'number')
    if (number <= 0) {
      continue
    }
    const repoFullName = extractRepoFullNameFromApiUrl(str(r, 'repository_url'))
    const rawState = str(r, 'state')
    const prObj = asRec(r['pull_request'])
    const mergedAt = prObj ? str(prObj, 'merged_at') : ''
    const state: 'open' | 'closed' | 'merged' = mergedAt
      ? 'merged'
      : rawState === 'closed'
        ? 'closed'
        : 'open'
    out.push({
      number,
      title: str(r, 'title'),
      state,
      draft: Boolean(r['draft']) === true && typeof r['draft'] === 'boolean',
      author: str(asRec(r['user']), 'login'),
      headRef: '',
      headSha: '',
      baseRef: '',
      htmlUrl: str(r, 'html_url'),
      updatedAt: str(r, 'updated_at'),
      commentsCount: num(r, 'comments'),
      labels: parseLabels(r['labels']),
      repoFullName
    })
  }
  return out
}

export function parseGitHubSearchIssues(raw: object): CodeHostIssueSummary[] {
  const rec = asRec(raw)
  const items = asArray(rec ? rec['items'] : undefined)
  if (!items) {
    return []
  }
  const out: CodeHostIssueSummary[] = []
  for (const item of items) {
    const r = asRec(item)
    if (!r || r['pull_request']) {
      continue
    }
    const number = num(r, 'number')
    if (number <= 0) {
      continue
    }
    const repoFullName = extractRepoFullNameFromApiUrl(str(r, 'repository_url'))
    out.push({
      number,
      title: str(r, 'title'),
      state: str(r, 'state') === 'closed' ? 'closed' : 'open',
      author: str(asRec(r['user']), 'login'),
      htmlUrl: str(r, 'html_url'),
      updatedAt: str(r, 'updated_at'),
      commentsCount: num(r, 'comments'),
      labels: parseLabels(r['labels']),
      repoFullName
    })
  }
  return out
}

export function parseGitHubPullRequestSummary(
  raw: object,
  repoFullName: string
): CodeHostPullRequestSummary | null {
  const rec = asRec(raw)
  const number = num(rec, 'number')
  if (!rec || number <= 0) {
    return null
  }
  const rawState = str(rec, 'state')
  const mergedAt = str(rec, 'merged_at')
  const state: 'open' | 'closed' | 'merged' = mergedAt
    ? 'merged'
    : rawState === 'closed'
      ? 'closed'
      : 'open'
  const head = asRec(rec['head'])
  const base = asRec(rec['base'])
  return {
    number,
    title: str(rec, 'title'),
    state,
    draft: Boolean(rec['draft']) === true && typeof rec['draft'] === 'boolean',
    author: str(asRec(rec['user']), 'login'),
    headRef: str(head, 'ref'),
    headSha: str(head, 'sha'),
    baseRef: str(base, 'ref'),
    htmlUrl: str(rec, 'html_url'),
    updatedAt: str(rec, 'updated_at'),
    commentsCount: num(rec, 'comments'),
    labels: parseLabels(rec['labels']),
    repoFullName
  }
}

export function parseGitHubPullRequestDetail(
  raw: object,
  repoFullName: string
): CodeHostPullRequestDetail | null {
  const base = parseGitHubPullRequestSummary(raw, repoFullName)
  const rec = asRec(raw)
  if (!base || !rec) {
    return null
  }
  return {
    ...base,
    body: str(rec, 'body'),
    additions: num(rec, 'additions'),
    deletions: num(rec, 'deletions'),
    changedFiles: num(rec, 'changed_files'),
    mergeableState: str(rec, 'mergeable_state')
  }
}

export function parseGitHubCheckRuns(raw: object): CodeHostCheckRun[] {
  const rec = asRec(raw)
  const list = asArray(rec ? rec['check_runs'] : undefined)
  if (!list) {
    return []
  }
  const out: CodeHostCheckRun[] = []
  for (const item of list) {
    const r = asRec(item)
    if (r && str(r, 'name')) {
      out.push({
        id: num(r, 'id'),
        name: str(r, 'name'),
        status: str(r, 'status'),
        conclusion: str(r, 'conclusion'),
        htmlUrl: str(r, 'html_url')
      })
    }
  }
  return out
}

export function parseGitHubChangedFiles(raw: object): CodeHostChangedFile[] {
  const list = asArray(raw)
  if (!list) {
    return []
  }
  const out: CodeHostChangedFile[] = []
  for (const item of list) {
    const r = asRec(item)
    if (r && str(r, 'filename')) {
      out.push({
        filename: str(r, 'filename'),
        status: str(r, 'status'),
        additions: num(r, 'additions'),
        deletions: num(r, 'deletions'),
        patch: str(r, 'patch'),
        previousFilename: str(r, 'previous_filename')
      })
    }
  }
  return out
}

export function parseGitHubComments(raw: object): CodeHostComment[] {
  const list = asArray(raw)
  if (!list) {
    return []
  }
  const out: CodeHostComment[] = []
  for (const item of list) {
    const r = asRec(item)
    if (r && num(r, 'id') > 0) {
      out.push({
        id: num(r, 'id'),
        author: str(asRec(r['user']), 'login'),
        body: str(r, 'body'),
        createdAt: str(r, 'created_at'),
        htmlUrl: str(r, 'html_url')
      })
    }
  }
  return out
}

export function parseGitHubIssueList(raw: object, repoFullName: string): CodeHostIssueSummary[] {
  const list = asArray(raw)
  if (!list) {
    return []
  }
  const out: CodeHostIssueSummary[] = []
  for (const item of list) {
    const r = asRec(item)
    if (!r || r['pull_request'] !== undefined) {
      continue
    }
    const number = num(r, 'number')
    if (number <= 0) {
      continue
    }
    out.push({
      number,
      title: str(r, 'title'),
      state: str(r, 'state') === 'closed' ? 'closed' : 'open',
      author: str(asRec(r['user']), 'login'),
      htmlUrl: str(r, 'html_url'),
      updatedAt: str(r, 'updated_at'),
      commentsCount: num(r, 'comments'),
      labels: parseLabels(r['labels']),
      repoFullName
    })
  }
  return out
}

export function parseGitHubIssueDetail(
  raw: object,
  repoFullName: string
): CodeHostIssueDetail | null {
  const list = parseGitHubIssueList([raw], repoFullName)
  const rec = asRec(raw)
  return list.length > 0 && rec ? { ...list[0], body: str(rec, 'body') } : null
}
