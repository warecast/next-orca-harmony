import { execFileSync } from 'node:child_process'
import {
  copyFileSync,
  cpSync,
  existsSync,
  mkdirSync,
  readFileSync,
  rmSync,
  statSync
} from 'node:fs'
import { homedir } from 'node:os'
import { basename, join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { HARMONY_DIR, ROOT_DIR, parseCliArgs } from './deveco-toolchain.mjs'

export const GHOSTTY_UPSTREAM_REPO = 'https://github.com/ghostty-org/ghostty.git'
export const GHOSTTY_UPSTREAM_TAG = 'vt-1.1.0'
export const GHOSTTY_UPSTREAM_COMMIT = '58deb5fb92503433c9da25047f9e7932b0ef1a2c'
export const GHOSTTY_TARGET_TRIPLE = 'aarch64-linux-musl'
export const GHOSTTY_OPTIMIZE_MODE = 'ReleaseFast'
export const GHOSTTY_ZIG_VERSION = '0.17.0'

const CACHE_DIR = resolve(ROOT_DIR, '.cache/ghostty-vt')
const GHOSTTY_DIR = resolve(CACHE_DIR, 'ghostty')
const DEPS_DIR = resolve(CACHE_DIR, 'deps')
const ZIG_CACHE_DIR = resolve(CACHE_DIR, 'zig-cache')
const OUTPUT_DIR = resolve(HARMONY_DIR, 'podpilot-ghostty-vt/prebuilt/arm64-v8a')
const OUTPUT_LIB = resolve(OUTPUT_DIR, 'libghostty_vt.a')
const OUTPUT_INCLUDE_DIR = resolve(OUTPUT_DIR, 'include')
const OUTPUT_VT_HEADER = resolve(OUTPUT_INCLUDE_DIR, 'ghostty/vt.h')

const LIB_VT_DEP_MANIFESTS = [
  { file: 'build.zig.zon', names: ['aro', 'uucode'] },
  { file: 'pkg/translate-c/build.zig.zon', names: ['translate_c'] },
  { file: 'pkg/wuffs/build.zig.zon', names: ['wuffs', 'pixels'] },
  { file: 'pkg/highway/build.zig.zon', names: ['highway'] }
]

function parseSemver(raw) {
  const match = /(\d+)\.(\d+)\.(\d+)/.exec(String(raw ?? ''))
  if (!match) {
    return null
  }
  return [Number(match[1]), Number(match[2]), Number(match[3])]
}

function semverGte(actual, required) {
  const a = parseSemver(actual)
  const r = parseSemver(required)
  if (!a || !r) {
    return false
  }
  for (let i = 0; i < 3; i++) {
    if (a[i] !== r[i]) {
      return a[i] > r[i]
    }
  }
  return true
}

function whichBinary(name) {
  try {
    return execFileSync('which', [name], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] })
      .trim()
      .split(/\r?\n/)[0]
  } catch {
    return ''
  }
}

function readZigVersion(cmd, prefixArgs = []) {
  try {
    return execFileSync(cmd, [...prefixArgs, 'version'], {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore']
    }).trim()
  } catch {
    return ''
  }
}

function readMinimumZigVersion(ghosttyDir) {
  const zonPath = resolve(ghosttyDir, 'build.zig.zon')
  if (!existsSync(zonPath)) {
    return GHOSTTY_ZIG_VERSION
  }
  const match = /\.minimum_zig_version\s*=\s*"([^"]+)"/.exec(readFileSync(zonPath, 'utf8'))
  return match ? match[1] : GHOSTTY_ZIG_VERSION
}

function resolveMiseBinary() {
  const fromPath = whichBinary('mise')
  if (fromPath) {
    return fromPath
  }
  const localMise = join(homedir(), '.local/bin/mise')
  return existsSync(localMise) ? localMise : ''
}

function resolveZigRunner(explicitZig, requiredVersion = GHOSTTY_ZIG_VERSION) {
  if (explicitZig) {
    return {
      cmd: explicitZig,
      prefixArgs: [],
      version: readZigVersion(explicitZig),
      source: 'flag'
    }
  }

  const pathZig = whichBinary('zig')
  if (pathZig) {
    const version = readZigVersion(pathZig)
    if (semverGte(version, requiredVersion)) {
      return { cmd: pathZig, prefixArgs: [], version, source: 'path' }
    }
  }

  const miseBin = resolveMiseBinary()
  if (miseBin) {
    const prefixArgs = ['exec', `zig@${requiredVersion}`, '--', 'zig']
    const version = readZigVersion(miseBin, prefixArgs)
    if (semverGte(version, requiredVersion)) {
      return { cmd: miseBin, prefixArgs, version, source: `mise:zig@${requiredVersion}` }
    }
    return { cmd: '', prefixArgs: [], version: '', source: '', miseBin }
  }

  return { cmd: '', prefixArgs: [], version: '', source: '', miseBin: '' }
}

