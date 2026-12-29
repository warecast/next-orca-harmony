import { effortRank } from '../../application/model-effort-options'

export type ComposerModelBadgeDisplay = {
  badge: string
  label: string
}

const OPENCODE_GO_LABEL_PREFIX = /^opencode[\s_-]*go\s*[/:-]\s*/i
const OPENCODE_GO_ID_PREFIX = /^opencode-go\//i

export function formatComposerModelDisplay(
  modelId: string,
  rawLabel: string
): ComposerModelBadgeDisplay {
  const trimmedLabel = rawLabel.trim()
  const trimmedId = modelId.trim()
  const isOpenCodeGo =
    OPENCODE_GO_ID_PREFIX.test(trimmedId) || OPENCODE_GO_LABEL_PREFIX.test(trimmedLabel)
  if (!isOpenCodeGo) {
    return { badge: '', label: trimmedLabel }
  }
  const strippedLabel = trimmedLabel.replace(OPENCODE_GO_LABEL_PREFIX, '').trim()
  if (strippedLabel.length > 0 && strippedLabel !== trimmedLabel) {
    return { badge: 'Go', label: strippedLabel }
  }
  const strippedId = trimmedLabel.replace(OPENCODE_GO_ID_PREFIX, '').trim()
  return { badge: 'Go', label: strippedId || trimmedLabel }
}

export type EffortMeterState = {
  activeBars: number
  totalBars: number
  shortLabel: string
  isMaxTier: boolean
}

export function formatShortEffortLabel(effort: string): string {
  const trimmed = effort.trim()
  if (!trimmed) {
    return ''
  }
  switch (trimmed.toLowerCase()) {
    case 'none':
      return 'None'
    case 'off':
      return 'Off'
    case 'minimal':
      return 'Min'
    case 'low':
      return 'Low'
    case 'medium':
      return 'Med'
    case 'high':
      return 'High'
    case 'xhigh':
      return 'XHigh'
    case 'max':
      return 'Max'
    case 'ultra':
      return 'Ultra'
    case 'default':
      return 'Default'
    default:
      return trimmed.charAt(0).toUpperCase() + trimmed.slice(1)
  }
}

export function formatEffortMenuLabel(effort: string): string {
  const trimmed = effort.trim()
  if (!trimmed) {
    return ''
  }
  switch (trimmed.toLowerCase()) {
    case 'none':
      return 'None'
    case 'off':
      return 'Off'
    case 'minimal':
      return 'Minimal'
    case 'low':
      return 'Low'
    case 'medium':
      return 'Medium'
    case 'high':
      return 'High'
    case 'xhigh':
      return 'Extra High'
    case 'max':
      return 'Max'
    case 'ultra':
      return 'Ultra'
    case 'default':
      return 'Default'
    default:
      return trimmed.charAt(0).toUpperCase() + trimmed.slice(1)
  }
}

export function computeEffortMeterState(
  efforts: readonly string[],
  currentEffort: string
): EffortMeterState | null {
  if (efforts.length === 0) {
    return null
  }
  const strengths: string[] = []
  for (let i = 0; i < efforts.length; i++) {
    const trimmed = efforts[i].trim()
    if (trimmed && trimmed.toLowerCase() !== 'default') {
      strengths.push(trimmed)
    }
  }
  const totalBars = Math.min(4, Math.max(1, strengths.length))
  const cur = currentEffort.trim().toLowerCase()
  const shortLabel = formatShortEffortLabel(currentEffort)
  if (!cur || cur === 'default' || cur === 'none' || cur === 'off') {
    return {
      activeBars: 0,
      totalBars: totalBars,
      shortLabel: shortLabel,
      isMaxTier: false
    }
  }
  let idx = -1
  for (let i = 0; i < strengths.length; i++) {
    if (strengths[i].toLowerCase() === cur) {
      idx = i
      break
    }
  }
  if (idx >= 0) {
    const activeBars =
      strengths.length <= 4
        ? idx + 1
        : Math.min(
            totalBars,
            Math.max(1, Math.round(1 + (idx / (strengths.length - 1)) * (totalBars - 1)))
          )
    const isMaxTier = idx === strengths.length - 1 && strengths.length >= 2
    return {
      activeBars: activeBars,
      totalBars: totalBars,
      shortLabel: shortLabel,
      isMaxTier: isMaxTier
    }
  }
  const curRank = effortRank(cur)
  if (curRank >= 0 && strengths.length > 0) {
    let minRank = 999
    let maxRank = -1
    for (let i = 0; i < strengths.length; i++) {
      const r = effortRank(strengths[i])
      if (r >= 0) {
        if (r < minRank) {
          minRank = r
        }
        if (r > maxRank) {
          maxRank = r
        }
      }
    }
    if (maxRank >= minRank && maxRank >= 0) {
      const span = Math.max(1, maxRank - minRank)
      const ratio = Math.min(1, Math.max(0, (curRank - minRank) / span))
      return {
        activeBars: Math.min(totalBars, Math.max(1, Math.round(1 + ratio * (totalBars - 1)))),
        totalBars: totalBars,
        shortLabel: shortLabel,
        isMaxTier: false
      }
    }
  }
  return {
    activeBars: Math.min(totalBars, Math.max(1, Math.round(totalBars / 2))),
    totalBars: totalBars,
    shortLabel: shortLabel,
    isMaxTier: false
  }
}
