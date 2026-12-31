import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { BotItemResolutionGuard } from '../entry/src/main/ets/application/bot-item-resolution-guard.ts'

const guard = new BotItemResolutionGuard(15_000)

// 1. Same fingerprint within TTL stays suppressed so stale refresh responses do not resurrect answered items
guard.recordResolved('h1:b1:item-1', '1000|ev-1', 10_000)
assert.equal(guard.isStalePending('h1:b1:item-1', '1000|ev-1', 10_500), true)
assert.equal(guard.isStalePending('h1:b1:item-1', '1000|ev-1', 24_999), true)

// 2. A newer question version (updatedAt or othersLastEventId changed) bypasses suppression immediately
assert.equal(guard.isStalePending('h1:b1:item-1', '1005|ev-2', 11_000), false)
// And clearing on version change keeps subsequent reads clean
assert.equal(guard.isStalePending('h1:b1:item-1', '1000|ev-1', 11_100), false)

// 3. Entry expires cleanly after TTL
guard.recordResolved('h1:b1:item-2', '2000|ev-3', 50_000)
assert.equal(guard.isStalePending('h1:b1:item-2', '2000|ev-3', 64_999), true)
assert.equal(guard.isStalePending('h1:b1:item-2', '2000|ev-3', 65_000), false)

// 4. Independent items remain unaffected
guard.recordResolved('h1:b1:item-3', '3000|ev-4', 70_000)
assert.equal(guard.isStalePending('h1:b1:item-other', '3000|ev-4', 70_100), false)

// 5. Disconnect/Demo-safe client access invariants (regression for CloudTest JS Crash on BotItemsSheet)
const harmonyRoot = resolve(import.meta.dirname, '..')
const readEts = (rel) => readFileSync(resolve(harmonyRoot, 'entry/src/main/ets', rel), 'utf8')

const extractBlock = (src, startMarker, endMarker) => {
  const startIdx = src.indexOf(startMarker)
  assert.notEqual(startIdx, -1, `Missing start marker: ${startMarker}`)
  const endIdx = endMarker ? src.indexOf(endMarker, startIdx + startMarker.length) : src.length
  assert.notEqual(endIdx, -1, `Missing end marker: ${endMarker}`)
  return src.slice(startIdx, endIdx)
}

const hostConnSrc = readEts('backends/orca/services/host-connection-service.ets')
assert.ok(
  hostConnSrc.includes('tryClient(hostId: string): DirectTransport | null'),
  'HostConnectionService must define tryClient(hostId: string): DirectTransport | null'
)

const botItemsSrc = readEts('features/bots/BotItemsSheet.ets')
const loadDetailBlock = extractBlock(
  botItemsSrc,
  'private async loadSelectedItemDetail(',
  'private openItemDetail('
)
assert.ok(
  loadDetailBlock.includes('this.store.service.tryClient(this.hostId)'),
  'loadSelectedItemDetail must use tryClient'
)
assert.ok(
  !loadDetailBlock.includes('this.store.service.client('),
  'loadSelectedItemDetail must not call throwing client()'
)
assert.notEqual(loadDetailBlock.indexOf('} catch'), -1, 'loadSelectedItemDetail must catch errors')
assert.ok(
  loadDetailBlock.indexOf('} catch') < loadDetailBlock.indexOf('} finally'),
  'loadSelectedItemDetail catch block must precede finally'
)

const hydrateBlock = extractBlock(
  botItemsSrc,
  'private hydrateOpenNeedsYouAsks(',
  'private itemDecision('
)
assert.ok(
  hydrateBlock.includes('this.store.service.tryClient(this.hostId)'),
  'hydrateOpenNeedsYouAsks must use tryClient'
)
assert.ok(
  !hydrateBlock.includes('this.store.service.client('),
  'hydrateOpenNeedsYouAsks must not call throwing client()'
)

