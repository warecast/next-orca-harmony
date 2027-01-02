import assert from 'node:assert/strict'
import { existsSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { inflateRawSync } from 'node:zlib'
import {
  HARMONY_DIR,
  computeCalVerVersionCode,
  parseCliArgs,
  readAppManifest
} from './deveco-toolchain.mjs'
import { CHANGELOG_PATH, findChangelogSection } from './release-notes.mjs'

export const DEFAULT_MAX_HAP_MB = 80
export const DEFAULT_TSNET_SO_PATH = resolve(HARMONY_DIR, 'entry/libs/arm64-v8a/liborca_tsnet.so')
export const TSNET_HAP_ENTRY = 'libs/arm64-v8a/liborca_tsnet.so'
export const GHOSTTY_VT_HAP_ENTRY = 'libs/arm64-v8a/libpodpilot_ghostty_vt.so'
export const DEFAULT_BUILD_PROFILE_PATH = resolve(HARMONY_DIR, 'entry/build-profile.json5')
export const DEFAULT_OBFUSCATION_RULES_PATH = resolve(HARMONY_DIR, 'entry/obfuscation-rules.txt')

const ELF_MAGIC = Buffer.from([0x7f, 0x45, 0x4c, 0x46])
const ELF_CLASS_64 = 2
const ELF_DATA_2LSB = 1
const EM_AARCH64 = 183
const MIN_ELF64_HEADER_BYTES = 64

export function validateCalVerAlignment({ versionName, versionCode, changelogMarkdown }) {
  const errors = []
  const warnings = []
  const name = String(versionName ?? '').trim()
  const code = Number(versionCode)

  if (!name) {
    errors.push('Missing versionName in app.json5')
    return { ok: false, errors, warnings, expectedCode: null }
  }
  if (!Number.isInteger(code) || code <= 0) {
    errors.push(`Invalid versionCode "${versionCode}": expected positive integer`)
  }

  const expectedCode = computeCalVerVersionCode(name)
  if (expectedCode === null) {
    warnings.push(`versionName "${name}" is not CalVer (YYYY.M.N); skipping CalVer code check`)
  } else if (code !== expectedCode) {
    errors.push(`versionCode mismatch for CalVer "${name}": expected ${expectedCode}, got ${code}`)
  }

  const section = findChangelogSection(String(changelogMarkdown ?? ''), name)
  if (!section) {
    errors.push(`Missing "## [${name}]" section in harmony/CHANGELOG.md`)
  } else {
    if (!section.zhText || !section.zhText.trim()) {
      errors.push(`CHANGELOG section [${name}] is missing Chinese release notes`)
    }
    if (!section.enText || !section.enText.trim()) {
      errors.push(`CHANGELOG section [${name}] is missing English release notes`)
    }
  }

  return { ok: errors.length === 0, errors, warnings, expectedCode }
}

export function validateArtifactSize(artifactPath, maxMb = DEFAULT_MAX_HAP_MB) {
  const errors = []
  const budgetMb = Number(maxMb)
  if (!Number.isFinite(budgetMb) || budgetMb <= 0) {
    errors.push(`Invalid --max-mb value "${maxMb}": expected positive number`)
    return { ok: false, errors, sizeBytes: 0, maxBytes: 0 }
  }
  const maxBytes = Math.floor(budgetMb * 1024 * 1024)
  if (!artifactPath || !existsSync(artifactPath)) {
    errors.push(`Release artifact not found: ${artifactPath || '(empty path)'}`)
    return { ok: false, errors, sizeBytes: 0, maxBytes }
  }
  const sizeBytes = statSync(artifactPath).size
  if (sizeBytes <= 0) {
    errors.push(`Release artifact is empty (0 bytes): ${artifactPath}`)
  } else if (sizeBytes > maxBytes) {
    const actualMb = (sizeBytes / (1024 * 1024)).toFixed(2)
    errors.push(
      `Release artifact exceeds size budget: ${actualMb} MiB > ${budgetMb} MiB (${artifactPath})`
    )
  }
  return { ok: errors.length === 0, errors, sizeBytes, maxBytes }
}

export function validateElf64Aarch64Buffer(buf, label = '(buffer)') {
  const errors = []
  if (!buf || buf.length < MIN_ELF64_HEADER_BYTES) {
    errors.push(
      `Native library too small for ELF64 header (${buf?.length ?? 0} < ${MIN_ELF64_HEADER_BYTES} bytes): ${label}`
    )
    return { ok: false, errors, machine: null, elfClass: null }
  }
  if (!buf.subarray(0, 4).equals(ELF_MAGIC)) {
    errors.push(`Invalid ELF magic bytes in ${label}`)
    return { ok: false, errors, machine: null, elfClass: null }
  }
  const elfClass = buf[4]
  const dataEncoding = buf[5]
  if (elfClass !== ELF_CLASS_64) {
    errors.push(`Expected ELF64 (class=2) in ${label}, got class=${elfClass}`)
  }
  if (dataEncoding !== ELF_DATA_2LSB) {
    errors.push(`Expected little-endian ELF (data=1) in ${label}, got data=${dataEncoding}`)
  }
  const machine = buf.readUInt16LE(18)
  if (machine !== EM_AARCH64) {
    errors.push(`Expected EM_AARCH64 (183) in ${label}, got e_machine=${machine}`)
  }
  return { ok: errors.length === 0, errors, machine, elfClass }
}

export function validateElf64Aarch64(filePath) {
  if (!filePath || !existsSync(filePath)) {
    return {
      ok: false,
      errors: [`Native library not found: ${filePath || '(empty path)'}`],
      machine: null,
      elfClass: null
    }
  }
  return validateElf64Aarch64Buffer(readFileSync(filePath), filePath)
}

export function readZipEntry(zipPath, targetName) {
  const buf = readFileSync(zipPath)
  const minEocd = 22
  const maxComment = 65535
  const searchStart = Math.max(0, buf.length - minEocd - maxComment)
  let eocdOffset = -1
  for (let i = buf.length - minEocd; i >= searchStart; i -= 1) {
    if (buf.readUInt32LE(i) === 0x06054b50) {
      eocdOffset = i
      break
    }
  }
  if (eocdOffset === -1) {
    throw new Error(`Invalid ZIP archive (missing EOCD): ${zipPath}`)
  }
  const totalEntries = buf.readUInt16LE(eocdOffset + 10)
  let cdOffset = buf.readUInt32LE(eocdOffset + 16)
  for (let i = 0; i < totalEntries; i += 1) {
    if (cdOffset + 46 > buf.length || buf.readUInt32LE(cdOffset) !== 0x02014b50) {
      throw new Error(`Corrupt ZIP central directory in ${zipPath}`)
    }
    const method = buf.readUInt16LE(cdOffset + 10)
    const compSize = buf.readUInt32LE(cdOffset + 20)
    const nameLen = buf.readUInt16LE(cdOffset + 28)
    const extraLen = buf.readUInt16LE(cdOffset + 30)
    const commentLen = buf.readUInt16LE(cdOffset + 32)
    const localOffset = buf.readUInt32LE(cdOffset + 42)
    const name = buf.subarray(cdOffset + 46, cdOffset + 46 + nameLen).toString('utf8')
    cdOffset += 46 + nameLen + extraLen + commentLen
    if (name !== targetName) {
      continue
    }
    if (localOffset + 30 > buf.length || buf.readUInt32LE(localOffset) !== 0x04034b50) {
      throw new Error(`Corrupt ZIP local header for "${targetName}" in ${zipPath}`)
    }
    const localNameLen = buf.readUInt16LE(localOffset + 26)
    const localExtraLen = buf.readUInt16LE(localOffset + 28)
    const dataStart = localOffset + 30 + localNameLen + localExtraLen
    const raw = buf.subarray(dataStart, dataStart + compSize)
    if (method === 0) {
      return raw
    }
    if (method === 8) {
      return inflateRawSync(raw)
    }
    throw new Error(`Unsupported ZIP compression method ${method} for "${targetName}"`)
  }
  return null
}

export function validateHapNativeLibraries(
  hapPath,
  requiredEntries = [GHOSTTY_VT_HAP_ENTRY],
  optionalEntries = [TSNET_HAP_ENTRY]
) {
  const errors = []
  const entries = {}
  if (!hapPath || !existsSync(hapPath)) {
    return {
      ok: false,
      errors: [`HAP not found: ${hapPath || '(empty path)'}`],
      entries
    }
  }
  for (const entryName of [...requiredEntries, ...optionalEntries]) {
    const required = requiredEntries.includes(entryName)
    let data = null
    try {
      data = readZipEntry(hapPath, entryName)
    } catch (err) {
      errors.push(err instanceof Error ? err.message : String(err))
      entries[entryName] = { ok: false, skipped: false }
      continue
    }
    if (!data) {
      if (required) {
        errors.push(`Missing required native library in HAP: ${entryName}`)
        entries[entryName] = { ok: false, skipped: false }
      } else {
        entries[entryName] = { ok: true, skipped: true }
      }
      continue
    }
    const elfRes = validateElf64Aarch64Buffer(data, `${hapPath}!/${entryName}`)
    entries[entryName] = { skipped: false, ...elfRes }
    errors.push(...elfRes.errors)
  }
  return { ok: errors.length === 0, errors, entries }
}

function extractBalancedBlock(text, openBraceIndex) {
  let depth = 0
  let quote = ''
  let comment = ''
  for (let i = openBraceIndex; i < text.length; i += 1) {
    const ch = text[i]
    const next = text[i + 1]
    if (comment === '//') {
      if (ch === '\n') {
        comment = ''
      }
      continue
    }
    if (comment === '/*') {
      if (ch === '*' && next === '/') {
        comment = ''
        i += 1
      }
      continue
    }
    if (quote) {
      if (ch === '\\') {
        i += 1
      } else if (ch === quote) {
        quote = ''
      }
      continue
    }
    if (ch === '/' && (next === '/' || next === '*')) {
      comment = `/${next}`
      i += 1
    } else if (ch === "'" || ch === '"') {
      quote = ch
    } else if (ch === '{') {
      depth += 1
    } else if (ch === '}' && --depth === 0) {
      return text.slice(openBraceIndex, i + 1)
    }
  }
  return ''
}

function findEnclosingObjectBlock(text, matchIndex) {
  for (let i = matchIndex; i >= 0; i -= 1) {
    if (text[i] === '{') {
      const candidate = extractBalancedBlock(text, i)
      if (candidate && i + candidate.length > matchIndex) {
        return candidate
      }
    }
  }
  return ''
}

export function parseReleaseObfuscationConfig(profileSource, rulesSource = '') {
  const releaseNameMatch = /\bname\s*:\s*['"]release['"]/.exec(profileSource)
  if (!releaseNameMatch) {
    return { found: false, enabled: null, ruleFiles: [], propertyObfuscationEnabled: false }
  }
  const block = findEnclosingObjectBlock(profileSource, releaseNameMatch.index)
  const obfKeyMatch = /\bobfuscation\s*:\s*\{/.exec(block)
  const obfText = obfKeyMatch
    ? extractBalancedBlock(block, obfKeyMatch.index + obfKeyMatch[0].length - 1)
    : ''
  const enableMatch = /\benable\s*:\s*(true|false)/.exec(obfText)
  const enabled = enableMatch ? enableMatch[1] === 'true' : null
  const filesMatch = /\bfiles\s*:\s*\[([^\]]*)\]/.exec(obfText)
  const ruleFiles = filesMatch
    ? [...filesMatch[1].matchAll(/['"]([^'"]+)['"]/g)].map((m) => m[1])
    : []
  const activeRuleLines = String(rulesSource ?? '')
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => line.length > 0 && !line.startsWith('#'))
  const propertyObfuscationEnabled = activeRuleLines.some((line) =>
    line.includes('-enable-property-obfuscation')
  )
  return {
    found: Boolean(obfKeyMatch),
    enabled,
    ruleFiles,
    propertyObfuscationEnabled
  }
}

export function validateReleaseObfuscation({
  profileSource,
  rulesSource = '',
  requireObfuscation = false
}) {
  const errors = []
  const warnings = []
  const config = parseReleaseObfuscationConfig(profileSource, rulesSource)

  if (!config.found || config.enabled === null) {
    const msg = 'Release obfuscation ruleOptions.enable not configured in entry/build-profile.json5'
    if (requireObfuscation) {
      errors.push(msg)
    } else {
      warnings.push(msg)
    }
  } else if (!config.enabled) {
    const msg = 'Release obfuscation is disabled (ruleOptions.enable: false)'
    if (requireObfuscation) {
      errors.push(msg)
    } else {
      warnings.push(`${msg}; pass --require-obfuscation once controlled ArkGuard rules are active`)
    }
  } else if (config.propertyObfuscationEnabled) {
    const msg =
      'ArkGuard obfuscation-rules.txt enables -enable-property-obfuscation, which risks breaking JSON/JS-bridge models'
    if (requireObfuscation) {
      errors.push(msg)
    } else {
      warnings.push(msg)
    }
  }

  return { ok: errors.length === 0, errors, warnings, config }
}

function makeMinimalElf64Header(elfClass = ELF_CLASS_64, machine = EM_AARCH64) {
  const buf = Buffer.alloc(MIN_ELF64_HEADER_BYTES, 0)
  ELF_MAGIC.copy(buf, 0)
  buf[4] = elfClass
  buf[5] = ELF_DATA_2LSB
  buf[6] = 1 // EV_CURRENT
  buf.writeUInt16LE(3, 16) // ET_DYN
  buf.writeUInt16LE(machine, 18)
  buf.writeUInt32LE(1, 20) // EV_CURRENT
  return buf
}

function makeStoredZip(files) {
  const localParts = []
  const cdParts = []
  let offset = 0
  for (const [name, data] of Object.entries(files)) {
    const nameBuf = Buffer.from(name, 'utf8')
    const dataBuf = Buffer.isBuffer(data) ? data : Buffer.from(data)
    const lfh = Buffer.alloc(30 + nameBuf.length, 0)
    lfh.writeUInt32LE(0x04034b50, 0)
    lfh.writeUInt16LE(20, 4)
    lfh.writeUInt16LE(0, 8) // STORED
    lfh.writeUInt32LE(dataBuf.length, 18)
    lfh.writeUInt32LE(dataBuf.length, 22)
    lfh.writeUInt16LE(nameBuf.length, 26)
    nameBuf.copy(lfh, 30)
    localParts.push(lfh, dataBuf)

    const cdh = Buffer.alloc(46 + nameBuf.length, 0)
    cdh.writeUInt32LE(0x02014b50, 0)
    cdh.writeUInt16LE(20, 4)
    cdh.writeUInt16LE(20, 6)
    cdh.writeUInt16LE(0, 10) // STORED
    cdh.writeUInt32LE(dataBuf.length, 20)
    cdh.writeUInt32LE(dataBuf.length, 24)
    cdh.writeUInt16LE(nameBuf.length, 28)
    cdh.writeUInt32LE(offset, 42)
    nameBuf.copy(cdh, 46)
    cdParts.push(cdh)
    offset += lfh.length + dataBuf.length
  }
  const cdSize = cdParts.reduce((sum, b) => sum + b.length, 0)
  const eocd = Buffer.alloc(22, 0)
  eocd.writeUInt32LE(0x06054b50, 0)
  eocd.writeUInt16LE(cdParts.length, 8)
  eocd.writeUInt16LE(cdParts.length, 10)
  eocd.writeUInt32LE(cdSize, 12)
  eocd.writeUInt32LE(offset, 16)
  return Buffer.concat([...localParts, ...cdParts, eocd])
}

export function runSelfTest() {
  const tmpDir = mkdtempSync(join(tmpdir(), 'podpilot-artifact-guard-'))
  try {
    const sampleChangelog =
      '## [2027.1.4] - 2027-01-02\n### 中文更新说明\n- 新增测试特性\n### English Release Notes\n- Add test feature'
    const calverCases = [
      ['2027.1.4', 202701004, sampleChangelog, true, 'valid CalVer + CHANGELOG must pass'],
      ['2027.1.4', 202701003, sampleChangelog, false, 'mismatched CalVer versionCode must fail'],
      ['2027.1.5', 202701005, sampleChangelog, false, 'missing CHANGELOG section must fail'],
      [
        '2027.1.4',
        202701004,
        '## [2027.1.4] - 2027-01-02\n### 中文更新说明\n- 仅有中文',
        false,
        'missing English notes must fail'
      ]
    ]
    for (const [versionName, versionCode, changelogMarkdown, expected, msg] of calverCases) {
      assert.equal(
        validateCalVerAlignment({ versionName, versionCode, changelogMarkdown }).ok,
        expected,
        msg
      )
    }

    const okHap = join(tmpDir, 'ok.hap')
    const emptyHap = join(tmpDir, 'empty.hap')
    const bigHap = join(tmpDir, 'big.hap')
    writeFileSync(okHap, Buffer.alloc(1024))
    writeFileSync(emptyHap, Buffer.alloc(0))
    writeFileSync(bigHap, Buffer.alloc(2 * 1024 * 1024 + 16))
    for (const [path, expected, msg] of [
      [okHap, true, 'under-budget HAP must pass'],
      [emptyHap, false, 'empty HAP must fail'],
      [bigHap, false, 'oversized HAP must fail']
    ]) {
      assert.equal(validateArtifactSize(path, 1).ok, expected, msg)
    }

    const goodElf = makeMinimalElf64Header(ELF_CLASS_64, EM_AARCH64)
    const x86Elf = makeMinimalElf64Header(ELF_CLASS_64, 62)
    const elf32 = makeMinimalElf64Header(1, EM_AARCH64)
    const textBytes = Buffer.from('not an elf binary, padded past 64 bytes '.repeat(2))
    for (const [name, bytes, expected, msg] of [
      ['good.so', goodElf, true, 'valid ELF64 AArch64 .so must pass'],
      ['text.so', textBytes, false, 'non-ELF .so must fail'],
      ['x86.so', x86Elf, false, 'x86_64 ELF .so must fail'],
      ['elf32.so', elf32, false, 'ELF32 .so must fail']
    ]) {
      const p = join(tmpDir, name)
      writeFileSync(p, bytes)
      assert.equal(validateElf64Aarch64(p).ok, expected, msg)
    }

    const makeProfile = (enabled) =>
      `{ buildOptionSet: [{ name: 'release', arkOptions: { buildProfileFields: { ENABLE_DEMO_MODE: false }, obfuscation: { ruleOptions: { enable: ${enabled}, files: ['./obfuscation-rules.txt'] } } } }] }`
    const disabledProfile = makeProfile(false)
    const enabledProfile = makeProfile(true)
    const safeRules = '-enable-toplevel-obfuscation\n-enable-filename-obfuscation\n'
    const unsafeRules = '-enable-property-obfuscation\n-enable-toplevel-obfuscation\n'
    assert.equal(parseReleaseObfuscationConfig(disabledProfile).enabled, false)
    assert.equal(parseReleaseObfuscationConfig(enabledProfile).enabled, true)
    for (const [profileSource, rulesSource, requireObfuscation, expected, msg] of [
      [disabledProfile, '', false, true, 'disabled warns when optional'],
      [disabledProfile, '', true, false, 'disabled fails when required'],
      [enabledProfile, safeRules, true, true, 'controlled ArkGuard passes'],
      [enabledProfile, unsafeRules, true, false, 'property obfuscation fails']
    ]) {
      assert.equal(
        validateReleaseObfuscation({ profileSource, rulesSource, requireObfuscation }).ok,
        expected,
        msg
      )
    }

    for (const [name, files, expected, msg] of [
      [
        'native-ok.hap',
        { [GHOSTTY_VT_HAP_ENTRY]: goodElf, [TSNET_HAP_ENTRY]: goodElf },
        true,
        'valid ELF64 aarch64 native libs in HAP must pass'
      ],
      ['native-missing.hap', { [TSNET_HAP_ENTRY]: goodElf }, false, 'missing ghostty .so fails'],
      ['native-bad.hap', { [GHOSTTY_VT_HAP_ENTRY]: x86Elf }, false, 'x86_64 ghostty .so fails']
    ]) {
      const p = join(tmpDir, name)
      writeFileSync(p, makeStoredZip(files))
      assert.equal(validateHapNativeLibraries(p).ok, expected, msg)
    }
  } finally {
    rmSync(tmpDir, { recursive: true, force: true })
  }
  return { ok: true, suites: 5 }
}

export function runGuard({
  hapPath = '',
  soPath = DEFAULT_TSNET_SO_PATH,
  ghosttySoPath = '',
  maxMb = DEFAULT_MAX_HAP_MB,
  manifestOnly = false,
  requireObfuscation = false,
  profilePath = DEFAULT_BUILD_PROFILE_PATH,
  rulesPath = DEFAULT_OBFUSCATION_RULES_PATH,
  changelogPath = CHANGELOG_PATH
} = {}) {
  const errors = []
  const warnings = []

  const manifest = readAppManifest()
  const changelogMarkdown = existsSync(changelogPath) ? readFileSync(changelogPath, 'utf8') : ''
  const versionCheck = validateCalVerAlignment({
    versionName: manifest.versionName,
    versionCode: manifest.versionCode,
    changelogMarkdown
  })
  errors.push(...versionCheck.errors)
  warnings.push(...versionCheck.warnings)

  let artifactCheck = null
  let hapNativeCheck = null
  if (!manifestOnly && hapPath) {
    const resolvedHap = resolve(hapPath)
    artifactCheck = validateArtifactSize(resolvedHap, maxMb)
    errors.push(...artifactCheck.errors)
    if (artifactCheck.ok) {
      hapNativeCheck = validateHapNativeLibraries(resolvedHap)
      errors.push(...hapNativeCheck.errors)
    }
  } else if (!manifestOnly && !hapPath) {
    warnings.push('No --hap specified; pass --hap <path> or --manifest-only')
  }

  let soCheck = { skipped: true, ok: true, path: soPath }
  if (soPath && existsSync(soPath)) {
    const elfRes = validateElf64Aarch64(soPath)
    soCheck = { skipped: false, path: soPath, ...elfRes }
    errors.push(...elfRes.errors)
  }

  let ghosttySoCheck = { skipped: true, ok: true, path: ghosttySoPath || GHOSTTY_VT_HAP_ENTRY }
  if (ghosttySoPath && existsSync(ghosttySoPath)) {
    const elfRes = validateElf64Aarch64(ghosttySoPath)
    ghosttySoCheck = { skipped: false, path: ghosttySoPath, ...elfRes }
    errors.push(...elfRes.errors)
  } else if (hapNativeCheck?.entries?.[GHOSTTY_VT_HAP_ENTRY]) {
    ghosttySoCheck = {
      path: `${hapPath}!/${GHOSTTY_VT_HAP_ENTRY}`,
      ...hapNativeCheck.entries[GHOSTTY_VT_HAP_ENTRY]
    }
  }

  const profileSource = existsSync(profilePath) ? readFileSync(profilePath, 'utf8') : ''
  const rulesSource = existsSync(rulesPath) ? readFileSync(rulesPath, 'utf8') : ''
  const obfuscationCheck = validateReleaseObfuscation({
    profileSource,
    rulesSource,
    requireObfuscation
  })
  errors.push(...obfuscationCheck.errors)
  warnings.push(...obfuscationCheck.warnings)

  return {
    ok: errors.length === 0,
    manifest,
    versionCheck,
    artifactCheck,
    hapNativeCheck,
    soCheck,
    ghosttySoCheck,
    obfuscationCheck,
    warnings,
    errors
  }
}

function runCli() {
  const { flags } = parseCliArgs(process.argv.slice(2))
  const runSelf = Boolean(flags['self-test'])
  const manifestOnly = Boolean(flags['manifest-only'])
  const requireObfuscation = Boolean(flags['require-obfuscation'])
  const asJson = Boolean(flags.json)
  const hapPath = typeof flags.hap === 'string' ? flags.hap : ''
  const soPath = typeof flags.so === 'string' ? flags.so : DEFAULT_TSNET_SO_PATH
  const ghosttySoPath = typeof flags['ghostty-so'] === 'string' ? flags['ghostty-so'] : ''
  const maxMb = flags['max-mb'] !== undefined ? Number(flags['max-mb']) : DEFAULT_MAX_HAP_MB

  const selfTest = runSelf ? runSelfTest() : null
  const result = runGuard({
    hapPath,
    soPath,
    ghosttySoPath,
    maxMb,
    manifestOnly,
    requireObfuscation
  })

  if (asJson) {
    console.log(JSON.stringify({ ...result, selfTest }, null, 2))
  } else {
    const tag = `v${result.manifest.versionName} (${result.manifest.versionCode})`
    const sizeInfo = result.artifactCheck
      ? ` hap=${(result.artifactCheck.sizeBytes / (1024 * 1024)).toFixed(2)}MiB/${maxMb}MiB`
      : ' hap=skipped'
    const soInfo = result.soCheck.skipped ? ' so=absent' : ` so=elf64-aarch64:${result.soCheck.ok}`
    const ghosttyInfo = result.ghosttySoCheck.skipped
      ? ' ghosttySo=absent'
      : ` ghosttySo=elf64-aarch64:${result.ghosttySoCheck.ok}`
    const obfState =
      result.obfuscationCheck.config.enabled === null
        ? 'unknown'
        : result.obfuscationCheck.config.enabled
          ? 'enabled'
          : 'disabled'
    console.log(
      `[release-artifact-guard] ${tag}${sizeInfo}${soInfo}${ghosttyInfo} obfuscation=${obfState}${selfTest ? ' selfTest=passed' : ''}`
    )
    for (const w of result.warnings) {
      console.warn(`[release-artifact-guard] WARN: ${w}`)
    }
    for (const e of result.errors) {
      console.error(`[release-artifact-guard] ERROR: ${e}`)
    }
  }

  if (!result.ok) {
    process.exitCode = 1
  }
}

const isDirectRun =
  Boolean(process.argv[1]) && import.meta.url === pathToFileURL(resolve(process.argv[1])).href

if (isDirectRun) {
  runCli()
} else {
  const selfTest = runSelfTest()
  const manifestResult = runGuard({ manifestOnly: true, requireObfuscation: false })
  if (!manifestResult.ok) {
    throw new Error(`release-artifact-guard failed: ${manifestResult.errors.join('; ')}`)
  }
  console.log(
    `release-artifact-guard passed (v${manifestResult.manifest.versionName}, ${selfTest.suites} negative self-test suites)`
  )
}
