export type AgentPlateTone = 'none' | 'light' | 'dark'
export type AgentIconPolicy = 'trial' | 'keep' | 'generic'
export type AgentMarkStyle = 'accent' | 'unframed' | 'default'

export type AgentSurfaceRgbColor = {
  alpha: number
  red: number
  green: number
  blue: number
}

export type NotificationAgentSurface = {
  tone: 'light' | 'dark'
  bgHex: string
  borderHex: string
  bg: AgentSurfaceRgbColor
  border: AgentSurfaceRgbColor
}

export type NotificationAvatarKeyInput = {
  kind: 'bot' | 'agent'
  mascot?: string
  avatarColor?: string
  avatarUri?: string
  agentType?: string
}

export const AGENT_LIGHT_PLATE_HEX = '#F3F4F6'
export const AGENT_LIGHT_BORDER_HEX = '#E5E7EB'
export const AGENT_DARK_PLATE_HEX = '#0E142A'
export const AGENT_DARK_BORDER_HEX = '#27314F'

const AGENT_LIGHT_PLATE_RGB: AgentSurfaceRgbColor = { alpha: 255, red: 243, green: 244, blue: 246 }
const AGENT_LIGHT_BORDER_RGB: AgentSurfaceRgbColor = { alpha: 255, red: 229, green: 231, blue: 235 }
const AGENT_DARK_PLATE_RGB: AgentSurfaceRgbColor = { alpha: 255, red: 14, green: 20, blue: 42 }
const AGENT_DARK_BORDER_RGB: AgentSurfaceRgbColor = { alpha: 255, red: 39, green: 49, blue: 79 }

const AGENT_SPELLING_ALIASES: Record<string, string> = {
  agy: 'antigravity',
  'opencode-2': 'opencode2'
}

const toSet = (csv: string): ReadonlySet<string> => new Set<string>(csv.split(','))

const TRIAL_AGENT_KEYS: ReadonlySet<string> = toSet(
  'amp,antigravity,claude,claude-agent-teams,claude-code,claudecode,cline,codebuddy,codex,codex-cli,command-code,copilot,cursor,cursor-agent,deepseek,devin,gemini,gemini-cli,github-copilot,goose,grok,hermes,kilo,kimi,kiro,minimax,muse,openai,openclaw,opencode,opencode-cli,opencode-go,opencode2,pi,qoder,qoder-cn,trae,windsurf,zcode'
)

const KEEP_AGENT_KEYS: ReadonlySet<string> = toSet(
  'ante,aug,autohand,codebuff,continue,crush,droid,dsb,dsh,freebuff,jcode,mimo-code,mistral-vibe,openclaude,prime-agent,qwen-code,reasonix,rovo'
)

const MONO_TINTABLE_ON_PRIMARY_KEYS: ReadonlySet<string> = toSet(
  'amp,antigravity,claude,claude-agent-teams,claude-code,claudecode,cline,codebuddy,codex,codex-cli,command-code,copilot,github-copilot,cursor,cursor-agent,deepseek,devin,gemini,gemini-cli,goose,grok,kilo,kimi,kiro,minimax,muse,openai,pi,trae,windsurf,zcode'
)

const OPENCODE_AGENT_KEYS: ReadonlySet<string> = toSet(
  'opencode,opencode-cli,opencode-go,opencode2'
)

const KEEP_DARK_INK_AGENT_IDS: ReadonlySet<string> = toSet(
  'codebuff,droid,freebuff,jcode,mimo-code'
)

const KEEP_LIGHT_INK_AGENT_IDS: ReadonlySet<string> = toSet(
  'reasonix,ante,aug,autohand,continue,openclaude,prime-agent'
)

const NOTIFICATION_LIGHT_INK_AGENT_IDS: ReadonlySet<string> = toSet(
  'reasonix,ante,aug,autohand,codebuddy,continue,copilot,github-copilot,goose,grok,openclaude,prime-agent,qoder,qoder-cn'
)

const LEGACY_THEME_ADAPTIVE_NOTIFICATION_IDS: ReadonlySet<string> = toSet(
  'codex,codex-cli,openai,opencode,opencode-go,opencode-cli,opencode2,zcode,antigravity'
)

export function normalizeAgentSurfaceKey(raw: string): string {
  return raw
    .trim()
    .toLowerCase()
    .replace(/[\s_]+/g, '-')
}

function isKnownAgentKey(key: string): boolean {
  return TRIAL_AGENT_KEYS.has(key) || KEEP_AGENT_KEYS.has(key)
}

