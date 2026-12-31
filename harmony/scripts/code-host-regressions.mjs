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
  parseGhIssueList,
  parseGhIssueView,
  parseGhPrList,
  parseGhPrView
} from '../entry/src/main/ets/application/code-host/gh-cli-codehost-parser.ts'
import {
  parseGitHubChangedFiles,
  parseGitHubCheckRuns,
  parseGitHubComments,
  parseGitHubIssueDetail,
  parseGitHubIssueList,
  parseGitHubPullRequestDetail,
  parseGitHubPullRequestSummary,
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

console.log('CodeHost types, redaction, and GitHub parser regressions passed')
