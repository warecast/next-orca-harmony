import { execFileSync } from 'node:child_process'
import { ROOT_DIR } from './deveco-toolchain.mjs'

const FORBIDDEN_PREFIXES = [
  'harmony/.sign/',
  'docs/legal/',
  'docs/agc-local/',
  'docs/assets/store-screenshots/agc-framed/'
]

const FORBIDDEN_EXTENSIONS = ['.p12', '.storepass', '.p7b', '.csr']
const ENTITLEMENT_SPEC_RE = /^docs\/assets\/[^/]+-entitlement-spec\.[^/]+$/i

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

export function assertPublicRepoBoundary(rootDir = ROOT_DIR) {
  const tracked = listGitPaths(rootDir, ['ls-files'])
  const staged = listGitPaths(rootDir, ['diff', '--cached', '--name-only'])
  const violations = findForbiddenPublicPaths([...tracked, ...staged])
  if (violations.length > 0) {
    const detail = violations.map((v) => `${v.path} (${v.reason})`).join('; ')
    throw new Error(`Public repository boundary check failed: ${detail}`)
  }
  return { ok: true, checked: tracked.length + staged.length }
}