function ensureGhosttyCheckout() {
  mkdirSync(CACHE_DIR, { recursive: true })
  if (!existsSync(resolve(GHOSTTY_DIR, '.git'))) {
    execFileSync(
      'git',
      [
        'clone',
        '--depth',
        '1',
        '--branch',
        GHOSTTY_UPSTREAM_TAG,
        GHOSTTY_UPSTREAM_REPO,
        GHOSTTY_DIR
      ],
      { stdio: 'inherit' }
    )
  }
  const head = execFileSync('git', ['-C', GHOSTTY_DIR, 'rev-parse', 'HEAD'], {
    encoding: 'utf8'
  }).trim()
  if (head !== GHOSTTY_UPSTREAM_COMMIT) {
    execFileSync(
      'git',
      ['-C', GHOSTTY_DIR, 'fetch', '--depth', '1', 'origin', 'tag', GHOSTTY_UPSTREAM_TAG],
      { stdio: 'inherit' }
    )
    execFileSync('git', ['-C', GHOSTTY_DIR, 'checkout', '--detach', GHOSTTY_UPSTREAM_COMMIT], {
      stdio: 'inherit'
    })
  }
}

function parseZonDependency(zonSource, depName) {
  const blockRe = new RegExp(`\\.${depName}\\s*=\\s*\\.\\{([\\s\\S]*?)\\n\\s*\\},`)
  const block = blockRe.exec(zonSource)
  if (!block) {
    throw new Error(`Dependency .${depName} not found in build.zig.zon`)
  }
  const urlMatch = /\.url\s*=\s*"([^"]+)"/.exec(block[1])
  const hashMatch = /\.hash\s*=\s*"([^"]+)"/.exec(block[1])
  if (!urlMatch || !hashMatch) {
    throw new Error(`Dependency .${depName} missing url/hash`)
  }
  return { name: depName, url: urlMatch[1], hash: hashMatch[1] }
}

// Prefetch tarballs via curl (respects HTTPS_PROXY) and stage them directly into
// ZIG_GLOBAL_CACHE_DIR/p/<hash>.tar.gz to bypass Zig 0.17.0 HTTP proxy 400 and local
// `zig fetch` double-nested archive repack bugs.
function prefetchLibVtDependencies(ghosttyDir) {
  const pkgCacheDir = resolve(ZIG_CACHE_DIR, 'p')
  mkdirSync(DEPS_DIR, { recursive: true })
  mkdirSync(pkgCacheDir, { recursive: true })

  for (const manifest of LIB_VT_DEP_MANIFESTS) {
    const zonSource = readFileSync(resolve(ghosttyDir, manifest.file), 'utf8')
    for (const depName of manifest.names) {
      const dep = parseZonDependency(zonSource, depName)
      const cachedTarball = resolve(pkgCacheDir, `${dep.hash}.tar.gz`)
      if (existsSync(cachedTarball)) {
        continue
      }
      const downloaded = resolve(DEPS_DIR, basename(dep.url))
      if (!existsSync(downloaded)) {
        execFileSync(
          'curl',
          ['-fSL', '--retry', '3', '--retry-delay', '2', dep.url, '-o', downloaded],
          { stdio: 'inherit' }
        )
      }
      copyFileSync(downloaded, cachedTarball)
    }
  }
}

function stagePrebuiltArtifacts(ghosttyDir) {
  const zigOutLib = resolve(ghosttyDir, 'zig-out/lib/libghostty-vt.a')
  const zigOutInclude = resolve(ghosttyDir, 'zig-out/include/ghostty')
  const umbrellaHeader = resolve(ghosttyDir, 'include/ghostty.h')

  if (!existsSync(zigOutLib)) {
    throw new Error(`Expected static archive not found: ${zigOutLib}`)
  }
  if (!existsSync(resolve(zigOutInclude, 'vt.h'))) {
    throw new Error(`Expected C headers not found under: ${zigOutInclude}`)
  }

  rmSync(OUTPUT_DIR, { recursive: true, force: true })
  mkdirSync(OUTPUT_INCLUDE_DIR, { recursive: true })
  copyFileSync(zigOutLib, OUTPUT_LIB)
  cpSync(zigOutInclude, resolve(OUTPUT_INCLUDE_DIR, 'ghostty'), { recursive: true })
  if (existsSync(umbrellaHeader)) {
    copyFileSync(umbrellaHeader, resolve(OUTPUT_INCLUDE_DIR, 'ghostty.h'))
  }
}

