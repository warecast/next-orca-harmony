import assert from 'node:assert/strict'
import { existsSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import {
  HARMONY_DIR,
  computeCalVerVersionCode,
  parseCliArgs,
  readAppManifest
} from './deveco-toolchain.mjs'
import { CHANGELOG_PATH, findChangelogSection } from './release-notes.mjs'

export const DEFAULT_MAX_HAP_MB = 80
export const DEFAULT_TSNET_SO_PATH = resolve(HARMONY_DIR, 'entry/libs/arm64-v8a/liborca_tsnet.so')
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

export function validateElf64Aarch64(filePath) {
  const errors = []
  if (!filePath || !existsSync(filePath)) {
    errors.push(`Native library not found: ${filePath || '(empty path)'}`)
    return { ok: false, errors, machine: null, elfClass: null }
  }
  const buf = readFileSync(filePath)
  if (buf.length < MIN_ELF64_HEADER_BYTES) {
    errors.push(
      `Native library too small for ELF64 header (${buf.length} < ${MIN_ELF64_HEADER_BYTES} bytes): ${filePath}`
    )
    return { ok: false, errors, machine: null, elfClass: null }
  }
  if (!buf.subarray(0, 4).equals(ELF_MAGIC)) {
    errors.push(`Invalid ELF magic bytes in ${filePath}`)
    return { ok: false, errors, machine: null, elfClass: null }
  }
  const elfClass = buf[4]
  const dataEncoding = buf[5]
  if (elfClass !== ELF_CLASS_64) {
    errors.push(`Expected ELF64 (class=2) in ${filePath}, got class=${elfClass}`)
  }
  if (dataEncoding !== ELF_DATA_2LSB) {
    errors.push(`Expected little-endian ELF (data=1) in ${filePath}, got data=${dataEncoding}`)
  }
  const machine = buf.readUInt16LE(18)
  if (machine !== EM_AARCH64) {
    errors.push(`Expected EM_AARCH64 (183) in ${filePath}, got e_machine=${machine}`)
  }
  return { ok: errors.length === 0, errors, machine, elfClass }
}

function extractBalancedBlock(text, openBraceIndex) {
  let depth = 0
  let inSingle = false
  let inDouble = false
  let inLineComment = false
  let inBlockComment = false
  for (let i = openBraceIndex; i < text.length; i += 1) {
    const ch = text[i]
    const next = text[i + 1]
    if (inLineComment) {
      if (ch === '\n') {
        inLineComment = false
      }
      continue
    }
    if (inBlockComment) {
      if (ch === '*' && next === '/') {
        inBlockComment = false
        i += 1
      }
      continue
    }
    if (inSingle) {
      if (ch === '\\') {
        i += 1
      } else if (ch === "'") {
        inSingle = false
      }
      continue
    }
    if (inDouble) {
      if (ch === '\\') {
        i += 1
      } else if (ch === '"') {
        inDouble = false
      }
      continue
    }
    if (ch === '/' && next === '/') {
      inLineComment = true
      i += 1
      continue
    }
    if (ch === '/' && next === '*') {
      inBlockComment = true
      i += 1
      continue
    }
    if (ch === "'") {
      inSingle = true
      continue
    }
    if (ch === '"') {
      inDouble = true
      continue
    }
    if (ch === '{') {
      depth += 1
    } else if (ch === '}') {
      depth -= 1
      if (depth === 0) {
        return text.slice(openBraceIndex, i + 1)
      }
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

export function runSelfTest() {
  const tmpDir = mkdtempSync(join(tmpdir(), 'podpilot-artifact-guard-'))
  try {
    // 1. Version & CHANGELOG alignment
    const sampleChangelog = [
      '## [2027.1.4] - 2027-01-02',
      '### 中文更新说明',
      '- 新增测试特性',
      '### English Release Notes',
      '- Add test feature'
    ].join('\n')
    assert.equal(
      validateCalVerAlignment({
        versionName: '2027.1.4',
        versionCode: 202701004,
        changelogMarkdown: sampleChangelog
      }).ok,
      true,
      'valid CalVer + CHANGELOG must pass'
    )
    assert.equal(
      validateCalVerAlignment({
        versionName: '2027.1.4',
        versionCode: 202701003,
        changelogMarkdown: sampleChangelog
      }).ok,
      false,
      'mismatched CalVer versionCode must fail'
    )
    assert.equal(
      validateCalVerAlignment({
        versionName: '2027.1.5',
        versionCode: 202701005,
        changelogMarkdown: sampleChangelog
      }).ok,
      false,
      'missing CHANGELOG section must fail'
    )
    assert.equal(
      validateCalVerAlignment({
        versionName: '2027.1.4',
        versionCode: 202701004,
        changelogMarkdown: '## [2027.1.4] - 2027-01-02\n### 中文更新说明\n- 仅有中文'
      }).ok,
      false,
      'missing English notes must fail'
    )

    // 2. Artifact size budget
    const okHap = join(tmpDir, 'ok.hap')
    const emptyHap = join(tmpDir, 'empty.hap')
    const bigHap = join(tmpDir, 'big.hap')
    writeFileSync(okHap, Buffer.alloc(1024))
    writeFileSync(emptyHap, Buffer.alloc(0))
    writeFileSync(bigHap, Buffer.alloc(2 * 1024 * 1024 + 16))
    assert.equal(validateArtifactSize(okHap, 1).ok, true, 'under-budget HAP must pass')
    assert.equal(validateArtifactSize(emptyHap, 1).ok, false, 'empty HAP must fail')
    assert.equal(validateArtifactSize(bigHap, 1).ok, false, 'oversized HAP must fail')

    // 3. ELF64 AArch64 check
    const goodSo = join(tmpDir, 'good.so')
    const textSo = join(tmpDir, 'text.so')
    const x86So = join(tmpDir, 'x86.so')
    const elf32So = join(tmpDir, 'elf32.so')
    writeFileSync(goodSo, makeMinimalElf64Header(ELF_CLASS_64, EM_AARCH64))
    writeFileSync(
      textSo,
      'not an elf binary at all, just padding bytes to exceed 64 bytes total length'
    )
    writeFileSync(x86So, makeMinimalElf64Header(ELF_CLASS_64, 62))
    writeFileSync(elf32So, makeMinimalElf64Header(1, EM_AARCH64))
    assert.equal(validateElf64Aarch64(goodSo).ok, true, 'valid ELF64 AArch64 .so must pass')
    assert.equal(validateElf64Aarch64(textSo).ok, false, 'non-ELF .so must fail')
    assert.equal(validateElf64Aarch64(x86So).ok, false, 'x86_64 ELF .so must fail')
    assert.equal(validateElf64Aarch64(elf32So).ok, false, 'ELF32 .so must fail')

    // 4. Release obfuscation policy check (mirrors nested buildProfileFields structure)
    const disabledProfile = `{
      buildOptionSet: [
        {
          name: 'release',
          arkOptions: {
            buildProfileFields: { ENABLE_DEMO_MODE: false },
            obfuscation: { ruleOptions: { enable: false, files: ['./obfuscation-rules.txt'] } }
          }
        }
      ]
    }`
    const enabledProfile = `{
      buildOptionSet: [
        {
          name: 'release',
          arkOptions: {
            buildProfileFields: { ENABLE_DEMO_MODE: false },
            obfuscation: { ruleOptions: { enable: true, files: ['./obfuscation-rules.txt'] } }
          }
        }
      ]
    }`
    const safeRules = '-enable-toplevel-obfuscation\n-enable-filename-obfuscation\n'
    const unsafeRules = '-enable-property-obfuscation\n-enable-toplevel-obfuscation\n'

    assert.equal(
      parseReleaseObfuscationConfig(disabledProfile).enabled,
      false,
      'nested release block must parse enable: false'
    )
    assert.equal(
      parseReleaseObfuscationConfig(enabledProfile).enabled,
      true,
      'nested release block must parse enable: true'
    )

    assert.equal(
      validateReleaseObfuscation({ profileSource: disabledProfile, requireObfuscation: false }).ok,
      true,
      'disabled obfuscation warns cleanly when not required'
    )
    assert.equal(
      validateReleaseObfuscation({ profileSource: disabledProfile, requireObfuscation: true }).ok,
      false,
      'disabled obfuscation must fail when --require-obfuscation is set'
    )
    assert.equal(
      validateReleaseObfuscation({
        profileSource: enabledProfile,
        rulesSource: safeRules,
        requireObfuscation: true
      }).ok,
      true,
      'controlled ArkGuard obfuscation without property obfuscation must pass'
    )
    assert.equal(
      validateReleaseObfuscation({
        profileSource: enabledProfile,
        rulesSource: unsafeRules,
        requireObfuscation: true
      }).ok,
      false,
      'property obfuscation must fail when --require-obfuscation is set'
    )
  } finally {
    rmSync(tmpDir, { recursive: true, force: true })
  }
  return { ok: true, suites: 4 }
}

export function runGuard({
  hapPath = '',
  soPath = DEFAULT_TSNET_SO_PATH,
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
  if (!manifestOnly && hapPath) {
    artifactCheck = validateArtifactSize(resolve(hapPath), maxMb)
    errors.push(...artifactCheck.errors)
  } else if (!manifestOnly && !hapPath) {
    warnings.push('No --hap specified; pass --hap <path> or --manifest-only')
  }

  let soCheck = { skipped: true, ok: true, path: soPath }
  if (soPath && existsSync(soPath)) {
    const elfRes = validateElf64Aarch64(soPath)
    soCheck = { skipped: false, path: soPath, ...elfRes }
    errors.push(...elfRes.errors)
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
    soCheck,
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
  const maxMb = flags['max-mb'] !== undefined ? Number(flags['max-mb']) : DEFAULT_MAX_HAP_MB

  const selfTest = runSelf ? runSelfTest() : null
  const result = runGuard({ hapPath, soPath, maxMb, manifestOnly, requireObfuscation })

  if (asJson) {
    console.log(JSON.stringify({ ...result, selfTest }, null, 2))
  } else {
    const tag = `v${result.manifest.versionName} (${result.manifest.versionCode})`
    const sizeInfo = result.artifactCheck
      ? ` hap=${(result.artifactCheck.sizeBytes / (1024 * 1024)).toFixed(2)}MiB/${maxMb}MiB`
      : ' hap=skipped'
    const soInfo = result.soCheck.skipped ? ' so=absent' : ` so=elf64-aarch64:${result.soCheck.ok}`
    const obfState =
      result.obfuscationCheck.config.enabled === null
        ? 'unknown'
        : result.obfuscationCheck.config.enabled
          ? 'enabled'
          : 'disabled'
    console.log(
      `[release-artifact-guard] ${tag}${sizeInfo}${soInfo} obfuscation=${obfState}${selfTest ? ' selfTest=passed' : ''}`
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
