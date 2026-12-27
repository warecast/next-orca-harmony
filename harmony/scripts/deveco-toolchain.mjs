import { createHash } from 'node:crypto'
import { execFileSync } from 'node:child_process'
import { createReadStream, existsSync, readFileSync, statSync, writeFileSync } from 'node:fs'
import { delimiter, dirname, join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'

export const ROOT_DIR = resolve(import.meta.dirname, '../..')
export const HARMONY_DIR = resolve(ROOT_DIR, 'harmony')
export const APP_JSON5_PATH = resolve(HARMONY_DIR, 'AppScope/app.json5')
export const BUILD_PROFILE_PATH = resolve(HARMONY_DIR, 'build-profile.json5')

const IS_WIN = process.platform === 'win32'

function pickExisting(candidates) {
  const valid = candidates.filter((p) => typeof p === 'string' && p.length > 0)
  return valid.find((p) => existsSync(p)) ?? valid[0] ?? ''
}

function resolveWindowsDevEcoRoot() {
  return pickExisting([
    process.env.DEVECO_STUDIO_HOME,
    'C:\\Program Files\\Huawei\\DevEco Studio',
    'D:\\Program Files\\Huawei\\DevEco Studio',
    process.env.LOCALAPPDATA ? join(process.env.LOCALAPPDATA, 'Huawei', 'DevEco Studio') : ''
  ])
}

function quoteCmdArg(arg) {
  if (/[\s"&|<>^()]/.test(arg)) {
    return `"${arg.replace(/"/g, '""')}"`
  }
  return arg
}

export function execToolchainSync(bin, args, options = {}) {
  if (IS_WIN && /\.(bat|cmd)$/i.test(bin)) {
    const comspec = process.env.ComSpec || 'cmd.exe'
    const cmdLine = `"${[quoteCmdArg(bin), ...args.map(quoteCmdArg)].join(' ')}"`
    return execFileSync(comspec, ['/d', '/s', '/c', cmdLine], {
      ...options,
      windowsVerbatimArguments: true
    })
  }
  return execFileSync(bin, args, options)
}

export function resolveToolchain() {
  const winStudioRoot = IS_WIN ? resolveWindowsDevEcoRoot() : ''
  const devecoSdkHome = pickExisting([
    process.env.DEVECO_SDK_HOME,
    winStudioRoot ? join(winStudioRoot, 'sdk') : '',
    '/Applications/DevEco-Studio.app/Contents/sdk'
  ])
  const javaHome = pickExisting([
    process.env.JAVA_HOME,
    winStudioRoot ? join(winStudioRoot, 'jbr') : '',
    '/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home'
  ])
  const javaExe = IS_WIN ? 'java.exe' : 'java'
  const hvigorExe = IS_WIN ? 'hvigorw.bat' : 'hvigorw'
  const ohpmExe = IS_WIN ? 'ohpm.bat' : 'ohpm'
  const hdcExe = IS_WIN ? 'hdc.exe' : 'hdc'
  return {
    devecoSdkHome,
    javaHome,
    javaBin: join(javaHome, 'bin', javaExe),
    hvigorwBin: pickExisting([
      process.env.HVIGORW_BIN,
      winStudioRoot ? join(winStudioRoot, 'tools', 'hvigor', 'bin', hvigorExe) : '',
      '/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw'
    ]),
    ohpmBin: pickExisting([
      process.env.OHPM_BIN,
      winStudioRoot ? join(winStudioRoot, 'tools', 'ohpm', 'bin', ohpmExe) : '',
      '/Applications/DevEco-Studio.app/Contents/tools/ohpm/bin/ohpm'
    ]),
    hdcBin: pickExisting([
      process.env.HDC_BIN,
      join(devecoSdkHome, 'default', 'openharmony', 'toolchains', hdcExe)
    ]),
    hapSignToolJar: pickExisting([
      process.env.HAP_SIGN_TOOL_JAR,
      join(devecoSdkHome, 'default', 'openharmony', 'toolchains', 'lib', 'hap-sign-tool.jar')
    ]),
    devecoNodeBinDir: pickExisting([
      winStudioRoot ? join(winStudioRoot, 'tools', 'node') : '',
      '/Applications/DevEco-Studio.app/Contents/tools/node/bin'
    ])
  }
}

export function buildToolchainEnv(toolchain = resolveToolchain()) {
  const pathKey = Object.keys(process.env).find((k) => k.toLowerCase() === 'path') ?? 'PATH'
  const pathParts = [
    join(toolchain.javaHome, 'bin'),
    toolchain.devecoNodeBinDir,
    toolchain.ohpmBin ? dirname(toolchain.ohpmBin) : '',
    dirname(toolchain.hvigorwBin),
    dirname(toolchain.hdcBin),
    process.env[pathKey] ?? ''
  ].filter(Boolean)
  return {
    ...process.env,
    DEVECO_SDK_HOME: toolchain.devecoSdkHome,
    JAVA_HOME: toolchain.javaHome,
    [pathKey]: pathParts.join(delimiter)
  }
}

export function readAppManifest() {
  const raw = readFileSync(APP_JSON5_PATH, 'utf8')
  const bundleMatch = /\bbundleName\s*:\s*['"]([^'"]+)['"]/.exec(raw)
  const nameMatch = /\bversionName\s*:\s*['"]([^'"]+)['"]/.exec(raw)
  const codeMatch = /\bversionCode\s*:\s*(\d+)/.exec(raw)
  if (!bundleMatch || !nameMatch || !codeMatch) {
    throw new Error(`Invalid app manifest: ${APP_JSON5_PATH}`)
  }
  const profileRaw = readFileSync(BUILD_PROFILE_PATH, 'utf8')
  const apiMatch = /compatibleSdkVersion\s*:\s*['"][^'"]*\((\d+)\)['"]/.exec(profileRaw)
  return {
    bundleName: bundleMatch[1],
    versionName: nameMatch[1],
    versionCode: Number(codeMatch[1]),
    compatibleApi: apiMatch ? apiMatch[1] : '20'
  }
}

const CALVER_RE = /^(20\d{2})\.([1-9]|1[0-2])\.([1-9]\d{0,2})$/
const SHANGHAI_YM_FORMATTER = new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Asia/Shanghai',
  year: 'numeric',
  month: 'numeric'
})

