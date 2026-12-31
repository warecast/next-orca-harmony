export type StructuredNotificationState =
  | 'approval'
  | 'needs-input'
  | 'error'
  | 'completed'
  | 'info'

export type StructuredNotificationInput = {
  rawTitle: string
  rawBody: string
  agentName?: string
  agentType?: string
  hostName?: string
  backendLabel?: string
  cwd?: string
  state: StructuredNotificationState
  blockedKind?: string
  options?: string[]
  isZh: boolean
}

export type StructuredNotificationOutput = {
  title: string
  additionalText: string
  briefText: string
  preview: string
  expandedBody: string
  isLongText: boolean
}

const KNOWN_AGENT_LABELS: Record<string, string> = {
  claude: 'Claude',
  'claude-code': 'Claude Code',
  codex: 'Codex',
  gemini: 'Gemini',
  cursor: 'Cursor',
  opencode: 'OpenCode',
  copilot: 'Copilot',
  aider: 'Aider',
  windsurf: 'Windsurf',
  kimi: 'Kimi',
  qwen: 'Qwen',
  amp: 'Amp',
  cline: 'Cline',
  goose: 'Goose',
  grok: 'Grok',
  kiro: 'Kiro'
}

const OPAQUE_TERMINAL_PATTERNS: readonly RegExp[] = [
  /^[tTpPwW]\d+(?:\s+[a-zA-Z0-9_-]{1,2})?$/,
  /^%\d+$/,
  /^(?:pane|win|window|tab|session|term|tty|pts)[-_:/\s]*\d+$/i,
  /^pty$/i,
  /^[a-zA-Z]$/,
  /^(?:bash|zsh|sh|fish|ash|dash|tcsh|ksh|pwsh|powershell|cmd(?:\.exe)?)$/i
]

function clipText(text: string, maxChars: number): string {
  if (maxChars <= 0) {
    return ''
  }
  if (text.length <= maxChars) {
    return text
  }
  return `${text.slice(0, Math.max(1, maxChars - 1)).trimEnd()}…`
}

const MULTI_WHITESPACE_RE = /\s{2,}|[\r\n\t]/

function cleanPlainLine(raw: string): string {
  const trimmed = raw.trim()
  if (trimmed.length === 0) {
    return ''
  }
  return MULTI_WHITESPACE_RE.test(trimmed) ? trimmed.replace(/\s+/g, ' ') : trimmed
}

export function isOpaqueTerminalTitle(raw: string): boolean {
  const trimmed = raw.trim()
  if (trimmed.length === 0) {
    return true
  }
  // All opaque terminal title patterns are short (<= 20 chars).
  if (trimmed.length > 24) {
    return false
  }
  const normalized = MULTI_WHITESPACE_RE.test(trimmed) ? trimmed.replace(/\s+/g, ' ') : trimmed
  for (let i = 0; i < OPAQUE_TERMINAL_PATTERNS.length; i++) {
    if (OPAQUE_TERMINAL_PATTERNS[i].test(normalized)) {
      return true
    }
  }
  return false
}

export function formatAgentDisplayName(raw: string): string {
  const trimmed = cleanPlainLine(raw)
  if (!trimmed) {
    return ''
  }
  const lower = trimmed.toLowerCase()
  const mapped = KNOWN_AGENT_LABELS[lower]
  if (mapped) {
    return mapped
  }
  if (isOpaqueTerminalTitle(trimmed)) {
    return ''
  }
  if (/^[a-z][a-z0-9_-]*$/.test(trimmed)) {
    return trimmed.charAt(0).toUpperCase() + trimmed.slice(1)
  }
  return trimmed
}

function lastPathSegment(cwd: string): string {
  const trimmed = cwd.trim().replace(/[\\/]+$/, '')
  if (!trimmed) {
    return ''
  }
  const match = trimmed.match(/([^\\/]+)$/)
  const last = match ? match[1] : ''
  return last === '…' ? '' : last
}

export function resolveReadableSessionTitle(
  rawTitle: string,
  agentType: string,
  cwd: string,
  fallback: string
): string {
  const cleaned = cleanPlainLine(rawTitle)
  if (cleaned.length > 0 && !isOpaqueTerminalTitle(cleaned)) {
    return cleaned
  }
  const dirName = lastPathSegment(cwd)
  if (dirName.length > 0 && !isOpaqueTerminalTitle(dirName)) {
    return dirName
  }
  const agentLabel = formatAgentDisplayName(agentType)
  if (agentLabel.length > 0) {
    return agentLabel
  }
  const fb = cleanPlainLine(fallback)
  return fb.length > 0 ? fb : 'PodPilot'
}

export function localizeBlockedKind(kind: string, isZh: boolean): string {
  const normalized = kind.trim().toLowerCase()
  if (!normalized) {
    return ''
  }
  if (normalized === 'permission' || normalized === 'approval' || normalized === 'approve') {
    return isZh ? '待审批' : 'Approval'
  }
  if (normalized === 'question' || normalized === 'ask') {
    return isZh ? '待回答' : 'Question'
  }
  if (normalized === 'input' || normalized === 'needs-input' || normalized === 'needs_input') {
    return isZh ? '待输入' : 'Input'
  }
  if (normalized === 'error' || normalized === 'failed') {
    return isZh ? '出错' : 'Error'
  }
  return kind.trim()
}

