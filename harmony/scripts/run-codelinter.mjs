import { strict as assert } from 'node:assert'
import { execFileSync } from 'node:child_process'
import { existsSync, mkdtempSync, readdirSync, readFileSync, rmSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { pathToFileURL } from 'node:url'
import { HARMONY_DIR, resolveToolchain } from './deveco-toolchain.mjs'

const ETS_ROOT = path.resolve(HARMONY_DIR, 'entry/src/main/ets')
const CODE_LINTER_CONFIG = path.resolve(HARMONY_DIR, 'code-linter.json5')

const SECURITY_RULES = [
  {
    id: '@security/no-unsafe-aes',
    severity: 'error',
    // GCM/CCM are AEAD modes that require NoPadding; flag ECB and non-AEAD NoPadding modes.
    pattern:
      /['"`]AES(?:128|192|256)?(?:[|/]ECB(?:[|/][^'"`]+)?|[|/](?!GCM\b|CCM\b)[A-Z0-9_]+[|/]NoPadding)['"`]/i,
    message: 'Avoid AES in ECB mode or non-AEAD NoPadding mode; use AES-GCM.'
  },
  {
    id: '@security/no-unsafe-hash',
    severity: 'error',
    pattern:
      /(?:createMd|createHash|createSymKeyGenerator|cryptoFramework)[^;\n]*['"`](?:MD5|SHA-?1)['"`]|['"`](?:MD5|SHA1)['"`]\s*(?:\)|,)/i,
    message: 'Avoid weak hash algorithms (MD5, SHA1); use SHA256 or stronger.'
  },
  {
    id: '@security/no-unsafe-mac',
    severity: 'warn',
    pattern: /['"`]HMAC(?:[|_](?:MD5|SHA-?1))['"`]|\bHmac(?:MD5|SHA1)\b/i,
    message: 'Avoid weak HMAC digest (MD5, SHA1); use HMAC-SHA256 or stronger.'
  },
  {
    id: '@security/no-unsafe-dh',
    severity: 'error',
    pattern: /['"`]DH(?:512|768|1024|1536|[_-]MODP[_-](?:768|1024|1536))(?:[|/_][^'"`]*)?['"`]/i,
    message: 'Avoid weak Diffie-Hellman parameters (< 2048 bits).'
  },
  {
    id: '@security/no-unsafe-dsa',
    severity: 'error',
    pattern: /['"`]DSA(?:512|768|1024)?[|/](?:SHA-?1|MD5|NoPadding)(?:[|/][^'"`]*)?['"`]/i,
    message: 'Avoid weak DSA algorithm configuration.'
  },
  {
    id: '@security/no-unsafe-ecdsa',
    severity: 'error',
    pattern:
      /['"`]ECC(?:160|192)?[|/](?:SHA-?1|MD5)(?:[|/][^'"`]*)?['"`]|\bsecp(?:160|192)[rk]1\b/i,
    message: 'Avoid weak ECDSA curve or digest.'
  },
  {
    id: '@security/no-unsafe-rsa-encrypt',
    severity: 'error',
    pattern:
      /['"`]RSA(?:512|768|1024|2048|3072|4096)?[|/](?:ECB[|/])?(?:PKCS1|NoPadding)(?:[|/][^'"`]*)?['"`]/i,
    message: 'Avoid RSA encryption with PKCS1 or NoPadding; use OAEP.'
  },
  {
    id: '@security/no-unsafe-rsa-sign',
    severity: 'error',
    pattern:
      /['"`]RSA(?:512|768|1024|2048|3072|4096)?[|/](?:PKCS1|PSS)[|/](?:MD5|SHA-?1)(?:[|/][^'"`]*)?['"`]/i,
    message: 'Avoid RSA signing with MD5 or SHA1; use SHA256 or stronger.'
  },
  {
    id: '@security/no-unsafe-rsa-key',
    severity: 'error',
    pattern: /['"`]RSA(?:512|768|1024)(?:[|_][^'"`]*)?['"`]/i,
    message: 'Avoid weak RSA key size (< 2048 bits).'
  },
  {
    id: '@security/no-unsafe-dsa-key',
    severity: 'error',
    pattern: /['"`]DSA(?:512|768|1024)(?:[|_][^'"`]*)?['"`]/i,
    message: 'Avoid weak DSA key size (< 2048 bits).'
  },
  {
    id: '@security/no-unsafe-dh-key',
    severity: 'error',
    pattern: /['"`]DH(?:512|768|1024|1536)(?:[|_][^'"`]*)?['"`]/i,
    message: 'Avoid weak DH key size (< 2048 bits).'
  },
  {
    id: '@security/no-unsafe-3des',
    severity: 'error',
    pattern: /['"`](?:3DES|DESede|TripleDES|DES[|/])[^'"`]*['"`]/i,
    message: 'Avoid DES/3DES ciphers; use AES-GCM.'
  }
]

const RAW_CONSOLE_PATTERN = /\bconsole\.(?:log|debug|info|warn|error)\s*\(/
const SYNC_FILE_IO_PATTERN = /\bfileIo\.[A-Za-z0-9_]+Sync\s*\(/g

function stripComments(source) {
  return source
    .replace(/\/\*[\s\S]*?\*\//g, (m) => m.replace(/[^\n]/g, ' '))
    .replace(/(^|[^:\\])\/\/.*$/gm, '$1')
}

function findLineNumber(text, index) {
  let line = 1
  for (let i = 0; i < index; i++) {
    if (text.charCodeAt(i) === 10) {
      line += 1
    }
  }
  return line
}

export function scanSources(files) {
  const findings = []
  const syncHints = []

  for (const [relPath, source] of Object.entries(files)) {
    const clean = stripComments(source)

    for (const rule of SECURITY_RULES) {
      const match = rule.pattern.exec(clean)
      if (match) {
        findings.push({
          ruleId: rule.id,
          severity: rule.severity,
          file: relPath,
          line: findLineNumber(clean, match.index),
          message: rule.message
        })
      }
    }

    const consoleMatch = RAW_CONSOLE_PATTERN.exec(clean)
    if (consoleMatch) {
      findings.push({
        ruleId: '@performance/no-raw-console',
        severity: 'error',
        file: relPath,
        line: findLineNumber(clean, consoleMatch.index),
        message: 'Avoid raw console.* in production ets; use diagnosticLogService or hilog.'
      })
    }

    const syncMatches = clean.match(SYNC_FILE_IO_PATTERN)
    if (syncMatches && syncMatches.length > 0) {
      syncHints.push({ file: relPath, count: syncMatches.length })
    }
  }

  return { findings, syncHints }
}

export function runSelfTests() {
  const counterexamples = [
    ['@security/no-unsafe-aes', "const alg = 'AES128|ECB|PKCS7';"],
    ['@security/no-unsafe-hash', "cryptoFramework.createMd('MD5');"],
    ['@security/no-unsafe-mac', "const mac = 'HMAC|SHA1';"],
    ['@security/no-unsafe-dh', "const dh = 'DH1024|SHA256';"],
    ['@security/no-unsafe-dsa', "const dsa = 'DSA1024|SHA1';"],
    ['@security/no-unsafe-ecdsa', "const ec = 'ECC160|SHA1';"],
    ['@security/no-unsafe-rsa-encrypt', "const enc = 'RSA2048|PKCS1';"],
    ['@security/no-unsafe-rsa-sign', "const sig = 'RSA2048|PKCS1|SHA1';"],
    ['@security/no-unsafe-rsa-key', "const key = 'RSA1024';"],
    ['@security/no-unsafe-dsa-key', "const key = 'DSA1024';"],
    ['@security/no-unsafe-dh-key', "const key = 'DH1024';"],
    ['@security/no-unsafe-3des', "const c = '3DES|ECB|PKCS7';"],
    ['@performance/no-raw-console', "console.log('debug leak');"]
  ]

  for (const [expectedRuleId, sample] of counterexamples) {
    const result = scanSources({ 'fixture.ets': sample })
    assert.ok(
      result.findings.some((f) => f.ruleId === expectedRuleId),
      `Self-test failed: ${expectedRuleId} did not catch fixture: ${sample}`
    )
  }

  // Safe AEAD GCM with NoPadding and comments mentioning legacy algorithms must not trigger false positives.
  const commentOnly = scanSources({
    'clean.ets':
      "// Avoid 'AES128|ECB|PKCS7' and console.log('x')\nconst ok = 'AES256|GCM|NoPadding';\n"
  })
  assert.equal(
    commentOnly.findings.length,
    0,
    'Comments and AES-GCM must not trigger false positives'
  )

  const unsafeCbc = scanSources({ 'cbc.ets': "const bad = 'AES256|CBC|NoPadding';" })
  assert.ok(
    unsafeCbc.findings.some((f) => f.ruleId === '@security/no-unsafe-aes'),
    'Self-test failed: AES-CBC with NoPadding must be flagged'
  )

  // Config parity check: every security rule in code-linter.json5 has a matching scanner rule.
  if (existsSync(CODE_LINTER_CONFIG)) {
    const configRaw = readFileSync(CODE_LINTER_CONFIG, 'utf8')
    const declared = [...configRaw.matchAll(/'(@security\/[a-z0-9-]+)'\s*:/g)].map((m) => m[1])
    const implemented = new Set(SECURITY_RULES.map((r) => r.id))
    for (const id of declared) {
      assert.ok(implemented.has(id), `Missing static rule implementation for ${id}`)
    }
  }
}

function collectEtsFiles(dir, rootDir, out = {}) {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name)
    if (entry.isDirectory()) {
      collectEtsFiles(full, rootDir, out)
    } else if (entry.name.endsWith('.ets')) {
      out[path.relative(rootDir, full).replace(/\\/g, '/')] = readFileSync(full, 'utf8')
    }
  }
  return out
}

function locateOnPath(cmd) {
  const probe = process.platform === 'win32' ? 'where' : 'which'
  try {
    const out = execFileSync(probe, [cmd], {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore']
    })
    const first = out
      .split(/\r?\n/)
      .map((l) => l.trim())
      .find(Boolean)
    return first && existsSync(first) ? first : ''
  } catch {
    return ''
  }
}

function probeCodeLinter() {
  if (process.env.CODELINTER_BIN && existsSync(process.env.CODELINTER_BIN)) {
    return { kind: 'cli', bin: process.env.CODELINTER_BIN }
  }
  const onPath = locateOnPath('codelinter')
  if (onPath) {
    return { kind: 'cli', bin: onPath }
  }
  const tc = resolveToolchain()
  const pluginEntry = '/Applications/DevEco-Studio.app/Contents/plugins/codelinter/index.js'
  const devecoNode = tc.devecoNodeBinDir ? path.join(tc.devecoNodeBinDir, 'node') : ''
  if (existsSync(pluginEntry) && devecoNode && existsSync(devecoNode)) {
    return {
      kind: 'deveco-plugin',
      nodeBin: devecoNode,
      entry: pluginEntry,
      sdkPath: tc.devecoSdkHome,
      workdir: path.dirname(pluginEntry)
    }
  }
  return null
}

function tryRunCodeLinterCli(info) {
  try {
    if (info.kind === 'cli') {
      const output = execFileSync(
        info.bin,
        ['-c', CODE_LINTER_CONFIG, '-p', HARMONY_DIR, '-f', 'json'],
        { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], timeout: 120_000 }
      )
      return { ok: true, output }
    }
    if (info.kind === 'deveco-plugin') {
      const tmpLogDir = mkdtempSync(path.join(os.tmpdir(), 'orca-codelinter-'))
      try {
        const output = execFileSync(
          info.nodeBin,
          [
            info.entry,
            '--config',
            CODE_LINTER_CONFIG,
            '--project',
            HARMONY_DIR,
            '--dir',
            JSON.stringify([ETS_ROOT]),
            '--sdkPath',
            info.sdkPath,
            '--workdir',
            info.workdir,
            '--logPath',
            path.join(tmpLogDir, 'codelinter.log')
          ],
          { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], timeout: 120_000 }
        )
        if (output.includes('Some error occurred during linting')) {
          return { ok: false, reason: 'plugin reported incomplete lint session' }
        }
        return { ok: true, output }
      } finally {
        rmSync(tmpLogDir, { recursive: true, force: true })
      }
    }
  } catch (err) {
    const raw = err instanceof Error ? err.message : String(err)
    const firstLine = raw.split(/\r?\n/)[0] ?? 'exit non-zero'
    return { ok: false, reason: firstLine.slice(0, 120) }
  }
  return { ok: false, reason: 'unavailable' }
}

function main() {
  const args = process.argv.slice(2)
  const selfTestOnly = args.includes('--self-test')
  const forceStatic = args.includes('--mode=static')

  runSelfTests()
  if (selfTestOnly) {
    console.log('run-codelinter: self-tests passed (12 @security/* rules + console.* + comments)')
    return
  }

  let mode = 'static-fallback'
  if (!forceStatic) {
    const probed = probeCodeLinter()
    if (probed) {
      const cliResult = tryRunCodeLinterCli(probed)
      if (cliResult.ok) {
        mode = 'codelinter-cli'
        console.log(
          `run-codelinter: mode=${mode} config=${path.relative(HARMONY_DIR, CODE_LINTER_CONFIG)}`
        )
        if (cliResult.output.trim().length > 0) {
          console.log(cliResult.output.trim())
        }
      } else {
        console.log(
          `run-codelinter: codelinter-cli unavailable (${cliResult.reason}), using static-fallback`
        )
      }
    }
  }

  const files = collectEtsFiles(ETS_ROOT, ETS_ROOT)
  const { findings, syncHints } = scanSources(files)
  const errors = findings.filter((f) => f.severity === 'error')
  const warnings = findings.filter((f) => f.severity !== 'error')

  for (const finding of findings) {
    const label = finding.severity === 'error' ? 'ERROR' : 'WARN'
    console.log(`[${label}] ${finding.ruleId} ${finding.file}:${finding.line} - ${finding.message}`)
  }

  const totalSyncCalls = syncHints.reduce((sum, item) => sum + item.count, 0)
  console.log(
    `run-codelinter: mode=${mode} files=${Object.keys(files).length} rules=${SECURITY_RULES.length + 1} errors=${errors.length} warnings=${warnings.length} syncIoHints=${totalSyncCalls}`
  )
  if (errors.length > 0) {
    process.exitCode = 1
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  main()
}
