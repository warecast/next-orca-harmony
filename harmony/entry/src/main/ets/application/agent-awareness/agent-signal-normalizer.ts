import type {
  Osc7501StatusEvent,
  OscNotificationEvent,
  OscTitleEvent
} from '../../backends/core/terminal-osc-parse'
import { osc7501StateToAttention } from '../../backends/core/terminal-osc-parse'
import {
  type AgentAttentionState,
  type AgentSignalSource,
  type NeedYouKind,
  signalSourcePriority
} from './agent-awareness-types'
export {
  countAgentAttention,
  fromUnifiedInboxItem,
  sortAgentSnapshots
} from './agent-snapshot-projection'

const SPINNER_CHAR_RE =
  /^[\u2800-\u28ff\u25dc-\u25e1\u25d0-\u25d3\u25f4-\u25f7\u2733\u2736\u273b\u273d\u2722-\u2728*+•·]+/
const PERMISSION_RE =
  /\b(allow|approve|permission|authorize|confirm|trust\s+this|yes\s*\/\s*no)\b|授权|允许|确认|审批/i
const QUESTION_RE =
  /\b(question|choose|select\s+an?\s+option|which\s+option|pick\s+one)\b|请选择|回答|提问|\?\s*$/i
const AUTH_RE =
  /\b(sign\s*in|log\s*in|authenticate|oauth|api\s*key|token\s+expired|re-auth)\b|登录|鉴权|认证|令牌过期/i
const INPUT_RE =
  /\b(waiting\s+for\s+(?:your\s+)?input|needs?\s+(?:your\s+)?input|follow[\s-]?up|type\s+your)\b|补充|等待输入|需要输入/i
const ERROR_RE =
  /\b(failed|fatal|crash(?:ed)?|exception|error:|rate\s*limit)\b|失败|出错|错误|异常/i
const DONE_RE =
  /\b(completed|finished|task\s+done|ready\s+for\s+review|all\s+tests?\s+passed)\b|已完成|完成|结束/i

const KNOWN_AGENT_DETECTORS: readonly [RegExp, string][] = [
  [/claude/i, 'claude'],
  [/codex/i, 'codex'],
  [/opencode/i, 'opencode'],
  [/antigravity|\bagy\b/i, 'antigravity'],
  [/gemini/i, 'gemini'],
  [/cursor/i, 'cursor'],
  [/aider/i, 'aider'],
  [/goose/i, 'goose'],
  [/cline/i, 'cline'],
  [/copilot/i, 'copilot'],
  [/kimi/i, 'kimi'],
  [/qwen/i, 'qwen']
]

export function detectAgentTypeFromText(text: string): string {
  const sample = text.trim()
  if (sample.length === 0) {
    return ''
  }
  for (let i = 0; i < KNOWN_AGENT_DETECTORS.length; i++) {
    if (KNOWN_AGENT_DETECTORS[i][0].test(sample)) {
      return KNOWN_AGENT_DETECTORS[i][1]
    }
  }
  return ''
}

const NEED_YOU_KIND_PATTERNS: readonly [RegExp, NeedYouKind][] = [
  [AUTH_RE, 'auth'],
  [PERMISSION_RE, 'permission'],
  [QUESTION_RE, 'question'],
  [INPUT_RE, 'input'],
  [ERROR_RE, 'error']
]

const NEED_YOU_ALIAS_MAP: Readonly<Record<string, NeedYouKind>> = {
  permission: 'permission',
  approval: 'permission',
  approve: 'permission',
  question: 'question',
  ask: 'question',
  choice: 'question',
  auth: 'auth',
  login: 'auth',
  oauth: 'auth',
  input: 'input',
  needs_input: 'input',
  'needs-input': 'input',
  followup: 'input',
  error: 'error',
  failed: 'error'
}

export function classifyNeedYouKind(blockedKind: string, text: string = ''): NeedYouKind {
  const mapped = NEED_YOU_ALIAS_MAP[blockedKind.trim().toLowerCase()]
  if (mapped) {
    return mapped
  }
  for (let i = 0; i < NEED_YOU_KIND_PATTERNS.length; i++) {
    if (NEED_YOU_KIND_PATTERNS[i][0].test(text)) {
      return NEED_YOU_KIND_PATTERNS[i][1]
    }
  }
  return 'general'
}

export type NormalizedTerminalSignal = {
  state: AgentAttentionState
  needYouKind: NeedYouKind | null
  agentType: string
  title: string
  message: string
  source: AgentSignalSource
  observedAt: number
}

