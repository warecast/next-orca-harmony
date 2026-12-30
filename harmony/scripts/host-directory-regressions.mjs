import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

function loadEtsWithStubs(relativeEtsPath, importReplacements) {
  let source = readFileSync(new URL(relativeEtsPath, import.meta.url), 'utf8')
  for (const [specifier, replacement] of Object.entries(importReplacements)) {
    const escaped = specifier.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
    source = source.replace(
      new RegExp(`import\\s+\\{([^}]+)\\}\\s+from\\s+['"]${escaped}['"];?`, 'g'),
      replacement
    )
  }
  const js = stripTypeScriptTypes(source, { mode: 'strip' })
  return import(`data:text/javascript;base64,${Buffer.from(js).toString('base64')}`)
}

const sharedStub = `
class RpcRefusal extends Error {
  constructor(message, code = 'refused', deliveryUnknown = false) {
    super(message)
    this.code = code
    this.deliveryUnknown = deliveryUnknown
  }
}
function readResult(response) {
  if (!response.ok) {
    throw new RpcRefusal(response.error?.message || 'Desktop refused', response.error?.code || 'refused')
  }
  if (!response.result || typeof response.result !== 'object') {
    throw new RpcRefusal('Invalid reply', 'invalid_reply')
  }
  if (response.result.ok === false) {
    const inner = response.result.error
    throw new RpcRefusal(inner?.message || 'Not accepted', inner?.code || 'refused')
  }
  return response.result
}
function tDynamic(_key, _params, fallback) {
  return fallback || _key
}
`

const mod = await loadEtsWithStubs(
  '../entry/src/main/ets/backends/orca/services/host-directory-service.ets',
  {
    '../i18n/harmony-i18n': sharedStub,
    '../protocol/reply-readers': '',
    '../transport/direct-transport': ''
  }
)

const {
  isHostDrivePath,
  isHostDriveRoot,
  hostDriveRootOf,
  joinHostBrowsePath,
  parentHostBrowsePath,
  hostFolderBaseName,
  formatHostHomeRelativePath,
  sortHostDirectoryEntries,
  filterVisibleHostDirectories,
  isBrowseMethodNotFound,
  readHostDirectory
} = mod

// 1. POSIX path helpers
assert.equal(joinHostBrowsePath('/', 'Users', 'posix'), '/Users')
assert.equal(joinHostBrowsePath('/Users/k', 'code', 'posix'), '/Users/k/code')
assert.equal(joinHostBrowsePath('/Users/k/', 'code', 'posix'), '/Users/k/code')
assert.equal(parentHostBrowsePath('/Users/k/code', 'posix'), '/Users/k')
assert.equal(parentHostBrowsePath('/Users', 'posix'), '/')
assert.equal(parentHostBrowsePath('/', 'posix'), null)
assert.equal(parentHostBrowsePath('', 'posix'), null)
assert.equal(hostFolderBaseName('/Users/k/code/', 'posix'), 'code')
assert.equal(hostFolderBaseName('/', 'posix'), '/')
assert.equal(formatHostHomeRelativePath('/Users/k', '/Users/k', 'posix'), '~')
assert.equal(formatHostHomeRelativePath('/Users/k/code/orca', '/Users/k', 'posix'), '~/code/orca')
assert.equal(formatHostHomeRelativePath('/Users/other', '/Users/k', 'posix'), '/Users/other')

