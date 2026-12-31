import {
  type CodeHostChangedFile,
  type CodeHostCheckRun,
  type CodeHostComment,
  type CodeHostIssueDetail,
  type CodeHostIssueSummary,
  type CodeHostPullRequestDetail,
  type CodeHostPullRequestSummary,
  parseRepoFullName
} from './code-host-types'

export type GhPrViewBundle = {
  detail: CodeHostPullRequestDetail
  files: CodeHostChangedFile[]
  checks: CodeHostCheckRun[]
  comments: CodeHostComment[]
}

export type GhIssueViewBundle = {
  detail: CodeHostIssueDetail
  comments: CodeHostComment[]
}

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

function assertRepo(raw: string): string {
  const parsed = parseRepoFullName(raw)
  if (!parsed) {
    throw new Error('Invalid repository identifier')
  }
  return parsed.fullName
}

function assertItemNumber(n: number): string {
  const numVal = Math.floor(n)
  if (!Number.isFinite(numVal) || numVal <= 0) {
    throw new Error('Invalid PR or issue number')
  }
  return String(numVal)
}

function parseGhLabels(raw: object | undefined): string[] {
  const list = asArray(raw)
  if (!list) {
    return []
  }
  const out: string[] = []
  for (const item of list) {
    const name = str(asRec(item), 'name')
    if (name) {
      out.push(name)
    }
  }
  return out
}

function parseGhComments(raw: object | undefined): CodeHostComment[] {
  const list = asArray(raw)
  if (!list) {
    return []
  }
  const out: CodeHostComment[] = []
  for (let i = 0; i < list.length; i++) {
    const r = asRec(list[i])
    if (r) {
      out.push({
        id: i + 1,
        author: str(asRec(r['author']), 'login'),
        body: str(r, 'body'),
        createdAt: str(r, 'createdAt'),
        htmlUrl: str(r, 'url')
      })
    }
  }
  return out
}

function parseGhStatePr(raw: string): 'open' | 'closed' | 'merged' {
  const upper = raw.toUpperCase()
  return upper === 'MERGED' ? 'merged' : upper === 'CLOSED' ? 'closed' : 'open'
}

function parseGhPrSummaryRec(
  r: Record<string, object>,
  repoFullName: string
): CodeHostPullRequestSummary | null {
  const number = num(r, 'number')
  if (number <= 0) {
    return null
  }
  const commentArr = asArray(r['comments'])
  return {
    number,
    title: str(r, 'title'),
    state: parseGhStatePr(str(r, 'state')),
    draft: typeof r['isDraft'] === 'boolean' ? Boolean(r['isDraft']) : false,
    author: str(asRec(r['author']), 'login'),
    headRef: str(r, 'headRefName'),
    headSha: str(r, 'headRefOid'),
    baseRef: str(r, 'baseRefName'),
    htmlUrl: str(r, 'url'),
    updatedAt: str(r, 'updatedAt'),
    commentsCount: commentArr ? commentArr.length : 0,
    labels: parseGhLabels(r['labels']),
    repoFullName
  }
}

export function buildGhAuthStatusArgv(): string[] {
  return ['gh', 'auth', 'status']
}

export function buildGhPrListArgv(repoFullName: string, state: 'open' | 'closed'): string[] {
  return [
    'gh',
    'pr',
    'list',
    '-R',
    assertRepo(repoFullName),
    '--state',
    state,
    '--limit',
    '30',
    '--json',
    'number,title,state,isDraft,author,headRefName,headRefOid,baseRefName,url,updatedAt,comments,labels'
  ]
}

export function buildGhIssueListArgv(repoFullName: string, state: 'open' | 'closed'): string[] {
  return [
    'gh',
    'issue',
    'list',
    '-R',
    assertRepo(repoFullName),
    '--state',
    state,
    '--limit',
    '30',
    '--json',
    'number,title,state,author,url,updatedAt,comments,labels'
  ]
}

export function buildGhPrViewArgv(repoFullName: string, prNumber: number): string[] {
  return [
    'gh',
    'pr',
    'view',
    assertItemNumber(prNumber),
    '-R',
    assertRepo(repoFullName),
    '--json',
    'number,title,state,isDraft,author,headRefName,headRefOid,baseRefName,url,updatedAt,body,additions,deletions,changedFiles,mergeStateStatus,comments,labels,files,statusCheckRollup'
  ]
}

