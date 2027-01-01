export type ComposerToolbarActionId = 'add' | 'terminal_link' | 'model' | 'effort' | 'voice'

export type ComposerToolbarZone = 'text_left' | 'beside_send' | 'hidden'

export type ComposerToolbarConfig = {
  textLeft: ComposerToolbarActionId[]
  besideSend: ComposerToolbarActionId[]
  hidden: ComposerToolbarActionId[]
}

export type ComposerToolbarHostMap = {
  defaultConfig: ComposerToolbarConfig
  byHost: Record<string, ComposerToolbarConfig>
}

export type ComposerActionCapabilities = {
  canAdd: boolean
  canTerminalLink: boolean
  canModel: boolean
  canEffort: boolean
  canVoice: boolean
}

export type ResolvedComposerToolbar = {
  textLeft: ComposerToolbarActionId[]
  besideSend: ComposerToolbarActionId[]
}

export const ALL_COMPOSER_TOOLBAR_ACTIONS: readonly ComposerToolbarActionId[] = [
  'add',
  'terminal_link',
  'model',
  'effort',
  'voice'
]

export const DEFAULT_COMPOSER_TOOLBAR_CONFIG: ComposerToolbarConfig = {
  textLeft: ['add', 'terminal_link', 'model', 'effort'],
  besideSend: ['voice'],
  hidden: []
}

const KNOWN_ACTIONS: ReadonlySet<string> = new Set<string>(ALL_COMPOSER_TOOLBAR_ACTIONS)

export function isComposerToolbarActionId(value: string): value is ComposerToolbarActionId {
  return KNOWN_ACTIONS.has(value)
}
export function defaultComposerToolbarConfig(): ComposerToolbarConfig {
  return {
    textLeft: DEFAULT_COMPOSER_TOOLBAR_CONFIG.textLeft.slice(),
    besideSend: DEFAULT_COMPOSER_TOOLBAR_CONFIG.besideSend.slice(),
    hidden: DEFAULT_COMPOSER_TOOLBAR_CONFIG.hidden.slice()
  }
}
export function cloneComposerToolbarConfig(config: ComposerToolbarConfig): ComposerToolbarConfig {
  return {
    textLeft: config.textLeft.slice(),
    besideSend: config.besideSend.slice(),
    hidden: config.hidden.slice()
  }
}
export function composerToolbarConfigKey(config: ComposerToolbarConfig): string {
  return `${config.textLeft.join(',')}|${config.besideSend.join(',')}|${config.hidden.join(',')}`
}
export function defaultComposerToolbarHostMap(): ComposerToolbarHostMap {
  return { defaultConfig: defaultComposerToolbarConfig(), byHost: {} }
}

function readActionList(
  raw: object | string | number | boolean | null | undefined,
  seen: Set<string>
): ComposerToolbarActionId[] {
  const out: ComposerToolbarActionId[] = []
  if (!Array.isArray(raw)) {
    return out
  }
  for (let i = 0; i < raw.length; i++) {
    const item: string | number | boolean | object | null | undefined = raw[i]
    if (typeof item === 'string' && isComposerToolbarActionId(item) && !seen.has(item)) {
      seen.add(item)
      out.push(item)
    }
  }
  return out
}

export function normalizeComposerToolbarConfig(
  raw: object | undefined | null
): ComposerToolbarConfig {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    return defaultComposerToolbarConfig()
  }
  // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: verified non-null non-array plain object above.
  const rec = raw as Record<string, object>
  const hasAny =
    Array.isArray(rec['textLeft']) ||
    Array.isArray(rec['besideSend']) ||
    Array.isArray(rec['hidden'])
  if (!hasAny) {
    return defaultComposerToolbarConfig()
  }
  const seen = new Set<string>()
  const textLeft = readActionList(rec['textLeft'], seen)
  const besideSend = readActionList(rec['besideSend'], seen)
  const hidden = readActionList(rec['hidden'], seen)
  for (let i = 0; i < ALL_COMPOSER_TOOLBAR_ACTIONS.length; i++) {
    const id = ALL_COMPOSER_TOOLBAR_ACTIONS[i]
    if (!seen.has(id)) {
      hidden.push(id)
    }
  }
  return { textLeft, besideSend, hidden }
}

export function normalizeComposerToolbarHostMap(
  raw: object | undefined | null
): ComposerToolbarHostMap {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    return defaultComposerToolbarHostMap()
  }
  // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: verified non-null non-array plain object above.
  const rec = raw as Record<string, object>
  const defaultRaw = rec['defaultConfig']
  const defaultConfig =
    defaultRaw && typeof defaultRaw === 'object' && !Array.isArray(defaultRaw)
      ? normalizeComposerToolbarConfig(defaultRaw)
      : normalizeComposerToolbarConfig(raw)
  const byHost: Record<string, ComposerToolbarConfig> = {}
  const byHostRaw = rec['byHost']
  if (byHostRaw && typeof byHostRaw === 'object' && !Array.isArray(byHostRaw)) {
    // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: verified non-null non-array plain object above.
    const hostRec = byHostRaw as Record<string, object>
    const keys = Object.keys(hostRec)
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i].trim()
      if (!k) {
        continue
      }
      const entry = hostRec[keys[i]]
      if (entry && typeof entry === 'object' && !Array.isArray(entry)) {
        byHost[k] = normalizeComposerToolbarConfig(entry)
      }
    }
  }
  return { defaultConfig, byHost }
}

