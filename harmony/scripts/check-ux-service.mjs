import { existsSync, readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'
import { pathToFileURL } from 'node:url'
import { parseCliArgs } from './deveco-toolchain.mjs'

const DEFAULT_UX_SERVICE_DIR = '/Applications/DevEco-Studio.app/Contents/tools/UxTestService'

function readBuildVersion(serviceDir) {
  const propsPath = path.join(serviceDir, 'buildInfo.properties')
  if (!existsSync(propsPath)) {
    return ''
  }
  const raw = readFileSync(propsPath, 'utf8')
  const match = /^buildVersion\s*=\s*(.+)$/m.exec(raw)
  return match ? match[1].trim() : ''
}

function countCheckMethods(serviceDir) {
  const methodsDir = path.join(serviceDir, 'checkMethod')
  if (!existsSync(methodsDir)) {
    return 0
  }
  try {
    return readdirSync(methodsDir).filter((name) => !name.startsWith('.')).length
  } catch {
    return 0
  }
}

export function probeUxTestService(
  serviceDir = process.env.UX_TEST_SERVICE_DIR || DEFAULT_UX_SERVICE_DIR
) {
  const entrypoint = path.join(serviceDir, 'ux_detect.py')
  const hasDir = existsSync(serviceDir)
  const hasEntrypoint = existsSync(entrypoint)
  if (!hasDir || !hasEntrypoint) {
    return {
      status: 'skipped',
      available: false,
      serviceDir,
      reason: !hasDir ? 'UxTestService directory not found' : 'ux_detect.py entrypoint missing',
      buildVersion: '',
      checkMethodCount: 0,
      hasConfigDir: false
    }
  }
  return {
    status: 'available',
    available: true,
    serviceDir,
    entrypoint,
    buildVersion: readBuildVersion(serviceDir),
    checkMethodCount: countCheckMethods(serviceDir),
    hasConfigDir: existsSync(path.join(serviceDir, 'config'))
  }
}

export function runCheckUxService(argv = process.argv.slice(2)) {
  const { flags } = parseCliArgs(argv)
  const strict = Boolean(flags.strict)
  const dryRun = Boolean(flags['dry-run'])
  const checkOnly = Boolean(flags.check) || (!dryRun && !flags.run)
  const report = probeUxTestService()

  if (!report.available) {
    console.log(`[ux-service] skipped: ${report.reason} (${report.serviceDir})`)
    if (strict) {
      console.error('[ux-service] --strict enabled: failing because UxTestService is unavailable')
      return 1
    }
    return 0
  }

  const versionPart = report.buildVersion ? ` v${report.buildVersion}` : ''
  console.log(
    `[ux-service] available:${versionPart} at ${report.serviceDir} (checkMethods=${report.checkMethodCount}, config=${report.hasConfigDir})`
  )
  if (dryRun) {
    console.log(
      `[ux-service] dry-run command: python3 "${report.entrypoint}" --task_type UxTest --check_param <check_param.json>`
    )
  } else if (checkOnly) {
    console.log('[ux-service] check passed (no device run requested).')
  }
  return 0
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  process.exitCode = runCheckUxService()
}
