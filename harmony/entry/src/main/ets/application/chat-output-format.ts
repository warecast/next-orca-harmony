// Match CSI, OSC, and 2-byte ESC terminal control sequences for plain chat tool output.
const ESC = String.fromCharCode(27)
const BEL = String.fromCharCode(7)
const ANSI_CSI_PATTERN = new RegExp(`${ESC}\\[[0-?]*[ -/]*[@-~]`, 'g')
const ANSI_OSC_PATTERN = new RegExp(`${ESC}\\][^${BEL}${ESC}]*(?:${BEL}|${ESC}\\\\)`, 'g')
const ANSI_TWO_CHAR_PATTERN = new RegExp(`${ESC}[@-Z\\\\-_]`, 'g')
const PLAN_CHECKLIST_LINE_PATTERN = /^\s*[-*]\s+\[([ xX~])\]\s+(.+)$/

export type PlanChecklistStep = {
  status: 'done' | 'running' | 'pending'
  label: string
}

export function stripAnsiEscapeCodes(text: string): string {
  if (!text) {
    return ''
  }
  return text
    .replace(ANSI_OSC_PATTERN, '')
    .replace(ANSI_CSI_PATTERN, '')
    .replace(ANSI_TWO_CHAR_PATTERN, '')
}

export function parseAcpPlanChecklist(markdown: string): PlanChecklistStep[] | null {
  if (!markdown) {
    return null
  }
  const rawLines = markdown.split(/\r?\n/)
  const steps: PlanChecklistStep[] = []
  for (let i = 0; i < rawLines.length; i++) {
    const trimmed = rawLines[i].trim()
    if (!trimmed) {
      continue
    }
    const match = PLAN_CHECKLIST_LINE_PATTERN.exec(rawLines[i])
    if (!match) {
      return null
    }
    const marker = match[1]
    const label = match[2].trim()
    if (!label) {
      return null
    }
    const status: 'done' | 'running' | 'pending' =
      marker === 'x' || marker === 'X' ? 'done' : marker === '~' ? 'running' : 'pending'
    steps.push({ status, label })
  }
  return steps.length > 0 ? steps : null
}

export function shouldCollapseMessageText(
  text: string,
  maxLines: number = 6,
  minHiddenLines: number = 3,
  charsPerLine: number = 42
): boolean {
  const trimmed = text.trim()
  if (!trimmed) {
    return false
  }
  const safeMaxLines = maxLines > 0 ? maxLines : 6
  const safeMinHidden = minHiddenLines > 0 ? minHiddenLines : 3
  const safeWidth = charsPerLine > 0 ? charsPerLine : 42
  const lines = trimmed.split(/\r?\n/)
  let estimatedLines = 0
  for (let i = 0; i < lines.length; i++) {
    const len = lines[i].trim().length
    estimatedLines += Math.max(1, Math.ceil(len / safeWidth))
    if (estimatedLines >= safeMaxLines + safeMinHidden) {
      return true
    }
  }
  return false
}