function stateBadgeLabel(
  state: StructuredNotificationState,
  blockedKind: string,
  isZh: boolean
): string {
  const localizedKind = localizeBlockedKind(blockedKind, isZh)
  if (localizedKind.length > 0 && (state === 'approval' || state === 'needs-input')) {
    return localizedKind
  }
  if (state === 'approval') {
    return isZh ? '待审批' : 'Approval'
  }
  if (state === 'needs-input') {
    return isZh ? '待你处理' : 'Needs you'
  }
  if (state === 'error') {
    return isZh ? '出错' : 'Error'
  }
  if (state === 'completed') {
    return isZh ? '已完成' : 'Completed'
  }
  return isZh ? '通知' : 'Update'
}

function defaultActionHint(state: StructuredNotificationState, isZh: boolean): string {
  if (state === 'approval') {
    return isZh ? '可操作：点击进入审批 / 确认或拒绝' : 'Actions: Open to approve or reject'
  }
  if (state === 'needs-input') {
    return isZh ? '可操作：直接回复或打开会话处理' : 'Actions: Reply directly or open session'
  }
  if (state === 'error') {
    return isZh ? '可操作：点击查看错误并重试' : 'Actions: Open to inspect and retry'
  }
  if (state === 'completed') {
    return isZh ? '可操作：点击查看结果' : 'Actions: Open to review results'
  }
  return ''
}

export function buildStructuredNotificationContent(
  input: StructuredNotificationInput
): StructuredNotificationOutput {
  const isZh = input.isZh
  const agentLabel =
    formatAgentDisplayName(input.agentType ?? '') ||
    (input.agentName && !isOpaqueTerminalTitle(input.agentName)
      ? cleanPlainLine(input.agentName)
      : '')
  const readableTitle = resolveReadableSessionTitle(
    input.rawTitle,
    input.agentType ?? '',
    input.cwd ?? '',
    agentLabel || input.backendLabel || 'PodPilot'
  )
  const dirName = lastPathSegment(input.cwd ?? '')
  const hostName = cleanPlainLine(input.hostName ?? '')
  const backendLabel = cleanPlainLine(input.backendLabel ?? '')

  // Header answers: WHO + WHERE (which agent/session on which device)
  let whoLabel = agentLabel || readableTitle
  if (agentLabel && readableTitle.toLowerCase() !== agentLabel.toLowerCase()) {
    whoLabel = `${agentLabel}（${readableTitle}）`
  } else if (!agentLabel && dirName && readableTitle.toLowerCase() !== dirName.toLowerCase()) {
    whoLabel = `${readableTitle}（${dirName}）`
  }
  if (!isZh && whoLabel.includes('（')) {
    whoLabel = whoLabel.replace('（', ' (').replace('）', ')')
  }
  const titleParts: string[] = [whoLabel]
  if (hostName.length > 0 && hostName.toLowerCase() !== whoLabel.toLowerCase()) {
    titleParts.push(hostName)
  }
  const title = clipText(titleParts.join(' · '), 48)

  const stateTag = stateBadgeLabel(input.state, input.blockedKind ?? '', isZh)
  const additionalParts: string[] = [stateTag]
  if (backendLabel.length > 0 && backendLabel.toLowerCase() !== stateTag.toLowerCase()) {
    additionalParts.push(backendLabel)
  }
  const additionalText = clipText(additionalParts.join(' · '), 32)

  // Preview answers: WHAT it wants to do
  const bodyClean = cleanPlainLine(input.rawBody)
  const actionSummary =
    bodyClean.length > 0
      ? bodyClean
      : isZh
        ? `${stateTag}，点击查看详情`
        : `${stateTag}. Tap to view details.`
  const preview = clipText(actionSummary, 56)

  // Expanded body answers: WHAT + OPTIONS (full context & actionable choices)
  const lines: string[] = []
  if (bodyClean.length > 0) {
    lines.push(bodyClean)
  } else {
    lines.push(actionSummary)
  }
  if (dirName.length > 0 && !title.includes(dirName)) {
    lines.push(isZh ? `目录：${dirName}` : `Folder: ${dirName}`)
  }
  const cleanOptions: string[] = []
  const rawOptions = input.options ?? []
  for (let i = 0; i < rawOptions.length; i++) {
    const opt = cleanPlainLine(rawOptions[i])
    if (opt.length > 0) {
      cleanOptions.push(opt)
    }
  }
  if (cleanOptions.length > 0) {
    const prefix = isZh ? '可选操作：' : 'Options: '
    lines.push(`${prefix}${cleanOptions.slice(0, 4).join(' / ')}`)
  } else {
    const hint = defaultActionHint(input.state, isZh)
    if (hint.length > 0) {
      lines.push(hint)
    }
  }

  return {
    title,
    additionalText,
    briefText: additionalText,
    preview,
    expandedBody: clipText(lines.join('\n'), 200),
    isLongText: true
  }
}
