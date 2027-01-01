import assert from 'node:assert/strict'
import { existsSync, readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'

const ETS_ROOT = path.resolve('harmony/entry/src/main/ets')
const SCAN_EXTENSIONS = new Set(['.ets', '.ts'])

function walkSourceFiles(dir, rootDir, out = {}) {
  for (const ent of readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, ent.name)
    if (ent.isDirectory()) {
      walkSourceFiles(full, rootDir, out)
    } else if (SCAN_EXTENSIONS.has(path.extname(ent.name))) {
      const rel = path.relative(rootDir, full).replace(/\\/g, '/')
      out[rel] = readFileSync(full, 'utf8')
    }
  }
  return out
}

function resolveSpecifier(relPath, spec) {
  if (spec.startsWith('.')) {
    return path.posix.normalize(path.posix.join(path.posix.dirname(relPath), spec))
  }
  return spec
}

function extractImportSpecifiers(source) {
  const specs = []
  const re = /(?:^|\n)\s*(?:import|export)\s+(?:type\s+)?(?:[\s\S]*?\s+from\s+)?['"]([^'"]+)['"]/g
  let match = re.exec(source)
  while (match !== null) {
    specs.push(match[1])
    match = re.exec(source)
  }
  return specs
}

function isAllowedConcreteBackendImporter(relPath) {
  return (
    relPath.startsWith('backends/herdr/') ||
    relPath.startsWith('backends/tmux/') ||
    relPath.startsWith('backends/ssh/') ||
    relPath.startsWith('backends/rex/') ||
    relPath.startsWith('features/herdr/') ||
    relPath.startsWith('features/tmux/') ||
    relPath.startsWith('features/rex/') ||
    relPath === 'app/bootstrap-backends.ets' ||
    relPath === 'app/ProtocolHostDispatcher.ets'
  )
}

const PROTOCOL_AGNOSTIC_CORE_FILES = new Set([
  'state/ShellStore.ets',
  'state/SettingsState.ets',
  'state/WindowMetricsState.ets',
  'state/WindowStorageKeys.ets',
  'state/DataSource.ets',
  'application/terminal-font-scale.ts',
  'application/multi-backend-widget-coordinator.ts',
  'application/multi-backend-liveview-coordinator.ts',
  'backends/core/structured-agent-port.ts',
  'navigation/Routes.ets',
  'navigation/AppNavigator.ets',
  'application/unified-inbox.ts',
  'notifications/local-notification-controller.ets',
  'notifications/notification-delivery-policy.ts',
  'notifications/notification-route.ets',
  'entryability/EntryAbility.ets',
  'entryability/entry-want-router.ets',
  'entryability/window-metrics-controller.ets',
  'formability/OrcaFormAbility.ets',
  'liveview/multi-backend-live-view.ts',
  'widget/pages/OrcaWidgetCard.ets'
])

const TERMINAL_SINGLE_TRACK_FILES = [
  'application/terminal-surface-controller.ets',
  'features/terminal/TerminalSurfaceView.ets',
  'features/terminal/GhosttyTerminalSurfaceView.ets',
  'features/terminal/TerminalPane.ets'
]

/**
 * Pure evaluators over `{ [relPath]: source }` so every rule is self-tested with
 * negative ("Prove It Fails") fixtures before running against the real source tree.
 */
function checkRule1ShellZeroConcreteBackend(files) {
  const violations = []
  for (const [relPath, source] of Object.entries(files)) {
    const specs = extractImportSpecifiers(source)
    if (!isAllowedConcreteBackendImporter(relPath)) {
      for (const spec of specs) {
        const resolved = resolveSpecifier(relPath, spec)
        if (
          /^(?:backends|features)\/(?:herdr|tmux|rex)(?:\/|$)/.test(resolved) ||
          /^backends\/ssh(?:\/|$)/.test(resolved)
        ) {
          violations.push(`${relPath}: forbidden concrete backend import "${spec}"`)
        }
      }
    }
    if (PROTOCOL_AGNOSTIC_CORE_FILES.has(relPath)) {
      for (const spec of specs) {
        const resolved = resolveSpecifier(relPath, spec)
        if (resolved.includes('orca-mobile') || resolved.includes('direct-transport')) {
          violations.push(`${relPath}: forbidden Orca transport/mobile import "${spec}"`)
        }
      }
    }
  }
  return violations
}