function classifyAttentionText(
  text: string,
  hasSpinner: boolean,
  isNotification: boolean,
  hasAgent: boolean
): { state: AgentAttentionState; needYouKind: NeedYouKind | null } {
  if (AUTH_RE.test(text)) {
    return { state: 'needs_you', needYouKind: 'auth' }
  }
  if (PERMISSION_RE.test(text)) {
    return { state: 'needs_you', needYouKind: 'permission' }
  }
  if (!isNotification) {
    if (QUESTION_RE.test(text) && hasAgent) {
      return { state: 'needs_you', needYouKind: 'question' }
    }
    if (INPUT_RE.test(text)) {
      return { state: 'needs_you', needYouKind: 'input' }
    }
    if (hasSpinner) {
      return { state: 'working', needYouKind: null }
    }
  }
  if (ERROR_RE.test(text)) {
    return { state: 'error', needYouKind: 'error' }
  }
  if (DONE_RE.test(text)) {
    return { state: 'done', needYouKind: null }
  }
  if (isNotification) {
    if (QUESTION_RE.test(text)) {
      return { state: 'needs_you', needYouKind: 'question' }
    }
    if (INPUT_RE.test(text)) {
      return { state: 'needs_you', needYouKind: 'input' }
    }
    return { state: 'needs_you', needYouKind: 'general' }
  }
  return { state: 'idle', needYouKind: null }
}

export function normalizeOsc7501Signal(ev: Osc7501StatusEvent): NormalizedTerminalSignal {
  const state = osc7501StateToAttention(ev.state)
  const combined = `${ev.kind} ${ev.title} ${ev.msg}`.trim()
  const needYouKind: NeedYouKind | null =
    state === 'needs_you'
      ? classifyNeedYouKind(ev.kind, combined)
      : state === 'error'
        ? 'error'
        : null
  return {
    state,
    needYouKind,
    agentType: ev.app || detectAgentTypeFromText(ev.title),
    title: ev.title,
    message: ev.msg,
    source: 'osc7501',
    observedAt: ev.observedAt
  }
}

export function classifyOscTitleSignal(ev: OscTitleEvent): NormalizedTerminalSignal | null {
  const raw = ev.title.trim()
  if (raw.length === 0) {
    return null
  }
  const hasSpinner = SPINNER_CHAR_RE.test(raw)
  const cleaned = raw.replace(SPINNER_CHAR_RE, '').trim()
  const agentType = detectAgentTypeFromText(cleaned)
  if (!agentType && !hasSpinner) {
    return null
  }
  const res = classifyAttentionText(cleaned, hasSpinner, false, agentType.length > 0)
  return {
    state: res.state,
    needYouKind: res.needYouKind,
    agentType,
    title: cleaned,
    message: '',
    source: 'osc_title',
    observedAt: ev.observedAt
  }
}

export function classifyOscNotificationSignal(
  ev: OscNotificationEvent
): NormalizedTerminalSignal | null {
  const title = ev.title.trim()
  const body = ev.body.trim()
  const combined = `${title} ${body}`.trim()
  if (combined.length === 0) {
    return null
  }
  const res = classifyAttentionText(combined, false, true, false)
  return {
    state: res.state,
    needYouKind: res.needYouKind,
    agentType: detectAgentTypeFromText(combined),
    title,
    message: body,
    source: 'osc_notification',
    observedAt: ev.observedAt
  }
}

/**
 * Higher-priority signal sources always win unless the higher signal is strictly older
 * by more than `staleWindowMs` (so a fresh OSC 7501 event can override a stale heuristic,
 * while a weak title update never clobbers an active structured approval).
 */
export function mergeAgentSignal(
  current: NormalizedTerminalSignal | null,
  incoming: NormalizedTerminalSignal,
  staleWindowMs: number = 60_000
): NormalizedTerminalSignal {
  if (!current) {
    return incoming
  }
  const curPrio = signalSourcePriority(current.source)
  const incPrio = signalSourcePriority(incoming.source)
  if (incPrio >= curPrio) {
    return {
      state: incoming.state,
      needYouKind: incoming.needYouKind,
      agentType: incoming.agentType || current.agentType,
      title: incoming.title || current.title,
      message: incoming.message || current.message,
      source: incoming.source,
      observedAt: Math.max(current.observedAt, incoming.observedAt)
    }
  }
  if (incoming.observedAt > current.observedAt + staleWindowMs) {
    return {
      state: incoming.state,
      needYouKind: incoming.needYouKind,
      agentType: incoming.agentType || current.agentType,
      title: incoming.title || current.title,
      message: incoming.message || current.message,
      source: incoming.source,
      observedAt: incoming.observedAt
    }
  }
  return {
    state: current.state,
    needYouKind: current.needYouKind,
    agentType: current.agentType || incoming.agentType,
    title: current.title || incoming.title,
    message: current.message || incoming.message,
    source: current.source,
    observedAt: current.observedAt
  }
}
