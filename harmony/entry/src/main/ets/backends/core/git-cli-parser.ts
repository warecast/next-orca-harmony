import { isFullGitObjectId, isSafeGitRef } from '../../features/source-control/source-control-model'
import type {
  GitChangeEntry,
  GitComparedFileEntry,
  GitHistoryCommitItem,
  GitHistoryPage,
  GitStatusSnapshot
} from './source-control-port'

export type ParsedGitRemoteRepo = { host: string; owner: string; repo: string; rawUrl: string }

export function assertSafeGitPath(filePath: string): string {
  const cleaned = filePath.replace(/\\/g, '/')
  if (
    !cleaned ||
    /[\0\r\n]/.test(cleaned) ||
    cleaned.startsWith('-') ||
    cleaned.split('/').includes('..')
  ) {
    throw new Error('Unsafe git path')
  }
  return cleaned
}

function assertSafeRef(ref: string): string {
  const trimmed = ref.trim()
  if (!isSafeGitRef(trimmed)) {
    throw new Error('Invalid git reference')
  }
  return trimmed
}

function assertFullOid(oid: string): string {
  const trimmed = oid.trim()
  if (!isFullGitObjectId(trimmed)) {
    throw new Error('Expected a full git object id')
  }
  return trimmed
}

function parseUnsignedInt(raw: string): number {
  if (!/^\d+$/.test(raw)) {
    return 0
  }
  const val = Number.parseInt(raw, 10)
  return Number.isFinite(val) && val >= 0 ? val : 0
}

function mapPorcelainStatusChar(code: string): string {
  return code === 'A' || code === 'D' || code === 'R' || code === 'C' || code === 'U' ? code : 'M'
}

function splitPorcelainFields(rest: string, count: number): { fields: string[]; tail: string } {
  const fields: string[] = []
  let idx = 0
  for (let i = 0; i < count; i++) {
    const space = rest.indexOf(' ', idx)
    if (space === -1) {
      return { fields, tail: '' }
    }
    fields.push(rest.slice(idx, space))
    idx = space + 1
  }
  return { fields, tail: rest.slice(idx) }
}

function pushXYEntries(changes: GitChangeEntry[], xy: string, path: string): void {
  const x = xy.charAt(0)
  const y = xy.charAt(1)
  if (x && x !== '.') {
    changes.push({ path, status: mapPorcelainStatusChar(x), staged: true })
  }
  if (y && y !== '.') {
    changes.push({ path, status: mapPorcelainStatusChar(y), staged: false })
  }
}

export function parseGitStatusPorcelainV2(stdout: string): GitStatusSnapshot {
  let branch = ''
  let upstreamName = ''
  let hasUpstream = false
  let ahead = 0
  let behind = 0
  const changes: GitChangeEntry[] = []

  for (const rawLine of stdout.split(/\r?\n/)) {
    if (!rawLine) {
      continue
    }
    if (rawLine.startsWith('# branch.head ')) {
      const name = rawLine.slice('# branch.head '.length).trim()
      branch = name === '(detached)' ? 'HEAD' : name
    } else if (rawLine.startsWith('# branch.upstream ')) {
      upstreamName = rawLine.slice('# branch.upstream '.length).trim()
      hasUpstream = upstreamName.length > 0
    } else if (rawLine.startsWith('# branch.ab ')) {
      for (const part of rawLine.slice('# branch.ab '.length).trim().split(/\s+/)) {
        if (part.startsWith('+')) {
          ahead = parseUnsignedInt(part.slice(1))
        } else if (part.startsWith('-')) {
          behind = parseUnsignedInt(part.slice(1))
        }
      }
    } else if (rawLine.startsWith('? ')) {
      const untrackedPath = rawLine.slice(2)
      if (untrackedPath) {
        changes.push({ path: untrackedPath, status: '?', staged: false })
      }
    } else if (rawLine.startsWith('1 ')) {
      const parsed = splitPorcelainFields(rawLine.slice(2), 7)
      if (parsed.fields.length >= 7 && parsed.tail) {
        pushXYEntries(changes, parsed.fields[0], parsed.tail)
      }
    } else if (rawLine.startsWith('2 ')) {
      const parsed = splitPorcelainFields(rawLine.slice(2), 8)
      if (parsed.fields.length >= 8 && parsed.tail) {
        const tabIdx = parsed.tail.indexOf('\t')
        const filePath = tabIdx !== -1 ? parsed.tail.slice(0, tabIdx) : parsed.tail
        pushXYEntries(changes, parsed.fields[0], filePath)
      }
    } else if (rawLine.startsWith('u ')) {
      const parsed = splitPorcelainFields(rawLine.slice(2), 9)
      if (parsed.fields.length >= 9 && parsed.tail) {
        changes.push({ path: parsed.tail, status: 'U', staged: false })
      }
    }
  }

  return { branch, ahead, behind, changes, hasUpstream, upstreamName }
}

