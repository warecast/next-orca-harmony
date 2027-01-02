import { strict as assert } from 'node:assert'
import { readFileSync } from 'node:fs'
import path from 'node:path'

const ROOT_DIR = path.resolve(import.meta.dirname, '../..')
const HARMONY_DIR = path.resolve(ROOT_DIR, 'harmony')

function activeObfuscationLines(text) {
  return text
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => line.length > 0 && !line.startsWith('#'))
}

function checkBuildProfileObfuscation(source) {
  const violations = []
  const releaseIdx = source.indexOf("name: 'release'")
  if (releaseIdx === -1) {
    return ['harmony/entry/build-profile.json5: missing release buildOptionSet']
  }
  const releaseSlice = source.slice(releaseIdx)
  if (
    !/obfuscation\s*:\s*\{[\s\S]*?ruleOptions\s*:\s*\{[\s\S]*?enable\s*:\s*true/.test(releaseSlice)
  ) {
    violations.push(
      'harmony/entry/build-profile.json5: release obfuscation.ruleOptions.enable must be true'
    )
  }
  return violations
}

function checkObfuscationRules(text) {
  const violations = []
  const lines = activeObfuscationLines(text)
  const lineSet = new Set(lines)

  if (lineSet.has('-enable-property-obfuscation')) {
    violations.push('obfuscation-rules.txt: active -enable-property-obfuscation is forbidden')
  }

  for (const requiredFlag of [
    '-enable-toplevel-obfuscation',
    '-enable-filename-obfuscation',
    '-enable-export-obfuscation',
    '-compact',
    '-remove-log',
    '-print-namecache'
  ]) {
    if (!lineSet.has(requiredFlag)) {
      violations.push(`obfuscation-rules.txt: missing required flag ${requiredFlag}`)
    }
  }

  for (const requiredEntry of [
    'EntryAbility',
    'EntryBackupAbility',
    'OrcaFormAbility',
    'OrcaLiveViewCardAbility',
    'OrcaInsightIntentExecutor',
    'libtsnet_napi.so',
    'libghostty-ohos',
    'podpilot-ghostty-vt',
    'podpilot_ghostty_vt',
    'libpodpilot_ghostty_vt',
    'libpodpilot_ghostty_vt.so',
    './src/main/ets/mobile/orca-mobile.js',
    './src/main/ets/tailscale/embedded-tailscale-bridge.ets',
    './src/main/ets/features/hosts/TailscaleSection.ets',
    'features',
    'hosts',
    'profile',
    'BuildProfile',
    'Index',
    'LiveViewCardPage'
  ]) {
    if (!lineSet.has(requiredEntry)) {
      violations.push(`obfuscation-rules.txt: missing keep allowlist entry ${requiredEntry}`)
    }
  }

  return violations
}

function checkOhosTestAssertions(source) {
  const violations = []
  if (/expect\s*\([^)]*>=\s*0\s*\)\.assertTrue\s*\(/.test(source)) {
    violations.push('Ability.test.ets: tautological ">= 0" assertion is forbidden')
  }
  for (const token of [
    'abilityInfo.bundleName',
    'abilityInfo.name',
    'podpilot_about_check_update',
    'tappedCount > 0'
  ]) {
    if (!source.includes(token)) {
      violations.push(`Ability.test.ets: missing falsifiable assertion token "${token}"`)
    }
  }
  return violations
}

function checkDiagnosticOptIn({ serviceSrc, settingsStoreSrc, settingsStateSrc }) {
  const violations = []
  if (!/private\s+enabled\s*:\s*boolean\s*=\s*false\s*;/.test(serviceSrc)) {
    violations.push('diagnostic-log-service.ets: enabled must default to false')
  }
  if (
    !/init\([^)]*\)\s*:\s*void\s*\{[\s\S]*?if\s*\(!this\.enabled\)\s*\{\s*return;\s*\}/.test(
      serviceSrc
    )
  ) {
    violations.push('diagnostic-log-service.ets: init() must return early when !this.enabled')
  }
  if (!serviceSrc.includes('APP_LAUNCH') || !serviceSrc.includes('RESOURCE_OVERLIMIT')) {
    violations.push(
      'diagnostic-log-service.ets: must subscribe to APP_LAUNCH and RESOURCE_OVERLIMIT'
    )
  }
  if (!/diagnosticLogsEnabled\s*:\s*false\b/.test(settingsStoreSrc)) {
    violations.push('settings-store.ets: diagnosticLogsEnabled must default to false')
  }
  if (!/diagnosticLogsEnabled\s*:\s*boolean\s*=\s*false\s*;/.test(settingsStateSrc)) {
    violations.push('SettingsState.ets: diagnosticLogsEnabled must default to false')
  }
  if (!settingsStateSrc.includes('this.privacyPolicyAccepted && this.diagnosticLogsEnabled')) {
    violations.push(
      'SettingsState.ets: diagnostics must require privacyPolicyAccepted && diagnosticLogsEnabled'
    )
  }
  return violations
}

function checkBackupConfig(rawJson) {
  const parsed = JSON.parse(rawJson)
  if (parsed.allowToBackupRestore !== false) {
    return ['backup_config.json: allowToBackupRestore must remain false']
  }
  return []
}

function checkStagedStartup(entryAbilitySrc) {
  const violations = []
  if (
    !entryAbilitySrc.includes('DeferredStartupStage') ||
    !entryAbilitySrc.includes('runNextDeferredStage')
  ) {
    violations.push('EntryAbility.ets: must use structured staged deferred startup scheduler')
  }
  if (!entryAbilitySrc.includes('elapsed=') || !entryAbilitySrc.includes('OrcaStartup')) {
    violations.push('EntryAbility.ets: must log observable per-stage elapsed timing')
  }
  if (!entryAbilitySrc.includes('SaveOccasionFlag.SAVE_WHEN_ERROR')) {
    violations.push(
      'EntryAbility.ets: appRecovery must specify SaveOccasionFlag.SAVE_WHEN_ERROR explicitly'
    )
  }
  return violations
}

function checkCiWorkflow(ciYaml) {
  const violations = []
  if (!ciYaml.includes('node harmony/scripts/run-codelinter.mjs')) {
    violations.push(
      'harmony-ci.yml: fast-checks must invoke node harmony/scripts/run-codelinter.mjs'
    )
  }
  if (!/^permissions:\s*\{\s*\}\s*$/m.test(ciYaml)) {
    violations.push('harmony-ci.yml: top-level permissions must remain {}')
  }
  return violations
}

// Prove It Fails: negative self-tests for every validator.
{
  assert.equal(
    checkBuildProfileObfuscation("name: 'release', obfuscation: { ruleOptions: { enable: false } }")
      .length,
    1
  )
  assert.equal(
    checkObfuscationRules('-enable-property-obfuscation\n-enable-toplevel-obfuscation').length > 0,
    true
  )
  assert.equal(checkOhosTestAssertions('expect(tappedCount >= 0).assertTrue();').length > 0, true)
  assert.equal(
    checkDiagnosticOptIn({
      serviceSrc: 'private enabled: boolean = true;',
      settingsStoreSrc: 'diagnosticLogsEnabled: true,',
      settingsStateSrc: 'diagnosticLogsEnabled: boolean = true;'
    }).length > 0,
    true
  )
  assert.equal(checkBackupConfig('{"allowToBackupRestore": true}').length, 1)
  assert.equal(checkStagedStartup('setTimeout(() => {}, 0);').length > 0, true)
  assert.equal(checkCiWorkflow('name: CI\n').length > 0, true)
}

const buildProfileSrc = readFileSync(path.join(HARMONY_DIR, 'entry/build-profile.json5'), 'utf8')
const obfRulesSrc = readFileSync(path.join(HARMONY_DIR, 'entry/obfuscation-rules.txt'), 'utf8')
const ohosTestSrc = readFileSync(
  path.join(HARMONY_DIR, 'entry/src/ohosTest/ets/test/Ability.test.ets'),
  'utf8'
)
const diagServiceSrc = readFileSync(
  path.join(HARMONY_DIR, 'entry/src/main/ets/platform/diagnostic-log-service.ets'),
  'utf8'
)
const settingsStoreSrc = readFileSync(
  path.join(HARMONY_DIR, 'entry/src/main/ets/persistence/settings-store.ets'),
  'utf8'
)
const settingsStateSrc = readFileSync(
  path.join(HARMONY_DIR, 'entry/src/main/ets/state/SettingsState.ets'),
  'utf8'
)
const backupConfigSrc = readFileSync(
  path.join(HARMONY_DIR, 'entry/src/main/resources/base/profile/backup_config.json'),
  'utf8'
)
const entryAbilitySrc = readFileSync(
  path.join(HARMONY_DIR, 'entry/src/main/ets/entryability/EntryAbility.ets'),
  'utf8'
)
const ciYamlSrc = readFileSync(path.join(ROOT_DIR, '.github/workflows/harmony-ci.yml'), 'utf8')

const violations = [
  ...checkBuildProfileObfuscation(buildProfileSrc),
  ...checkObfuscationRules(obfRulesSrc),
  ...checkOhosTestAssertions(ohosTestSrc),
  ...checkDiagnosticOptIn({
    serviceSrc: diagServiceSrc,
    settingsStoreSrc,
    settingsStateSrc
  }),
  ...checkBackupConfig(backupConfigSrc),
  ...checkStagedStartup(entryAbilitySrc),
  ...checkCiWorkflow(ciYamlSrc)
]

assert.deepEqual(
  violations,
  [],
  `Dev quality governance violations detected:\n${violations.join('\n')}`
)

console.log(
  'dev-quality-governance-regressions: all checks passed (Prove-It-Fails self-tests included)'
)
