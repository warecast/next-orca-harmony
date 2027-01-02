import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { existsSync, readFileSync } from 'node:fs'
import path from 'node:path'
import {
  APP_ICON_CATALOG,
  APP_ICON_DEFAULT_ID,
  APP_ICON_RESET_ALREADY_DEFAULT_CODE,
  findAppIconOption,
  isAlreadyDefaultIconError,
  resolveActiveAppIconId
} from '../entry/src/main/ets/platform/app-icon-catalog.ts'

const LEGACY_DARK_RIPPLE_SHA256 = '444a088fb47b4307ba9cb08959cea0fc308744dca84f80f8de228b819f487634'

function sha256Hex(buf) {
  return createHash('sha256').update(buf).digest('hex')
}

function readPngDimensionsFromBuffer(buf, label) {
  assert.ok(buf.length >= 24, `PNG too small: ${label}`)
  assert.equal(buf[0], 0x89)
  assert.equal(buf[1], 0x50)
  assert.equal(buf[2], 0x4e)
  assert.equal(buf[3], 0x47)
  return { width: buf.readUInt32BE(16), height: buf.readUInt32BE(20) }
}

function checkLayeredJson(rawJson, label, allowCompiledIds = false) {
  const violations = []
  let parsed
  try {
    parsed = JSON.parse(rawJson)
  } catch {
    return [`${label}: invalid JSON`]
  }
  const layered = parsed?.['layered-image']
  const bgOk = allowCompiledIds
    ? /^\$media:(?:background|\d+)$/.test(String(layered?.background ?? ''))
    : layered?.background === '$media:background'
  const fgOk = allowCompiledIds
    ? /^\$media:(?:foreground|\d+)$/.test(String(layered?.foreground ?? ''))
    : layered?.foreground === '$media:foreground'
  if (!bgOk) {
    violations.push(`${label}: background must reference $media:background or compiled resource id`)
  }
  if (!fgOk) {
    violations.push(`${label}: foreground must reference $media:foreground or compiled resource id`)
  }
  return violations
}

