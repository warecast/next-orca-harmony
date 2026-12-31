import assert from 'node:assert/strict'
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
assert.equal(isSafeGitRef('-u'), false)
assert.equal(isSafeGitRef('--upload-pack=sh'), false)
assert.equal(isSafeGitRef('   '), false)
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

console.log('SourceControlPort and source-control model regressions passed')
