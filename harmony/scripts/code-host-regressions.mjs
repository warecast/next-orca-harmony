import assert from 'node:assert/strict'
import { buildCodeHostAgentPrompt } from '../entry/src/main/ets/application/code-host/code-host-agent-handoff.ts'
import {
  deriveWebBaseUrlFromApi,
  normalizeGitHubApiBaseUrl,
  parseRepoFullName,
  redactCodeHostSecrets,
  summarizeCheckRuns
} from '../entry/src/main/ets/application/code-host/code-host-types.ts'
import {
  buildGhAuthStatusArgv,
  buildGhIssueListArgv,
  buildGhIssueViewArgv,
  buildGhPrListArgv,
  buildGhPrViewArgv,
  buildGhSearchIssuesArgv,
  buildGhSearchPrsArgv,
  parseGhIssueList,
  parseGhIssueView,
  parseGhPrList,
  parseGhPrView,
  parseGhSearchIssueList,
  parseGhSearchPrList
} from '../entry/src/main/ets/application/code-host/gh-cli-codehost-parser.ts'
import {
  buildGitHubAutoSearchQuery,
  discoverReposFromWorkspaces,
  parseGitHubRepoFromRemoteUrl
} from '../entry/src/main/ets/application/code-host/github-remote-discovery.ts'
import {
  parseGitHubChangedFiles,
  parseGitHubCheckRuns,
  parseGitHubComments,
  parseGitHubIssueDetail,
  parseGitHubIssueList,
  parseGitHubPullRequestDetail,
  parseGitHubPullRequestSummary,
  parseGitHubRepoList,
  parseGitHubSearchIssues,
  parseGitHubSearchPullRequests,
  parseGitHubUserLogin
} from '../entry/src/main/ets/application/code-host/github-rest-parsers.ts'

// API base URL validation & web derivation.
assert.equal(normalizeGitHubApiBaseUrl(''), 'https://api.github.com')
assert.equal(
  normalizeGitHubApiBaseUrl('https://git.corp.example/api/v3/'),
  'https://git.corp.example/api/v3'
)
assert.equal(deriveWebBaseUrlFromApi('https://api.github.com'), 'https://github.com')
assert.equal(deriveWebBaseUrlFromApi('https://git.corp.example/api/v3'), 'https://git.corp.example')
assert.throws(() => normalizeGitHubApiBaseUrl('http://api.github.com'))
assert.throws(() => normalizeGitHubApiBaseUrl('https://api.github.com?foo=1'))
assert.throws(() => normalizeGitHubApiBaseUrl('https://api.github.com#frag'))

// Repo identifier parsing.
assert.deepEqual(parseRepoFullName('warecast/next-orca-harmony'), {
  owner: 'warecast',
  repo: 'next-orca-harmony',
  fullName: 'warecast/next-orca-harmony'
})
assert.deepEqual(parseRepoFullName('git@github.com:warecast/next-orca-harmony.git'), {
  owner: 'warecast',
  repo: 'next-orca-harmony',
  fullName: 'warecast/next-orca-harmony'
})
assert.equal(parseRepoFullName('not valid'), null)

// Secret redaction (build fake tokens dynamically so public-boundary-guard stays clean).
const fakeGhp = ['ghp', '1234567890abcdefghijklmnop'].join('_')
const fakePat = ['github', 'pat', '11ABCDE', '1234567890abcdef'].join('_')
assert.equal(redactCodeHostSecrets(`failed ${fakeGhp}`).includes(fakeGhp), false)
assert.equal(redactCodeHostSecrets(`failed ${fakePat}`).includes(fakePat), false)
assert.equal(
  redactCodeHostSecrets('Authorization: Bearer supersecretvalue123').includes(
    'supersecretvalue123'
  ),
  false
)

// GitHub response parsers.
assert.equal(parseGitHubUserLogin({ login: 'octocat' }), 'octocat')

const prRaw = {
  number: 42,
  title: 'Add SourceControlPort',
  state: 'open',
  draft: true,
  user: { login: 'dev' },
  head: { ref: 'feat/sc', sha: 'deadbeef' },
  base: { ref: 'main' },
  html_url: 'https://github.com/org/repo/pull/42',
  updated_at: '2026-12-31T01:00:00Z',
  comments: 3,
  labels: [{ name: 'enhancement' }],
  body: 'Decouples source control',
  additions: 120,
  deletions: 40,
  changed_files: 5,
  mergeable_state: 'clean'
}
const pr = parseGitHubPullRequestSummary(prRaw, 'org/repo')
assert.ok(pr)
assert.equal(pr.number, 42)
assert.equal(pr.draft, true)
assert.equal(pr.headRef, 'feat/sc')
assert.deepEqual(pr.labels, ['enhancement'])