function checkLayeredLauncherConfig(input) {
  const violations = []
  if (
    !/icon:\s*['"]\$media:layered_image['"]|"icon":\s*"\$media:layered_image"/.test(input.appJson5)
  ) {
    violations.push('AppScope/app.json5 must reference $media:layered_image')
  }
  if (
    !/icon:\s*['"]\$media:layered_image['"]|"icon":\s*"\$media:layered_image"/.test(
      input.moduleJson5
    )
  ) {
    violations.push('entry/src/main/module.json5 must reference $media:layered_image')
  }
  for (const mod of input.modules) {
    violations.push(...checkLayeredJson(mod.layeredJson, `${mod.label} layered_image.json`))
    if (!mod.baseBackgroundHash) {
      violations.push(`${mod.label}: missing base/media/background.png`)
    }
    if (!mod.foregroundExists) {
      violations.push(`${mod.label}: missing base/media/foreground.png`)
    }
    if (!mod.darkBackgroundHash) {
      violations.push(`${mod.label}: missing dark/media/background.png`)
    } else {
      if (mod.darkBackgroundHash === LEGACY_DARK_RIPPLE_SHA256) {
        violations.push(
          `${mod.label}: dark/media/background.png uses legacy ripple without PP emblem`
        )
      }
      if (mod.baseBackgroundHash && mod.darkBackgroundHash !== mod.baseBackgroundHash) {
        violations.push(
          `${mod.label}: dark/media/background.png must match base/media/background.png`
        )
      }
    }
    if (
      mod.baseBackgroundDims &&
      (mod.baseBackgroundDims.width !== 1024 || mod.baseBackgroundDims.height !== 1024)
    ) {
      violations.push(`${mod.label}: base/media/background.png must be 1024x1024`)
    }
    if (
      mod.darkBackgroundDims &&
      (mod.darkBackgroundDims.width !== 1024 || mod.darkBackgroundDims.height !== 1024)
    ) {
      violations.push(`${mod.label}: dark/media/background.png must be 1024x1024`)
    }
    if (
      mod.foregroundDims &&
      (mod.foregroundDims.width !== 1024 || mod.foregroundDims.height !== 1024)
    ) {
      violations.push(`${mod.label}: base/media/foreground.png must be 1024x1024`)
    }
  }
  if (input.hap) {
    violations.push(
      ...checkLayeredJson(input.hap.layeredJson, `${input.hap.label} layered_image.json`, true)
    )
    if (!input.hap.baseBackgroundHash) {
      violations.push(`${input.hap.label}: missing resources/base/media/background.png`)
    }
    if (!input.hap.foregroundExists) {
      violations.push(`${input.hap.label}: missing resources/base/media/foreground.png`)
    }
    if (!input.hap.darkBackgroundHash) {
      violations.push(`${input.hap.label}: missing resources/dark/media/background.png`)
    } else {
      if (input.hap.darkBackgroundHash === LEGACY_DARK_RIPPLE_SHA256) {
        violations.push(
          `${input.hap.label}: resources/dark/media/background.png uses legacy ripple without PP emblem`
        )
      }
      if (
        input.hap.baseBackgroundHash &&
        input.hap.darkBackgroundHash !== input.hap.baseBackgroundHash
      ) {
        violations.push(
          `${input.hap.label}: resources/dark/media/background.png must match base/media/background.png`
        )
      }
    }
    if (
      input.hap.baseBackgroundDims &&
      (input.hap.baseBackgroundDims.width !== 512 || input.hap.baseBackgroundDims.height !== 512)
    ) {
      violations.push(`${input.hap.label}: resources/base/media/background.png must be 512x512`)
    }
    if (
      input.hap.darkBackgroundDims &&
      (input.hap.darkBackgroundDims.width !== 512 || input.hap.darkBackgroundDims.height !== 512)
    ) {
      violations.push(`${input.hap.label}: resources/dark/media/background.png must be 512x512`)
    }
    if (
      input.hap.foregroundDims &&
      (input.hap.foregroundDims.width !== 512 || input.hap.foregroundDims.height !== 512)
    ) {
      violations.push(`${input.hap.label}: resources/base/media/foreground.png must be 512x512`)
    }
  }
  return violations
}

function readZipEntryOrNull(archivePath, entryPath) {
  try {
    return execFileSync('unzip', ['-p', archivePath, entryPath], {
      maxBuffer: 16 * 1024 * 1024,
      stdio: ['ignore', 'pipe', 'pipe']
    })
  } catch {
    return null
  }
}

// 1. app.json5 declares bundleType: 'app' and matches APP_ICON_CATALOG alternate icons 1:1.
{
  const appJson5 = readFileSync(path.resolve('harmony/AppScope/app.json5'), 'utf8')
  assert.ok(appJson5.includes("bundleType: 'app'"), 'app.json5 must declare bundleType: app')

  const matchRe = /\{\s*name:\s*'([^']+)'\s*,\s*icon:\s*'\$media:([^']+)'\s*\}/g
  const configured = []
  let m
  while ((m = matchRe.exec(appJson5)) !== null) {
    configured.push({ name: m[1], media: m[2] })
  }

  const expectedAlts = APP_ICON_CATALOG.filter((opt) => opt.id !== APP_ICON_DEFAULT_ID).map(
    (opt) => ({ name: opt.alternateName, media: opt.mediaName })
  )
  assert.deepEqual(configured, expectedAlts)
}

function readPngDimensions(filePath) {
  const buf = readFileSync(filePath)
  assert.ok(buf.length >= 24, `PNG too small: ${filePath}`)
  assert.equal(buf[0], 0x89)
  assert.equal(buf[1], 0x50)
  assert.equal(buf[2], 0x4e)
  assert.equal(buf[3], 0x47)
  return { width: buf.readUInt32BE(16), height: buf.readUInt32BE(20) }
}

// 2. Every referenced icon PNG exists on disk (AppScope + entry startIcon + store icon)
//    and all 6 selectable app_icon_*.png previews share uniform 512x512 dimensions.
{
  const appMediaDir = path.resolve('harmony/AppScope/resources/base/media')
  for (const opt of APP_ICON_CATALOG) {
    const filePath = path.join(appMediaDir, `${opt.mediaName}.png`)
    assert.ok(existsSync(filePath), `missing icon asset: ${filePath}`)
    const dims = readPngDimensions(filePath)
    assert.deepEqual(
      dims,
      { width: 512, height: 512 },
      `expected ${opt.mediaName}.png to be 512x512, got ${dims.width}x${dims.height}`
    )
  }
  assert.ok(existsSync(path.join(appMediaDir, 'foreground.png')))
  assert.ok(existsSync(path.join(appMediaDir, 'background.png')))
  assert.ok(existsSync(path.resolve('harmony/entry/src/main/resources/base/media/foreground.png')))
  assert.ok(existsSync(path.resolve('harmony/entry/src/main/resources/base/media/background.png')))
  assert.ok(existsSync(path.resolve('harmony/entry/src/main/resources/base/media/startIcon.png')))
  assert.ok(existsSync(path.resolve('docs/assets/store-icon-216.png')))
}

// 2b. Layered launcher icon parity across AppScope, entry, dark mode, and packaged HAP.
{
  const appJson5 = readFileSync(path.resolve('harmony/AppScope/app.json5'), 'utf8')
  const moduleJson5 = readFileSync(path.resolve('harmony/entry/src/main/module.json5'), 'utf8')
  const readModuleLayerState = (label, rootDir) => {
    const layeredPath = path.resolve(rootDir, 'resources/base/media/layered_image.json')
    const baseBgPath = path.resolve(rootDir, 'resources/base/media/background.png')
    const darkBgPath = path.resolve(rootDir, 'resources/dark/media/background.png')
    const fgPath = path.resolve(rootDir, 'resources/base/media/foreground.png')
    const baseBgBuf = existsSync(baseBgPath) ? readFileSync(baseBgPath) : null
    const darkBgBuf = existsSync(darkBgPath) ? readFileSync(darkBgPath) : null
    const fgBuf = existsSync(fgPath) ? readFileSync(fgPath) : null
    return {
      label,
      layeredJson: existsSync(layeredPath) ? readFileSync(layeredPath, 'utf8') : '',
      baseBackgroundHash: baseBgBuf ? sha256Hex(baseBgBuf) : '',
      darkBackgroundHash: darkBgBuf ? sha256Hex(darkBgBuf) : '',
      foregroundExists: fgBuf !== null,
      baseBackgroundDims: baseBgBuf ? readPngDimensionsFromBuffer(baseBgBuf, baseBgPath) : null,
      darkBackgroundDims: darkBgBuf ? readPngDimensionsFromBuffer(darkBgBuf, darkBgPath) : null,
      foregroundDims: fgBuf ? readPngDimensionsFromBuffer(fgBuf, fgPath) : null
    }
  }

  const appScopeState = readModuleLayerState('AppScope', 'harmony/AppScope')
  const entryState = readModuleLayerState('entry', 'harmony/entry/src/main')

  const hapCandidates = [
    'harmony/entry/build/default/outputs/default/entry-default-signed.hap',
    'harmony/entry/build/default/outputs/default/entry-default-unsigned.hap'
  ]
  const hapRel = hapCandidates.find((p) => existsSync(path.resolve(p)))
  let hapState = null
  if (hapRel) {
    const hapPath = path.resolve(hapRel)
    const layeredBuf = readZipEntryOrNull(hapPath, 'resources/base/media/layered_image.json')
    const baseBgBuf = readZipEntryOrNull(hapPath, 'resources/base/media/background.png')
    const darkBgBuf = readZipEntryOrNull(hapPath, 'resources/dark/media/background.png')
    const fgBuf = readZipEntryOrNull(hapPath, 'resources/base/media/foreground.png')
    hapState = {
      label: path.basename(hapRel),
      layeredJson: layeredBuf ? layeredBuf.toString('utf8') : '',
      baseBackgroundHash: baseBgBuf ? sha256Hex(baseBgBuf) : '',
      darkBackgroundHash: darkBgBuf ? sha256Hex(darkBgBuf) : '',
      foregroundExists: fgBuf !== null,
      baseBackgroundDims: baseBgBuf
        ? readPngDimensionsFromBuffer(baseBgBuf, `${hapRel}:base/background.png`)
        : null,
      darkBackgroundDims: darkBgBuf
        ? readPngDimensionsFromBuffer(darkBgBuf, `${hapRel}:dark/background.png`)
        : null,
      foregroundDims: fgBuf
        ? readPngDimensionsFromBuffer(fgBuf, `${hapRel}:base/foreground.png`)
        : null
    }
  }

  const liveInput = {
    appJson5,
    moduleJson5,
    modules: [appScopeState, entryState],
    hap: hapState
  }
  assert.deepEqual(checkLayeredLauncherConfig(liveInput), [])

  // Prove-It-Fails: legacy dark ripple hash must be rejected on source and packaged HAP.
  const legacyDarkApp = { ...appScopeState, darkBackgroundHash: LEGACY_DARK_RIPPLE_SHA256 }
  const legacySourceViolations = checkLayeredLauncherConfig({
    appJson5,
    moduleJson5,
    modules: [legacyDarkApp, entryState],
    hap: null
  })
  assert.ok(
    legacySourceViolations.some((v) => v.includes('legacy ripple')),
    'must reject legacy dark ripple background without PP emblem'
  )

  const missingDarkViolations = checkLayeredLauncherConfig({
    appJson5,
    moduleJson5,
    modules: [{ ...appScopeState, darkBackgroundHash: '' }, entryState],
    hap: null
  })
  assert.ok(
    missingDarkViolations.some((v) => v.includes('missing dark/media/background.png')),
    'must reject missing dark background'
  )

  const mismatchedDarkViolations = checkLayeredLauncherConfig({
    appJson5,
    moduleJson5,
    modules: [appScopeState, { ...entryState, darkBackgroundHash: 'deadbeef' }],
    hap: null
  })
  assert.ok(
    mismatchedDarkViolations.some((v) => v.includes('must match base/media/background.png')),
    'must reject mismatched dark background'
  )

  const legacyHapViolations = checkLayeredLauncherConfig({
    appJson5,
    moduleJson5,
    modules: [appScopeState, entryState],
    hap: {
      label: 'legacy-test.hap',
      layeredJson:
        '{"layered-image":{"background":"$media:16777223","foreground":"$media:16777224"}}',
      baseBackgroundHash: appScopeState.baseBackgroundHash,
      darkBackgroundHash: LEGACY_DARK_RIPPLE_SHA256,
      foregroundExists: true,
      baseBackgroundDims: { width: 512, height: 512 },
      darkBackgroundDims: { width: 512, height: 512 },
      foregroundDims: { width: 512, height: 512 }
    }
  })
  assert.ok(
    legacyHapViolations.some((v) => v.includes('legacy-test.hap') && v.includes('legacy ripple')),
    'must reject packaged HAP containing legacy dark ripple'
  )
}

// 3. Active icon resolution & reset error handling.
{
  assert.equal(resolveActiveAppIconId([]), APP_ICON_DEFAULT_ID)
  assert.equal(
    resolveActiveAppIconId([
      { iconName: 'daylight', enabled: false },
      { iconName: 'lagoon', enabled: true }
    ]),
    'lagoon'
  )
  assert.equal(resolveActiveAppIconId([{ iconName: 'unknown_icon', enabled: true }]), 'midnight')
  assert.equal(findAppIconOption('sunrise')?.alternateName, 'sunrise')
  assert.equal(findAppIconOption('missing'), undefined)
  assert.equal(isAlreadyDefaultIconError(APP_ICON_RESET_ALREADY_DEFAULT_CODE), true)
  assert.equal(isAlreadyDefaultIconError(17700310), false)
  assert.equal(isAlreadyDefaultIconError(undefined), false)
}

console.log(
  'PodPilot Glass app icon catalog, app.json5 alternateIcons, and asset invariants passed'
)
