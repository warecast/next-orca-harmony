import { copyFileSync, existsSync, mkdirSync, statSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { HARMONY_DIR, parseCliArgs } from './deveco-toolchain.mjs'

const TARGET_LIB = resolve(HARMONY_DIR, 'libghostty-ohos/prebuilt/arm64-v8a/libghostty_vt.a')

function printRebuildHint() {
  console.log(
    [
      'libghostty_vt.a is missing (gitignored local build artifact).',
      'Populate it with one of:',
      '  node harmony/scripts/prepare-ghostty-vt.mjs --from-path <path/to/libghostty_vt.a>',
      '  # Or build from upstream ghostty-org/ghostty (vt-1.1.0):',
      '  # zig build -Dtarget=aarch64-linux-musl -Doptimize=ReleaseFast'
    ].join('\n')
  )
}

export function runPrepareGhosttyVt(argv = process.argv.slice(2)) {
  const { flags } = parseCliArgs(argv)
  const dryRun = Boolean(flags['dry-run'])
  const checkOnly = Boolean(flags.check)
  const fromPath = typeof flags['from-path'] === 'string' ? resolve(flags['from-path']) : ''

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
  runPrepareGhosttyVt()
}
