export type SessionModelOptionLike = {
  id: string
  label: string
  efforts?: string[]
  effortsKnown?: boolean
  defaultEffort?: string
}

export type SessionModelOptionPatch = {
  label: string
  efforts?: string[]
  effortsKnown?: boolean
  defaultEffort?: string
}

export function effortRank(value: string): number {
  switch (value.toLowerCase()) {
    case 'none':
    case 'off':
      return 0
    case 'minimal':
      return 1
    case 'low':
      return 2
    case 'medium':
      return 3
    case 'high':
      return 4
    case 'xhigh':
      return 5
    case 'max':
      return 6
    case 'ultra':
      return 7
    default:
      return -1
  }
}

function isDefaultEffort(value: string): boolean {
  return value.toLowerCase() === 'default'
}

export function orderEffortLevelStrings(levels: readonly string[]): string[] {
  const unique: string[] = []
  const seen: Set<string> = new Set<string>()
  for (let i = 0; i < levels.length; i++) {
    const trimmed = levels[i].trim()
    if (!trimmed) {
      continue
    }
    const key = trimmed.toLowerCase()
    if (!seen.has(key)) {
      seen.add(key)
      unique.push(trimmed)
    }
  }

  const nonDefault: string[] = []
  const defaults: string[] = []
  for (let i = 0; i < unique.length; i++) {
    if (isDefaultEffort(unique[i])) {
      defaults.push(unique[i])
    } else {
      nonDefault.push(unique[i])
    }
  }

  const ranked: string[] = []
  for (let i = 0; i < nonDefault.length; i++) {
    if (effortRank(nonDefault[i]) >= 0) {
      ranked.push(nonDefault[i])
    }
  }
  ranked.sort((a: string, b: string) => effortRank(a) - effortRank(b))

  const ordered: string[] = []
  let nextRanked = 0
  for (let i = 0; i < nonDefault.length; i++) {
    if (effortRank(nonDefault[i]) >= 0) {
      ordered.push(ranked[nextRanked])
      nextRanked++
    } else {
      ordered.push(nonDefault[i])
    }
  }
  for (let i = 0; i < defaults.length; i++) {
    ordered.push(defaults[i])
  }
  return ordered
}

export function mergeEffortLists(
  primary: readonly string[],
  chat: readonly string[],
  reasoning: readonly string[]
): string[] {
  const collected: string[] = []
  for (let i = 0; i < primary.length; i++) {
    collected.push(primary[i])
  }
  for (let i = 0; i < chat.length; i++) {
    collected.push(chat[i])
  }
  for (let i = 0; i < reasoning.length; i++) {
    collected.push(reasoning[i])
  }
  return orderEffortLevelStrings(collected)
}

export function fillsLiveModelsFromCatalog(agentId: string): boolean {
  const normalized = agentId.trim().toLowerCase()
  return (
    normalized === 'opencode' ||
    normalized === 'opencode2' ||
    normalized === 'omp' ||
    normalized === 'kilo' ||
    normalized === 'dsh' ||
    normalized === 'cursor'
  )
}

export function needsCatalogEnrichment(
  agentId: string,
  models: readonly SessionModelOptionLike[],
  modelsKnown: boolean,
  listedModelCount: number
): boolean {
  if (models.length <= 1 || !modelsKnown || listedModelCount === 0) {
    return true
  }
  for (let i = 0; i < models.length; i++) {
    if (models[i].effortsKnown === false) {
      return true
    }
  }
  if (fillsLiveModelsFromCatalog(agentId)) {
    for (let i = 0; i < models.length; i++) {
      const ef = models[i].efforts
      if (!ef || ef.length === 0) {
        return true
      }
    }
  }
  return false
}

export function scoreCatalogRichness(models: readonly SessionModelOptionLike[]): number {
  let withEfforts = 0
  for (let i = 0; i < models.length; i++) {
    const ef = models[i].efforts
    if (ef && ef.length > 0) {
      withEfforts++
    }
  }
  return withEfforts * 1000 + models.length
}

export function mergeCatalogIntoSessionModels<T extends SessionModelOptionLike>(
  sessionModels: readonly T[],
  catalogModels: readonly T[],
  cloneWith: (base: T, patch: SessionModelOptionPatch) => T
): T[] {
  if (catalogModels.length === 0) {
    return sessionModels.slice()
  }
  const merged: T[] = []
  const seenIds: Set<string> = new Set<string>()

  if (sessionModels.length <= 1) {
    const liveById: Map<string, T> = new Map<string, T>()
    for (let i = 0; i < sessionModels.length; i++) {
      liveById.set(sessionModels[i].id, sessionModels[i])
    }
    for (let i = 0; i < catalogModels.length; i++) {
      const cat = catalogModels[i]
      if (seenIds.has(cat.id)) {
        continue
      }
      seenIds.add(cat.id)
      const live = liveById.get(cat.id)
      if (
        live &&
        live.effortsKnown !== false &&
        live.efforts &&
        live.efforts.length > 0 &&
        (cat.effortsKnown === false || !cat.efforts || cat.efforts.length === 0)
      ) {
        merged.push(
          cloneWith(cat, {
            label: cat.label || live.label,
            efforts: live.efforts.slice(),
            effortsKnown: true,
            defaultEffort: cat.defaultEffort || live.defaultEffort
          })
        )
      } else {
        merged.push(cat)
      }
    }
    for (let i = 0; i < sessionModels.length; i++) {
      const live = sessionModels[i]
      if (!seenIds.has(live.id)) {
        seenIds.add(live.id)
        merged.push(live)
      }
    }
    return merged
  }

  const catalogById: Map<string, T> = new Map<string, T>()
  for (let i = 0; i < catalogModels.length; i++) {
    const cat = catalogModels[i]
    if (!catalogById.has(cat.id)) {
      catalogById.set(cat.id, cat)
    }
  }

  for (let i = 0; i < sessionModels.length; i++) {
    const row = sessionModels[i]
    if (seenIds.has(row.id)) {
      continue
    }
    seenIds.add(row.id)
    const cat = catalogById.get(row.id)
    const rowHasEfforts = row.efforts !== undefined && row.efforts.length > 0
    if (cat && cat.effortsKnown !== false && (row.effortsKnown === false || !rowHasEfforts)) {
      merged.push(
        cloneWith(row, {
          label: row.label || cat.label,
          efforts: cat.efforts ? cat.efforts.slice() : [],
          effortsKnown: true,
          defaultEffort: row.defaultEffort || cat.defaultEffort
        })
      )
    } else {
      merged.push(row)
    }
  }

  for (let i = 0; i < catalogModels.length; i++) {
    const cat = catalogModels[i]
    if (!seenIds.has(cat.id)) {
      seenIds.add(cat.id)
      merged.push(cat)
    }
  }
  return merged
}

export function resolveActiveModelEfforts(
  models: readonly SessionModelOptionLike[],
  currentModel: string
): string[] {
  for (let i = 0; i < models.length; i++) {
    if (models[i].id === currentModel) {
      const ef = models[i].efforts
      return ef && ef.length > 0 ? ef.slice() : []
    }
  }
  return []
}
