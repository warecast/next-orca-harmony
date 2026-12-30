import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { transform } from 'esbuild'

const source = readFileSync(
  new URL(
    '../entry/src/main/ets/backends/orca/services/workspace-actions-service.ets',
    import.meta.url
  ),
  'utf8'
)

const stubbedSource = source
  .replace(
    /import\s+\{[^}]+\}\s+from\s+'\.\.\/protocol\/reply-readers';?/,
    `
class RpcRefusal extends Error {
  constructor(message, code = 'refused') {
    super(message);
    this.code = code;
  }
}
function readResult(response) {
  if (!response.ok) {
    throw new RpcRefusal(response.error?.message || 'refused', response.error?.code || 'refused');
  }
  return response.result || {};
}
`
  )
  .replace(
    /import\s+\{[^}]+\}\s+from\s+'\.\.\/transport\/direct-transport';?/,
    'type DirectTransport = { request(method: string, params?: Object): Promise<any> };'
  )

const { code } = await transform(stubbedSource, { loader: 'ts', format: 'esm' })
const mod = await import(`data:text/javascript;base64,${Buffer.from(code).toString('base64')}`)

const {
  renameWorkspaceOnClient,
  checkAtRiskLocalFilesOnClient,
  deleteWorkspaceOnClient,
  setWorkspaceNotificationMutedOnClient,
  readNotificationMutesFromUi,
  buildAtRiskSummaryText,
  buildAtRiskDetailText
} = mod

function createMockClient(handler) {
  const calls = []
  return {
    calls,
    async request(method, params) {
      calls.push({ method, params })
      return await handler(method, params)
    }
  }
}

// 1. renameWorkspaceOnClient: top-level displayName for worktree, updates.name for folder
{
  const client = createMockClient(() => ({ ok: true, result: {} }))
  await renameWorkspaceOnClient(client, 'wt-1', '  Feature A  ')
  await renameWorkspaceOnClient(client, 'folder:f-9', '  Notes  ')
  assert.deepEqual(client.calls, [
    { method: 'worktree.set', params: { worktree: 'id:wt-1', displayName: 'Feature A' } },
    {
      method: 'folderWorkspace.update',
      params: { folderWorkspaceId: 'f-9', updates: { name: 'Notes' } }
    }
  ])
}

// 2. checkAtRiskLocalFilesOnClient: folder skips RPCs
{
  const client = createMockClient(() => {
    throw new Error('should not call RPC for folder')
  })
  const res = await checkAtRiskLocalFilesOnClient(client, 'folder:f-1')
  assert.equal(client.calls.length, 0)
  assert.equal(res.count, 0)
  assert.equal(res.unsupported, false)
  assert.equal(res.failed, false)
  assert.equal(res.complete, true)
}

// 3. checkAtRiskLocalFilesOnClient: aggregates ignored files + git.status entries, caps samplePaths at 5
{
  const client = createMockClient((method) => {
    if (method === 'git.atRiskLocalFiles') {
      return {
        ok: true,
        result: {
          count: 7,
          samplePaths: ['.env', '.env.local', 'a', 'b', 'c', 'd', 'e'],
          complete: true
        }
      }
    }
    if (method === 'git.status') {
      return {
        ok: true,
        result: { entries: [{ path: 'src/a.ts' }, { path: 'src/b.ts' }] }
      }
    }
    return { ok: false, error: { code: 'method_not_found', message: 'not found' } }
  })
  const res = await checkAtRiskLocalFilesOnClient(client, 'wt-2')
  assert.equal(res.count, 7)
  assert.equal(res.samplePaths.length, 5)
  assert.equal(res.complete, true)
  assert.equal(res.uncommittedCount, 2)
  assert.equal(res.uncommittedChecked, true)
  assert.equal(
    buildAtRiskSummaryText(res),
    '2 uncommitted changes and 7 ignored local files will be lost'
  )
  assert.equal(buildAtRiskDetailText(res), '.env, .env.local, a, b, c +2')
}

