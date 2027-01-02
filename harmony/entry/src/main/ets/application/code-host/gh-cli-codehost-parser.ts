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
import type { GitHubSearchScope } from './github-remote-discovery'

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
  // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: guarded non-null non-array object below
  return val && typeof val === 'object' && !Array.isArray(val)
    ? (val as Record<string, object>)
    : null
}

function asArray(val: object | null | undefined): object[] | null {
  // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: guarded by Array.isArray below
  return Array.isArray(val) ? (val as object[]) : null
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
  return (asArray(raw) ?? []).map((item) => str(asRec(item), 'name')).filter((n) => n.length > 0)
}

function parseGhComments(raw: object | undefined): CodeHostComment[] {
  return (asArray(raw) ?? [])
    .map((item, i) => {
      const r = asRec(item)
      return r
        ? {
            id: i + 1,
            author: str(asRec(r['author']), 'login'),
            body: str(r, 'body'),
            createdAt: str(r, 'createdAt'),
            htmlUrl: str(r, 'url')
          }
        : null
    })
    .filter((c): c is CodeHostComment => c !== null)
}

function parseGhStatePr(raw: string): 'open' | 'closed' | 'merged' {
  const upper = raw.toUpperCase()
  return upper === 'MERGED' ? 'merged' : upper === 'CLOSED' ? 'closed' : 'open'
}

function parseGhBaseItem(r: Record<string, object>, repoFullName: string, fromSearch: boolean) {
  const number = num(r, 'number')
  const commentArr = fromSearch ? null : asArray(r['comments'])
  return number <= 0
    ? null
    : {
        number,
        title: str(r, 'title'),
        author: str(asRec(r['author']), 'login'),
        htmlUrl: str(r, 'url'),
        updatedAt: str(r, 'updatedAt'),
        commentsCount: fromSearch ? num(r, 'commentsCount') : commentArr ? commentArr.length : 0,
        labels: parseGhLabels(r['labels']),
        repoFullName: repoFullName || str(asRec(r['repository']), 'nameWithOwner')
      }
}

function parseGhPrSummaryRec(
  r: Record<string, object>,
  repoFullName: string,
  fromSearch: boolean = false
): CodeHostPullRequestSummary | null {
  const base = parseGhBaseItem(r, repoFullName, fromSearch)
  return base
    ? {
        ...base,
        state: parseGhStatePr(str(r, 'state')),
        draft: typeof r['isDraft'] === 'boolean' ? Boolean(r['isDraft']) : false,
        headRef: fromSearch ? '' : str(r, 'headRefName'),
        headSha: fromSearch ? '' : str(r, 'headRefOid'),
        baseRef: fromSearch ? '' : str(r, 'baseRefName')
      }
    : null
}

function parseGhIssueSummaryRec(
  r: Record<string, object>,
  repoFullName: string,
  fromSearch: boolean = false
): CodeHostIssueSummary | null {
  const base = parseGhBaseItem(r, repoFullName, fromSearch)
  return base
    ? { ...base, state: str(r, 'state').toUpperCase() === 'CLOSED' ? 'closed' : 'open' }
    : null
}

function parseGhList<T>(jsonText: string, map: (r: Record<string, object>) => T | null): T[] {
  return (asArray(JSON.parse(jsonText)) ?? [])
    .map((item) => {
      const r = asRec(item)
      return r ? map(r) : null
    })
    .filter((v): v is T => v !== null)
}

export function buildGhAuthStatusArgv(): string[] {
  return ['gh', 'auth', 'status']
}

function buildGhListArgv(
  kind: 'pr' | 'issue',
  repo: string,
  state: 'open' | 'closed',
  fields: string
): string[] {
  return [
    'gh',
    kind,
    'list',
    '-R',
    assertRepo(repo),
    '--state',
    state,
    '--limit',
    '30',
    '--json',
    fields
  ]
}