export function parseGitLogOutput(stdout: string, limit: number, skip: number): GitHistoryPage {
  const safeLimit = Math.max(1, limit)
  const safeSkip = Math.max(0, skip)
  const items: GitHistoryCommitItem[] = []
  for (const rawRecord of stdout.split('\x1e')) {
    const trimmed = rawRecord.trim()
    if (!trimmed) {
      continue
    }
    const lines = trimmed.split(/\r?\n/)
    const cols = (lines[0] ?? '').split('\x1f')
    if (cols.length < 6 || !cols[0].trim()) {
      continue
    }
    const id = cols[0].trim()
    const epochSec = parseUnsignedInt(cols[5].trim())
    let files = 0
    let insertions = 0
    let deletions = 0
    for (let i = 1; i < lines.length; i++) {
      const statLine = lines[i].trim()
      const f = /(\d+)\s+file/.exec(statLine)
      const ins = /(\d+)\s+insertion/.exec(statLine)
      const del = /(\d+)\s+deletion/.exec(statLine)
      files = f ? parseUnsignedInt(f[1]) : files
      insertions = ins ? parseUnsignedInt(ins[1]) : insertions
      deletions = del ? parseUnsignedInt(del[1]) : deletions
    }
    const subject = cols[3].trim()
    items.push({
      id,
      shortId: cols[1].trim() || id.slice(0, 7),
      parentIds: cols[2].trim() ? cols[2].trim().split(/\s+/).filter(Boolean) : [],
      subject,
      message: subject,
      author: cols[4].trim(),
      timestamp: epochSec > 0 ? epochSec * 1000 : null,
      files,
      insertions,
      deletions,
      pushed: null
    })
  }
  const hasMore = items.length > safeLimit
  const pageItems = hasMore ? items.slice(0, safeLimit) : items
  return {
    items: pageItems,
    hasMore,
    canPage: true,
    nextSkip: safeSkip + pageItems.length,
    baseRefName: ''
  }
}

function parseRenamePath(rawPath: string): { path: string; oldPath: string; status: string } {
  const braceMatch = /^(.*)\{([^}]*)\s+=>\s+([^}]*)\}(.*)$/.exec(rawPath)
  if (braceMatch) {
    return {
      path: `${braceMatch[1]}${braceMatch[3]}${braceMatch[4]}`.replace(/\/+/g, '/'),
      oldPath: `${braceMatch[1]}${braceMatch[2]}${braceMatch[4]}`.replace(/\/+/g, '/'),
      status: 'R'
    }
  }
  const arrowIdx = rawPath.indexOf(' => ')
  if (arrowIdx !== -1) {
    return {
      path: rawPath.slice(arrowIdx + 4).trim(),
      oldPath: rawPath.slice(0, arrowIdx).trim(),
      status: 'R'
    }
  }
  return { path: rawPath, oldPath: '', status: 'M' }
}

export function parseGitDiffNumstat(stdout: string): GitComparedFileEntry[] {
  const entries: GitComparedFileEntry[] = []
  for (const rawLine of stdout.split(/\r?\n/)) {
    const firstTab = rawLine.indexOf('\t')
    const secondTab = firstTab !== -1 ? rawLine.indexOf('\t', firstTab + 1) : -1
    if (firstTab === -1 || secondTab === -1) {
      continue
    }
    const pathRaw = rawLine.slice(secondTab + 1).trim()
    if (!pathRaw) {
      continue
    }
    const addedRaw = rawLine.slice(0, firstTab).trim()
    const removedRaw = rawLine.slice(firstTab + 1, secondTab).trim()
    const rename = parseRenamePath(pathRaw)
    entries.push({
      path: rename.path,
      status: rename.status,
      oldPath: rename.oldPath,
      added: addedRaw === '-' ? 0 : parseUnsignedInt(addedRaw),
      removed: removedRaw === '-' ? 0 : parseUnsignedInt(removedRaw)
    })
  }
  return entries
}