function checkRule2ZeroSentinelStrings(files) {
  const violations = []
  for (const [relPath, source] of Object.entries(files)) {
    if (source.includes("'__herdr__'") || source.includes('"__herdr__"')) {
      violations.push(`${relPath}: contains forbidden sentinel "__herdr__"`)
    }
    if (source.includes("'__tmux__'") || source.includes('"__tmux__"')) {
      violations.push(`${relPath}: contains forbidden sentinel "__tmux__"`)
    }
  }
  return violations
}

function checkRule3SingleHuksVault(files) {
  const violations = []
  for (const [relPath, source] of Object.entries(files)) {
    if (relPath === 'security/huks-secret-vault.ets') {
      continue
    }
    const specs = extractImportSpecifiers(source)
    if (specs.includes('@kit.UniversalKeystoreKit')) {
      violations.push(`${relPath}: imports @kit.UniversalKeystoreKit directly`)
    }
  }
  return violations
}

function checkRule4TerminalSingleTrack(files) {
  const violations = []
  for (const target of TERMINAL_SINGLE_TRACK_FILES) {
    const source = files[target]
    if (source === undefined) {
      continue
    }
    for (const spec of extractImportSpecifiers(source)) {
      const resolved = resolveSpecifier(target, spec)
      if (
        resolved.includes('transport/direct-transport') ||
        resolved.includes('session-command-service')
      ) {
        violations.push(`${target}: forbidden terminal transport import "${spec}"`)
      }
    }
    if (/\bcustomStream\b/.test(source)) {
      violations.push(`${target}: forbidden legacy customStream prop`)
    }
  }
  return violations
}

function checkRule5PureUiLayer(files) {
  const violations = []
  for (const [relPath, source] of Object.entries(files)) {
    if (!relPath.startsWith('ui/')) {
      continue
    }
    if (/^ui\/Orca[^/]*\.ets$/.test(relPath)) {
      violations.push(`${relPath}: legacy ui/Orca*.ets filename must be renamed to App*.ets`)
    }
    for (const spec of extractImportSpecifiers(source)) {
      const resolved = resolveSpecifier(relPath, spec)
      if (
        resolved.startsWith('mobile/') ||
        resolved.startsWith('backends/') ||
        resolved.includes('BotAvatarRegistry')
      ) {
        violations.push(`${relPath}: forbidden domain import in pure ui/ layer "${spec}"`)
      }
    }
  }
  return violations
}

function checkRule6NoAppStoreResurrection(files) {
  const violations = []
  if (Object.hasOwn(files, 'state/AppStore.ets')) {
    violations.push(
      'state/AppStore.ets must not be resurrected (split into ShellStore + OrcaBackendStore)'
    )
  }
  for (const relPath of Object.keys(files)) {
    if (/^state\/[^/]*Store\.ets$/.test(relPath) && relPath !== 'state/ShellStore.ets') {
      violations.push(
        `${relPath}: only ShellStore.ets may live in state/*Store.ets (move backend stores under backends/<proto>/)`
      )
    }
  }
  return violations
}

function checkRule7BackendIsolation(files) {
  const violations = []
  for (const [relPath, source] of Object.entries(files)) {
    if (
      !relPath.startsWith('backends/herdr/') &&
      !relPath.startsWith('backends/tmux/') &&
      !relPath.startsWith('backends/ssh/') &&
      !relPath.startsWith('backends/rex/')
    ) {
      continue
    }
    for (const spec of extractImportSpecifiers(source)) {
      const resolved = resolveSpecifier(relPath, spec)
      if (
        resolved.includes('orca-mobile') ||
        resolved.includes('direct-transport') ||
        resolved.startsWith('backends/orca/')
      ) {
        violations.push(`${relPath}: non-Orca backend imports forbidden Orca module "${spec}"`)
      }
    }
  }
  return violations
}

