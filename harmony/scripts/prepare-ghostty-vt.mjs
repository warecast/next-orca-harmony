import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import {
  copyFileSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync
} from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { HARMONY_DIR, parseCliArgs } from './deveco-toolchain.mjs'

const TARGET_LIB = resolve(HARMONY_DIR, 'libghostty-ohos/prebuilt/arm64-v8a/libghostty_vt.a')
const OHPM_HAR_URL = 'https://ohpm.openharmony.cn/ohpm/libghostty-ohos/-/libghostty-ohos-0.1.1.har'
const EXPECTED_HAR_SHA512 =
  'p1Ag9mjQpbcAm+/NgOsAdmkdLASXWDNAvmyp1JJoewtEsKmMTAfxjppPlSMdnhk+0LjXHix14gY2WpSqO2vlpA=='
const EXPECTED_VT_SHA256 = '0f546802c8aac5262e41d02835974722dec172fd322171d1901b0971607907c0'
const HAR_ARCHIVE_MEMBER = 'package/prebuilt/arm64-v8a/libghostty_vt.a'

function sha256Hex(filePath) {
  return createHash('sha256').update(readFileSync(filePath)).digest('hex')
}

function printRebuildHint() {
  console.log(
    [
      'libghostty_vt.a is missing (gitignored local build artifact).',
      'Populate it with one of:',
      '  node harmony/scripts/prepare-ghostty-vt.mjs --from-ohpm',
      '  node harmony/scripts/prepare-ghostty-vt.mjs --from-path <path/to/libghostty_vt.a>',
      '  # Or build from upstream ghostty-org/ghostty (vt-1.1.0):',
      '  # zig build -Dtarget=aarch64-linux-musl -Doptimize=ReleaseFast'
    ].join('\n')
  )
}

async function fetchFromOhpm(dryRun) {
  if (dryRun) {
    console.log(
      `[dry-run] Would fetch ${OHPM_HAR_URL} (sha256=${EXPECTED_VT_SHA256}) -> ${TARGET_LIB}`
    )
    return { ok: true, target: TARGET_LIB, dryRun: true }
  }

  if (existsSync(TARGET_LIB) && sha256Hex(TARGET_LIB) === EXPECTED_VT_SHA256) {
    const size = statSync(TARGET_LIB).size
    console.log(
      `libghostty_vt.a already verified (${size} bytes, sha256=${EXPECTED_VT_SHA256}) at ${TARGET_LIB}`
    )
    return { ok: true, target: TARGET_LIB, size, verified: true }
  }

  console.log(`Downloading ${OHPM_HAR_URL}...`)
  const response = await fetch(OHPM_HAR_URL)
  if (!response.ok) {
    throw new Error(`Failed to download libghostty-ohos HAR: HTTP ${response.status}`)
  }
  const harBuffer = Buffer.from(await response.arrayBuffer())
  const actualSha512 = createHash('sha512').update(harBuffer).digest('base64')
  if (actualSha512 !== EXPECTED_HAR_SHA512) {
    throw new Error(
      `libghostty-ohos HAR SHA-512 mismatch: expected ${EXPECTED_HAR_SHA512}, got ${actualSha512}`
    )
  }

  const tmpDir = mkdtempSync(join(tmpdir(), 'podpilot-ghostty-vt-'))
  try {
    const harPath = join(tmpDir, 'libghostty-ohos-0.1.1.har')
    writeFileSync(harPath, harBuffer)
    execFileSync('tar', ['-xzf', harPath, '-C', tmpDir, HAR_ARCHIVE_MEMBER])
    const extractedLib = join(tmpDir, HAR_ARCHIVE_MEMBER)
    if (!existsSync(extractedLib)) {
      throw new Error(`Archive member not found after extraction: ${HAR_ARCHIVE_MEMBER}`)
    }
    const actualVtSha256 = sha256Hex(extractedLib)
    if (actualVtSha256 !== EXPECTED_VT_SHA256) {
      throw new Error(
        `libghostty_vt.a SHA-256 mismatch: expected ${EXPECTED_VT_SHA256}, got ${actualVtSha256}`
      )
    }
    mkdirSync(dirname(TARGET_LIB), { recursive: true })
    copyFileSync(extractedLib, TARGET_LIB)
    const size = statSync(TARGET_LIB).size
    console.log(
      `Prepared libghostty_vt.a (${size} bytes, sha256=${actualVtSha256}) at ${TARGET_LIB}`
    )
    return { ok: true, target: TARGET_LIB, size, verified: true }
  } finally {
    rmSync(tmpDir, { recursive: true, force: true })
  }
}

export async function runPrepareGhosttyVt(argv = process.argv.slice(2)) {
  const { flags } = parseCliArgs(argv)
  const dryRun = Boolean(flags['dry-run'])
  const checkOnly = Boolean(flags.check)
  const fromOhpm = Boolean(flags['from-ohpm'])
  const fromPath = typeof flags['from-path'] === 'string' ? resolve(flags['from-path']) : ''

  if (fromOhpm) {
    return fetchFromOhpm(dryRun)
  }

  if (fromPath) {
    if (!existsSync(fromPath)) {
      throw new Error(`Source libghostty_vt.a not found: ${fromPath}`)
    }
    if (dryRun) {
      console.log(`[dry-run] Would copy ${fromPath} -> ${TARGET_LIB}`)
      return { ok: true, target: TARGET_LIB, dryRun: true }
    }
    mkdirSync(dirname(TARGET_LIB), { recursive: true })
    copyFileSync(fromPath, TARGET_LIB)
    const size = statSync(TARGET_LIB).size
    console.log(`Prepared libghostty_vt.a (${size} bytes) at ${TARGET_LIB}`)
    return { ok: true, target: TARGET_LIB, size }
  }

  if (existsSync(TARGET_LIB)) {
    const size = statSync(TARGET_LIB).size
    console.log(`libghostty_vt.a present (${size} bytes) at ${TARGET_LIB}`)
    return { ok: true, target: TARGET_LIB, size }
  }

  if (dryRun) {
    console.log(`[dry-run] Target path: ${TARGET_LIB}`)
    return { ok: true, target: TARGET_LIB, dryRun: true }
  }

  printRebuildHint()
  if (checkOnly) {
    process.exitCode = 1
    return { ok: false, target: TARGET_LIB }
  }
  return { ok: false, target: TARGET_LIB }
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  runPrepareGhosttyVt().catch((err) => {
    console.error(err instanceof Error ? err.message : String(err))
    process.exit(1)
  })
}