function buildGhViewArgv(
  kind: 'pr' | 'issue',
  repo: string,
  numVal: number,
  fields: string
): string[] {
  return ['gh', kind, 'view', assertItemNumber(numVal), '-R', assertRepo(repo), '--json', fields]
}

function buildGhSearchArgv(
  kind: 'prs' | 'issues',
  scope: GitHubSearchScope,
  state: 'open' | 'closed',
  fields: string
): string[] {
  const flag =
    kind === 'prs' && scope === 'review_requested'
      ? '--review-requested=@me'
      : scope === 'authored'
        ? '--author=@me'
        : '--involves=@me'
  return [
    'gh',
    'search',
    kind,
    '--state',
    state,
    '--limit',
    '30',
    '--sort',
    'updated',
    '--order',
    'desc',
    '--json',
    fields,
    flag
  ]
}

const PR_LIST_FIELDS =
  'number,title,state,isDraft,author,headRefName,headRefOid,baseRefName,url,updatedAt,comments,labels'
const ISSUE_LIST_FIELDS = 'number,title,state,author,url,updatedAt,comments,labels'
const PR_VIEW_FIELDS = `${PR_LIST_FIELDS},body,additions,deletions,changedFiles,mergeStateStatus,files,statusCheckRollup`
const ISSUE_VIEW_FIELDS = 'number,title,state,author,url,updatedAt,body,comments,labels'
const PR_SEARCH_FIELDS =
  'number,title,state,isDraft,author,repository,url,updatedAt,commentsCount,labels'
const ISSUE_SEARCH_FIELDS =
  'number,title,state,author,repository,url,updatedAt,commentsCount,labels'

export function buildGhPrListArgv(repoFullName: string, state: 'open' | 'closed'): string[] {
  return buildGhListArgv('pr', repoFullName, state, PR_LIST_FIELDS)
}
export function buildGhIssueListArgv(repoFullName: string, state: 'open' | 'closed'): string[] {
  return buildGhListArgv('issue', repoFullName, state, ISSUE_LIST_FIELDS)
}
export function buildGhPrViewArgv(repoFullName: string, prNumber: number): string[] {
  return buildGhViewArgv('pr', repoFullName, prNumber, PR_VIEW_FIELDS)
}
export function buildGhIssueViewArgv(repoFullName: string, issueNumber: number): string[] {
  return buildGhViewArgv('issue', repoFullName, issueNumber, ISSUE_VIEW_FIELDS)
}
export function buildGhSearchPrsArgv(
  scope: GitHubSearchScope,
  stateFilter: 'open' | 'closed'
): string[] {
  return buildGhSearchArgv('prs', scope, stateFilter, PR_SEARCH_FIELDS)
}
export function buildGhSearchIssuesArgv(
  scope: GitHubSearchScope,
  stateFilter: 'open' | 'closed'
): string[] {
  return buildGhSearchArgv('issues', scope, stateFilter, ISSUE_SEARCH_FIELDS)
}

export function parseGhPrList(
  jsonText: string,
  repoFullName: string
): CodeHostPullRequestSummary[] {
  return parseGhList(jsonText, (r) => parseGhPrSummaryRec(r, repoFullName))
}

export function parseGhIssueList(jsonText: string, repoFullName: string): CodeHostIssueSummary[] {
  return parseGhList(jsonText, (r) => parseGhIssueSummaryRec(r, repoFullName))
}

export function parseGhSearchPrList(jsonText: string): CodeHostPullRequestSummary[] {
  return parseGhList(jsonText, (r) => parseGhPrSummaryRec(r, '', true))
}

export function parseGhSearchIssueList(jsonText: string): CodeHostIssueSummary[] {
  return parseGhList(jsonText, (r) => parseGhIssueSummaryRec(r, '', true))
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
  const summary = r ? parseGhIssueSummaryRec(r, repoFullName) : null
  if (!r || !summary) {
    return null
  }
  const comments = parseGhComments(r['comments'])
  return {
    detail: { ...summary, commentsCount: comments.length, body: str(r, 'body') },
    comments
  }
}