const PROTOCOL_AGNOSTIC_SHELL_UI_FILES = new Set([
  'features/settings/SettingsScreen.ets',
  'features/settings/SettingsMenuSections.ets',
  'features/settings/AppearanceSettings.ets',
  'features/settings/TerminalSettings.ets',
  'features/settings/ComposerToolbarSettings.ets',
  'features/settings/ProtocolsSettings.ets',
  'features/settings/ProtocolDetailSettings.ets',
  'features/settings/SecuritySettings.ets',
  'features/settings/TailscaleSettings.ets',
  'features/settings/DemoModeSettings.ets',
  'features/settings/AboutSettings.ets',
  'features/home/TabOrderSheet.ets',
  'features/browser/BrowserScreen.ets',
  'features/onboarding/OnboardingScreen.ets',
  'features/hosts/MeTabView.ets'
])

function checkRule8GenericSettingsPurity(files) {
  const violations = []
  for (const [relPath, source] of Object.entries(files)) {
    if (!PROTOCOL_AGNOSTIC_SHELL_UI_FILES.has(relPath)) {
      continue
    }
    for (const spec of extractImportSpecifiers(source)) {
      const resolved = resolveSpecifier(relPath, spec)
      if (resolved.startsWith('backends/orca/') || resolved.includes('orca-mobile')) {
        violations.push(`${relPath}: generic settings screen must not import "${spec}"`)
      }
    }
    if (/\bOrcaBackendStore\b/.test(source)) {
      violations.push(
        `${relPath}: generic settings screen must depend on ShellStore, not OrcaBackendStore`
      )
    }
  }
  return violations
}

function checkRule9SourceControlPurity(files) {
  const violations = []
  for (const [relPath, source] of Object.entries(files)) {
    if (
      !relPath.startsWith('features/source-control/') &&
      !relPath.startsWith('features/code-host/')
    ) {
      continue
    }
    const specs = extractImportSpecifiers(source)
    for (const spec of specs) {
      const resolved = resolveSpecifier(relPath, spec)
      if (
        /^backends\/orca(?:\/|$)/.test(resolved) ||
        /^transport\/direct-transport(?:$|\.)/.test(resolved) ||
        resolved.includes('orca-mobile')
      ) {
        violations.push(`${relPath}: forbidden Orca coupling "${spec}" in source-control/code-host`)
      }
    }
  }
  return violations
}