export function runBuildLibghosttyVt(argv = process.argv.slice(2)) {
  const { flags } = parseCliArgs(argv)
  const dryRun = Boolean(flags['dry-run'])
  const checkOnly = Boolean(flags.check)
  const useDocker = Boolean(flags.docker)
  const requiredZig = readMinimumZigVersion(GHOSTTY_DIR)
  const explicitZig = typeof flags.zig === 'string' ? flags.zig : ''

  const summary = {
    repo: GHOSTTY_UPSTREAM_REPO,
    tag: GHOSTTY_UPSTREAM_TAG,
    commit: GHOSTTY_UPSTREAM_COMMIT,
    target: GHOSTTY_TARGET_TRIPLE,
    optimize: GHOSTTY_OPTIMIZE_MODE,
    zigVersion: requiredZig,
    cacheDir: CACHE_DIR,
    outputLib: OUTPUT_LIB,
    outputIncludeDir: OUTPUT_INCLUDE_DIR,
    mode: useDocker ? 'docker' : 'host-zig'
  }

  if (dryRun) {
    console.log(JSON.stringify({ dryRun: true, ...summary }, null, 2))
    return { ok: true, dryRun: true, ...summary }
  }

  if (checkOnly) {
    const present = existsSync(OUTPUT_LIB)
    const headersPresent = existsSync(OUTPUT_VT_HEADER)
    const size = present ? statSync(OUTPUT_LIB).size : 0
    const ok = present && headersPresent
    console.log(JSON.stringify({ present, headersPresent, size, ...summary }, null, 2))
    if (!ok) {
      process.exitCode = 1
    }
    return { ok, present, headersPresent, size, ...summary }
  }

  if (useDocker) {
    console.error(
      [
        '--docker mode is not configured for Route C yet.',
        `Use host Zig via mise: mise install zig@${requiredZig} && node harmony/scripts/build-libghostty-vt.mjs`
      ].join('\n')
    )
    process.exitCode = 1
    return { ok: false, reason: 'docker-unsupported', ...summary }
  }

  ensureGhosttyCheckout()
  const zigRequired = readMinimumZigVersion(GHOSTTY_DIR)
  const zigRunner = resolveZigRunner(explicitZig, zigRequired)

  if (!zigRunner.cmd) {
    const hint = zigRunner.miseBin
      ? `Install via mise: ${zigRunner.miseBin} install zig@${zigRequired}`
      : `Install Zig ${zigRequired} (or install mise and run: mise install zig@${zigRequired})`
    console.error(
      [
        `zig >= ${zigRequired} not found in PATH or mise.`,
        hint,
        `Pinned upstream: ${GHOSTTY_UPSTREAM_REPO} @ ${GHOSTTY_UPSTREAM_TAG} (${GHOSTTY_UPSTREAM_COMMIT})`
      ].join('\n')
    )
    process.exitCode = 1
    return { ok: false, reason: 'missing-zig', ...summary, zigVersion: zigRequired }
  }

  prefetchLibVtDependencies(GHOSTTY_DIR)

  const buildArgs = [
    ...zigRunner.prefixArgs,
    'build',
    '-Demit-lib-vt=true',
    `-Dtarget=${GHOSTTY_TARGET_TRIPLE}`,
    `-Doptimize=${GHOSTTY_OPTIMIZE_MODE}`,
    '--summary',
    'all'
  ]
  execFileSync(zigRunner.cmd, buildArgs, {
    cwd: GHOSTTY_DIR,
    stdio: 'inherit',
    env: {
      ...process.env,
      ZIG_GLOBAL_CACHE_DIR: ZIG_CACHE_DIR
    }
  })

  stagePrebuiltArtifacts(GHOSTTY_DIR)
  const size = statSync(OUTPUT_LIB).size
  console.log(
    JSON.stringify(
      {
        ok: true,
        ...summary,
        zigVersion: zigRunner.version,
        zigSource: zigRunner.source,
        size
      },
      null,
      2
    )
  )
  return { ok: true, ...summary, zigVersion: zigRunner.version, zigSource: zigRunner.source, size }
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  runBuildLibghosttyVt()
}
