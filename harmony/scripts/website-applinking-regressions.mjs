import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { sanitizeExternalHttpUrl } from '../entry/src/main/ets/platform/external-url-policy.ts'

const WORKTREE_ROOT = resolve(import.meta.dirname, '../..')

const REQUIRED_PATH_PREFIXES = ['/pair', '/session', '/host', '/hosts', '/tasks', '/settings']
const EXPECTED_PERMISSIONS = [
  'ohos.permission.INTERNET',
  'ohos.permission.GET_NETWORK_INFO',
  'ohos.permission.VIBRATE',
  'ohos.permission.ACCESS_BIOMETRIC',
  'ohos.permission.PRIVACY_WINDOW',
  'ohos.permission.DETECT_GESTURE',
  'ohos.permission.MICROPHONE'
]

function parseUriObjects(urisBlock) {
  return [...urisBlock.matchAll(/\{([^{}]*)\}/g)].map((match) => {
    const body = match[1]
    const scheme = /scheme:\s*'([^']*)'/.exec(body)?.[1] ?? ''
    const host = /host:\s*'([^']*)'/.exec(body)?.[1] ?? ''
    const pathStartWith = /pathStartWith:\s*'([^']*)'/.exec(body)?.[1]
    return { scheme, host, pathStartWith }
  })
}

export function validatePodpilotAppLinkSkill(moduleJson5) {
  const violations = []
  const permissionNames = [...moduleJson5.matchAll(/name:\s*'(ohos\.permission\.[A-Z_]+)'/g)].map(
    (match) => match[1]
  )
  if (JSON.stringify(permissionNames) !== JSON.stringify(EXPECTED_PERMISSIONS)) {
    violations.push(`unexpected permissions: ${permissionNames.join(', ')}`)
  }

  const skillMatch = /\{[^{}]*domainVerify:\s*true[^{}]*uris:\s*\[([\s\S]*?)\]\s*\}/.exec(
    moduleJson5
  )
  if (!skillMatch) {
    violations.push('missing domainVerify: true skill block with uris')
    return violations
  }

  const uris = parseUriObjects(skillMatch[1])
  const podpilotUris = uris.filter((entry) => entry.host === 'podpilot.cn')
  const bareEntries = podpilotUris.filter((entry) => !entry.pathStartWith)
  if (bareEntries.length > 0) {
    violations.push('found bare podpilot.cn URI entry without pathStartWith')
  }

  const seenPaths = new Set()
  for (const entry of podpilotUris) {
    if (entry.scheme !== 'https') {
      violations.push(`podpilot.cn entry must use https scheme, got "${entry.scheme}"`)
    }
    if (entry.pathStartWith) {
      if (!REQUIRED_PATH_PREFIXES.includes(entry.pathStartWith)) {
        violations.push(`unexpected podpilot.cn pathStartWith "${entry.pathStartWith}"`)
      }
      if (seenPaths.has(entry.pathStartWith)) {
        violations.push(`duplicate podpilot.cn pathStartWith "${entry.pathStartWith}"`)
      }
      seenPaths.add(entry.pathStartWith)
    }
  }

  for (const required of REQUIRED_PATH_PREFIXES) {
    if (!seenPaths.has(required)) {
      violations.push(`missing required podpilot.cn pathStartWith "${required}"`)
    }
  }

  return violations
}

export function validateAboutSettingsWebsiteEntry(source) {
  const violations = []
  if (!source.includes("systemKits.openExternalUrl('https://podpilot.cn')")) {
    violations.push("AboutSettings must call systemKits.openExternalUrl('https://podpilot.cn')")
  }
  if (!source.includes(".id('podpilot_about_website')")) {
    violations.push("AboutSettings must expose .id('podpilot_about_website')")
  }
  if (!source.includes("t('settings.harmony.about.websiteLabel')")) {
    violations.push("AboutSettings must use t('settings.harmony.about.websiteLabel')")
  }
  if (!source.includes("hyperlinkUri: 'https://podpilot.cn'")) {
    violations.push("AboutSettings knockShare hyperlinkUri must point to 'https://podpilot.cn'")
  }
  if (/kind:\s*'browser'[\s\S]{0,160}podpilot\.cn/i.test(source)) {
    violations.push('AboutSettings must not route podpilot.cn through internal browser')
  }
  if (/appgallery\.huawei\.com\/apptest/i.test(source)) {
    violations.push('AboutSettings must not hardcode appgallery.huawei.com/apptest')
  }
  if (/测试版|\bBeta\b|邀测|公测|apptest/i.test(source)) {
    violations.push('AboutSettings must not mention beta/apptest channels')
  }

  const projectIdx = source.indexOf("t('settings.harmony.about.projectInfo')")
  const websiteIdx = source.indexOf("t('settings.harmony.about.websiteLabel')")
  const repoIdx = source.indexOf("t('settings.harmony.about.repositoryLabel')")
  if (projectIdx === -1 || websiteIdx < projectIdx || (repoIdx !== -1 && websiteIdx > repoIdx)) {
    violations.push('Official Website row must appear at the top of projectInfo section')
  }

  return violations
}