// Prove It Fails: every rule must catch its matching negative fixture.
{
  assert.equal(
    checkRule1ShellZeroConcreteBackend({
      'features/home/Demo.ets':
        "import { herdrStore } from '../../backends/herdr/herdr-session-store';"
    }).length,
    1,
    'Rule 1 must reject concrete backend import in shell'
  )
  assert.equal(
    checkRule1ShellZeroConcreteBackend({
      'state/ShellStore.ets': "import { HomeRow } from '../mobile/orca-mobile';"
    }).length,
    1,
    'Rule 1 must reject orca-mobile import in ShellStore'
  )
  assert.equal(
    checkRule2ZeroSentinelStrings({
      'state/FeedStore.ets': "const id = '__herdr__';"
    }).length,
    1,
    'Rule 2 must reject __herdr__ sentinel'
  )
  assert.equal(
    checkRule2ZeroSentinelStrings({
      'state/FeedStore.ets': 'const id = "__tmux__";'
    }).length,
    1,
    'Rule 2 must reject __tmux__ sentinel'
  )
  assert.equal(
    checkRule3SingleHuksVault({
      'persistence/other-store.ets': "import { huks } from '@kit.UniversalKeystoreKit';"
    }).length,
    1,
    'Rule 3 must reject direct HUKS import outside huks-secret-vault.ets'
  )
  assert.equal(
    checkRule4TerminalSingleTrack({
      'features/terminal/TerminalPane.ets':
        "import { DirectTransport } from '../../transport/direct-transport';\nconst x = customStream;"
    }).length,
    2,
    'Rule 4 must reject direct-transport import and customStream prop'
  )
  assert.equal(
    checkRule5PureUiLayer({
      'ui/OrcaLegacy.ets': "import { BOT_MASCOTS } from '../mobile/bot-mascots';"
    }).length,
    2,
    'Rule 5 must reject ui/Orca*.ets and mobile/ import in ui/'
  )
  assert.equal(
    checkRule6NoAppStoreResurrection({
      'state/AppStore.ets': 'export class AppStore {}'
    }).length,
    2,
    'Rule 6 must reject state/AppStore.ets resurrection and non-Shell *Store.ets in state/'
  )
  assert.equal(
    checkRule6NoAppStoreResurrection({
      'state/FeedStore.ets': 'export class FeedStore {}',
      'state/ShellStore.ets': 'export class ShellStore {}'
    }).length,
    1,
    'Rule 6 must allow state/ShellStore.ets and reject Orca sub-stores in state/'
  )
  assert.equal(
    checkRule7BackendIsolation({
      'backends/tmux/bad.ets': "import { OrcaBackendStore } from '../orca/orca-backend-store';"
    }).length,
    1,
    'Rule 7 must reject backends/orca/ import inside non-Orca backend'
  )
  assert.equal(
    checkRule7BackendIsolation({
      'backends/ssh/bad.ets': "import { OrcaBackendStore } from '../orca/orca-backend-store';"
    }).length,
    1,
    'Rule 7 must reject backends/orca/ import inside backends/ssh/'
  )
  assert.equal(
    checkRule7BackendIsolation({
      'backends/rex/bad.ets': "import { OrcaBackendStore } from '../orca/orca-backend-store';"
    }).length,
    1,
    'Rule 7 must reject backends/orca/ import inside backends/rex/'
  )
  assert.equal(
    checkRule8GenericSettingsPurity({
      'features/settings/SettingsScreen.ets':
        "import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';\n@Param store: OrcaBackendStore;"
    }).length,
    2,
    'Rule 8 must reject OrcaBackendStore import and usage in generic settings screens'
  )
  assert.equal(
    checkRule9SourceControlPurity({
      'features/source-control/Bad.ets':
        "import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';\nimport { DirectTransport } from '../../transport/direct-transport';",
      'features/code-host/Bad.ets': "import { foo } from '../../mobile/orca-mobile';"
    }).length,
    3,
    'Rule 9 must reject Orca/DirectTransport/orca-mobile imports in source-control and code-host'
  )
}

// Evaluate all 7 rules against the real harmony/entry/src/main/ets/ tree.
const realFiles = walkSourceFiles(ETS_ROOT, ETS_ROOT)
assert.equal(
  existsSync(path.join(ETS_ROOT, 'state/AppStore.ets')),
  false,
  'state/AppStore.ets must not exist on disk'
)

const allViolations = [
  ...checkRule1ShellZeroConcreteBackend(realFiles),
  ...checkRule2ZeroSentinelStrings(realFiles),
  ...checkRule3SingleHuksVault(realFiles),
  ...checkRule4TerminalSingleTrack(realFiles),
  ...checkRule5PureUiLayer(realFiles),
  ...checkRule6NoAppStoreResurrection(realFiles),
  ...checkRule7BackendIsolation(realFiles),
  ...checkRule8GenericSettingsPurity(realFiles),
  ...checkRule9SourceControlPurity(realFiles)
]

assert.deepEqual(
  allViolations,
  [],
  `Architecture boundary violations detected:\n${allViolations.join('\n')}`
)

console.log(
  `Architecture boundary gate passed (9 rules, Prove-It-Fails self-tests, ${Object.keys(realFiles).length} files checked)`
)
