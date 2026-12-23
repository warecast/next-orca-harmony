import assert from 'node:assert/strict'
import {
  buildGitFileStatsLabel,
  classifyGitActionAvailability,
  formatErrorText,
  formatRelativeCommitTime,
  formatShortCommitId,
  isBranchCompareDiffReady,
  isFullGitObjectId,
  isGitMethodUnsupportedMessage,
  isSafeGitRef,
  mergeHistoryPageItems,
  normalizeGitBaseRef,
  pickDefaultCompareBaseRef,
  resolveUnifiedDiffLineKind
} from '../entry/src/main/ets/features/source-control/source-control-model.ts'

const shaA = 'a'.repeat(40)
const shaB = 'b'.repeat(40)
const sha256 = 'c'.repeat(64)

assert.equal(isFullGitObjectId(shaA), true)
assert.equal(isFullGitObjectId(sha256), true)
assert.equal(isFullGitObjectId('abc1234'), false)
assert.equal(isFullGitObjectId('z'.repeat(40)), false)

assert.equal(isSafeGitRef('main'), true)
assert.equal(isSafeGitRef('origin/main'), true)
assert.equal(isSafeGitRef('--upload-pack=evil'), false)
assert.equal(isSafeGitRef('   '), false)

assert.equal(normalizeGitBaseRef('refs/heads/main'), 'main')
assert.equal(normalizeGitBaseRef('refs/remotes/origin/main'), 'origin/main')
assert.equal(normalizeGitBaseRef(' feature/sc '), 'feature/sc')

assert.equal(formatShortCommitId(shaA), 'aaaaaaa')
assert.equal(formatShortCommitId(shaA, 'custom9'), 'custom9')

const now = 1_700_000_000_000
assert.equal(formatRelativeCommitTime(null, now), '')
assert.equal(formatRelativeCommitTime(now - 20_000, now), 'just now')
assert.equal(formatRelativeCommitTime(now - 5 * 60_000, now), '5m ago')
assert.equal(formatRelativeCommitTime(now - 3 * 3600_000, now), '3h ago')
assert.equal(formatRelativeCommitTime(now - 4 * 86400_000, now), '4d ago')

const publishActions = classifyGitActionAvailability(
  'feat/x',
  0,
  0,
  true,
  false,
  0,
  2,
  false,
  false
)
assert.equal(publishActions.shouldPublish, true)
assert.equal(publishActions.canPush, true)
assert.equal(publishActions.canPull, false)
assert.equal(publishActions.canFastForward, false)
assert.equal(publishActions.canStageAll, true)
assert.equal(publishActions.canUnstageAll, false)

const behindActions = classifyGitActionAvailability('feat/x', 1, 3, true, true, 2, 0, false, false)
assert.equal(behindActions.shouldPublish, false)
assert.equal(behindActions.canPull, true)
assert.equal(behindActions.canFastForward, true)
assert.equal(behindActions.canPush, true)
assert.equal(behindActions.canStageAll, false)
assert.equal(behindActions.canUnstageAll, true)

const cappedBusy = classifyGitActionAvailability('feat/x', 0, 0, false, false, 0, 0, true, false)
assert.equal(cappedBusy.canStageAll, true)
assert.equal(cappedBusy.canPush, true)
assert.equal(cappedBusy.canPull, true)

const disabledBusy = classifyGitActionAvailability('feat/x', 2, 2, true, true, 1, 1, true, true)
assert.equal(disabledBusy.canFetch, false)
assert.equal(disabledBusy.canPull, false)
assert.equal(disabledBusy.canPush, false)
assert.equal(disabledBusy.canStageAll, false)
assert.equal(disabledBusy.canUnstageAll, false)

const merged = mergeHistoryPageItems(
  [
    { id: 'c1', subject: 'first' },
    { id: 'c2', subject: 'second' }
  ],
  [
    { id: 'c2', subject: 'duplicate-from-moved-head' },
    { id: 'c3', subject: 'third' }
  ]
)
assert.deepEqual(
  merged.map((item) => item.id),
  ['c1', 'c2', 'c3']
)
assert.equal(merged[1].subject, 'second')

assert.equal(isGitMethodUnsupportedMessage('Method not found: git.history'), true)
assert.equal(isGitMethodUnsupportedMessage('Not on mobile allowlist'), true)
assert.equal(isGitMethodUnsupportedMessage('Authentication failed'), false)

assert.equal(isBranchCompareDiffReady('ready', shaA, shaB), true)
assert.equal(isBranchCompareDiffReady('unborn-head', shaA, shaB), false)
assert.equal(isBranchCompareDiffReady('ready', 'short', shaB), false)

assert.equal(
  pickDefaultCompareBaseRef('feat/a', 'refs/remotes/origin/main', ['main', 'feat/a']),
  'origin/main'
)
assert.equal(pickDefaultCompareBaseRef('feat/a', '', ['develop', 'main', 'feat/a']), 'main')
assert.equal(pickDefaultCompareBaseRef('main', '', ['main', 'master']), 'master')
assert.equal(pickDefaultCompareBaseRef('main', '', ['main']), 'master')

assert.equal(resolveUnifiedDiffLineKind('+added'), 'add')
assert.equal(resolveUnifiedDiffLineKind('+++ b/file.ts'), 'context')
assert.equal(resolveUnifiedDiffLineKind('-removed'), 'del')
assert.equal(resolveUnifiedDiffLineKind('--- a/file.ts'), 'context')
assert.equal(resolveUnifiedDiffLineKind('@@ -1,2 +1,2 @@'), 'hunk')
assert.equal(resolveUnifiedDiffLineKind(' same'), 'context')

assert.equal(formatErrorText(new Error('boom')), 'boom')
assert.equal(formatErrorText('plain'), 'plain')
assert.equal(buildGitFileStatsLabel(12, 3), '+12 -3')
assert.equal(buildGitFileStatsLabel(0, 4), '-4')
assert.equal(buildGitFileStatsLabel(0, 0), '')

console.log('source-control regressions passed')
