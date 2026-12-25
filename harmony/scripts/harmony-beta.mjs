import { execFileSync } from 'node:child_process'
import { readFileSync, writeFileSync } from 'node:fs'
import { join, basename } from 'node:path'
import { parseArgs } from 'node:util'
import { strict as assert } from 'node:assert'
import { snapshot, versions, git } from './release-status.mjs'
import * as releaseTools from './harmony-release.mjs'
import { handleUpload, handleInviteTestSubmit } from './agc-apptest.mjs'
import {
  HARMONY_DIR,
  buildWarecastGhEnv,
  computeFileDigest,
  readAppManifest,
  loadAgcConfig,
  detectGhUser
} from './deveco-toolchain.mjs'
import {
  AGC_TEST_DESC_MAX_LEN,
  extractAgcTestDesc,
  resolveReleaseNotes,
  truncateAgcTestDesc
} from './release-notes.mjs'
import {
  ICP_FILING_RE,
  assertPublicRepoBoundary,
  findForbiddenPublicPaths
} from './public-boundary-guard.mjs'

function matchVersion(data, rows) {
  const matches = rows.filter((v) =>
    v.packageList?.some(
      (p) => p.versionName === data.versionName || Number(p.versionCode) === data.versionCode
    )
  )
  if (matches.length > 1) {
    throw new Error('Ambiguous AppTest version')
  }
  const v = matches[0]
  if (!v) {
    return null
  }
  const pkg = v.packageList[0]
  if (
    v.packageList.length !== 1 ||
    pkg.versionName !== data.versionName ||
    Number(pkg.versionCode) !== data.versionCode ||
    !v.versionId ||
    !pkg.packageId
  ) {
    throw new Error('Verify AppTest package identity')
  }
  return v
}

function plan(data, rows, resume) {
  const v = matchVersion(data, rows)
  if (data.tag && data.tag !== data.head) {
    throw new Error('Tag points to a different commit')
  }
  const github = data.releases.find((r) => r.tagName === `v${data.versionName}`)
  if (github?.isDraft) {
    throw new Error('Inspect existing draft before recovery')
  }
  if (github && !data.tag) {
    throw new Error('Release missing tag')
  }
  const agc = v
    ? v.state === 7
      ? 'pending-confirmation'
      : [0, 3, 4, 12].includes(v.state)
        ? 'submitted'
        : 'inspect'
    : 'missing'
  const jobs = []
  if (!resume && !github && !data.tag && !v) {
    jobs.push('github', 'agc')
  }
  if (resume === 'github' && !github) {
    jobs.push('github')
  }
  if (resume === 'agc' && github && !v) {
    jobs.push('agc')
  }
  if (
    jobs.includes('agc') &&
    rows.some(
      (r) =>
        !r.packageList?.length ||
        r.packageList.some((p) => !p.versionCode || Number(p.versionCode) >= data.versionCode)
    )
  ) {
    throw new Error('Inspect unbound or newer AppTest packages')
  }
  return {
    github: github ? 'published' : data.tag ? 'tag-only' : 'missing',
    agc,
    state: v?.state,
    jobs
  }
}
const README_PATH = join(HARMONY_DIR, '..', 'README.md')

function pickLiveAppTestVersion(rows, fallbackVersionName) {
  let best = null
  for (const row of rows) {
    if (row?.state !== 0) {
      continue
    }
    const pkg = row.packageList?.[0]
    const versionName = pkg?.versionName
    const versionCode = Number(pkg?.versionCode)
    if (
      typeof versionName !== 'string' ||
      !/^\d+\.\d+\.\d+$/.test(versionName) ||
      !Number.isFinite(versionCode)
    ) {
      continue
    }
    if (!best || versionCode > best.versionCode) {
      best = { versionName, versionCode }
    }
  }
  return best?.versionName ?? fallbackVersionName
}

const RELEASE_NOTES_MAX_LEN = 500
const BANNED_RELEASE_NOTES_RE = /VPN|翻墙|科学上网|Orca\s*官方|harmony:beta|AppTest|taskId/i
const FORMAL_BANNED_RELEASE_NOTES_RE = /测试版|Beta|内部试用/i

