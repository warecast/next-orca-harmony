import { execFileSync } from 'node:child_process'
import { existsSync, readFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { ROOT_DIR } from './deveco-toolchain.mjs'

const FORBIDDEN_PREFIXES = ['harmony/.sign/', 'docs/legal/']

const FORBIDDEN_EXACT_PATHS = new Set([
  'harmony/entry/src/main/ets/protocol/local-build-metadata.generated.ets'
])

const FORBIDDEN_NATIVE_BINARY_RE = /^harmony\/entry\/libs\/.+\.so$/i

const FORBIDDEN_EXTENSIONS = [
  '.p12',
  '.storepass',
  '.p7b',
  '.csr',
  '.cer',
  '.jks',
  '.keystore',
  '.pem',
  '.key'
]

const ENTITLEMENT_SPEC_RE = /^docs\/assets\/[^/]+-entitlement-spec\.[^/]+$/i
const ICP_FILING_PATTERN =
  '[京津沪渝冀豫云辽黑湘皖鲁新苏浙赣鄂桂甘晋蒙陕吉闽贵粤青藏川宁琼]ICP备[0-9]+号'
export const ICP_FILING_RE = new RegExp(ICP_FILING_PATTERN)

const PRIVATE_KEY_PATTERN = ['-----BEGIN', '([A-Z0-9]+ )?PRIVATE KEY-----'].join(' ')
const SECRET_TOKEN_PATTERNS = [
  {
    label: 'Tailscale auth/api key',
    pattern: ['tskey', '-(auth|api|client)-[A-Za-z0-9_-]{10,}'].join('')
  },
  {
    label: 'GitHub token',
    pattern: ['(ghp|gho|ghu|ghs|ghr)', '_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{20,}'].join('')
  },
  {
    label: 'AWS access key ID',
    pattern: ['\\b(AKIA|ASIA)', '[0-9A-Z]{16}\\b'].join('')
  }
]
const IMAGE_METADATA_SCOPES = ['docs/assets', 'harmony']
const IMAGE_EXT_RE = /\.(jpe?g|png|webp)$/i
const IMAGE_METADATA_MARKERS = [
  { label: 'EXIF', bytes: Buffer.from('Exif\0\0', 'latin1') },
  { label: 'IPTC/Photoshop', bytes: Buffer.from('Photoshop 3.0', 'latin1') },
  { label: 'XMP', bytes: Buffer.from('x:xmpmeta', 'latin1') }
]

const MACHINE_HOME_PATH_RE = /\/Users\/([A-Za-z0-9._-]+)(?:\/|["'`\s)]|$)/g
const ALLOWED_PLACEHOLDER_USERS = new Set([
  'demo',
  'name',
  'dev',
  'alice',
  'bob',
  'k',
  'other',
  'user',
  'username',
  'you',
  'yourname',
  'example',
  'runner',
  'test'
])

const CONTENT_SCAN_SCOPES = [
  'harmony',
  'cloud/apps/push',
  '.github',
  'AGENTS.md',
  'PRODUCT.md',
  'DESIGN.md',
  'README.md',
  'SPONSOR.md',
  'NOTICE',
  'TRADEMARK.md',
  'THIRD_PARTY_NOTICES.md'
]

function normalizeRepoPath(rawPath) {
  return String(rawPath ?? '')
    .trim()
    .replaceAll('\\', '/')
    .replace(/^\.\//, '')
}

export function findForbiddenPublicPaths(paths, extraForbiddenPrefixes = []) {
  const prefixes = [...FORBIDDEN_PREFIXES, ...extraForbiddenPrefixes]
  const hits = []
  const seen = new Set()
  for (const raw of paths) {
    const p = normalizeRepoPath(raw)
    if (!p || seen.has(p)) {
      continue
    }
    const lower = p.toLowerCase()
    const matchedPrefix = prefixes.find(
      (prefix) => lower === prefix.slice(0, -1) || lower.startsWith(prefix)
    )
    const matchedExt = FORBIDDEN_EXTENSIONS.find((ext) => lower.endsWith(ext))
    if (matchedPrefix) {
      hits.push({ path: p, reason: `forbidden private prefix (${matchedPrefix})` })
      seen.add(p)
    } else if (FORBIDDEN_EXACT_PATHS.has(lower)) {
      hits.push({ path: p, reason: 'forbidden local generated build metadata' })
      seen.add(p)
    } else if (FORBIDDEN_NATIVE_BINARY_RE.test(p)) {
      hits.push({ path: p, reason: 'forbidden prebuilt native library (.so)' })
      seen.add(p)
    } else if (ENTITLEMENT_SPEC_RE.test(p)) {
      hits.push({ path: p, reason: 'forbidden store entitlement spec asset' })
      seen.add(p)
    } else if (matchedExt) {
      hits.push({ path: p, reason: `forbidden credential/key extension (${matchedExt})` })
      seen.add(p)
    }
  }
  return hits
}

function listGitPaths(rootDir, args) {
  const out = execFileSync('git', args, {
    cwd: rootDir,
    encoding: 'utf8',
    maxBuffer: 32 * 1024 * 1024
  })
  return out
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter(Boolean)
}

function runGitGrep(rootDir, args) {
  try {
    return execFileSync('git', args, {
      cwd: rootDir,
      encoding: 'utf8',
      maxBuffer: 8 * 1024 * 1024
    })
      .split(/\r?\n/)
      .map((line) => line.trim())
      .filter(Boolean)
  } catch (err) {
    if (err && typeof err === 'object' && 'status' in err && err.status === 1) {
      return []
    }
    throw err
  }
}

export function assertNoPublicIcpFilingNumbers(rootDir = ROOT_DIR) {
  const trackedHits = runGitGrep(rootDir, ['grep', '-I', '-n', '-E', ICP_FILING_PATTERN])
  const stagedHits = runGitGrep(rootDir, ['grep', '--cached', '-I', '-n', '-E', ICP_FILING_PATTERN])
  const hits = [...new Set([...trackedHits, ...stagedHits])]
  if (hits.length > 0) {
    throw new Error(`Public repository contains ICP filing number(s): ${hits.join('; ')}`)
  }
}

export function assertNoPrivateKeysOrLocalLeaks(rootDir = ROOT_DIR, extraForbiddenPatterns = []) {
  const keyTracked = runGitGrep(rootDir, [
    'grep',
    '-I',
    '-n',
    '-E',
    '-e',
    PRIVATE_KEY_PATTERN,
    '--',
    ...CONTENT_SCAN_SCOPES
  ])
  const keyStaged = runGitGrep(rootDir, [
    'grep',
    '--cached',
    '-I',
    '-n',
    '-E',
    '-e',
    PRIVATE_KEY_PATTERN,
    '--',
    ...CONTENT_SCAN_SCOPES
  ])
  const keyHits = [...new Set([...keyTracked, ...keyStaged])]
  if (keyHits.length > 0) {
    throw new Error(`Public repository contains PEM private key header(s): ${keyHits.join('; ')}`)
  }

  for (const tokenRule of SECRET_TOKEN_PATTERNS) {
    const tracked = runGitGrep(rootDir, [
      'grep',
      '-I',
      '-l',
      '-E',
      '-e',
      tokenRule.pattern,
      '--',
      ...CONTENT_SCAN_SCOPES
    ])
    const staged = runGitGrep(rootDir, [
      'grep',
      '--cached',
      '-I',
      '-l',
      '-E',
      '-e',
      tokenRule.pattern,
      '--',
      ...CONTENT_SCAN_SCOPES
    ])
    const hits = [...new Set([...tracked, ...staged])]
    if (hits.length > 0) {
      throw new Error(
        `Public repository contains ${tokenRule.label} pattern in: ${hits.join(', ')}`
      )
    }
  }

  for (const literal of extraForbiddenPatterns) {
    if (!literal) {
      continue
    }
    const tracked = runGitGrep(rootDir, [
      'grep',
      '-I',
      '-n',
      '-F',
      literal,
      '--',
      ...CONTENT_SCAN_SCOPES
    ])
    const staged = runGitGrep(rootDir, [
      'grep',
      '--cached',
      '-I',
      '-n',
      '-F',
      literal,
      '--',
      ...CONTENT_SCAN_SCOPES
    ])
    const hits = [...new Set([...tracked, ...staged])]
    if (hits.length > 0) {
      throw new Error(
        `Public repository contains forbidden private reference "${literal}": ${hits.join('; ')}`
      )
    }
  }

  const homeTracked = runGitGrep(rootDir, [
    'grep',
    '-I',
    '-n',
    '-F',
    '/Users/',
    '--',
    ...CONTENT_SCAN_SCOPES
  ])
  const homeStaged = runGitGrep(rootDir, [
    'grep',
    '--cached',
    '-I',
    '-n',
    '-F',
    '/Users/',
    '--',
    ...CONTENT_SCAN_SCOPES
  ])
  const unexpectedHomeHits = []
  for (const line of new Set([...homeTracked, ...homeStaged])) {
    for (const match of line.matchAll(MACHINE_HOME_PATH_RE)) {
      const user = match[1].toLowerCase()
      if (!ALLOWED_PLACEHOLDER_USERS.has(user)) {
        unexpectedHomeHits.push(line)
        break
      }
    }
  }
  if (unexpectedHomeHits.length > 0) {
    throw new Error(
      `Public repository contains machine-local /Users/ path(s): ${unexpectedHomeHits.join('; ')}`
    )
  }
}

export function findImageMetadataMarkers(buffer) {
  const found = []
  for (const marker of IMAGE_METADATA_MARKERS) {
    if (buffer.includes(marker.bytes)) {
      found.push(marker.label)
    }
  }
  return found
}

export function assertNoImageMetadataLeaks(rootDir = ROOT_DIR) {
  const tracked = listGitPaths(rootDir, ['ls-files', '--', ...IMAGE_METADATA_SCOPES])
  const violations = []
  for (const relPath of tracked) {
    if (!IMAGE_EXT_RE.test(relPath)) {
      continue
    }
    const fullPath = join(rootDir, relPath)
    if (!existsSync(fullPath)) {
      continue
    }
    const markers = findImageMetadataMarkers(readFileSync(fullPath))
    if (markers.length > 0) {
      violations.push(`${relPath} (${markers.join(', ')})`)
    }
  }
  if (violations.length > 0) {
    throw new Error(
      `Public repository image(s) contain unstripped metadata: ${violations.join('; ')}`
    )
  }
}

const INTERNAL_COMMIT_SUBJECT_PATTERNS = [
  {
    label: 'internal swarm merge commit',
    pattern: /^Merge (?:branch|pull request) .*['"]?swarm-/i
  },
  {
    label: 'internal swarm branch identifier',
    pattern: /\bswarm-[a-z0-9-]{4,}\b/i
  },
  {
    label: 'unsquashed fixup/squash commit',
    pattern: /^(?:fixup|squash)!/i
  },
  {
    label: 'WIP scratch commit',
    pattern: /\bWIP\b/
  },
  {
    label: 'internal planning wave/route/priority code',
    pattern: /\b(?:Wave\s+\d+[A-Z]?|Route\s+[A-C]|P[0-2]-P[0-2])\b/
  }
]

export function findInternalProcessCommitSubjects(commits) {
  const hits = []
  for (const entry of commits) {
    const sha = typeof entry === 'string' ? '' : String(entry?.sha ?? '').trim()
    const subject = typeof entry === 'string' ? entry.trim() : String(entry?.subject ?? '').trim()
    if (!subject) {
      continue
    }
    for (const rule of INTERNAL_COMMIT_SUBJECT_PATTERNS) {
      if (rule.pattern.test(subject)) {
        hits.push({ sha, subject, reason: rule.label })
        break
      }
    }
  }
  return hits
}

export function assertCleanUnpushedCommitHistory(rootDir = ROOT_DIR, options = {}) {
  const range = options.range ?? 'origin/main..HEAD'
  if (range === 'origin/main..HEAD') {
    try {
      execFileSync('git', ['rev-parse', '--verify', '--quiet', 'refs/remotes/origin/main'], {
        cwd: rootDir,
        stdio: 'ignore'
      })
    } catch {
      return { ok: true, checked: 0, skipped: true }
    }
  }
  let raw = ''
  try {
    raw = execFileSync('git', ['log', '--format=%h%x09%s', range], {
      cwd: rootDir,
      encoding: 'utf8',
      maxBuffer: 4 * 1024 * 1024
    })
  } catch {
    return { ok: true, checked: 0, skipped: true }
  }
  const commits = raw
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter(Boolean)
    .map((line) => {
      const tabIdx = line.indexOf('\t')
      return tabIdx !== -1
        ? { sha: line.slice(0, tabIdx), subject: line.slice(tabIdx + 1) }
        : { sha: '', subject: line }
    })
  const hits = findInternalProcessCommitSubjects(commits)
  if (hits.length > 0) {
    const detail = hits
      .map((h) => `${h.sha ? `${h.sha} ` : ''}"${h.subject}" (${h.reason})`)
      .join('; ')
    throw new Error(
      `Unpushed commit history contains internal process jargon (${range}). Squash/reword before pushing: ${detail}`
    )
  }
  return { ok: true, checked: commits.length, skipped: false }
}

export function assertPublicRepoBoundary(rootDir = ROOT_DIR, options = {}) {
  const extraForbiddenPrefixes = options.extraForbiddenPrefixes ?? []
  const extraForbiddenPatterns = options.extraForbiddenPatterns ?? []
  const tracked = listGitPaths(rootDir, ['ls-files'])
  const staged = listGitPaths(rootDir, ['diff', '--cached', '--name-only'])
  const violations = findForbiddenPublicPaths([...tracked, ...staged], extraForbiddenPrefixes)
  if (violations.length > 0) {
    const detail = violations.map((v) => `${v.path} (${v.reason})`).join('; ')
    throw new Error(`Public repository boundary check failed: ${detail}`)
  }
  assertNoPublicIcpFilingNumbers(rootDir)
  assertNoPrivateKeysOrLocalLeaks(rootDir, extraForbiddenPatterns)
  assertNoImageMetadataLeaks(rootDir)
  if (!options.skipCommitHistoryCheck) {
    assertCleanUnpushedCommitHistory(rootDir, options)
  }
  return { ok: true, checked: tracked.length + staged.length }
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  const result = assertPublicRepoBoundary(ROOT_DIR)
  console.log(`Public repository boundary check passed (${result.checked} paths checked).`)
}