export function buildGhIssueViewArgv(repoFullName: string, issueNumber: number): string[] {
  return [
    'gh',
    'issue',
    'view',
    assertItemNumber(issueNumber),
    '-R',
    assertRepo(repoFullName),
    '--json',
    'number,title,state,author,url,updatedAt,body,comments,labels'
  ]
}

export function parseGhPrList(
  jsonText: string,
  repoFullName: string
): CodeHostPullRequestSummary[] {
  const list = asArray(JSON.parse(jsonText))
  if (!list) {
    return []
  }
  const out: CodeHostPullRequestSummary[] = []
  for (const item of list) {
    const r = asRec(item)
    const parsed = r ? parseGhPrSummaryRec(r, repoFullName) : null
    if (parsed) {
      out.push(parsed)
    }
  }
  return out
}

export function parseGhIssueList(jsonText: string, repoFullName: string): CodeHostIssueSummary[] {
  const list = asArray(JSON.parse(jsonText))
  if (!list) {
    return []
  }
  const out: CodeHostIssueSummary[] = []
  for (const item of list) {
    const r = asRec(item)
    const number = num(r, 'number')
    if (r && number > 0) {
      const commentArr = asArray(r['comments'])
      out.push({
        number,
        title: str(r, 'title'),
        state: str(r, 'state').toUpperCase() === 'CLOSED' ? 'closed' : 'open',
        author: str(asRec(r['author']), 'login'),
        htmlUrl: str(r, 'url'),
        updatedAt: str(r, 'updatedAt'),
        commentsCount: commentArr ? commentArr.length : 0,
        labels: parseGhLabels(r['labels']),
        repoFullName
      })
    }
  }
  return out
}

export function parseGhPrView(jsonText: string, repoFullName: string): GhPrViewBundle | null {
  const r = asRec(JSON.parse(jsonText))
  const summary = r ? parseGhPrSummaryRec(r, repoFullName) : null
  if (!r || !summary) {
    return null
  }
  const files: CodeHostChangedFile[] = []
  const rawFiles = asArray(r['files']) ?? []
  for (const item of rawFiles) {
    const f = asRec(item)
    if (f && str(f, 'path')) {
      files.push({
        filename: str(f, 'path'),
        status: 'modified',
        additions: num(f, 'additions'),
        deletions: num(f, 'deletions'),
        patch: '',
        previousFilename: ''
      })
    }
  }
  const checks: CodeHostCheckRun[] = []
  const rawChecks = asArray(r['statusCheckRollup']) ?? []
  for (let i = 0; i < rawChecks.length; i++) {
    const c = asRec(rawChecks[i])
    const name = str(c, 'name') || str(c, 'context')
    if (c && name) {
      const rawStatus = (str(c, 'status') || 'completed').toLowerCase()
      const rawConc = (str(c, 'conclusion') || str(c, 'state')).toLowerCase()
      checks.push({
        id: i + 1,
        name,
        status: rawStatus,
        conclusion: rawConc,
        htmlUrl: str(c, 'detailsUrl')
      })
    }
  }
  return {
    detail: {
      ...summary,
      body: str(r, 'body'),
      additions: num(r, 'additions'),
      deletions: num(r, 'deletions'),
      changedFiles: num(r, 'changedFiles') || files.length,
      mergeableState: str(r, 'mergeStateStatus').toLowerCase()
    },
    files,
    checks,
    comments: parseGhComments(r['comments'])
  }
}

export function parseGhIssueView(jsonText: string, repoFullName: string): GhIssueViewBundle | null {
  const r = asRec(JSON.parse(jsonText))
  const number = num(r, 'number')
  if (!r || number <= 0) {
    return null
  }
  const comments = parseGhComments(r['comments'])
  return {
    detail: {
      number,
      title: str(r, 'title'),
      state: str(r, 'state').toUpperCase() === 'CLOSED' ? 'closed' : 'open',
      author: str(asRec(r['author']), 'login'),
      htmlUrl: str(r, 'url'),
      updatedAt: str(r, 'updatedAt'),
      commentsCount: comments.length,
      labels: parseGhLabels(r['labels']),
      repoFullName,
      body: str(r, 'body')
    },
    comments
  }
}