const prDetail = parseGitHubPullRequestDetail(prRaw, 'org/repo')
assert.ok(prDetail)
assert.equal(prDetail.changedFiles, 5)
assert.equal(prDetail.additions, 120)

const mergedPr = parseGitHubPullRequestSummary(
  { ...prRaw, state: 'closed', merged_at: '2026-12-31T02:00:00Z' },
  'org/repo'
)
assert.equal(mergedPr?.state, 'merged')

// Checks summary.
const checks = parseGitHubCheckRuns({
  check_runs: [
    {
      id: 1,
      name: 'build',
      status: 'completed',
      conclusion: 'success',
      html_url: 'https://example.com/1'
    },
    {
      id: 2,
      name: 'lint',
      status: 'completed',
      conclusion: 'failure',
      html_url: 'https://example.com/2'
    },
    { id: 3, name: 'e2e', status: 'in_progress', conclusion: '', html_url: 'https://example.com/3' }
  ]
})
assert.equal(checks.length, 3)
assert.deepEqual(summarizeCheckRuns(checks), {
  total: 3,
  passed: 1,
  failed: 1,
  pending: 1,
  overall: 'fail'
})

// Files & comments.
const files = parseGitHubChangedFiles([
  {
    filename: 'src/a.ts',
    status: 'modified',
    additions: 4,
    deletions: 2,
    patch: '@@ -1 +1 @@\n-a\n+b'
  }
])
assert.equal(files.length, 1)
assert.equal(files[0].additions, 4)

const comments = parseGitHubComments([
  {
    id: 7,
    user: { login: 'rev' },
    body: 'LGTM',
    created_at: '2026-12-31T01:00:00Z',
    html_url: 'https://example.com/c7'
  }
])
assert.equal(comments.length, 1)
assert.equal(comments[0].author, 'rev')

// Issues list must exclude PR entries containing pull_request key.
const issues = parseGitHubIssueList(
  [
    {
      number: 1,
      title: 'Real issue',
      state: 'open',
      user: { login: 'u1' },
      comments: 1,
      labels: []
    },
    {
      number: 2,
      title: 'Actually a PR',
      state: 'open',
      pull_request: { url: 'x' },
      user: { login: 'u2' }
    }
  ],
  'org/repo'
)
assert.equal(issues.length, 1)
assert.equal(issues[0].number, 1)

const issueDetail = parseGitHubIssueDetail(
  {
    number: 1,
    title: 'Real issue',
    state: 'open',
    body: 'Bug details',
    user: { login: 'u1' },
    comments: 1,
    labels: []
  },
  'org/repo'
)
assert.equal(issueDetail?.body, 'Bug details')

// Agent handoff prompt formatting.
const prPrompt = buildCodeHostAgentPrompt(
  {
    kind: 'pr',
    repoFullName: 'org/repo',
    number: 9,
    title: 'Fix race condition',
    url: 'https://github.com/org/repo/pull/9',
    body: 'x'.repeat(200),
    headRef: 'fix/race',
    baseRef: 'main'
  },
  120
)
assert.ok(prPrompt.includes('[PR] org/repo#9: Fix race condition'))
assert.ok(prPrompt.includes('Branch: fix/race -> main'))
assert.ok(prPrompt.includes('…'))

const issuePrompt = buildCodeHostAgentPrompt({
  kind: 'issue',
  repoFullName: 'org/repo',
  number: 10,
  title: 'Crash on resume',
  url: 'https://github.com/org/repo/issues/10',
  body: 'Steps to reproduce'
})
assert.ok(issuePrompt.includes('[Issue] org/repo#10: Crash on resume'))
assert.ok(issuePrompt.includes('investigate this issue'))

// Host gh CLI argv validation & parsers.
assert.deepEqual(buildGhAuthStatusArgv(), ['gh', 'auth', 'status'])
assert.throws(() => buildGhPrListArgv('invalid repo!', 'open'))
assert.throws(() => buildGhPrViewArgv('org/repo', 0))
assert.equal(buildGhPrListArgv('org/repo', 'open')[0], 'gh')
assert.equal(buildGhIssueListArgv('org/repo', 'closed')[0], 'gh')
assert.equal(buildGhPrViewArgv('org/repo', 12)[2], 'view')
assert.equal(buildGhIssueViewArgv('org/repo', 13)[2], 'view')