export function parseGitRemoteOriginUrl(rawUrl: string): ParsedGitRemoteRepo | null {
  const trimmed = rawUrl.trim()
  if (!trimmed) {
    return null
  }
  const scp =
    /^(?:[^@\s]+@)?([A-Za-z0-9.-]+):([A-Za-z0-9_.-]+)\/([A-Za-z0-9_.-]+?)(?:\.git)?\/?$/.exec(
      trimmed
    )
  if (scp) {
    return { host: scp[1].toLowerCase(), owner: scp[2], repo: scp[3], rawUrl: trimmed }
  }
  const url =
    /^(?:https?|ssh):\/\/(?:[^@/\s]+@)?([A-Za-z0-9.-]+)(?::\d+)?\/([A-Za-z0-9_.-]+)\/([A-Za-z0-9_.-]+?)(?:\.git)?\/?$/.exec(
      trimmed
    )
  return url ? { host: url[1].toLowerCase(), owner: url[2], repo: url[3], rawUrl: trimmed } : null
}

export function buildGitStatusArgv(): string[] {
  return ['git', 'status', '--porcelain=v2', '--branch']
}

export function buildGitDiffArgv(filePath: string, staged: boolean): string[] {
  const safePath = assertSafeGitPath(filePath)
  return staged ? ['git', 'diff', '--cached', '--', safePath] : ['git', 'diff', '--', safePath]
}

export function buildGitLogArgv(limit: number, skip: number): string[] {
  const safeLimit = Math.max(1, Math.min(200, Math.floor(limit))) + 1
  return [
    'git',
    'log',
    '--format=%x1e%H%x1f%h%x1f%P%x1f%s%x1f%an%x1f%at',
    '--shortstat',
    `-n${safeLimit}`,
    `--skip=${Math.max(0, Math.floor(skip))}`
  ]
}

export function buildGitCommitCompareArgv(commitOid: string): string[] {
  return ['git', 'diff-tree', '--no-commit-id', '--numstat', '-M', '-r', assertFullOid(commitOid)]
}

function diffPaths(filePath: string, oldPath?: string): string[] {
  const safePath = assertSafeGitPath(filePath)
  const cleanOld = oldPath?.trim() ?? ''
  return cleanOld && cleanOld !== safePath ? [assertSafeGitPath(cleanOld), safePath] : [safePath]
}

export function buildGitCommitDiffArgv(
  commitOid: string,
  parentOid: string,
  filePath: string,
  oldPath?: string
): string[] {
  const oid = assertFullOid(commitOid)
  const paths = diffPaths(filePath, oldPath)
  return parentOid && isFullGitObjectId(parentOid)
    ? ['git', 'diff', parentOid.trim(), oid, '--', ...paths]
    : ['git', 'show', '--format=', oid, '--', ...paths]
}

export function buildGitLocalBranchesArgv(): string[] {
  return ['git', 'for-each-ref', '--format=%(refname:short)', 'refs/heads']
}

export function buildGitBranchCompareArgv(baseRef: string): string[] {
  return ['git', 'diff', '--numstat', '-M', `${assertSafeRef(baseRef)}...HEAD`]
}

export function buildGitBranchDiffArgv(
  mergeBase: string,
  headOid: string,
  filePath: string,
  oldPath?: string
): string[] {
  return [
    'git',
    'diff',
    assertFullOid(mergeBase),
    assertFullOid(headOid),
    '--',
    ...diffPaths(filePath, oldPath)
  ]
}

export function buildGitRemoteOriginArgv(): string[] {
  return ['git', 'remote', 'get-url', 'origin']
}

export function buildGitShowToplevelArgv(): string[] {
  return ['git', 'rev-parse', '--show-toplevel']
}
