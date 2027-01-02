import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import {
  CURRENT_STORAGE_SCHEMA_VERSION,
  runVersionMigrations
} from '../entry/src/main/ets/persistence/version-migration-runner.ts'
import {
  PASSIVE_UPDATE_CHECK_DELAY_MS,
  PASSIVE_UPDATE_CHECK_INTERVAL_MS,
  resolvePassiveUpdateState,
  shouldRunPassiveUpdateCheck
} from '../entry/src/main/ets/platform/update-check-policy.ts'

const WORKTREE_ROOT = resolve(import.meta.dirname, '../..')

function extractMethodBody(source, signature) {
  const start = source.indexOf(signature)
  assert.ok(start !== -1, `Could not find method signature: ${signature}`)
  const openBrace = source.indexOf('{', start)
  assert.ok(openBrace !== -1, `Could not find opening brace for: ${signature}`)
  let depth = 0
  for (let i = openBrace; i < source.length; i++) {
    const ch = source[i]
    if (ch === '{') {
      depth += 1
    } else if (ch === '}') {
      depth -= 1
      if (depth === 0) {
        return source.slice(openBrace, i + 1)
      }
    }
  }
  assert.fail(`Unbalanced braces in method: ${signature}`)
}

export function assertPassiveCheckContract(serviceSource) {
  const body = extractMethodBody(serviceSource, 'async checkSilently(')
  assert.match(body, /if\s*\(!context\)\s*\{\s*return\s*'unavailable';\s*\}/)
  assert.match(body, /updateManager\.checkAppUpdate\(context\)/)
  assert.match(body, /catch\s*\{[\s\S]*return\s*'unavailable';/)
  assert.doesNotMatch(
    body,
    /showUpdateDialog/,
    'checkSilently must never reference showUpdateDialog'
  )
}

export function assertSettingsPassivePathPure(settingsStateSource) {
  const runBody = extractMethodBody(settingsStateSource, 'private async runPassiveUpdateCheck(')
  assert.match(runBody, /checkForUpdateSilently\(\)/)
  assert.match(runBody, /resolvePassiveUpdateState\(/)
  assert.doesNotMatch(
    runBody,
    /checkForAppGalleryUpdate\(/,
    'passive update path must never call interactive checkForAppGalleryUpdate'
  )
  assert.doesNotMatch(runBody, /showUpdateDialog/)
  const scheduleBody = extractMethodBody(settingsStateSource, 'private schedulePassiveUpdateCheck(')
  assert.match(scheduleBody, /shouldRunPassiveUpdateCheck\(/)
  assert.match(scheduleBody, /setTimeout\(/)
}

export function assertThrottlePolicy(shouldRunFn, intervalMs) {
  const now = 1_800_000_000_000
  assert.equal(intervalMs, 24 * 60 * 60 * 1000)
  assert.equal(shouldRunFn(0, now), true, 'zero timestamp must allow check')
  assert.equal(shouldRunFn(-100, now), true, 'negative timestamp must allow check')
  assert.equal(shouldRunFn(Number.NaN, now), true, 'NaN timestamp must allow check')
  assert.equal(shouldRunFn(0, 0), false, 'invalid nowMs=0 must skip check')
  assert.equal(shouldRunFn(0, Number.NaN), false, 'invalid nowMs=NaN must skip check')
  assert.equal(shouldRunFn(now - (intervalMs - 1), now), false, 'just under 24h must skip')
  assert.equal(shouldRunFn(now - intervalMs, now), true, 'at 24h boundary must run')
  assert.equal(shouldRunFn(now - (intervalMs + 5000), now), true, 'past 24h must run')
  assert.equal(shouldRunFn(now + 1000, now), true, 'slight future clock skew must self-heal')
  assert.equal(
    shouldRunFn(now + intervalMs * 30, now),
    true,
    'large future clock skew must self-heal'
  )
}

export function assertPassiveResolutionInvariants(resolveFn) {
  assert.deepEqual(resolveFn('update_available', false), {
    hasAvailableUpdate: true,
    shouldRecordTimestamp: true,
    shouldShowDialog: false
  })
  assert.deepEqual(resolveFn('up_to_date', true), {
    hasAvailableUpdate: false,
    shouldRecordTimestamp: true,
    shouldShowDialog: false
  })
  assert.deepEqual(resolveFn('unavailable', true), {
    hasAvailableUpdate: true,
    shouldRecordTimestamp: true,
    shouldShowDialog: false
  })
  assert.deepEqual(resolveFn('unavailable', false), {
    hasAvailableUpdate: false,
    shouldRecordTimestamp: true,
    shouldShowDialog: false
  })
  assert.deepEqual(resolveFn('unexpected_status', true), {
    hasAvailableUpdate: true,
    shouldRecordTimestamp: true,
    shouldShowDialog: false
  })
}

export function assertOrderedStepList(executedSteps, expectedSteps) {
  assert.deepEqual(executedSteps, expectedSteps)
}

export function runUpdateMigrationRegressions() {
  // 1. Prove It Fails: negative self-tests for every contract guard
  assert.throws(
    () =>
      assertPassiveCheckContract(`
        class BadService {
          async checkSilently(context) {
            if (!context) { return 'unavailable'; }
            try {
              const res = await updateManager.checkAppUpdate(context);
              await updateManager.showUpdateDialog(context);
              return res ? 'update_available' : 'up_to_date';
            } catch {
              return 'unavailable';
            }
          }
        }
      `),
    /showUpdateDialog/
  )
  assert.throws(
    () =>
      assertPassiveCheckContract(`
        class BadNoQueryService {
          async checkSilently(context) {
            if (!context) { return 'unavailable'; }
            try { return 'up_to_date'; } catch { return 'unavailable'; }
          }
        }
      `),
    /checkAppUpdate/
  )
  assert.throws(
    () =>
      assertSettingsPassivePathPure(`
        class BadState {
          private schedulePassiveUpdateCheck(kits) {
            if (!shouldRunPassiveUpdateCheck(0, 1)) return;
            setTimeout(() => void this.runPassiveUpdateCheck(kits), 4000);
          }
          private async runPassiveUpdateCheck(kits) {
            await kits.checkForAppGalleryUpdate();
            resolvePassiveUpdateState('up_to_date', false);
          }
        }
      `),
    /checkForUpdateSilently|checkForAppGalleryUpdate/
  )
  assert.throws(
    () => assertThrottlePolicy(() => false, PASSIVE_UPDATE_CHECK_INTERVAL_MS),
    /zero timestamp/
  )
  assert.throws(
    () =>
      assertThrottlePolicy(
        (last, now) =>
          !Number.isFinite(last) || last <= 0 || !Number.isFinite(now) || now <= 0
            ? Number.isFinite(now) && now > 0
            : now - last >= 1000,
        PASSIVE_UPDATE_CHECK_INTERVAL_MS
      ),
    /just under 24h/
  )
  assert.throws(
    () =>
      assertThrottlePolicy(
        (last, now) =>
          !Number.isFinite(now) || now <= 0
            ? false
            : !Number.isFinite(last) || last <= 0 || now - last >= PASSIVE_UPDATE_CHECK_INTERVAL_MS,
        PASSIVE_UPDATE_CHECK_INTERVAL_MS
      ),
    /future clock skew/
  )
  assert.throws(
    () =>
      assertPassiveResolutionInvariants((status) => ({
        hasAvailableUpdate: status === 'update_available',
        shouldRecordTimestamp: true,
        shouldShowDialog: status === 'update_available'
      })),
    /shouldShowDialog|hasAvailableUpdate/
  )
  assert.throws(
    () => assertOrderedStepList(['s4', 's2', 's3'], ['s2', 's3', 's4']),
    /Expected values to be strictly deep-equal/
  )

  // 2. Policy unit tests (24h throttle + passive resolution)
  assertThrottlePolicy(shouldRunPassiveUpdateCheck, PASSIVE_UPDATE_CHECK_INTERVAL_MS)
  assert.ok(
    PASSIVE_UPDATE_CHECK_DELAY_MS >= 1000,
    'passive check delay must avoid blocking first frame'
  )
  assertPassiveResolutionInvariants(resolvePassiveUpdateState)

  // 3. Logic check simulating sideload/error/available/up-to-date passive check without dialog
  let dialogCalls = 0
  let queryCalls = 0
  async function simulateCheckSilently(context, mode) {
    if (!context) {
      return 'unavailable'
    }
    try {
      queryCalls += 1
      if (mode === 'error') {
        throw new Error('sideloaded / AppGallery missing')
      }
      return mode === 'later' ? 'update_available' : 'up_to_date'
    } catch {
      return 'unavailable'
    }
  }
  const simChecks = Promise.all([
    simulateCheckSilently(null, 'later'),
    simulateCheckSilently({}, 'error'),
    simulateCheckSilently({}, 'later'),
    simulateCheckSilently({}, 'same')
  ])

  // 4. Migration runner unit tests
  const fresh = runVersionMigrations(
    { lastInstalledVersionCode: 0, storageSchemaVersion: 0, lastSeenWhatsNewVersion: '' },
    202701004,
    '2027.1.4',
    []
  )
  assert.equal(fresh.isFreshInstall, true)
  assert.equal(fresh.isUpgrade, false)
  assert.equal(fresh.hasUnseenWhatsNew, false)
  assert.deepEqual(fresh.nextState, {
    lastInstalledVersionCode: 202701004,
    storageSchemaVersion: CURRENT_STORAGE_SCHEMA_VERSION,
    lastSeenWhatsNewVersion: '2027.1.4'
  })
  assert.deepEqual(fresh.executedSteps, [])
  assert.deepEqual(fresh.failedSteps, [])

  // Same-version relaunch after fresh install is idempotent
  let relaunchCalls = 0
  const relaunch = runVersionMigrations(fresh.nextState, 202701004, '2027.1.4', [
    {
      targetSchemaVersion: 1,
      name: 's1',
      migrate: () => {
        relaunchCalls += 1
      }
    }
  ])
  assert.equal(relaunchCalls, 0)
  assert.equal(relaunch.isFreshInstall, false)
  assert.equal(relaunch.isUpgrade, false)
  assert.equal(relaunch.hasUnseenWhatsNew, false)
  assert.deepEqual(relaunch.executedSteps, [])

  // Multi-version jump runs steps strictly in ascending order without mutating input
  const contexts = []
  const unsortedSteps = [
    {
      targetSchemaVersion: 4,
      name: 's4',
      migrate: (ctx) =>
        contexts.push({ step: 's4', from: ctx.fromSchemaVersion, to: ctx.toSchemaVersion })
    },
    {
      targetSchemaVersion: 2,
      name: 's2',
      migrate: (ctx) =>
        contexts.push({ step: 's2', from: ctx.fromSchemaVersion, to: ctx.toSchemaVersion })
    },
    {
      targetSchemaVersion: 1,
      name: 's1-already-applied',
      migrate: () => {
        throw new Error('must not re-run schema 1')
      }
    },
    {
      targetSchemaVersion: 3,
      name: 's3',
      migrate: (ctx) =>
        contexts.push({ step: 's3', from: ctx.fromSchemaVersion, to: ctx.toSchemaVersion })
    }
  ]
  const stepOrderSnapshot = unsortedSteps.map((s) => s.name)
  const upgrade = runVersionMigrations(
    {
      lastInstalledVersionCode: 202701001,
      storageSchemaVersion: 1,
      lastSeenWhatsNewVersion: '2027.1.1'
    },
    202701004,
    '2027.1.4',
    unsortedSteps
  )
  assert.equal(upgrade.isFreshInstall, false)
  assert.equal(upgrade.isUpgrade, true)
  assert.equal(upgrade.hasUnseenWhatsNew, true)
  assertOrderedStepList(upgrade.executedSteps, ['s2', 's3', 's4'])
  assert.deepEqual(contexts, [
    { step: 's2', from: 1, to: 2 },
    { step: 's3', from: 2, to: 3 },
    { step: 's4', from: 3, to: 4 }
  ])
  assert.equal(upgrade.nextState.lastInstalledVersionCode, 202701004)
  assert.equal(upgrade.nextState.storageSchemaVersion, 4)
  assert.equal(upgrade.nextState.lastSeenWhatsNewVersion, '2027.1.1')
  assert.deepEqual(
    unsortedSteps.map((s) => s.name),
    stepOrderSnapshot,
    'caller steps array must not be mutated'
  )

  // Relaunch before user acknowledges What's New keeps badge active without re-running migrations
  const unseenRelaunch = runVersionMigrations(
    upgrade.nextState,
    202701004,
    '2027.1.4',
    unsortedSteps
  )
  assert.equal(unseenRelaunch.isUpgrade, false)
  assert.equal(unseenRelaunch.hasUnseenWhatsNew, true)
  assert.deepEqual(unseenRelaunch.executedSteps, [])

  // Failing migration stops cleanly and leaves schema contiguous for retry
  const partialFail = runVersionMigrations(
    {
      lastInstalledVersionCode: 202701001,
      storageSchemaVersion: 1,
      lastSeenWhatsNewVersion: '2027.1.1'
    },
    202701004,
    '2027.1.4',
    [
      { targetSchemaVersion: 2, name: 's2-ok', migrate: () => {} },
      {
        targetSchemaVersion: 3,
        name: 's3-boom',
        migrate: () => {
          throw new Error('disk full')
        }
      },
      { targetSchemaVersion: 4, name: 's4-skipped', migrate: () => {} }
    ]
  )
  assert.deepEqual(partialFail.executedSteps, ['s2-ok'])
  assert.deepEqual(partialFail.failedSteps, ['s3-boom'])
  assert.equal(partialFail.nextState.storageSchemaVersion, 2)

  // Downgrade never executes migrations backwards or shows What's New
  const downgrade = runVersionMigrations(
    {
      lastInstalledVersionCode: 202701010,
      storageSchemaVersion: 5,
      lastSeenWhatsNewVersion: '2027.1.10'
    },
    202701004,
    '2027.1.4',
    [
      {
        targetSchemaVersion: 6,
        name: 's6',
        migrate: () => {
          throw new Error('must not run on downgrade')
        }
      }
    ]
  )
  assert.equal(downgrade.isUpgrade, false)
  assert.equal(downgrade.hasUnseenWhatsNew, false)
  assert.equal(downgrade.nextState.lastInstalledVersionCode, 202701010)
  assert.equal(downgrade.nextState.storageSchemaVersion, 5)

  // Corrupted / invalid state inputs fall back safely without throwing
  for (const badState of [
    null,
    undefined,
    'not-an-object',
    { lastInstalledVersionCode: 'bad', storageSchemaVersion: -9, lastSeenWhatsNewVersion: 42 },
    {
      lastInstalledVersionCode: Number.NaN,
      storageSchemaVersion: Number.POSITIVE_INFINITY,
      lastSeenWhatsNewVersion: null
    }
  ]) {
    const recovered = runVersionMigrations(badState, 202701004, '2027.1.4', [])
    assert.equal(recovered.isFreshInstall, true)
    assert.equal(recovered.hasUnseenWhatsNew, false)
    assert.equal(recovered.nextState.lastInstalledVersionCode, 202701004)
    assert.equal(recovered.nextState.storageSchemaVersion, CURRENT_STORAGE_SCHEMA_VERSION)
    assert.equal(recovered.nextState.lastSeenWhatsNewVersion, '2027.1.4')
  }

  // Partial corruption (schema survived, version code & seen version lost) does not falsely flag What's New
  const partialCorruption = runVersionMigrations(
    { lastInstalledVersionCode: 0, storageSchemaVersion: 1, lastSeenWhatsNewVersion: '' },
    202701004,
    '2027.1.4',
    []
  )
  assert.equal(partialCorruption.isFreshInstall, false)
  assert.equal(partialCorruption.hasUnseenWhatsNew, false)
  assert.equal(partialCorruption.nextState.lastInstalledVersionCode, 202701004)
  assert.equal(partialCorruption.nextState.lastSeenWhatsNewVersion, '2027.1.4')

  // 5. Static source checks on real HarmonyOS files
  const updateServiceSrc = readFileSync(
    resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/platform/app-gallery-update-service.ets'),
    'utf8'
  )
  assertPassiveCheckContract(updateServiceSrc)
  assert.match(updateServiceSrc, /async checkForUpdate\([\s\S]*showUpdateDialog\(context\)/)

  const facadeSrc = readFileSync(
    resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/platform/system-kits-facade.ets'),
    'utf8'
  )
  assert.match(
    facadeSrc,
    /async checkForUpdateSilently\(\):[\s\S]*checkSilently\(this\.appContext\)/
  )

  const contractsSrc = readFileSync(
    resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/platform/contracts.ets'),
    'utf8'
  )
  for (const token of [
    'checkSilently(',
    'checkForUpdateSilently()',
    'lastUpdateCheckAtMs',
    'lastInstalledVersionCode',
    'storageSchemaVersion',
    'lastSeenWhatsNewVersion'
  ]) {
    assert.ok(contractsSrc.includes(token), `contracts.ets missing ${token}`)
  }

  const settingsStoreSrc = readFileSync(
    resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/persistence/settings-store.ets'),
    'utf8'
  )
  for (const key of [
    'lastUpdateCheckAtMs',
    'lastInstalledVersionCode',
    'storageSchemaVersion',
    'lastSeenWhatsNewVersion'
  ]) {
    const count = settingsStoreSrc.split(key).length - 1
    assert.ok(
      count >= 6,
      `settings-store.ets should wire ${key} across defaults/clone/patch/serialize/read (found ${count})`
    )
  }

  const settingsStateSrc = readFileSync(
    resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/state/SettingsState.ets'),
    'utf8'
  )
  assertSettingsPassivePathPure(settingsStateSrc)
  assert.match(settingsStateSrc, /@Trace hasAvailableUpdate: boolean = false/)
  assert.match(settingsStateSrc, /@Trace hasUnseenWhatsNew: boolean = false/)
  assert.match(settingsStateSrc, /runVersionMigrations\(/)
  assert.match(settingsStateSrc, /markWhatsNewSeen\(\): void/)

  const aboutSrc = readFileSync(
    resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/features/settings/AboutSettings.ets'),
    'utf8'
  )
  assert.match(aboutSrc, /podpilot_about_whats_new/)
  assert.match(aboutSrc, /hasAvailableUpdate/)
  assert.match(aboutSrc, /hasUnseenWhatsNew/)
  assert.match(aboutSrc, /markWhatsNewSeen\(\)/)
  assert.match(aboutSrc, /recordManualUpdateCheckResult\(/)

  const menuSrc = readFileSync(
    resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/features/settings/SettingsMenuSections.ets'),
    'utf8'
  )
  assert.match(menuSrc, /hasAvailableUpdate/)
  assert.match(menuSrc, /hasUnseenWhatsNew/)
  assert.match(menuSrc, /trailingDotColor:\s*this\.aboutHasBadge\(\)/)

  return simChecks.then((results) => {
    assert.deepEqual(results, ['unavailable', 'unavailable', 'update_available', 'up_to_date'])
    assert.equal(queryCalls, 3)
    assert.equal(dialogCalls, 0)
  })
}

await runUpdateMigrationRegressions()
console.log(
  'update-migration-regressions: ALL PASSED (Prove-It-Fails self-tests + policy/migration/static checks)'
)