function assertReleaseNotesCompliance(resolved, { formal = false } = {}) {
  const issues = []
  for (const [label, raw] of [
    ['zh', resolved.zhText],
    ['en', resolved.enText]
  ]) {
    const text = String(raw ?? '').trim()
    if (!text) {
      issues.push(`${label}: empty release notes`)
      continue
    }
    if (Array.from(text).length > RELEASE_NOTES_MAX_LEN) {
      issues.push(`${label}: exceeds ${RELEASE_NOTES_MAX_LEN} chars (${Array.from(text).length})`)
    }
    if (text.includes('`')) {
      issues.push(`${label}: contains backticks`)
    }
    if (text.includes('**')) {
      issues.push(`${label}: contains bold markdown (**)`)
    }
    if (/#\d+/.test(text)) {
      issues.push(`${label}: contains PR/Issue reference (#<num>)`)
    }
    const banned = text.match(BANNED_RELEASE_NOTES_RE)
    if (banned) {
      issues.push(`${label}: contains banned term "${banned[0]}"`)
    }
    if (formal) {
      const formalBanned = text.match(FORMAL_BANNED_RELEASE_NOTES_RE)
      if (formalBanned) {
        issues.push(`${label}: contains formal-review banned term "${formalBanned[0]}"`)
      }
    }
  }
  if (issues.length > 0) {
    throw new Error(`Release notes compliance failed: ${issues.join('; ')}`)
  }
}