export function resolveComposerToolbarForHost(
  map: ComposerToolbarHostMap,
  hostKey?: string
): ComposerToolbarConfig {
  const cleanKey = (hostKey ?? '').trim()
  if (cleanKey.length > 0 && Object.keys(map.byHost).includes(cleanKey)) {
    return map.byHost[cleanKey]
  }
  return map.defaultConfig
}

export function setComposerToolbarForHost(
  map: ComposerToolbarHostMap,
  config: ComposerToolbarConfig,
  hostKey?: string
): ComposerToolbarHostMap {
  const normalized = normalizeComposerToolbarConfig(config)
  const nextByHost: Record<string, ComposerToolbarConfig> = {}
  const keys = Object.keys(map.byHost)
  for (let i = 0; i < keys.length; i++) {
    nextByHost[keys[i]] = cloneComposerToolbarConfig(map.byHost[keys[i]])
  }
  const cleanKey = (hostKey ?? '').trim()
  if (cleanKey.length === 0) {
    return { defaultConfig: normalized, byHost: nextByHost }
  }
  nextByHost[cleanKey] = normalized
  return {
    defaultConfig: cloneComposerToolbarConfig(map.defaultConfig),
    byHost: nextByHost
  }
}

export function applyComposerToolbarToAllHosts(
  _map: ComposerToolbarHostMap,
  config: ComposerToolbarConfig
): ComposerToolbarHostMap {
  return {
    defaultConfig: normalizeComposerToolbarConfig(config),
    byHost: {}
  }
}

export function clearComposerToolbarHostOverride(
  map: ComposerToolbarHostMap,
  hostKey: string
): ComposerToolbarHostMap {
  const cleanKey = hostKey.trim()
  const nextByHost: Record<string, ComposerToolbarConfig> = {}
  const keys = Object.keys(map.byHost)
  for (let i = 0; i < keys.length; i++) {
    if (keys[i] !== cleanKey) {
      nextByHost[keys[i]] = cloneComposerToolbarConfig(map.byHost[keys[i]])
    }
  }
  return {
    defaultConfig: cloneComposerToolbarConfig(map.defaultConfig),
    byHost: nextByHost
  }
}

export function getComposerToolbarActionZone(
  config: ComposerToolbarConfig,
  id: ComposerToolbarActionId
): ComposerToolbarZone {
  if (config.textLeft.includes(id)) {
    return 'text_left'
  }
  if (config.besideSend.includes(id)) {
    return 'beside_send'
  }
  return 'hidden'
}

export function moveComposerToolbarAction(
  config: ComposerToolbarConfig,
  id: ComposerToolbarActionId,
  targetZone: ComposerToolbarZone
): ComposerToolbarConfig {
  const textLeft = config.textLeft.filter((item: ComposerToolbarActionId) => item !== id)
  const besideSend = config.besideSend.filter((item: ComposerToolbarActionId) => item !== id)
  const hidden = config.hidden.filter((item: ComposerToolbarActionId) => item !== id)
  if (targetZone === 'text_left') {
    textLeft.push(id)
  } else if (targetZone === 'beside_send') {
    besideSend.push(id)
  } else {
    hidden.push(id)
  }
  return { textLeft, besideSend, hidden }
}

export function reorderComposerToolbarAction(
  config: ComposerToolbarConfig,
  id: ComposerToolbarActionId,
  delta: -1 | 1
): ComposerToolbarConfig {
  const next = cloneComposerToolbarConfig(config)
  const lists: ComposerToolbarActionId[][] = [next.textLeft, next.besideSend, next.hidden]
  for (let l = 0; l < lists.length; l++) {
    const arr = lists[l]
    const idx = arr.indexOf(id)
    if (idx !== -1) {
      const target = idx + delta
      if (target >= 0 && target < arr.length) {
        const tmp = arr[idx]
        arr[idx] = arr[target]
        arr[target] = tmp
      }
      break
    }
  }
  return next
}

export function isComposerActionSupported(
  id: ComposerToolbarActionId,
  caps: ComposerActionCapabilities
): boolean {
  if (id === 'add') {
    return caps.canAdd
  }
  if (id === 'terminal_link') {
    return caps.canTerminalLink
  }
  if (id === 'model') {
    return caps.canModel
  }
  if (id === 'effort') {
    return caps.canEffort
  }
  return caps.canVoice
}
export function resolveVisibleComposerToolbar(
  config: ComposerToolbarConfig,
  caps: ComposerActionCapabilities,
  collapsed: boolean
): ResolvedComposerToolbar {
  const allow = (id: ComposerToolbarActionId): boolean =>
    isComposerActionSupported(id, caps) && (!collapsed || id === 'add' || id === 'voice')
  return {
    textLeft: config.textLeft.filter(allow),
    besideSend: config.besideSend.filter(allow)
  }
}
