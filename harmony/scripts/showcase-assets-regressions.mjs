import assert from 'node:assert/strict'
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync
} from 'node:fs'
import { tmpdir } from 'node:os'
import path from 'node:path'

const WORKTREE_ROOT = path.resolve(import.meta.dirname, '../..')

export const STORE_SCREENSHOT_NAMES = [
  '01-feed.jpg',
  '02-workspaces.jpg',
  '03-session.jpg',
  '04-devices.jpg'
]

export const STORE_SCREENSHOT_PATHS = [
  ...STORE_SCREENSHOT_NAMES.map((name) => `docs/assets/store-screenshots/agc-ready/phone/${name}`),
  ...STORE_SCREENSHOT_NAMES.map((name) => `docs/assets/store-screenshots/agc-ready/tablet/${name}`)
]

export const GLASS_ICON_NAMES = [
  'ic_glass_agent.webp',
  'ic_glass_bot.webp',
  'ic_glass_terminal.webp',
  'ic_glass_workspace.webp',
  'ic_glass_proto_orca.webp',
  'ic_glass_proto_herdr.webp',
  'ic_glass_proto_rex.webp',
  'ic_glass_proto_tmux.webp',
  'ic_glass_proto_ssh.webp',
  'ic_glass_proto_tailscale.webp'
]

export const GLASS_ICON_PATHS = GLASS_ICON_NAMES.map(
  (name) => `harmony/entry/src/main/resources/base/media/${name}`
)

export const APP_ICON_NAMES = [
  'app_icon_midnight.png',
  'app_icon_daylight.png',
  'app_icon_lagoon.png',
  'app_icon_aurora.png',
  'app_icon_sunrise.png',
  'app_icon_graphite.png'
]

export const APP_ICON_PATHS = APP_ICON_NAMES.map(
  (name) => `harmony/AppScope/resources/base/media/${name}`
)

export const REQUIRED_SHOWCASE_ASSETS = [
  ...STORE_SCREENSHOT_PATHS,
  ...GLASS_ICON_PATHS,
  ...APP_ICON_PATHS
]

const FORBIDDEN_PRIVATE_SEGMENTS = ['docs/agc-local/', 'docs/legal/', 'agc-framed/']
const MACHINE_LOCAL_RE = /^(?:\/Users\/|\/Volumes\/|\/home\/|\/private\/|file:\/\/|[A-Za-z]:[\\/])/i

