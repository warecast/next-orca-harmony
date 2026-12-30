import assert from 'node:assert/strict'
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

// 2. Every referenced icon PNG exists on disk (AppScope + entry startIcon + store icon).
{
  const appMediaDir = path.resolve('harmony/AppScope/resources/base/media')
  for (const opt of APP_ICON_CATALOG) {
    const filePath = path.join(appMediaDir, `${opt.mediaName}.png`)
    assert.ok(existsSync(filePath), `missing icon asset: ${filePath}`)
  }
  assert.ok(existsSync(path.join(appMediaDir, 'foreground.png')))
  assert.ok(existsSync(path.join(appMediaDir, 'background.png')))
  assert.ok(existsSync(path.resolve('harmony/entry/src/main/resources/base/media/foreground.png')))
  assert.ok(existsSync(path.resolve('harmony/entry/src/main/resources/base/media/background.png')))
  assert.ok(existsSync(path.resolve('harmony/entry/src/main/resources/base/media/startIcon.png')))
  assert.ok(existsSync(path.resolve('docs/assets/store-icon-216.png')))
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