function updateReadmeReleaseStatus(readmeSrc, { liveVersion, targetVersion }) {
  const badgePattern =
    /App%20Test-v\d+\.\d+\.\d+%20%E5%B7%B2%E5%BC%80%E6%94%BE-07C160([^"]*)" alt="App Test v\d+\.\d+\.\d+ 已开放"/
  if (!badgePattern.test(readmeSrc)) {
    throw new Error('README.md is missing the App Test badge anchor')
  }
  const appTestRowPattern = /(\|\s*\*\*应用尝鲜（AppTest 邀测）\*\*\s*\|\s*)[^|]+(\|)/
  if (!appTestRowPattern.test(readmeSrc)) {
    throw new Error('README.md is missing the AppTest channel matrix row anchor')
  }
  const githubRowPattern = /(\|\s*\*\*GitHub Releases（未签名 `\.hap`）\*\*\s*\|\s*)[^|]+(\|)/
  if (!githubRowPattern.test(readmeSrc)) {
    throw new Error('README.md is missing the GitHub Releases channel matrix row anchor')
  }
  const same = liveVersion === targetVersion
  const appTestCell = same
    ? `\`v${targetVersion}\` 已开放`
    : `\`v${liveVersion}\` 已开放（\`v${targetVersion}\` 审核中）`
  const githubCell = `\`v${targetVersion}\``
  return readmeSrc
    .replace(
      badgePattern,
      `App%20Test-v${liveVersion}%20%E5%B7%B2%E5%BC%80%E6%94%BE-07C160$1" alt="App Test v${liveVersion} 已开放"`
    )
    .replace(appTestRowPattern, `$1${appTestCell} $2`)
    .replace(githubRowPattern, `$1${githubCell} $2`)
}

function assertReadmeReleaseStatus(versionName, readmeSrc) {
  const src = readmeSrc ?? readFileSync(README_PATH, 'utf8')
  const appTestRow = src.match(/^\|\s*\*\*应用尝鲜（AppTest 邀测）\*\*\s*\|.+$/m)?.[0] ?? ''
  const githubRow = src.match(/^\|\s*\*\*GitHub Releases（未签名 `\.hap`）\*\*\s*\|.+$/m)?.[0] ?? ''
  const token = `\`v${versionName}\``
  if (!appTestRow.includes(token) || !githubRow.includes(token)) {
    throw new Error(
      `README.md release status is out of sync with app.json5 (expected v${versionName}). Run "pnpm harmony:beta --sync-readme" and commit README.md before publishing.`
    )
  }
}

function assertGeneratedReleaseMetadata(versionName, versionCode, contents) {
  const buildVersionSrc =
    contents?.buildVersion ??
    readFileSync(
      join(HARMONY_DIR, 'entry/src/main/ets/protocol/build-version.generated.ets'),
      'utf8'
    )
  const releaseNotesSrc =
    contents?.releaseNotes ??
    readFileSync(
      join(HARMONY_DIR, 'entry/src/main/ets/protocol/release-notes.generated.ets'),
      'utf8'
    )
  const nameMatch = buildVersionSrc.match(/BUILD_VERSION_NAME\s*=\s*['"]([^'"]+)['"]/)
  const codeMatch = buildVersionSrc.match(/BUILD_VERSION_CODE\s*=\s*(\d+)/)
  const notesMatch = releaseNotesSrc.match(/RELEASE_NOTES_VERSION\s*=\s*['"]([^'"]+)['"]/)
  if (
    nameMatch?.[1] !== versionName ||
    Number(codeMatch?.[1]) !== Number(versionCode) ||
    notesMatch?.[1] !== versionName
  ) {
    throw new Error(
      `Generated build-version/release-notes files are out of sync with app.json5 (expected ${versionName}/${versionCode}). Run "node harmony/mobile-adapter/generate.mjs" and commit them before publishing.`
    )
  }
}
function assertReady(data) {
  if (data.branch !== 'main' || data.dirty || data.head !== data.main) {
    throw new Error('Need clean main at remote main')
  }
  const tag = `v${data.versionName}`
  if (!/^v\d+\.\d+\.\d+$/.test(tag)) {
    throw new Error('Invalid release version')
  }
  if (git('tag', '-l', tag) && git('rev-parse', `${tag}^{commit}`) !== data.head) {
    throw new Error('Local tag conflict')
  }
  if (
    !/^((https:\/\/github\.com\/)|(git@github(?:\.com|-warecast):))warecast\/next-orca-harmony(\.git)?$/.test(
      git('remote', 'get-url', '--push', 'origin')
    )
  ) {
    throw new Error('Unexpected push target')
  }
  if (detectGhUser() !== 'warecast') {
    throw new Error('Check isolated gh identity')
  }
  assertPublicRepoBoundary()
  const resolvedNotes = resolveReleaseNotes({ versionName: data.versionName })
  assertReleaseNotesCompliance(resolvedNotes)
  assertGeneratedReleaseMetadata(data.versionName, data.versionCode)
  assertReadmeReleaseStatus(data.versionName)
}
function checkArtifacts(saved, head, hap, app) {
  assert.deepEqual(saved, { head, hap, app }, 'Artifact or commit mismatch')
}
const manifestPath = join(HARMONY_DIR, 'build/beta-artifacts.json')
async function artifacts(data, resume) {
  if (!resume) {
    const result = await releaseTools.runHarmonyRelease([])
    writeFileSync(
      manifestPath,
      JSON.stringify({
        head: data.head,
        hap: result.hapDigest.sha256,
        app: result.appDigest.sha256
      })
    )
    return result
  }
  const saved = JSON.parse(readFileSync(manifestPath, 'utf8'))
  const signedAppPath = join(
    HARMONY_DIR,
    'build/outputs/default',
    `podpilot-${data.versionName}-release-signed.app`
  )
  const hapDigest = await computeFileDigest(releaseTools.UNSIGNED_HAP)
  const appDigest = await computeFileDigest(signedAppPath)
  checkArtifacts(saved, data.head, hapDigest.sha256, appDigest.sha256)
  return {
    manifest: readAppManifest(),
    unsignedHapPath: releaseTools.UNSIGNED_HAP,
    signedAppPath,
    hapDigest,
    appDigest
  }
}
function verifyGitHub(bundle) {
  const tag = `v${bundle.manifest.versionName}`
  const release = JSON.parse(
    execFileSync('gh', ['api', `repos/${releaseTools.GITHUB_REPO}/releases/tags/${tag}`], {
      env: buildWarecastGhEnv(),
      encoding: 'utf8'
    })
  )
  if (
    release.draft ||
    release.tag_name !== tag ||
    !release.assets.some(
      (a) =>
        a.name === basename(releaseTools.UNSIGNED_HAP) &&
        a.digest === `sha256:${bundle.hapDigest.sha256}`
    )
  ) {
    throw new Error('GitHub asset mismatch')
  }
}
async function dispatch(
  jobs,
  actions,
  onError = (job, reason) =>
    console.error(
      `[harmony:beta] ${job} failed: ${reason instanceof Error ? reason.message : String(reason)}`
    )
) {
  const results = await Promise.allSettled(jobs.map(async (job) => actions[job]()))
  return Object.fromEntries(
    jobs.map((job, i) => {
      const result = results[i]
      if (result.status === 'fulfilled') {
        return [job, result.value]
      }
      onError(job, result.reason)
      return [job, 'failed-check-remote']
    })
  )
}
async function main() {
  const { values: flags } = parseArgs({
    options: {
      publish: { type: 'boolean' },
      resume: { type: 'string' },
      simulate: { type: 'boolean' },
      status: { type: 'boolean' },
      'sync-readme': { type: 'boolean' },
      'dry-run': { type: 'boolean' }
    }
  })
  if (flags['sync-readme']) {
    if (flags.publish || flags.status || flags.simulate || flags.resume !== undefined) {
      throw new Error('Conflicting --sync-readme flags')
    }
    const data = snapshot()
    const rows = await versions()
    const liveVersion = pickLiveAppTestVersion(rows, data.versionName)
    const targetVersion = data.versionName
    const raw = readFileSync(README_PATH, 'utf8')
    const next = updateReadmeReleaseStatus(raw, { liveVersion, targetVersion })
    const changed = next !== raw
    if (changed) {
      writeFileSync(README_PATH, next)
    }
    console.log({ readmePath: README_PATH, liveVersion, targetVersion, changed })
    return
  }
  if (flags.simulate && !flags.publish) {
    return simulate()
  }
  if (flags.publish && (flags.status || flags.simulate || flags['dry-run'])) {
    throw new Error('Conflicting publish flags')
  }
  if (flags.resume !== undefined && !['github', 'agc'].includes(flags.resume)) {
    throw new Error('Specify github or agc')
  }
  const data = snapshot()
  const rows = await versions()
  if (flags.status) {
    const current = matchVersion(data, rows)
    const release = data.releases.find((r) => r.tagName === `v${data.versionName}`)
    console.log({
      version: data.versionName,
      openIssues: data.issues.map((i) => i.number),
      tagAtHead: data.tag === data.head,
      github: release ? (release.isDraft ? 'draft' : 'published') : 'not-in-recent-releases',
      state: current?.state ?? null,
      pendingConfirmation: current?.state === 7
    })
    return
  }
  const decision = plan(data, rows, flags.resume)
  console.log({
    version: data.versionName,
    openIssues: data.issues.map((i) => i.number),
    ...decision
  })
  if (!flags.publish) {
    return
  }

  if (!decision.jobs.length) {
    throw new Error('No safe work to publish')
  }
  assertReady(data)
  const bundle = await artifacts(data, flags.resume)
  const fresh = snapshot()
  assertReady(fresh)
  assert.equal(fresh.head, data.head)
  assert.deepEqual(fresh.issues, data.issues, 'Issues changed during build')
  assert.deepEqual(plan(fresh, await versions(), flags.resume), decision)
  if (flags.resume === 'agc') {
    verifyGitHub(bundle)
  }
  const results = await dispatch(decision.jobs, {
    github: async () => {
      await releaseTools.publishGitHubRelease({ ...bundle, hapPath: bundle.unsignedHapPath })
      verifyGitHub(bundle)
      if (snapshot().tag !== data.head) {
        throw new Error('Published tag mismatch')
      }
      return 'verified'
    },
    agc: async () => {
      const cfg = loadAgcConfig()
      const { pkgId } = await handleUpload(cfg, { file: bundle.signedAppPath }, false)
      if (!pkgId) {
        throw new Error('Missing package')
      }
      const { versionId } = await handleInviteTestSubmit(cfg, { 'pkg-id': pkgId }, false)
      const actual = matchVersion(data, await versions())
      if (
        !actual ||
        String(actual.versionId) !== String(versionId) ||
        String(actual.packageList[0].packageId) !== String(pkgId) ||
        ![0, 3, 4, 12].includes(actual.state)
      ) {
        return 'pending-confirmation'
      }
      return 'verified'
    }
  })
  console.log(results)
  if (Object.values(results).some((r) => r !== 'verified')) {
    process.exitCode = 1
  }
}
async function simulate() {
  const data = { head: 'a', versionName: '1.0.0', versionCode: 1, releases: [] }
  const row = { versionId: 'v', packageList: [{ ...data, packageId: 'p' }], state: 7 }
  const released = { ...data, tag: 'a', releases: [{ tagName: 'v1.0.0' }] }
  const { jobs } = plan(data, [])
  assert.deepEqual(jobs, ['github', 'agc'])
  const loggedErrors = []
  const results = await dispatch(
    jobs,
    {
      github: async () => {
        throw new Error('Simulated upload failure')
      },
      agc: async () => 'pending-confirmation'
    },
    (job, reason) =>
      loggedErrors.push([job, reason instanceof Error ? reason.message : String(reason)])
  )
  assert.deepEqual(results, { github: 'failed-check-remote', agc: 'pending-confirmation' })
  assert.deepEqual(loggedErrors, [['github', 'Simulated upload failure']])
  assertGeneratedReleaseMetadata('1.0.0', 1000001, {
    buildVersion:
      "export const BUILD_VERSION_NAME = '1.0.0';\nexport const BUILD_VERSION_CODE = 1000001;",
    releaseNotes: 'export const RELEASE_NOTES_VERSION = "1.0.0";'
  })
  assert.throws(() =>
    assertGeneratedReleaseMetadata('1.0.1', 1000001, {
      buildVersion:
        "export const BUILD_VERSION_NAME = '1.0.0';\nexport const BUILD_VERSION_CODE = 1000001;",
      releaseNotes: 'export const RELEASE_NOTES_VERSION = "1.0.1";'
    })
  )
  assert.throws(() =>
    assertGeneratedReleaseMetadata('1.0.0', 1000002, {
      buildVersion:
        "export const BUILD_VERSION_NAME = '1.0.0';\nexport const BUILD_VERSION_CODE = 1000001;",
      releaseNotes: 'export const RELEASE_NOTES_VERSION = "1.0.0";'
    })
  )
  assert.throws(() =>
    assertGeneratedReleaseMetadata('1.0.0', 1000001, {
      buildVersion:
        "export const BUILD_VERSION_NAME = '1.0.0';\nexport const BUILD_VERSION_CODE = 1000001;",
      releaseNotes: 'export const RELEASE_NOTES_VERSION = "0.9.9";'
    })
  )
  assert.deepEqual(plan(data, [row], 'github').jobs, ['github'])
  assert.deepEqual(plan(released, [], 'agc').jobs, ['agc'])
  assert.equal(plan(released, [row]).agc, 'pending-confirmation')
  for (const state of [0, 3, 4, 7, 12]) {
    assert.deepEqual(plan(released, [{ ...row, state }], 'agc').jobs, [])
  }
  assert.throws(() => plan(data, [row, row]))
  assert.throws(() => plan({ ...data, versionCode: 2 }, [row]))
  assert.throws(() => plan({ ...data, tag: 'b' }, []))
  assert.throws(() => plan(data, [{}]))
  assert.throws(() => checkArtifacts({ head: 'a', hap: 'b', app: 'c' }, 'a', 'b', 'changed'))
  assert.throws(() => checkArtifacts({ head: 'a', hap: 'b', app: 'c' }, 'a', 'changed', 'c'))
  assert.throws(() =>
    plan({ ...released, releases: [{ tagName: 'v1.0.0', isDraft: true }] }, [], 'github')
  )
  const zhDesc = extractAgcTestDesc(
    {
      zhText:
        '- 新增自定义 Tailscale 服务器（Headscale）与一次性登录密钥支持：可在「设置 → Tailscale」配置。'
    },
    '0.1.22'
  )
  assert.equal(zhDesc, 'v0.1.22 新增自定义 Tailscale 服务器…')
  assert.ok(Array.from(zhDesc).length <= AGC_TEST_DESC_MAX_LEN)
  const enDesc = extractAgcTestDesc(
    { rawBody: '- Added custom Tailscale control server and Auth Key support' },
    '0.1.22'
  )
  assert.equal(enDesc, 'v0.1.22 Added custom…')
  assert.ok(Array.from(enDesc).length <= AGC_TEST_DESC_MAX_LEN)
  const emojiDesc = truncateAgcTestDesc(`v0.1.22 ${'🚀'.repeat(30)}`)
  assert.equal(Array.from(emojiDesc).length, AGC_TEST_DESC_MAX_LEN)
  assert.equal(emojiDesc.isWellFormed(), true)
  assert.equal(truncateAgcTestDesc('a'.repeat(AGC_TEST_DESC_MAX_LEN)), 'a'.repeat(30))
  assert.equal(
    truncateAgcTestDesc('v0.1.22 修复若干关键问题并优化整体使用体验并补充：详情见更新日志'),
    'v0.1.22 修复若干关键问题并优化整体使用体验并补充…'
  )
  assert.equal(
    pickLiveAppTestVersion(
      [
        { state: 7, packageList: [{ versionName: '0.1.40', versionCode: 1000040 }] },
        { state: 0, packageList: [{ versionName: '0.1.35', versionCode: 1000035 }] },
        { state: 0, packageList: [{ versionName: '0.1.36', versionCode: 1000036 }] }
      ],
      '0.1.40'
    ),
    '0.1.36'
  )
  assert.equal(
    pickLiveAppTestVersion(
      [{ state: 7, packageList: [{ versionName: '0.1.40', versionCode: 1000040 }] }],
      '0.1.40'
    ),
    '0.1.40'
  )
  const sampleReadme = [
    '  <a href="https://example.com"><img src="https://img.shields.io/badge/App%20Test-v0.1.35%20%E5%B7%B2%E5%BC%80%E6%94%BE-07C160?style=flat" alt="App Test v0.1.35 已开放" /></a>',
    '| **应用尝鲜（AppTest 邀测）** | `v0.1.35` 已开放（`v0.1.36` 审核中） | 抢先体验新修复 | 自动更新 | [加入尝鲜](https://example.com) |',
    '| **GitHub Releases（未签名 `.hap`）** | `v0.1.36` | 开发者 / 自签安装 | 手动重签 | [Releases](https://example.com) |'
  ].join('\n')
  const updatedSplit = updateReadmeReleaseStatus(sampleReadme, {
    liveVersion: '0.1.36',
    targetVersion: '0.1.40'
  })
  assert.ok(updatedSplit.includes('App%20Test-v0.1.36%20%E5%B7%B2%E5%BC%80%E6%94%BE-07C160'))
  assert.ok(updatedSplit.includes('alt="App Test v0.1.36 已开放"'))
  assert.ok(
    updatedSplit.includes('| **应用尝鲜（AppTest 邀测）** | `v0.1.36` 已开放（`v0.1.40` 审核中） |')
  )
  assert.ok(updatedSplit.includes('| **GitHub Releases（未签名 `.hap`）** | `v0.1.40` |'))
  assertReadmeReleaseStatus('0.1.40', updatedSplit)
  assert.throws(() => assertReadmeReleaseStatus('0.1.41', updatedSplit))
  const updatedSame = updateReadmeReleaseStatus(updatedSplit, {
    liveVersion: '0.1.40',
    targetVersion: '0.1.40'
  })
  assert.ok(updatedSame.includes('| **应用尝鲜（AppTest 邀测）** | `v0.1.40` 已开放 |'))
  assert.ok(updatedSame.includes('| **GitHub Releases（未签名 `.hap`）** | `v0.1.40` |'))
  assertReadmeReleaseStatus('0.1.40', updatedSame)
  const realReadme = readFileSync(README_PATH, 'utf8')
  const realApp = readAppManifest()
  assertReadmeReleaseStatus(realApp.versionName, realReadme)
  assertReleaseNotesCompliance(resolveReleaseNotes({ versionName: realApp.versionName }))
  assertReleaseNotesCompliance(resolveReleaseNotes({ versionName: '0.1.39' }))
  for (const [zhText, opts] of [
    ['含 `code` 反引号'],
    ['含 **加粗** 标记'],
    ['修复问题 (#123)'],
    ['支持 VPN 接入'],
    ['字'.repeat(501)],
    ['本次为测试版更新', { formal: true }]
  ]) {
    assert.throws(() => assertReleaseNotesCompliance({ zhText, enText: 'Clean note' }, opts))
  }
  assert.deepEqual(
    findForbiddenPublicPaths(['README.md', 'docs/harmony-dev-test-release-workflow.md']),
    []
  )
  const forbiddenPaths = [
    'harmony/.sign/release/next-orca-release.p12',
    'harmony/entry/src/main/ets/protocol/local-build-metadata.generated.ets',
    'docs/legal/site/index.html',
    'docs/agc-local/liveview-entitlement-spec.jpg',
    'docs/assets/store-screenshots/agc-framed/phone/01-feed.jpg',
    'docs/assets/liveview-entitlement-spec.jpg',
    'tmp/foo.storepass',
    'tmp/foo.p7b',
    'tmp/foo.csr'
  ]
  assert.equal(findForbiddenPublicPaths(forbiddenPaths).length, forbiddenPaths.length)
  assert.equal(ICP_FILING_RE.test(`沪${'ICP'}备12345678号-1A`), true)
  assert.equal(ICP_FILING_RE.test('APP Filing'), false)
  assertPublicRepoBoundary()
  console.log(
    'Offline simulation passed: partial failure, channel recovery, pending, duplicate, identity, testDesc, release notes compliance, README and public boundary guards'
  )
}
await main()