const reconcileBlock = extractBlock(
  botItemsSrc,
  'private async reconcileStaleItem(',
  'private async runItemAction('
)
assert.ok(
  reconcileBlock.includes('this.store.service.tryClient(this.hostId)'),
  'reconcileStaleItem must use tryClient'
)
assert.ok(
  !reconcileBlock.includes('this.store.service.client('),
  'reconcileStaleItem must not call throwing client()'
)

const sessionStoreSrc = readEts('backends/orca/orca-session-store.ets')
const stopWorkerBlock = extractBlock(
  sessionStoreSrc,
  'stopWorkerCards(): void {',
  'private watchWorkerCards(): void {'
)
assert.ok(
  stopWorkerBlock.includes('this.service.tryClient(this.workerHost)'),
  'stopWorkerCards must use tryClient'
)
assert.ok(
  !stopWorkerBlock.includes('this.service.client('),
  'stopWorkerCards must not call throwing client()'
)

const assertInsideTry = (src, fileLabel, callExpr) => {
  const callIdx = src.indexOf(callExpr)
  assert.notEqual(callIdx, -1, `${fileLabel} missing expected call: ${callExpr}`)
  const tryIdx = src.lastIndexOf('try {', callIdx)
  assert.notEqual(tryIdx, -1, `${fileLabel} call ${callExpr} must be inside try { ... }`)
  const between = src.slice(tryIdx, callIdx)
  assert.equal(
    between.includes('} catch') || between.includes('} finally'),
    false,
    `${fileLabel} call ${callExpr} appeared after a closed try block`
  )
}

const filesScreenSrc = readEts('features/files/FilesScreen.ets')
assertInsideTry(filesScreenSrc, 'FilesScreen.ets', 'this.store.service.scopedClient(hId, execHost)')

const filePreviewSrc = readEts('features/files/FilePreviewSheet.ets')
assertInsideTry(
  filePreviewSrc,
  'FilePreviewSheet.ets',
  'this.store.service.scopedClient(this.hostId, execHost)'
)

const folderBrowserSrc = readEts('features/hosts/HostFolderBrowserSheet.ets')
const folderInitBlock = extractBlock(
  folderBrowserSrc,
  'private async loadInitialDirectory(',
  'private async openDirectory('
)
assertInsideTry(
  folderInitBlock,
  'HostFolderBrowserSheet.ets#loadInitialDirectory',
  'this.store.service.client(this.hostId)'
)
const folderOpenBlock = extractBlock(
  folderBrowserSrc,
  'private async openDirectory(',
  'private currentParentPath('
)
assertInsideTry(
  folderOpenBlock,
  'HostFolderBrowserSheet.ets#openDirectory',
  'this.store.service.client(this.hostId)'
)

const newWsSrc = readEts('features/home/NewWorkspaceSheet.ets')
const prefillBlock = extractBlock(
  newWsSrc,
  'private async prefillCloneDestination(',
  'private browseButtonLabel('
)
assert.ok(
  prefillBlock.includes('this.store.service.tryClient(hostId)'),
  'prefillCloneDestination must use tryClient'
)
assert.ok(
  !prefillBlock.includes('this.store.service.client('),
  'prefillCloneDestination must not call throwing client()'
)

const cancelCloneBlock = extractBlock(
  newWsSrc,
  'private async cancelActiveClone(',
  'private async submitRepoAdmission('
)
assert.ok(
  cancelCloneBlock.includes('this.store.service.tryClient(this.selectedHostId)'),
  'cancelActiveClone must use tryClient'
)
assert.ok(
  !cancelCloneBlock.includes('this.store.service.client('),
  'cancelActiveClone must not call throwing client()'
)

const submitAdmissionBlock = extractBlock(
  newWsSrc,
  'private async submitRepoAdmission(',
  'private canSubmit('
)
assertInsideTry(
  submitAdmissionBlock,
  'NewWorkspaceSheet.ets#submitRepoAdmission',
  'this.store.service.client(hostId)'
)

console.log('Bot item resolution guard regressions passed')