// 2. Windows drive path helpers
assert.equal(isHostDrivePath('C:\\Users'), true)
assert.equal(isHostDrivePath('d:/code'), true)
assert.equal(isHostDrivePath('/Users'), false)
assert.equal(isHostDriveRoot('C:\\'), true)
assert.equal(isHostDriveRoot('c:'), true)
assert.equal(isHostDriveRoot('C:\\Users'), false)
assert.equal(hostDriveRootOf('d:/code'), 'D:\\')
assert.equal(joinHostBrowsePath('/', 'C:\\', 'win32'), 'C:\\')
assert.equal(joinHostBrowsePath('C:\\', 'Users', 'win32'), 'C:\\Users')
assert.equal(joinHostBrowsePath('C:\\Users', 'k', 'win32'), 'C:\\Users\\k')
assert.equal(parentHostBrowsePath('C:\\Users\\k', 'win32'), 'C:\\Users')
assert.equal(parentHostBrowsePath('C:\\Users', 'win32'), 'C:\\')
assert.equal(parentHostBrowsePath('C:\\', 'win32'), '/')
assert.equal(parentHostBrowsePath('/', 'win32'), null)
assert.equal(hostFolderBaseName('C:\\Users\\k\\code', 'win32'), 'code')
assert.equal(hostFolderBaseName('C:\\', 'win32'), 'C:\\')
assert.equal(formatHostHomeRelativePath('c:\\users\\k\\code', 'C:\\Users\\k', 'win32'), '~\\code')
assert.equal(formatHostHomeRelativePath('C:\\Users\\k', 'C:\\Users\\k', 'win32'), '~')
assert.equal(formatHostHomeRelativePath('D:\\data', 'C:\\Users\\k', 'win32'), 'D:\\data')

// 3. Sorting and hidden directory filtering
const sorted = sortHostDirectoryEntries([
  { name: 'z-file.txt', path: '/z-file.txt', isDirectory: false, isGitRepo: false },
  { name: 'dir10', path: '/dir10', isDirectory: true, isGitRepo: false },
  { name: 'dir2', path: '/dir2', isDirectory: true, isGitRepo: true },
  { name: 'a-file.txt', path: '/a-file.txt', isDirectory: false, isGitRepo: false },
  { name: '.hidden', path: '/.hidden', isDirectory: true, isGitRepo: false }
])
assert.deepEqual(
  sorted.map((e) => e.name),
  ['.hidden', 'dir2', 'dir10', 'a-file.txt', 'z-file.txt']
)
assert.deepEqual(
  filterVisibleHostDirectories(sorted, false).map((e) => e.name),
  ['dir2', 'dir10']
)
assert.deepEqual(
  filterVisibleHostDirectories(sorted, true).map((e) => e.name),
  ['.hidden', 'dir2', 'dir10']
)

// 4. Error classification
assert.equal(isBrowseMethodNotFound(new Error('Method not found: files.browseServerDir')), true)
assert.equal(isBrowseMethodNotFound(new Error('RPC method_not_found')), true)
assert.equal(isBrowseMethodNotFound(new Error('Unknown method')), true)
assert.equal(isBrowseMethodNotFound(new Error('ENOENT: no such file or directory')), false)
assert.equal(isBrowseMethodNotFound(new Error('EACCES: permission denied')), false)

// 5. readHostDirectory: files.browseServerDir happy path
{
  const calls = []
  const client = {
    async request(method, params) {
      calls.push({ method, params })
      return {
        ok: true,
        result: {
          resolvedPath: '/Users/dev',
          pathFlavor: 'posix',
          isGitRepo: false,
          entries: [
            { name: '..', isDirectory: true },
            { name: '.', isDirectory: true },
            { name: 'notes.md', isDirectory: false },
            { name: 'repo-10', isDirectory: true, isGitRepo: false },
            { name: 'repo-2', isDirectory: true, isGitRepo: true },
            { name: 'repo-2', isDirectory: true, isGitRepo: false }
          ]
        }
      }
    }
  }
  const listing = await readHostDirectory(client, '~', { markGitRepos: true })
  assert.equal(calls.length, 1)
  assert.equal(calls[0].method, 'files.browseServerDir')
  assert.deepEqual(calls[0].params, { path: '~', markGitRepos: true })
  assert.equal(listing.currentPath, '/Users/dev')
  assert.equal(listing.parentPath, '/Users')
  assert.equal(listing.pathFlavor, 'posix')
  assert.equal(listing.isDriveList, false)
  assert.equal(listing.usedFallback, false)
  assert.deepEqual(
    listing.entries.map((e) => ({
      name: e.name,
      path: e.path,
      isDirectory: e.isDirectory,
      isGitRepo: e.isGitRepo
    })),
    [
      { name: 'repo-2', path: '/Users/dev/repo-2', isDirectory: true, isGitRepo: true },
      { name: 'repo-10', path: '/Users/dev/repo-10', isDirectory: true, isGitRepo: false },
      { name: 'notes.md', path: '/Users/dev/notes.md', isDirectory: false, isGitRepo: false }
    ]
  )
}