// 4. checkAtRiskLocalFilesOnClient: graceful fail-open on method_not_found & generic failure
{
  const unsupportedClient = createMockClient((method) => {
    if (method === 'git.atRiskLocalFiles') {
      return { ok: false, error: { code: 'method_not_found', message: 'Method not found' } }
    }
    return { ok: true, result: { entries: [{ path: 'only.ts' }] } }
  })
  const unsupported = await checkAtRiskLocalFilesOnClient(unsupportedClient, 'wt-3')
  assert.equal(unsupported.unsupported, true)
  assert.equal(unsupported.failed, false)
  assert.equal(unsupported.uncommittedCount, 1)
  assert.equal(buildAtRiskSummaryText(unsupported), '1 uncommitted change will be lost')

  const failingClient = createMockClient(() => ({
    ok: false,
    error: { code: 'internal_error', message: 'git failed' }
  }))
  const failed = await checkAtRiskLocalFilesOnClient(failingClient, 'wt-4')
  assert.equal(failed.failed, true)
  assert.equal(failed.complete, false)
  assert.equal(failed.unsupported, false)
}

// 5. deleteWorkspaceOnClient: routes folder vs worktree cleanly
{
  const client = createMockClient((method) => {
    if (method === 'worktree.rm') {
      return { ok: true, result: { removing: true } }
    }
    return { ok: true, result: {} }
  })
  const folderOut = await deleteWorkspaceOnClient(client, 'folder:f-2', { runHooks: false })
  const wtOut = await deleteWorkspaceOnClient(client, 'wt-5', { deleteBranch: true, force: true })
  assert.deepEqual(folderOut, { accepted: true, removed: true, removing: false })
  assert.deepEqual(wtOut, { accepted: true, removed: false, removing: true })
  assert.deepEqual(client.calls, [
    { method: 'folderWorkspace.delete', params: { folderWorkspaceId: 'f-2', runHooks: false } },
    { method: 'worktree.rm', params: { worktree: 'id:wt-5', deleteBranch: true, force: true } }
  ])
}

// 6. setWorkspaceNotificationMutedOnClient: atomic RPC preferred, ui.get/ui.set fallback on older host
{
  const atomicClient = createMockClient(() => ({
    ok: true,
    result: { ui: { notificationsMutedByWorktree: { 'wt-1': true, 'wt-9': true } } }
  }))
  const m1 = await setWorkspaceNotificationMutedOnClient(atomicClient, 'wt-1', true)
  assert.equal(m1.get('wt-1'), true)
  assert.equal(m1.get('wt-9'), true)
  assert.equal(atomicClient.calls[0].method, 'ui.setWorkspaceNotificationMuted')

  const fallbackClient = createMockClient((method) => {
    if (method === 'ui.setWorkspaceNotificationMuted') {
      return { ok: false, error: { code: 'method_not_found', message: 'Method not found' } }
    }
    if (method === 'ui.get') {
      return {
        ok: true,
        result: { ui: { notificationsMutedByWorktree: { 'wt-a': true, 'wt-b': true } } }
      }
    }
    if (method === 'ui.set') {
      return { ok: true, result: { ui: { notificationsMutedByWorktree: { 'wt-b': true } } } }
    }
    return { ok: false, error: { code: 'unexpected', message: method } }
  })
  const m2 = await setWorkspaceNotificationMutedOnClient(fallbackClient, 'wt-a', false)
  assert.equal(m2.has('wt-a'), false)
  assert.equal(m2.get('wt-b'), true)
  assert.deepEqual(
    fallbackClient.calls.map((c) => c.method),
    ['ui.setWorkspaceNotificationMuted', 'ui.get', 'ui.set']
  )
  assert.deepEqual(fallbackClient.calls[2].params, {
    notificationsMutedByWorktree: { 'wt-b': true }
  })
  assert.equal(
    readNotificationMutesFromUi({ ui: { notificationsMutedByWorktree: { x: true, y: false } } })
      .size,
    1
  )

  const hardErrorClient = createMockClient(() => ({
    ok: false,
    error: { code: 'permission_denied', message: 'denied' }
  }))
  await assert.rejects(
    () => setWorkspaceNotificationMutedOnClient(hardErrorClient, 'wt-x', true),
    /denied/
  )
}

// 7. Incomplete scan detail message
assert.equal(
  buildAtRiskDetailText({
    count: 2,
    samplePaths: ['.env'],
    complete: false,
    unsupported: false,
    failed: false,
    uncommittedCount: 0,
    uncommittedChecked: true
  }),
  '.env and more'
)
assert.equal(
  buildAtRiskDetailText({
    count: 0,
    samplePaths: [],
    complete: false,
    unsupported: false,
    failed: false,
    uncommittedCount: 0,
    uncommittedChecked: true
  }),
  'Ignored files could not be fully checked'
)

console.log('workspace-actions-regressions passed')
