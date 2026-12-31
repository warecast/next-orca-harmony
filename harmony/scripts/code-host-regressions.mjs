import assert from 'node:assert/strict'
import {
  deriveWebBaseUrlFromApi,
  normalizeGitHubApiBaseUrl,
  parseRepoFullName,
  redactCodeHostSecrets,
  summarizeCheckRuns
} from '../entry/src/main/ets/application/code-host/code-host-types.ts'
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

// Secret redaction.
const fakeGhp = 'ghp_1234567890abcdefghijklmnop'
const fakePat = 'github_pat_11ABCDE_1234567890abcdef'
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

console.log('CodeHost types, redaction, and GitHub parser regressions passed')