// 6. readHostDirectory: Windows drive list
{
  const client = {
    async request() {
      return {
        ok: true,
        result: {
          resolvedPath: '/',
          pathFlavor: 'win32',
          entries: [
            { name: 'D:\\', isDirectory: true },
            { name: 'C:\\', isDirectory: true }
          ]
        }
      }
    }
  }
  const listing = await readHostDirectory(client, '/')
  assert.equal(listing.isDriveList, true)
  assert.equal(listing.parentPath, null)
  assert.deepEqual(
    listing.entries.map((e) => e.path),
    ['C:\\', 'D:\\']
  )
}

// 7. readHostDirectory: falls back to files.readDir on method_not_found
{
  const calls = []
  const client = {
    async request(method, params) {
      calls.push({ method, params })
      if (method === 'files.browseServerDir') {
        return {
          ok: false,
          error: { code: 'method_not_found', message: 'Method not found' }
        }
      }
      if (method === 'files.readDir') {
        return {
          ok: true,
          result: [
            { name: 'src', isDirectory: true },
            { name: 'README.md', isDirectory: false }
          ]
        }
      }
      throw new Error(`Unexpected method: ${method}`)
    }
  }
  const rootListing = await readHostDirectory(client, '~', {
    fallbackWorktree: 'wt-1',
    fallbackRootPath: '/Users/dev/app'
  })
  assert.equal(calls.length, 2)
  assert.equal(calls[0].method, 'files.browseServerDir')
  assert.equal(calls[1].method, 'files.readDir')
  assert.deepEqual(calls[1].params, { worktree: 'id:wt-1', relativePath: '', limit: 200 })
  assert.equal(rootListing.usedFallback, true)
  assert.equal(rootListing.currentPath, '/Users/dev/app')
  assert.equal(rootListing.parentPath, null)
  assert.deepEqual(
    rootListing.entries.map((e) => e.path),
    ['/Users/dev/app/src', '/Users/dev/app/README.md']
  )

  const subListing = await readHostDirectory(client, '/Users/dev/app/src', {
    fallbackWorktree: 'wt-1',
    fallbackRootPath: '/Users/dev/app'
  })
  assert.equal(subListing.usedFallback, true)
  assert.equal(subListing.currentPath, '/Users/dev/app/src')
  assert.equal(subListing.parentPath, '/Users/dev/app')
}

// 8. readHostDirectory: outside fallbackRootPath rethrows original method-not-found error
{
  const client = {
    async request(method) {
      if (method === 'files.browseServerDir') {
        return {
          ok: false,
          error: { code: 'method_not_found', message: 'Method not found' }
        }
      }
      throw new Error('Should not call files.readDir outside fallbackRootPath')
    }
  }
  await assert.rejects(
    () =>
      readHostDirectory(client, '/Users/other', {
        fallbackWorktree: 'wt-1',
        fallbackRootPath: '/Users/dev/app'
      }),
    /Method not found/
  )
}

// 9. readHostDirectory: non-method-not-found error does NOT fall back
{
  const calls = []
  const client = {
    async request(method) {
      calls.push(method)
      return {
        ok: false,
        error: { code: 'permission_denied', message: 'EACCES: permission denied' }
      }
    }
  }
  await assert.rejects(() => readHostDirectory(client, '/root'), /permission denied/)
  assert.deepEqual(calls, ['files.browseServerDir'])
}

console.log('host-directory-regressions: all assertions passed')