function stripQueryAndHash(rawRef) {
  return rawRef.split(/[?#]/, 1)[0]
}

function normalizeRef(rawRef) {
  return stripQueryAndHash(String(rawRef ?? '').trim())
    .replaceAll('\\', '/')
    .replace(/^\.\//, '')
}

export function extractReadmeImageRefs(markdown) {
  const refs = []
  const htmlImgRe = /<img\b[^>]*\bsrc\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>"']+))[^>]*>/gi
  for (const match of markdown.matchAll(htmlImgRe)) {
    const raw = (match[1] ?? match[2] ?? match[3] ?? '').trim()
    if (raw) {
      refs.push(raw)
    }
  }
  const mdImgRe = /!\[[^\]]*\]\(\s*(?:<([^>]+)>|([^\s)]+))(?:\s+["'][^"']*["'])?\s*\)/g
  for (const match of markdown.matchAll(mdImgRe)) {
    const raw = (match[1] ?? match[2] ?? '').trim()
    if (raw) {
      refs.push(raw)
    }
  }
  return refs
}

export function findPrivateImageRefReason(rawRef) {
  const trimmed = String(rawRef ?? '').trim()
  if (/^https?:\/\//i.test(trimmed) || /^data:/i.test(trimmed)) {
    return null
  }
  const slashNormalized = stripQueryAndHash(trimmed).replaceAll('\\', '/')
  if (MACHINE_LOCAL_RE.test(slashNormalized)) {
    return 'machine-local path'
  }
  const normalized = normalizeRef(trimmed).toLowerCase()
  for (const segment of FORBIDDEN_PRIVATE_SEGMENTS) {
    if (normalized === segment.slice(0, -1) || normalized.includes(segment)) {
      return `private path (${segment})`
    }
  }
  return null
}

export function validateReadmeImages(rootDir, readmeText) {
  const violations = []
  const refs = extractReadmeImageRefs(readmeText)
  for (const rawRef of refs) {
    if (/^https?:\/\//i.test(rawRef) || /^data:/i.test(rawRef)) {
      continue
    }
    const privateReason = findPrivateImageRefReason(rawRef)
    if (privateReason) {
      violations.push(`README image ref "${rawRef}" violates public boundary: ${privateReason}`)
      continue
    }
    const normalized = normalizeRef(rawRef)
    const resolvedRoot = path.resolve(rootDir)
    const fullPath = path.resolve(resolvedRoot, normalized)
    if (fullPath !== resolvedRoot && !fullPath.startsWith(`${resolvedRoot}${path.sep}`)) {
      violations.push(`README image ref "${rawRef}" escapes repository root`)
      continue
    }
    if (!existsSync(fullPath)) {
      violations.push(`README image ref "${rawRef}" does not exist`)
      continue
    }
    if (statSync(fullPath).size <= 0) {
      violations.push(`README image ref "${rawRef}" is empty`)
    }
  }
  return violations
}

export function validateRequiredAssets(rootDir, relPaths = REQUIRED_SHOWCASE_ASSETS) {
  const violations = []
  for (const relPath of relPaths) {
    const fullPath = path.join(rootDir, relPath)
    if (!existsSync(fullPath)) {
      violations.push(`Missing required visual asset: ${relPath}`)
      continue
    }
    if (statSync(fullPath).size <= 0) {
      violations.push(`Required visual asset is empty: ${relPath}`)
    }
  }
  return violations
}

export function validateShowcaseAssets(rootDir = WORKTREE_ROOT) {
  const readmePath = path.join(rootDir, 'README.md')
  if (!existsSync(readmePath)) {
    return ['Missing README.md']
  }
  const readmeText = readFileSync(readmePath, 'utf8')
  return [...validateReadmeImages(rootDir, readmeText), ...validateRequiredAssets(rootDir)]
}

function writeFixtureFile(rootDir, relPath, bytes = Buffer.from('ok')) {
  const fullPath = path.join(rootDir, relPath)
  mkdirSync(path.dirname(fullPath), { recursive: true })
  writeFileSync(fullPath, bytes)
}

function runNegativeSelfTests() {
  const tmpRoot = mkdtempSync(path.join(tmpdir(), 'podpilot-showcase-assets-'))
  try {
    for (const relPath of REQUIRED_SHOWCASE_ASSETS) {
      writeFixtureFile(tmpRoot, relPath)
    }
    writeFixtureFile(tmpRoot, 'docs/assets/valid.png')
    const validReadme = [
      '<img src="./docs/assets/valid.png" alt="ok" />',
      '<img src="https://img.shields.io/badge/ok-1-blue" alt="remote" />',
      '![shot](./docs/assets/store-screenshots/agc-ready/phone/01-feed.jpg)'
    ].join('\n')
    writeFileSync(path.join(tmpRoot, 'README.md'), validReadme, 'utf8')
    assert.deepEqual(validateShowcaseAssets(tmpRoot), [], 'baseline fixture must pass')

    // Missing image referenced in README
    const missingImgViolations = validateReadmeImages(
      tmpRoot,
      '<img src="./docs/assets/does-not-exist.png" alt="missing" />'
    )
    assert.ok(
      missingImgViolations.some((v) => v.includes('does not exist')),
      'must reject missing README image'
    )

    // Private agc-framed reference in README
    const framedViolations = validateReadmeImages(
      tmpRoot,
      '![framed](./docs/agc-local/store-screenshots/agc-framed/phone/01-feed.jpg)'
    )
    assert.ok(
      framedViolations.some((v) => v.includes('private path')),
      'must reject private agc-local/agc-framed README image ref'
    )

    const bareFramedViolations = validateReadmeImages(
      tmpRoot,
      '<img src="./agc-framed/tablet/01-feed.jpg" alt="framed" />'
    )
    assert.ok(
      bareFramedViolations.some((v) => v.includes('agc-framed/')),
      'must reject agc-framed/ README image ref'
    )

    // Machine-local path in README (placeholder user keeps public-boundary-guard clean)
    const machineLocalViolations = validateReadmeImages(
      tmpRoot,
      '<img src="/Users/alice/Desktop/shot.png" alt="local" />'
    )
    assert.ok(
      machineLocalViolations.some((v) => v.includes('machine-local path')),
      'must reject machine-local path in README'
    )

    // Missing R1 glass icon
    const missingGlass = path.join(tmpRoot, GLASS_ICON_PATHS[0])
    rmSync(missingGlass)
    const glassViolations = validateRequiredAssets(tmpRoot)
    assert.ok(
      glassViolations.some((v) => v.includes(GLASS_ICON_PATHS[0])),
      'must reject missing R1 glass icon'
    )
    writeFixtureFile(tmpRoot, GLASS_ICON_PATHS[0])

    // Empty store screenshot
    const emptyShot = STORE_SCREENSHOT_PATHS[0]
    writeFixtureFile(tmpRoot, emptyShot, Buffer.alloc(0))
    const emptyShotViolations = validateRequiredAssets(tmpRoot)
    assert.ok(
      emptyShotViolations.some((v) => v.includes(emptyShot) && v.includes('empty')),
      'must reject empty store screenshot'
    )
    writeFixtureFile(tmpRoot, emptyShot)

    // Missing app icon
    rmSync(path.join(tmpRoot, APP_ICON_PATHS[0]))
    const appIconViolations = validateRequiredAssets(tmpRoot)
    assert.ok(
      appIconViolations.some((v) => v.includes(APP_ICON_PATHS[0])),
      'must reject missing app icon'
    )
  } finally {
    rmSync(tmpRoot, { recursive: true, force: true })
  }
}

runNegativeSelfTests()
const violations = validateShowcaseAssets(WORKTREE_ROOT)
assert.deepEqual(violations, [], `Showcase asset regressions failed:\n${violations.join('\n')}`)

console.log(
  `showcase-assets-regressions: ALL PASSED (${REQUIRED_SHOWCASE_ASSETS.length} required assets + README refs)`
)
