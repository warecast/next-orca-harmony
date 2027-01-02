import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import {
  assertSafeGitPath,
  buildGitBranchCompareArgv,
  buildGitBranchDiffArgv,
  buildGitCommitCompareArgv,
  buildGitCommitDiffArgv,
  buildGitDiffArgv,
  buildGitLogArgv,
  buildGitRemoteOriginArgv,
  buildGitShowToplevelArgv,
  buildGitStatusArgv,
  parseGitDiffNumstat,
  parseGitLogOutput,
  parseGitRemoteOriginUrl,
  parseGitStatusPorcelainV2
} from '../entry/src/main/ets/backends/core/git-cli-parser.ts'
import {
  FULL_SOURCE_CONTROL_CAPABILITIES,
  READ_ONLY_SOURCE_CONTROL_CAPABILITIES
} from '../entry/src/main/ets/backends/core/source-control-port.ts'
import {
  classifyGitActionAvailability,
  isFullGitObjectId,
  isSafeGitRef,
  mergeHistoryPageItems,
  normalizeGitBaseRef,
  resolveUnifiedDiffLineKind
} from '../entry/src/main/ets/features/source-control/source-control-model.ts'

// Capability preset invariants.
assert.equal(FULL_SOURCE_CONTROL_CAPABILITIES.canStage, true)
assert.equal(FULL_SOURCE_CONTROL_CAPABILITIES.canCommit, true)
assert.equal(FULL_SOURCE_CONTROL_CAPABILITIES.canSync, true)
assert.equal(READ_ONLY_SOURCE_CONTROL_CAPABILITIES.canStage, false)
assert.equal(READ_ONLY_SOURCE_CONTROL_CAPABILITIES.canCommit, false)
assert.equal(READ_ONLY_SOURCE_CONTROL_CAPABILITIES.canSync, false)
assert.equal(READ_ONLY_SOURCE_CONTROL_CAPABILITIES.canCompare, true)
assert.equal(READ_ONLY_SOURCE_CONTROL_CAPABILITIES.canHistory, true)

// Ref / OID validation guards (must reject flag-injection refs).
assert.equal(isSafeGitRef('main'), true)
assert.equal(isSafeGitRef('feature/pr-view'), true)
assert.equal(isSafeGitRef('origin/main'), true)
assert.equal(isSafeGitRef('v1.2.3+build1'), true)
assert.equal(isSafeGitRef('-u'), false)
assert.equal(isSafeGitRef('--upload-pack=sh'), false)
assert.equal(isSafeGitRef('   '), false)
assert.equal(isSafeGitRef('main;id'), false)
assert.equal(isSafeGitRef('main&&id'), false)
assert.equal(isSafeGitRef('main|cat'), false)
assert.equal(isSafeGitRef('main$(id)'), false)
assert.equal(isSafeGitRef('main`id`'), false)
assert.equal(isSafeGitRef('main..HEAD'), false)
assert.equal(isSafeGitRef('HEAD@{0}'), false)
assert.equal(isSafeGitRef('HEAD~1'), false)
assert.equal(isSafeGitRef('/refs/heads/main'), false)
assert.equal(isSafeGitRef('branch.lock'), false)
assert.equal(isSafeGitRef('main\nid'), false)
assert.equal(isSafeGitRef('main foo'), false)
assert.equal(isFullGitObjectId('a'.repeat(40)), true)
assert.equal(isFullGitObjectId('b'.repeat(64)), true)
assert.equal(isFullGitObjectId('abc1234'), false)

assert.equal(normalizeGitBaseRef('refs/heads/main'), 'main')
assert.equal(normalizeGitBaseRef('refs/remotes/origin/main'), 'origin/main')
assert.equal(normalizeGitBaseRef('main'), 'main')

// Action availability invariants.
const publishCase = classifyGitActionAvailability('feat/x', 0, 0, true, false, 0, 2, false, false)
assert.equal(publishCase.shouldPublish, true)
assert.equal(publishCase.canPush, true)
assert.equal(publishCase.canPull, false)
assert.equal(publishCase.canStageAll, true)
assert.equal(publishCase.canUnstageAll, false)

const busyCase = classifyGitActionAvailability('main', 2, 1, true, true, 1, 1, false, true)
assert.equal(busyCase.canFetch, false)
assert.equal(busyCase.canPush, false)
assert.equal(busyCase.canFastForward, false)