const ghPrList = parseGhPrList(
  JSON.stringify([
    {
      number: 12,
      title: 'CLI PR',
      state: 'MERGED',
      isDraft: false,
      author: { login: 'alice' },
      headRefName: 'feat/cli',
      headRefOid: 'abc',
      baseRefName: 'main',
      url: 'https://github.com/org/repo/pull/12',
      updatedAt: '2026-12-31T01:00:00Z',
      comments: [{ body: 'hi' }],
      labels: [{ name: 'ready' }]
    }
  ]),
  'org/repo'
)
assert.equal(ghPrList.length, 1)
assert.equal(ghPrList[0].state, 'merged')
assert.equal(ghPrList[0].commentsCount, 1)

const ghPrBundle = parseGhPrView(
  JSON.stringify({
    number: 12,
    title: 'CLI PR',
    state: 'OPEN',
    isDraft: true,
    author: { login: 'alice' },
    headRefName: 'feat/cli',
    headRefOid: 'abc',
    baseRefName: 'main',
    url: 'https://github.com/org/repo/pull/12',
    updatedAt: '2026-12-31T01:00:00Z',
    body: 'Details',
    additions: 10,
    deletions: 2,
    changedFiles: 1,
    mergeStateStatus: 'CLEAN',
    comments: [{ author: { login: 'bob' }, body: 'Looks good', createdAt: 't', url: 'u' }],
    labels: [{ name: 'wip' }],
    files: [{ path: 'src/a.ts', additions: 10, deletions: 2 }],
    statusCheckRollup: [{ name: 'ci', status: 'COMPLETED', conclusion: 'SUCCESS', detailsUrl: 'd' }]
  }),
  'org/repo'
)
assert.ok(ghPrBundle)
assert.equal(ghPrBundle.files.length, 1)
assert.equal(ghPrBundle.checks[0].conclusion, 'success')
assert.equal(ghPrBundle.comments[0].author, 'bob')

const ghIssues = parseGhIssueList(
  JSON.stringify([
    {
      number: 5,
      title: 'CLI issue',
      state: 'OPEN',
      author: { login: 'carol' },
      url: 'u',
      updatedAt: 't',
      comments: [],
      labels: []
    }
  ]),
  'org/repo'
)
assert.equal(ghIssues.length, 1)
const ghIssueBundle = parseGhIssueView(
  JSON.stringify({
    number: 5,
    title: 'CLI issue',
    state: 'CLOSED',
    author: { login: 'carol' },
    url: 'u',
    updatedAt: 't',
    body: 'Full body',
    comments: [],
    labels: []
  }),
  'org/repo'
)
assert.equal(ghIssueBundle?.detail.state, 'closed')
assert.equal(ghIssueBundle?.detail.body, 'Full body')

// Host gh CLI search argv builders & parsers.
assert.deepEqual(buildGhSearchPrsArgv('all', 'open'), [
  'gh',
  'search',
  'prs',
  '--state',
  'open',
  '--limit',
  '30',
  '--sort',
  'updated',
  '--order',
  'desc',
  '--json',
  'number,title,state,isDraft,author,repository,url,updatedAt,commentsCount,labels',
  '--involves=@me'
])
assert.ok(buildGhSearchPrsArgv('review_requested', 'open').includes('--review-requested=@me'))
assert.ok(buildGhSearchPrsArgv('authored', 'closed').includes('--author=@me'))
assert.ok(buildGhSearchPrsArgv('repo', 'open').includes('--involves=@me'))

assert.deepEqual(buildGhSearchIssuesArgv('all', 'open'), [
  'gh',
  'search',
  'issues',
  '--state',
  'open',
  '--limit',
  '30',
  '--sort',
  'updated',
  '--order',
  'desc',
  '--json',
  'number,title,state,author,repository,url,updatedAt,commentsCount,labels',
  '--involves=@me'
])
assert.ok(buildGhSearchIssuesArgv('authored', 'closed').includes('--author=@me'))
assert.ok(buildGhSearchIssuesArgv('review_requested', 'open').includes('--involves=@me'))

