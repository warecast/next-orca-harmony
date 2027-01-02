export const CURRENT_STORAGE_SCHEMA_VERSION: number = 1

export type MigrationContext = {
  fromVersionCode: number
  toVersionCode: number
  fromSchemaVersion: number
  toSchemaVersion: number
  currentVersionName: string
}

export type VersionMigrationStep = {
  targetSchemaVersion: number
  name: string
  migrate: (ctx: MigrationContext) => void
}

export type VersionMigrationState = {
  lastInstalledVersionCode: number
  storageSchemaVersion: number
  lastSeenWhatsNewVersion: string
}

export type VersionMigrationResult = {
  nextState: VersionMigrationState
  isFreshInstall: boolean
  isUpgrade: boolean
  hasUnseenWhatsNew: boolean
  executedSteps: string[]
  failedSteps: string[]
}

function sanitizePositiveInt(value: number | undefined | null): number {
  if (typeof value !== 'number' || !Number.isFinite(value) || value <= 0) {
    return 0
  }
  return Math.floor(value)
}

function sanitizeNonNegativeInt(value: number | undefined | null): number {
  if (typeof value !== 'number' || !Number.isFinite(value) || value < 0) {
    return 0
  }
  return Math.floor(value)
}

function sanitizeVersionName(value: string | undefined | null): string {
  if (typeof value !== 'string') {
    return ''
  }
  return value.trim()
}

function sanitizeState(raw: VersionMigrationState | undefined | null): VersionMigrationState {
  if (!raw || typeof raw !== 'object') {
    return {
      lastInstalledVersionCode: 0,
      storageSchemaVersion: 0,
      lastSeenWhatsNewVersion: ''
    }
  }
  return {
    lastInstalledVersionCode: sanitizePositiveInt(raw.lastInstalledVersionCode),
    storageSchemaVersion: sanitizeNonNegativeInt(raw.storageSchemaVersion),
    lastSeenWhatsNewVersion: sanitizeVersionName(raw.lastSeenWhatsNewVersion)
  }
}

function sortValidSteps(
  steps: readonly VersionMigrationStep[] | undefined | null
): VersionMigrationStep[] {
  if (!Array.isArray(steps)) {
    return []
  }
  const valid: VersionMigrationStep[] = []
  for (let i = 0; i < steps.length; i++) {
    const step = steps[i]
    if (
      step &&
      typeof step === 'object' &&
      typeof step.targetSchemaVersion === 'number' &&
      Number.isFinite(step.targetSchemaVersion) &&
      step.targetSchemaVersion > 0 &&
      typeof step.name === 'string' &&
      typeof step.migrate === 'function'
    ) {
      valid.push(step)
    }
  }
  valid.sort(
    (a: VersionMigrationStep, b: VersionMigrationStep) =>
      a.targetSchemaVersion - b.targetSchemaVersion
  )
  return valid
}

export function runVersionMigrations(
  state: VersionMigrationState | undefined | null,
  currentVersionCode: number,
  currentVersionName: string,
  steps: readonly VersionMigrationStep[] = []
): VersionMigrationResult {
  const prev = sanitizeState(state)
  const safeCurrentCode = sanitizePositiveInt(currentVersionCode)
  const safeCurrentName = sanitizeVersionName(currentVersionName)
  const orderedSteps = sortValidSteps(steps)

  let maxStepSchema = CURRENT_STORAGE_SCHEMA_VERSION
  for (let i = 0; i < orderedSteps.length; i++) {
    const target = Math.floor(orderedSteps[i].targetSchemaVersion)
    if (target > maxStepSchema) {
      maxStepSchema = target
    }
  }

  // Fresh installs establish the baseline without triggering migrations or a spurious What's New badge.
  if (prev.lastInstalledVersionCode === 0 && prev.storageSchemaVersion === 0) {
    return {
      nextState: {
        lastInstalledVersionCode: safeCurrentCode,
        storageSchemaVersion: maxStepSchema,
        lastSeenWhatsNewVersion: safeCurrentName
      },
      isFreshInstall: true,
      isUpgrade: false,
      hasUnseenWhatsNew: false,
      executedSteps: [],
      failedSteps: []
    }
  }

  // Never run migrations backwards on version downgrades.
  const isDowngrade =
    prev.lastInstalledVersionCode > 0 &&
    safeCurrentCode > 0 &&
    safeCurrentCode < prev.lastInstalledVersionCode
  if (isDowngrade) {
    return {
      nextState: {
        lastInstalledVersionCode: prev.lastInstalledVersionCode,
        storageSchemaVersion: prev.storageSchemaVersion,
        lastSeenWhatsNewVersion: prev.lastSeenWhatsNewVersion
      },
      isFreshInstall: false,
      isUpgrade: false,
      hasUnseenWhatsNew: false,
      executedSteps: [],
      failedSteps: []
    }
  }

  const versionIncreased =
    prev.lastInstalledVersionCode > 0 && safeCurrentCode > prev.lastInstalledVersionCode
  const executedSteps: string[] = []
  const failedSteps: string[] = []
  let currentSchema = prev.storageSchemaVersion

  for (let i = 0; i < orderedSteps.length; i++) {
    const step = orderedSteps[i]
    const targetSchema = Math.floor(step.targetSchemaVersion)
    if (targetSchema <= currentSchema) {
      continue
    }
    const ctx: MigrationContext = {
      fromVersionCode: prev.lastInstalledVersionCode,
      toVersionCode: safeCurrentCode,
      fromSchemaVersion: currentSchema,
      toSchemaVersion: targetSchema,
      currentVersionName: safeCurrentName
    }
    try {
      step.migrate(ctx)
      executedSteps.push(step.name)
      currentSchema = targetSchema
    } catch {
      // Stop on the first failing step so schema state remains contiguous and retryable.
      failedSteps.push(step.name)
      break
    }
  }

  if (failedSteps.length === 0 && currentSchema < maxStepSchema) {
    currentSchema = maxStepSchema
  }

  const schemaAdvanced = currentSchema > prev.storageSchemaVersion
  const isUpgrade = versionIncreased || schemaAdvanced
  const nextVersionCode =
    safeCurrentCode > prev.lastInstalledVersionCode
      ? safeCurrentCode
      : prev.lastInstalledVersionCode

  // Recover partial corruption where schema existed without any recorded version or What's New baseline.
  const recoveredMissingBaseline =
    prev.lastInstalledVersionCode === 0 && prev.lastSeenWhatsNewVersion.length === 0
  const nextSeenWhatsNew = recoveredMissingBaseline ? safeCurrentName : prev.lastSeenWhatsNewVersion
  const hasUnseenWhatsNew =
    safeCurrentName.length > 0 &&
    nextSeenWhatsNew !== safeCurrentName &&
    (isUpgrade || prev.lastSeenWhatsNewVersion.length > 0)

  return {
    nextState: {
      lastInstalledVersionCode: nextVersionCode,
      storageSchemaVersion: currentSchema,
      lastSeenWhatsNewVersion: nextSeenWhatsNew
    },
    isFreshInstall: false,
    isUpgrade: isUpgrade,
    hasUnseenWhatsNew: hasUnseenWhatsNew,
    executedSteps: executedSteps,
    failedSteps: failedSteps
  }
}