// History pagination de-duplication invariant.
const merged = mergeHistoryPageItems([{ id: '1' }, { id: '2' }], [{ id: '2' }, { id: '3' }])
assert.deepEqual(
  merged.map((item) => item.id),
  ['1', '2', '3']
)

// Diff line classification.
assert.equal(resolveUnifiedDiffLineKind('+++ b/file.ts'), 'context')
assert.equal(resolveUnifiedDiffLineKind('--- a/file.ts'), 'context')
assert.equal(resolveUnifiedDiffLineKind('@@ -1,2 +1,3 @@'), 'hunk')
assert.equal(resolveUnifiedDiffLineKind('+const a = 1'), 'add')
assert.equal(resolveUnifiedDiffLineKind('-const a = 0'), 'del')
assert.equal(resolveUnifiedDiffLineKind(' unchanged'), 'context')

// Git porcelain v2 status parser.
const status = parseGitStatusPorcelainV2(
  [
    '# branch.oid 0123456789abcdef0123456789abcdef01234567',
    '# branch.head feat/code-host',
    '# branch.upstream origin/feat/code-host',
    '# branch.ab +3 -1',
    '1 MM N... 100644 100644 100644 aaa bbb src/app.ts',
    '2 R. N... 100644 100644 100644 ccc ddd R100 src/new.ts\tsrc/old.ts',
    'u UU N... 100644 100644 100644 100644 aaa bbb ccc conflict.ts',
    '? untracked.md'
  ].join('\n')
)
assert.equal(status.branch, 'feat/code-host')
assert.equal(status.upstreamName, 'origin/feat/code-host')
assert.equal(status.hasUpstream, true)
assert.equal(status.ahead, 3)
assert.equal(status.behind, 1)
assert.deepEqual(status.changes, [
  { path: 'src/app.ts', status: 'M', staged: true },
  { path: 'src/app.ts', status: 'M', staged: false },
  { path: 'src/new.ts', status: 'R', staged: true },
  { path: 'conflict.ts', status: 'U', staged: false },
  { path: 'untracked.md', status: '?', staged: false }
])

// Git log parser & pagination (matches --format=%x1e%H... --shortstat).
const logStdout = [
  `\x1e${'a'.repeat(40)}\x1faaaaaaa\x1f${'b'.repeat(40)}\x1ffeat: one\x1fAlice\x1f1700000000`,
  ' 2 files changed, 10 insertions(+), 3 deletions(-)',
  `\x1e${'c'.repeat(40)}\x1fccccccc\x1f\x1ffix: two\x1fBob\x1f1700000100`,
  ' 1 file changed, 1 insertion(+)'
].join('\n')
const logPage = parseGitLogOutput(logStdout, 1, 0)
assert.equal(logPage.hasMore, true)
assert.equal(logPage.nextSkip, 1)
assert.equal(logPage.items.length, 1)
assert.equal(logPage.items[0].author, 'Alice')
assert.equal(logPage.items[0].files, 2)
assert.equal(logPage.items[0].insertions, 10)
assert.equal(logPage.items[0].deletions, 3)

// Git diff --numstat parser (including rename & binary).
const numstat = parseGitDiffNumstat(
  ['12\t4\tsrc/a.ts', '-\t-\tassets/logo.png', '3\t1\tsrc/{old => new}/b.ts'].join('\n')
)
assert.deepEqual(numstat, [
  { path: 'src/a.ts', status: 'M', oldPath: '', added: 12, removed: 4 },
  { path: 'assets/logo.png', status: 'M', oldPath: '', added: 0, removed: 0 },
  { path: 'src/new/b.ts', status: 'R', oldPath: 'src/old/b.ts', added: 3, removed: 1 }
])

// Remote origin URL parser (SSH, SCP, HTTPS, Enterprise).
assert.deepEqual(parseGitRemoteOriginUrl('git@github.com:warecast/next-orca-harmony.git'), {
  host: 'github.com',
  owner: 'warecast',
  repo: 'next-orca-harmony',
  rawUrl: 'git@github.com:warecast/next-orca-harmony.git'
})
assert.deepEqual(parseGitRemoteOriginUrl('ssh://git@git.example.com:2222/team/app.git'), {
  host: 'git.example.com',
  owner: 'team',
  repo: 'app',
  rawUrl: 'ssh://git@git.example.com:2222/team/app.git'
})
assert.deepEqual(parseGitRemoteOriginUrl('https://github.com/org/repo'), {
  host: 'github.com',
  owner: 'org',
  repo: 'repo',
  rawUrl: 'https://github.com/org/repo'
})
assert.equal(parseGitRemoteOriginUrl('not-a-remote'), null)