const ghSearchPrs = parseGhSearchPrList(
  JSON.stringify([
    {
      number: 101,
      title: 'Search open PR',
      state: 'OPEN',
      isDraft: true,
      author: { login: 'alice' },
      repository: { nameWithOwner: 'podpilot/core' },
      url: 'https://github.com/podpilot/core/pull/101',
      updatedAt: '2026-12-31T01:00:00Z',
      commentsCount: 5,
      labels: [{ name: 'harmony' }, { name: 'ui' }]
    },
    {
      number: 102,
      title: 'Search merged PR',
      state: 'MERGED',
      isDraft: false,
      author: { login: 'bob' },
      repository: { nameWithOwner: 'podpilot/tsnet-go' },
      url: 'https://github.com/podpilot/tsnet-go/pull/102',
      updatedAt: '2026-12-30T01:00:00Z',
      commentsCount: 0,
      labels: []
    },
    {
      number: 0,
      title: 'Invalid PR number skipped',
      state: 'OPEN',
      repository: { nameWithOwner: 'podpilot/core' }
    }
  ])
)
assert.equal(ghSearchPrs.length, 2)
assert.equal(ghSearchPrs[0].repoFullName, 'podpilot/core')
assert.equal(ghSearchPrs[0].state, 'open')
assert.equal(ghSearchPrs[0].draft, true)
assert.equal(ghSearchPrs[0].author, 'alice')
assert.equal(ghSearchPrs[0].commentsCount, 5)
assert.deepEqual(ghSearchPrs[0].labels, ['harmony', 'ui'])
assert.equal(ghSearchPrs[1].repoFullName, 'podpilot/tsnet-go')
assert.equal(ghSearchPrs[1].state, 'merged')

assert.deepEqual(parseGhSearchPrList('{"items":[]}'), [])
assert.deepEqual(parseGhSearchPrList('[]'), [])

const ghSearchIssues = parseGhSearchIssueList(
  JSON.stringify([
    {
      number: 201,
      title: 'Search open issue',
      state: 'OPEN',
      author: { login: 'carol' },
      repository: { nameWithOwner: 'podpilot/core' },
      url: 'https://github.com/podpilot/core/issues/201',
      updatedAt: '2026-12-31T02:00:00Z',
      commentsCount: 3,
      labels: [{ name: 'bug' }]
    },
    {
      number: 202,
      title: 'Search closed issue',
      state: 'CLOSED',
      author: { login: 'dave' },
      repository: { nameWithOwner: 'podpilot/push-gateway' },
      url: 'https://github.com/podpilot/push-gateway/issues/202',
      updatedAt: '2026-12-29T02:00:00Z',
      commentsCount: 1,
      labels: []
    },
    {
      number: -1,
      title: 'Invalid issue number skipped',
      state: 'OPEN',
      repository: { nameWithOwner: 'podpilot/core' }
    }
  ])
)
assert.equal(ghSearchIssues.length, 2)
assert.equal(ghSearchIssues[0].repoFullName, 'podpilot/core')
assert.equal(ghSearchIssues[0].state, 'open')
assert.equal(ghSearchIssues[0].author, 'carol')
assert.equal(ghSearchIssues[0].commentsCount, 3)
assert.deepEqual(ghSearchIssues[0].labels, ['bug'])
assert.equal(ghSearchIssues[1].repoFullName, 'podpilot/push-gateway')
assert.equal(ghSearchIssues[1].state, 'closed')
assert.deepEqual(parseGhSearchIssueList('{}'), [])

// Remote URL discovery & GHES host filtering.
assert.equal(parseGitHubRepoFromRemoteUrl('git@github.com:podpilot/core.git'), 'podpilot/core')
assert.equal(parseGitHubRepoFromRemoteUrl('https://github.com/podpilot/core.git'), 'podpilot/core')
assert.equal(
  parseGitHubRepoFromRemoteUrl('ssh://git@github.com:22/podpilot/core.git'),
  'podpilot/core'
)
assert.equal(parseGitHubRepoFromRemoteUrl('https://gitlab.example.com/podpilot/core.git'), null)
assert.equal(
  parseGitHubRepoFromRemoteUrl('https://git.corp.example/org/app.git', 'git.corp.example'),
  'org/app'
)