// 1. Unit tests for sanitizeExternalHttpUrl
assert.equal(sanitizeExternalHttpUrl('https://podpilot.cn'), 'https://podpilot.cn')
assert.equal(
  sanitizeExternalHttpUrl('  https://podpilot.cn/beta?x=1#top  '),
  'https://podpilot.cn/beta?x=1#top'
)
assert.equal(sanitizeExternalHttpUrl('http://localhost:3000/test'), 'http://localhost:3000/test')
assert.equal(sanitizeExternalHttpUrl('http://127.0.0.1:8080'), 'http://127.0.0.1:8080')
assert.equal(sanitizeExternalHttpUrl('https://[::1]:8443/a'), 'https://[::1]:8443/a')

for (const rejected of [
  '',
  '   ',
  'javascript:alert(1)',
  'JAVASCRIPT:alert(1)',
  'file:///etc/passwd',
  'orca://pair?code=123',
  'data:text/html,hi',
  'ftp://podpilot.cn',
  'podpilot.cn',
  'https://',
  'http://',
  'https:///path',
  'https://podpilot.cn\nfoo',
  'https://podpilot.cn\r\nbar',
  'https://podpilot.cn\x00',
  'https://podpilot.cn\x7f',
  'https://podpilot.cn/a b',
  'https://user:pass@podpilot.cn',
  'https://evil.com@podpilot.cn',
  'https://podpilot.cn:99999',
  'https://podpilot.cn:0',
  'https://.podpilot.cn',
  'https://podpilot..cn',
  'https://podpilot.cn.',
  'https://podpilot.cn\\@evil.com',
  'https://[invalid]'
]) {
  assert.equal(
    sanitizeExternalHttpUrl(rejected),
    null,
    `expected reject for ${JSON.stringify(rejected)}`
  )
}

// 2. Prove It Fails: negative self-tests against counterexample fixtures
const realModuleJson5 = readFileSync(
  resolve(WORKTREE_ROOT, 'harmony/entry/src/main/module.json5'),
  'utf8'
)
const realAboutSettings = readFileSync(
  resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/features/settings/AboutSettings.ets'),
  'utf8'
)

assert.ok(
  validatePodpilotAppLinkSkill(
    realModuleJson5.replace(
      "pathStartWith: '/pair'",
      "pathStartWith: '/pair'\n              },\n              {\n                scheme: 'https',\n                host: 'podpilot.cn'"
    )
  ).some((msg) => msg.includes('bare podpilot.cn')),
  'validator must reject bare podpilot.cn URI'
)
assert.ok(
  validatePodpilotAppLinkSkill(
    realModuleJson5.replace(
      "{\n                scheme: 'https',\n                host: 'podpilot.cn',\n                pathStartWith: '/tasks'\n              },",
      ''
    )
  ).some((msg) => msg.includes('missing required podpilot.cn pathStartWith "/tasks"')),
  'validator must reject missing pathStartWith entry'
)
assert.ok(
  validateAboutSettingsWebsiteEntry(
    realAboutSettings.replace(
      "systemKits.openExternalUrl('https://podpilot.cn')",
      "this.shell.openRoute({ kind: 'browser', initialUrl: 'https://podpilot.cn', title: 'Site' })"
    )
  ).some((msg) => msg.includes('internal browser')),
  'validator must reject routing podpilot.cn to internal browser'
)
assert.ok(
  validateAboutSettingsWebsiteEntry(
    `${realAboutSettings}\n// https://appgallery.huawei.com/apptest/7SuxZzbPYOb`
  ).some((msg) => msg.includes('apptest')),
  'validator must reject hardcoded appgallery apptest URL'
)
assert.ok(
  validateAboutSettingsWebsiteEntry(
    realAboutSettings.replace(
      "hyperlinkUri: 'https://podpilot.cn'",
      "hyperlinkUri: 'https://github.com/warecast/next-orca-harmony'"
    )
  ).some((msg) => msg.includes('knockShare hyperlinkUri')),
  'validator must reject legacy knockShare hyperlinkUri'
)

// 3. Validate real repository files
assert.deepEqual(validatePodpilotAppLinkSkill(realModuleJson5), [])
assert.deepEqual(validateAboutSettingsWebsiteEntry(realAboutSettings), [])

console.log('website-applinking-regressions: ALL PASSED')
