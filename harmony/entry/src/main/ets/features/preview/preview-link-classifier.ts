import { extractPreviewExtension } from './preview-format-maps'

export type OpenLinkKind =
  | 'http'
  | 'orca'
  | 'bot-item'
  | 'bot-chat'
  | 'bot'
  | 'conversation'
  | 'worktree'
  | 'anchor'
  | 'external-scheme'
  | 'local-file'
  | 'unknown'

export type OpenLinkClassification = {
  kind: OpenLinkKind
  normalizedUrl: string
  targetId: string
  secondaryId: string
}

export type ParsedOrcaBotDeepLink = {
  botIdOrHandle: string
  conversation: string
  botItemNumber: number
}

function unwrapAngleBrackets(raw: string): string {
  const trimmed = (raw || '').trim()
  if (trimmed.startsWith('<') && trimmed.endsWith('>') && trimmed.length > 2) {
    return trimmed.slice(1, -1).trim()
  }
  return trimmed
}

function safeDecodeUriSegment(raw: string): string {
  if (!raw.includes('%')) {
    return raw
  }
  try {
    return decodeURIComponent(raw)
  } catch {
    return raw
  }
}

function stripSchemePayload(unwrapped: string, prefixLen: number): string {
  let payload = unwrapped.slice(prefixLen)
  if (payload.startsWith('//')) {
    payload = payload.slice(2)
  }
  const cutIdx = payload.search(/[?#]/)
  if (cutIdx !== -1) {
    payload = payload.slice(0, cutIdx)
  }
  return safeDecodeUriSegment(payload.replace(/^\/+|\/+$/g, '').trim())
}

export function parseOrcaBotDeepLink(rawUrl: string): ParsedOrcaBotDeepLink | null {
  const unwrapped = unwrapAngleBrackets(rawUrl)
  if (!unwrapped || !unwrapped.toLowerCase().startsWith('orca://')) {
    return null
  }
  const rest = unwrapped.slice('orca://'.length)
  const hashIdx = rest.indexOf('#')
  const withoutHash = hashIdx !== -1 ? rest.slice(0, hashIdx) : rest
  const queryIdx = withoutHash.indexOf('?')
  const pathPart = queryIdx !== -1 ? withoutHash.slice(0, queryIdx) : withoutHash
  const queryPart = queryIdx !== -1 ? withoutHash.slice(queryIdx + 1) : ''
  const segments = pathPart.split('/').filter((s: string) => s.length > 0)
  if (segments.length < 2 || segments[0].toLowerCase() !== 'bot') {
    return null
  }
  const botIdOrHandle = safeDecodeUriSegment(segments[1]).trim()
  if (!botIdOrHandle) {
    return null
  }
  let conversation = ''
  let botItemNumber = 0
  if (queryPart) {
    const pairs = queryPart.split('&')
    for (let i = 0; i < pairs.length; i++) {
      const eq = pairs[i].indexOf('=')
      if (eq <= 0) {
        continue
      }
      const key = safeDecodeUriSegment(pairs[i].slice(0, eq)).trim().toLowerCase()
      const val = safeDecodeUriSegment(pairs[i].slice(eq + 1)).trim()
      if (key === 'conversation' || key === 'chat' || key === 'chatid' || key === 'session') {
        conversation = val
      } else if (key === 'botitem' || key === 'item') {
        const parsed = Number(val)
        if (Number.isInteger(parsed) && parsed > 0) {
          botItemNumber = parsed
        }
      }
    }
  }
  return { botIdOrHandle, conversation, botItemNumber }
}

export function normalizeWorktreeSelector(raw: string): string {
  const trimmed = (raw || '').trim()
  if (!trimmed || trimmed === 'global-floating-terminal') {
    return ''
  }
  const lower = trimmed.toLowerCase()
  if (lower.startsWith('bot:') || lower.startsWith('id:bot:')) {
    return ''
  }
  if (lower.startsWith('id:folder:')) {
    const rest = trimmed.slice(3)
    return rest.length > 'folder:'.length ? rest : ''
  }
  if (trimmed.startsWith('folder:')) {
    return trimmed.length > 'folder:'.length ? trimmed : ''
  }
  if (trimmed.startsWith('id:')) {
    return trimmed.length > 3 ? trimmed : ''
  }
  return `id:${trimmed}`
}

export function stripWorktreeSelectorPrefix(selector: string): string {
  const trimmed = (selector || '').trim()
  if (trimmed.startsWith('id:')) {
    return trimmed.slice(3)
  }
  return trimmed
}

export function stripFileSchemeAndLocation(raw: string): string {
  let value = unwrapAngleBrackets(raw)
  if (!value) {
    return ''
  }
  const lower = value.toLowerCase()
  if (lower.startsWith('file://localhost/')) {
    value = safeDecodeUriSegment(value.slice('file://localhost'.length))
  } else if (lower.startsWith('file://')) {
    value = safeDecodeUriSegment(value.slice('file://'.length))
  } else if (/^sandbox:(?:\/\/)?(?=\/(?!\/))/i.test(value)) {
    value = safeDecodeUriSegment(value.replace(/^sandbox:(?:\/\/)?/i, ''))
  } else if (value.includes('%')) {
    value = safeDecodeUriSegment(value)
  }
  if (/^\/[a-zA-Z]:[\\/]/.test(value)) {
    value = value.slice(1)
  }
  const hashIdx = value.indexOf('#')
  if (hashIdx !== -1) {
    value = value.slice(0, hashIdx)
  }
  const queryIdx = value.indexOf('?')
  if (queryIdx !== -1) {
    value = value.slice(0, queryIdx)
  }
  value = value.replace(/:\d+(?::\d+)?$/, '')
  return value.trim()
}

export function classifyOpenLinkUrl(raw: string): OpenLinkClassification {
  const unwrapped = unwrapAngleBrackets(raw)
  if (!unwrapped) {
    return { kind: 'unknown', normalizedUrl: '', targetId: '', secondaryId: '' }
  }
  if (unwrapped.startsWith('#')) {
    return {
      kind: 'anchor',
      normalizedUrl: unwrapped,
      targetId: unwrapped.slice(1),
      secondaryId: ''
    }
  }
  const lower = unwrapped.toLowerCase()
  if (lower.startsWith('http://') || lower.startsWith('https://')) {
    return { kind: 'http', normalizedUrl: unwrapped, targetId: '', secondaryId: '' }
  }
  if (lower.startsWith('orca://')) {
    return { kind: 'orca', normalizedUrl: unwrapped, targetId: '', secondaryId: '' }
  }
  const itemMatch = /^item:(?:\/\/)?([1-9]\d{0,9})(?:[/?#].*)?$/i.exec(unwrapped)
  if (itemMatch) {
    return { kind: 'bot-item', normalizedUrl: unwrapped, targetId: itemMatch[1], secondaryId: '' }
  }
  if (lower.startsWith('bot-chat:')) {
    const payload = stripSchemePayload(unwrapped, 'bot-chat:'.length)
    const slashIdx = payload.indexOf('/')
    if (slashIdx > 0) {
      return {
        kind: 'bot-chat',
        normalizedUrl: unwrapped,
        targetId: payload.slice(0, slashIdx).trim(),
        secondaryId: payload.slice(slashIdx + 1).trim()
      }
    }
    return { kind: 'bot-chat', normalizedUrl: unwrapped, targetId: '', secondaryId: payload }
  }
  if (lower.startsWith('bot:')) {
    const payload = stripSchemePayload(unwrapped, 'bot:'.length)
    const atIdx = payload.indexOf('@')
    return {
      kind: 'bot',
      normalizedUrl: unwrapped,
      targetId: atIdx > 0 ? payload.slice(0, atIdx).trim() : payload,
      secondaryId: atIdx > 0 ? payload.slice(atIdx + 1).trim() : ''
    }
  }
  const sessionSchemeMatch =
    /^(conversation|session|chat|thread|dispatch|worker|agent-session):/i.exec(unwrapped)
  if (sessionSchemeMatch) {
    return {
      kind: 'conversation',
      normalizedUrl: unwrapped,
      targetId: stripSchemePayload(unwrapped, sessionSchemeMatch[0].length),
      secondaryId: sessionSchemeMatch[1].toLowerCase()
    }
  }
  if (lower.startsWith('worktree:') || lower.startsWith('folder:')) {
    const isFolder = lower.startsWith('folder:')
    const payload = stripSchemePayload(unwrapped, isFolder ? 'folder:'.length : 'worktree:'.length)
    const selector = isFolder ? `folder:${payload}` : normalizeWorktreeSelector(payload)
    return { kind: 'worktree', normalizedUrl: unwrapped, targetId: selector, secondaryId: payload }
  }
  if (
    lower.startsWith('javascript:') ||
    lower.startsWith('vbscript:') ||
    lower.startsWith('data:')
  ) {
    return { kind: 'unknown', normalizedUrl: unwrapped, targetId: '', secondaryId: '' }
  }
  if (
    lower.startsWith('file://') ||
    /^sandbox:(?:\/\/)?(?=\/(?!\/))/i.test(unwrapped) ||
    /^[a-zA-Z]:[\\/]/.test(unwrapped)
  ) {
    return { kind: 'local-file', normalizedUrl: unwrapped, targetId: '', secondaryId: '' }
  }
  if (lower.startsWith('mailto:') || lower.startsWith('tel:') || lower.startsWith('sms:')) {
    return { kind: 'external-scheme', normalizedUrl: unwrapped, targetId: '', secondaryId: '' }
  }
  if (/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(unwrapped)) {
    if (/^[^\s:/\\?#]+\.[a-zA-Z0-9_+-]+:\d+(?::\d+)?$/.test(unwrapped)) {
      return { kind: 'local-file', normalizedUrl: unwrapped, targetId: '', secondaryId: '' }
    }
    return { kind: 'unknown', normalizedUrl: unwrapped, targetId: '', secondaryId: '' }
  }
  if (
    unwrapped.startsWith('/') ||
    unwrapped.startsWith('./') ||
    unwrapped.startsWith('../') ||
    unwrapped.startsWith('~/')
  ) {
    return { kind: 'local-file', normalizedUrl: unwrapped, targetId: '', secondaryId: '' }
  }
  const cleaned = stripFileSchemeAndLocation(unwrapped)
  if (extractPreviewExtension(cleaned).length > 0 && !/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(cleaned)) {
    return { kind: 'local-file', normalizedUrl: unwrapped, targetId: '', secondaryId: '' }
  }
  return { kind: 'unknown', normalizedUrl: unwrapped, targetId: '', secondaryId: '' }
}

export function isLikelyLocalFilePathOrLink(raw: string): boolean {
  return classifyOpenLinkUrl(raw).kind === 'local-file'
}

export function formatLinkResolutionErrorMessage(rawError: string): string {
  const msg = (rawError || '').trim()
  if (!msg) {
    return ''
  }
  if (
    /\n|\bat \S+ \(|\(node:|\b[a-z][a-z0-9_]*_(error|not_found|failed|unavailable)\b/i.test(msg)
  ) {
    return ''
  }
  if (msg.length > 160) {
    return `${msg.slice(0, 157)}...`
  }
  return msg
}