const discovered = discoverReposFromWorkspaces([
  {
    id: 'orca:h1:/a',
    hostId: 'h1',
    hostName: 'Host 1',
    backend: 'orca',
    path: '/a',
    normalizedPath: '/a',
    displayName: 'core',
    repoName: 'core',
    branch: 'main',
    isWorktree: false,
    originRemoteUrl: 'git@github.com:podpilot/core.git',
    agentCount: 1,
    needsYouCount: 0,
    workingCount: 0,
    errorCount: 0,
    lastActivityAt: 1,
    sessionKeys: []
  },
  {
    id: 'tmux:h2:/b',
    hostId: 'h2',
    hostName: 'Host 2',
    backend: 'tmux',
    path: '/b',
    normalizedPath: '/b',
    displayName: 'core-wt',
    repoName: 'core',
    branch: 'feat',
    isWorktree: true,
    originRemoteUrl: 'https://github.com/PODPILOT/core',
    agentCount: 1,
    needsYouCount: 0,
    workingCount: 0,
    errorCount: 0,
    lastActivityAt: 2,
    sessionKeys: []
  },
  {
    id: 'ssh:h3:/c',
    hostId: 'h3',
    hostName: 'Host 3',
    backend: 'ssh',
    path: '/c',
    normalizedPath: '/c',
    displayName: 'other',
    repoName: 'other',
    branch: 'main',
    isWorktree: false,
    originRemoteUrl: 'https://gitlab.com/other/repo.git',
    agentCount: 0,
    needsYouCount: 0,
    workingCount: 0,
    errorCount: 0,
    lastActivityAt: 3,
    sessionKeys: []
  }
])
assert.equal(discovered.length, 1)
assert.equal(discovered[0].fullName, 'podpilot/core')
assert.equal(discovered[0].source, 'workspace_origin')

// Zero-manual-pick auto search query builder.
assert.equal(buildGitHubAutoSearchQuery('pr', 'open', 'all'), 'is:pr is:open involves:@me')
assert.equal(
  buildGitHubAutoSearchQuery('pr', 'open', 'review_requested'),
  'is:pr is:open review-requested:@me'
)
assert.equal(
  buildGitHubAutoSearchQuery('issue', 'closed', 'authored'),
  'is:issue is:closed author:@me'
)
assert.equal(
  buildGitHubAutoSearchQuery('pr', 'open', 'repo', 'podpilot/core'),
  'is:pr is:open repo:podpilot/core'
)
assert.equal(
  buildGitHubAutoSearchQuery('pr', 'open', 'repo', 'invalid repo!'),
  'is:pr is:open involves:@me'
)

// Search & repo list parsers.
assert.deepEqual(
  parseGitHubRepoList([
    { full_name: 'podpilot/core' },
    { full_name: 'PODPILOT/core' },
    { full_name: 'podpilot/tsnet-go' },
    { missing: true }
  ]),
  ['podpilot/core', 'podpilot/tsnet-go']
)

const searchPrs = parseGitHubSearchPullRequests({
  items: [
    {
      number: 148,
      title: 'Polish code workbench',
      state: 'open',
      draft: false,
      repository_url: 'https://api.github.com/repos/podpilot/core',
      user: { login: 'alex' },
      html_url: 'https://github.com/podpilot/core/pull/148',
      updated_at: '2026-12-31T01:00:00Z',
      comments: 4,
      labels: [{ name: 'ui' }],
      pull_request: { url: 'https://api.github.com/repos/podpilot/core/pulls/148' }
    },
    {
      number: 63,
      title: 'Merged PR',
      state: 'closed',
      repository_url: 'https://api.github.com/repos/podpilot/tsnet-go',
      user: { login: 'li' },
      pull_request: { merged_at: '2026-12-31T02:00:00Z' }
    },
    {
      number: 99,
      title: 'Issue entry must be excluded',
      state: 'open',
      repository_url: 'https://api.github.com/repos/podpilot/core'
    }
  ]
})
assert.equal(searchPrs.length, 2)
assert.equal(searchPrs[0].repoFullName, 'podpilot/core')
assert.equal(searchPrs[0].state, 'open')
assert.equal(searchPrs[1].state, 'merged')

const searchIssues = parseGitHubSearchIssues({
  items: [
    {
      number: 152,
      title: 'Real search issue',
      state: 'open',
      repository_url: 'https://api.github.com/repos/podpilot/core',
      user: { login: 'alex' },
      comments: 2,
      labels: [{ name: 'bug' }]
    },
    {
      number: 148,
      title: 'PR must be excluded from issues',
      state: 'open',
      repository_url: 'https://api.github.com/repos/podpilot/core',
      pull_request: { url: 'x' }
    }
  ]
})
assert.equal(searchIssues.length, 1)
assert.equal(searchIssues[0].repoFullName, 'podpilot/core')
assert.equal(searchIssues[0].number, 152)

console.log('CodeHost types, redaction, discovery, and GitHub parser regressions passed')
