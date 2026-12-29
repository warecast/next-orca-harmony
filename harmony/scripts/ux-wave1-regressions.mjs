import { strict as assert } from 'node:assert'
import { abbreviateWorkspacePath } from '../entry/src/main/ets/application/workspace-path-format.ts'
import {
  computeLiveViewHeaderCounts,
  computeLiveViewOverflowBreakdown,
  formatLiveViewCapsuleTitle,
  resolveLiveViewCardDensity
} from '../entry/src/main/ets/liveview/live-view-card-layout.ts'

{
  assert.equal(
    abbreviateWorkspacePath('/Volumes/Data/Projects/orca-harmony'),
    '/V/D/P/orca-harmony'
  )
  assert.equal(
    abbreviateWorkspacePath('/Users/alice/workspace/projects/my-orca-app'),
    '~/w/p/my-orca-app'
  )
  assert.equal(
    abbreviateWorkspacePath('/home/bob/code/services/my-service-api'),
    '~/c/s/my-service-api'
  )
  assert.equal(
    abbreviateWorkspacePath('C:\\Users\\alice\\Documents\\dev\\orca-app', 16),
    '~\\D\\d\\orca-app'
  )
  assert.equal(abbreviateWorkspacePath('/tmp/app'), '/tmp/app')
  assert.equal(abbreviateWorkspacePath('/Users/alice/app'), '~/app')
  assert.equal(abbreviateWorkspacePath(''), '')
}

{
  assert.equal(resolveLiveViewCardDensity(1, 90, 320), 'single')
  assert.equal(resolveLiveViewCardDensity(2, 90, 320), 'miniCards')
  assert.equal(resolveLiveViewCardDensity(3, 72, 260), 'miniCards')
  assert.equal(resolveLiveViewCardDensity(3, 48, 260), 'compactOneLine')
  assert.equal(resolveLiveViewCardDensity(2, 90, 200), 'twoLine')

  const counts = computeLiveViewHeaderCounts(
    [{ p: 'completed' }, { p: 'running' }, { p: 'approval' }, { p: 'completed' }, { p: 'running' }],
    'running',
    5
  )
  assert.equal(formatLiveViewCapsuleTitle(counts), '✓2 ○3')
  const overflow = computeLiveViewOverflowBreakdown(
    [{ p: 'completed' }, { p: 'running' }, { p: 'approval' }],
    counts
  )
  assert.deepEqual(overflow, {
    hiddenCompleted: 1,
    hiddenUnfinished: 1,
    totalHidden: 2
  })
}

console.log('Wave 1 live-view miniCards/capsule & workspace path abbreviation invariants passed')
