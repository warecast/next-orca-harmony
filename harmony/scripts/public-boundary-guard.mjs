import { execFileSync } from 'node:child_process'
import { ROOT_DIR } from './deveco-toolchain.mjs'

const FORBIDDEN_PREFIXES = [
  'harmony/.sign/',
  'docs/legal/',
  'docs/agc-local/',
  'docs/assets/store-screenshots/agc-framed/'
]

const FORBIDDEN_EXACT_PATHS = new Set([
  'harmony/entry/src/main/ets/protocol/local-build-metadata.generated.ets'
])
const FORBIDDEN_EXTENSIONS = ['.p12', '.storepass', '.p7b', '.csr']
const ENTITLEMENT_SPEC_RE = /^docs\/assets\/[^/]+-entitlement-spec\.[^/]+$/i
const ICP_FILING_PATTERN =
  '[京津沪渝冀豫云辽黑湘皖鲁新苏浙赣鄂桂甘晋蒙陕吉闽贵粤青藏川宁琼]ICP备[0-9]+号'
export const ICP_FILING_RE = new RegExp(ICP_FILING_PATTERN)

function normalizeRepoPath(rawPath) {
  return String(rawPath ?? '')
    .trim()
    .replaceAll('\\', '/')
    .replace(/^\.\//, '')
}

export function findForbiddenPublicPaths(paths) {
  const hits = []
  const seen = new Set()
  for (const raw of paths) {
    const p = normalizeRepoPath(raw)
    if (!p || seen.has(p)) {
      continue
    }
    const lower = p.toLowerCase()
    const matchedPrefix = FORBIDDEN_PREFIXES.find(
      (prefix) => lower === prefix.slice(0, -1) || lower.startsWith(prefix)
    )
    const matchedExt = FORBIDDEN_EXTENSIONS.find((ext) => lower.endsWith(ext))
    if (matchedPrefix) {
      hits.push({ path: p, reason: `forbidden private prefix (${matchedPrefix})` })
      seen.add(p)
    } else if (FORBIDDEN_EXACT_PATHS.has(lower)) {
      hits.push({ path: p, reason: 'forbidden local generated build metadata' })
      seen.add(p)
    } else if (ENTITLEMENT_SPEC_RE.test(p)) {
      hits.push({ path: p, reason: 'forbidden AGC entitlement spec asset' })
      seen.add(p)
    } else if (matchedExt) {
      hits.push({ path: p, reason: `forbidden signing credential extension (${matchedExt})` })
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

export function assertPublicRepoBoundary(rootDir = ROOT_DIR) {
  const tracked = listGitPaths(rootDir, ['ls-files'])
  const staged = listGitPaths(rootDir, ['diff', '--cached', '--name-only'])
  const violations = findForbiddenPublicPaths([...tracked, ...staged])
  if (violations.length > 0) {
    const detail = violations.map((v) => `${v.path} (${v.reason})`).join('; ')
    throw new Error(`Public repository boundary check failed: ${detail}`)
  }
  assertNoPublicIcpFilingNumbers(rootDir)
  return { ok: true, checked: tracked.length + staged.length }
}