// Argv safety & injection rejection guards.
assert.equal(assertSafeGitPath('src/file.ts'), 'src/file.ts')
assert.throws(() => assertSafeGitPath('-u'))
assert.throws(() => assertSafeGitPath('../secret'))
assert.throws(() => assertSafeGitPath('a\0b'))
assert.deepEqual(buildGitDiffArgv('src/a.ts', true), ['git', 'diff', '--cached', '--', 'src/a.ts'])
assert.throws(() => buildGitDiffArgv('--output=/tmp/x', false))
assert.throws(() => buildGitBranchCompareArgv('--exec=sh'))
assert.throws(() => buildGitBranchCompareArgv('main;id'))
assert.throws(() => buildGitBranchCompareArgv('main$(id)'))
assert.throws(() => buildGitBranchCompareArgv('main..HEAD'))
assert.equal(buildGitBranchCompareArgv('main').at(-1), 'main...HEAD')
assert.deepEqual(buildGitStatusArgv(), ['git', 'status', '--porcelain=v2', '--branch'])
assert.deepEqual(buildGitRemoteOriginArgv(), ['git', 'remote', 'get-url', 'origin'])
assert.deepEqual(buildGitShowToplevelArgv(), ['git', 'rev-parse', '--show-toplevel'])
assert.equal(buildGitLogArgv(20, 40).at(-1), '--skip=40')
assert.equal(buildGitCommitCompareArgv('a'.repeat(40))[0], 'git')
assert.throws(() => buildGitCommitDiffArgv('short', '', 'a.ts'))
assert.equal(buildGitBranchDiffArgv('a'.repeat(40), 'b'.repeat(40), 'a.ts')[0], 'git')

// Go SSH read-only git allowlist & adapter boundary guards.
const goGitReadSrc = readFileSync(
  new URL('../tailscale-go/git_ssh_read.go', import.meta.url),
  'utf8'
)
assert.ok(goGitReadSrc.includes('func isSafeGitRef('), 'git_ssh_read.go must define isSafeGitRef')
assert.ok(
  goGitReadSrc.includes('func buildSafeGitSSHCommand('),
  'git_ssh_read.go must build quoted commands'
)
assert.ok(
  goGitReadSrc.includes('"--porcelain=v2"'),
  'git_ssh_read.go must allow status --porcelain=v2'
)
assert.ok(
  goGitReadSrc.includes('"--show-toplevel"'),
  'git_ssh_read.go must allow rev-parse --show-toplevel'
)
assert.ok(goGitReadSrc.includes('"get-url"'), 'git_ssh_read.go must allow remote get-url origin')
assert.ok(goGitReadSrc.includes('gitReadErrorTimeout'), 'git_ssh_read.go must enforce timeout')
assert.ok(goGitReadSrc.includes('cappedOutputWriter'), 'git_ssh_read.go must cap output size')
assert.ok(
  !/case\s+"(push|commit|checkout|reset|clean|config)"/.test(goGitReadSrc),
  'git_ssh_read.go must not allow mutating subcommands'
)

const sshScAdapterSrc = readFileSync(
  new URL('../entry/src/main/ets/backends/core/ssh-source-control-adapter.ets', import.meta.url),
  'utf8'
)
assert.ok(
  sshScAdapterSrc.includes('implements SourceControlPort'),
  'SshSourceControlAdapter must implement SourceControlPort'
)
assert.ok(
  sshScAdapterSrc.includes('READ_ONLY_SOURCE_CONTROL_CAPABILITIES'),
  'SshSourceControlAdapter must be read-only'
)
assert.ok(
  sshScAdapterSrc.includes('sshNativeGitRead'),
  'SshSourceControlAdapter must delegate to sshNativeGitRead'
)
assert.ok(
  !sshScAdapterSrc.includes('backends/orca'),
  'SshSourceControlAdapter must not import Orca backend'
)

console.log('SourceControlPort and source-control model regressions passed')