// Match resolveAgentIcon's lookup order: exact key -> explicit spelling alias -> suffix fallback.
export function resolveCanonicalAgentKey(raw: string): string {
  const normalized = normalizeAgentSurfaceKey(raw)
  if (!normalized) {
    return ''
  }
  if (isKnownAgentKey(normalized)) {
    return normalized
  }
  const aliased = AGENT_SPELLING_ALIASES[normalized]
  if (aliased && isKnownAgentKey(aliased)) {
    return aliased
  }
  const strippedDigits = normalized.replace(/\d+$/, '')
  if (isKnownAgentKey(strippedDigits)) {
    return strippedDigits
  }
  const strippedSuffix = strippedDigits.replace(/-(cli|code|agent)$/, '')
  if (isKnownAgentKey(strippedSuffix)) {
    return strippedSuffix
  }
  return normalized
}

export function resolveAgentIconPolicy(agentOrProvider: string): AgentIconPolicy {
  const key = resolveCanonicalAgentKey(agentOrProvider)
  if (!key) {
    return 'generic'
  }
  if (TRIAL_AGENT_KEYS.has(key)) {
    return 'trial'
  }
  if (KEEP_AGENT_KEYS.has(key)) {
    return 'keep'
  }
  return 'generic'
}

export function resolveAgentMarkStyle(agentOrProvider: string): AgentMarkStyle {
  return resolveAgentIconPolicy(agentOrProvider) === 'trial' ? 'unframed' : 'default'
}

export function canTintAgentCompactOnPrimary(agentOrProvider: string): boolean {
  const key = resolveCanonicalAgentKey(agentOrProvider)
  return MONO_TINTABLE_ON_PRIMARY_KEYS.has(key)
}

export function isOpenCodeAgent(agentOrProvider: string): boolean {
  const key = resolveCanonicalAgentKey(agentOrProvider)
  return OPENCODE_AGENT_KEYS.has(key)
}

export function shouldHideAgentCompactMark(
  agentOrProvider: string,
  iconSizeVp: number,
  onPrimary: boolean
): boolean {
  if (!isOpenCodeAgent(agentOrProvider)) {
    return false
  }
  return onPrimary || iconSizeVp < 16
}

export function resolveAgentCardPlateTone(
  agentOrProvider: string,
  isDark: boolean
): AgentPlateTone {
  const key = resolveCanonicalAgentKey(agentOrProvider)
  if (!key || TRIAL_AGENT_KEYS.has(key)) {
    return 'none'
  }
  if (KEEP_DARK_INK_AGENT_IDS.has(key)) {
    return isDark ? 'light' : 'none'
  }
  if (KEEP_LIGHT_INK_AGENT_IDS.has(key)) {
    return isDark ? 'none' : 'dark'
  }
  return 'none'
}

export function resolveAgentCardPlateBg(agentOrProvider: string, isDark: boolean): string {
  const tone = resolveAgentCardPlateTone(agentOrProvider, isDark)
  if (tone === 'light') {
    return AGENT_LIGHT_PLATE_HEX
  }
  if (tone === 'dark') {
    return AGENT_DARK_PLATE_HEX
  }
  return ''
}

export function resolveNotificationAgentSurface(
  agentOrProvider: string,
  hasAgentIcon: boolean,
  isDark: boolean
): NotificationAgentSurface {
  const key = resolveCanonicalAgentKey(agentOrProvider)
  const useDarkSurface =
    hasAgentIcon &&
    (NOTIFICATION_LIGHT_INK_AGENT_IDS.has(key) ||
      (isDark && LEGACY_THEME_ADAPTIVE_NOTIFICATION_IDS.has(key)))
  if (useDarkSurface) {
    return {
      tone: 'dark',
      bgHex: AGENT_DARK_PLATE_HEX,
      borderHex: AGENT_DARK_BORDER_HEX,
      bg: AGENT_DARK_PLATE_RGB,
      border: AGENT_DARK_BORDER_RGB
    }
  }
  return {
    tone: 'light',
    bgHex: AGENT_LIGHT_PLATE_HEX,
    borderHex: AGENT_LIGHT_BORDER_HEX,
    bg: AGENT_LIGHT_PLATE_RGB,
    border: AGENT_LIGHT_BORDER_RGB
  }
}

export function normalizeNotificationMascotKey(raw?: string): string {
  const trimmed = (raw ?? '').trim()
  if (!trimmed) {
    return ''
  }
  const withoutPrefix = trimmed.toLowerCase().startsWith('mascot:')
    ? trimmed.slice('mascot:'.length).trim()
    : trimmed
  return withoutPrefix.toUpperCase()
}

export function buildNotificationAvatarCacheKey(
  meta: NotificationAvatarKeyInput,
  isDark: boolean
): string {
  if (meta.kind === 'bot') {
    const uri = (meta.avatarUri ?? '').trim()
    if (uri.length > 0) {
      return `bot:uri:${uri}`
    }
    const mascot = normalizeNotificationMascotKey(meta.mascot)
    const color = (meta.avatarColor ?? '').trim().toLowerCase()
    return `bot:mascot:${mascot || 'default'}:${color || 'default'}`
  }
  const agent = normalizeAgentSurfaceKey(meta.agentType ?? '')
  return `agent:${agent || 'default'}:${isDark ? 'dark' : 'light'}`
}