export function computeCalVerVersionCode(versionName) {
  const match = CALVER_RE.exec(String(versionName ?? '').trim())
  if (!match) {
    return null
  }
  const year = Number(match[1])
  const month = Number(match[2])
  const seq = Number(match[3])
  return year * 100000 + month * 1000 + seq
}

export function computeNextCalVerVersion(currentVersionName, currentVersionCode, now = new Date()) {
  const parts = Object.fromEntries(
    SHANGHAI_YM_FORMATTER.formatToParts(now).map((part) => [part.type, part.value])
  )
  const year = Number(parts.year)
  const month = Number(parts.month)
  let seq = 1
  const match = CALVER_RE.exec(String(currentVersionName ?? '').trim())
  if (match && Number(match[1]) === year && Number(match[2]) === month) {
    seq = Number(match[3]) + 1
  }
  const versionName = `${year}.${month}.${seq}`
  const calverCode = year * 100000 + month * 1000 + Math.min(seq, 999)
  const versionCode = Math.max(Number(currentVersionCode) + 1, calverCode)
  return { versionName, versionCode }
}

export function bumpAppVersion(nextVersionName) {
  if (!/^\d+\.\d+\.\d+$/.test(nextVersionName)) {
    throw new Error(`Expected x.y.z or YYYY.M.N, got: ${nextVersionName}`)
  }
  const current = readAppManifest()
  const calverCode = computeCalVerVersionCode(nextVersionName)
  const nextCode =
    calverCode !== null ? Math.max(current.versionCode + 1, calverCode) : current.versionCode + 1
  const raw = readFileSync(APP_JSON5_PATH, 'utf8')
  const updated = raw
    .replace(/\bversionCode\s*:\s*\d+/, `versionCode: ${nextCode}`)
    .replace(/\bversionName\s*:\s*['"][^'"]+['"]/, `versionName: '${nextVersionName}'`)
  writeFileSync(APP_JSON5_PATH, updated)
  return { ...current, versionName: nextVersionName, versionCode: nextCode }
}

export async function computeFileDigest(filePath) {
  const size = statSync(filePath).size
  const hash = createHash('sha256')
  await new Promise((resolveDone, rejectDone) => {
    const stream = createReadStream(filePath)
    stream.on('data', (chunk) => hash.update(chunk))
    stream.on('end', resolveDone)
    stream.on('error', rejectDone)
  })
  return { size, sha256: hash.digest('hex') }
}

export function parseCliArgs(argv) {
  const flags = {}
  const positionals = []
  for (let i = 0; i < argv.length; i++) {
    const token = argv[i]
    if (token === '--') {
      continue
    }
    if (!token.startsWith('--')) {
      positionals.push(token)
      continue
    }
    const eqIdx = token.indexOf('=')
    if (eqIdx !== -1) {
      flags[token.slice(2, eqIdx)] = token.slice(eqIdx + 1)
      continue
    }
    const key = token.slice(2)
    const next = argv[i + 1]
    if (next && !next.startsWith('--')) {
      flags[key] = next
      i++
    } else {
      flags[key] = true
    }
  }
  return { flags, positionals }
}

export function listHdcTargets(toolchain = resolveToolchain()) {
  if (!existsSync(toolchain.hdcBin)) {
    return []
  }
  try {
    const out = execFileSync(toolchain.hdcBin, ['list', 'targets'], {
      env: buildToolchainEnv(toolchain),
      encoding: 'utf8'
    })
    return out
      .split(/\r?\n/)
      .map((line) => line.trim())
      .filter((line) => line && line !== '[Empty]')
  } catch {
    return []
  }
}

export function printDoctorReport() {
  const tc = resolveToolchain()
  const manifest = readAppManifest()
  const targets = listHdcTargets(tc)
  const report = {
    app: manifest,
    toolchain: {
      hvigorw: existsSync(tc.hvigorwBin) ? tc.hvigorwBin : `MISSING (${tc.hvigorwBin})`,
      hdc: existsSync(tc.hdcBin) ? tc.hdcBin : `MISSING (${tc.hdcBin})`,
      java: existsSync(tc.javaBin) ? tc.javaBin : `MISSING (${tc.javaBin})`,
      hapSignToolJar: existsSync(tc.hapSignToolJar)
        ? tc.hapSignToolJar
        : `MISSING (${tc.hapSignToolJar})`
    },
    hdcTargets: targets
  }
  console.log(JSON.stringify(report, null, 2))
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  if (process.argv.includes('--doctor')) {
    printDoctorReport()
  }
}
