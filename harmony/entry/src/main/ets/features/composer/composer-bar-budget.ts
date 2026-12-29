export type ComposerPillDisplayMode = 'full' | 'icon' | 'hidden'

export type ComposerBarBudgetInput = {
  barWidthVp: number
  paneCompact: boolean
  hasCamera: boolean
  hasPermission: boolean
  hasModelPill: boolean
  modelLabelChars: number
  hasEffortPill?: boolean
  hasContextRing: boolean
  hasPlanPill: boolean
  hasRawSend: boolean
  hasDictation: boolean
}

export type ComposerBarBudget = {
  gapVp: number
  showCameraInline: boolean
  showRawSend: boolean
  planPillMode: ComposerPillDisplayMode
  effortPillMode: ComposerPillDisplayMode
  modelPillMode: 'full' | 'icon'
  modelMaxWidthVp: number
}

const PLUS_BTN_VP = 38
const ACTION_BTN_VP = 38
const SECONDARY_CIRCLE_VP = 34
const PLAN_FULL_VP = 72
const EFFORT_FULL_VP = 68
const EFFORT_ICON_VP = 38
const RAW_SEND_VP = 72
const MODEL_MIN_FULL_VP = 72
const MODEL_MAX_COMPACT_VP = 136
const MODEL_MAX_REGULAR_VP = 240
const MODEL_CHROME_VP = 38
const MODEL_CHAR_WIDTH_VP = 7

function safeWidth(raw: number, paneCompact: boolean): number {
  if (Number.isFinite(raw) && raw > 0) {
    return raw
  }
  return paneCompact ? 320 : 380
}

function estimateModelIdealWidth(labelChars: number, paneCompact: boolean): number {
  const cap = paneCompact ? MODEL_MAX_COMPACT_VP : MODEL_MAX_REGULAR_VP
  const chars = Number.isFinite(labelChars) && labelChars > 0 ? labelChars : 6
  return Math.max(MODEL_MIN_FULL_VP, Math.min(cap, MODEL_CHROME_VP + chars * MODEL_CHAR_WIDTH_VP))
}

function slotCost(widthVp: number, gapVp: number): number {
  return widthVp + gapVp
}

/**
 * Three-tier responsive layout budget for RichComposer's lower action row:
 * 1) Protected: `+`, dictation, and send/stop buttons never clip.
 * 2) Yields: raw-send and Plan pill yield label to icon-only before squeezing the model label.
 * 3) Flexible: model pill expands into leftover horizontal budget (or collapses to icon on ultra-narrow windows).
 */
export function computeComposerBarBudget(input: ComposerBarBudgetInput): ComposerBarBudget {
  const width = safeWidth(input.barWidthVp, input.paneCompact)
  const tightWidth = input.paneCompact || width < 360
  const gapVp = tightWidth ? 4 : 6

  // Protected controls: `+` on the left, primary Send/Stop on the right, optional dictation on the right.
  let usedVp = PLUS_BTN_VP + ACTION_BTN_VP + gapVp
  if (input.hasDictation) {
    usedVp += slotCost(ACTION_BTN_VP, gapVp)
  }

  // Fixed compact circle utilities that remain accessible without overflowing.
  let showCameraInline = input.hasCamera
  if (showCameraInline) {
    usedVp += slotCost(SECONDARY_CIRCLE_VP, gapVp)
  }
  if (input.hasPermission) {
    usedVp += slotCost(SECONDARY_CIRCLE_VP, gapVp)
  }
  if (input.hasContextRing) {
    usedVp += slotCost(SECONDARY_CIRCLE_VP, gapVp)
  }

  const idealModelVp = input.hasModelPill
    ? estimateModelIdealWidth(input.modelLabelChars, input.paneCompact)
    : 0

  // Raw-send pill (terminal composer only): keep when enough room remains for model pill.
  let showRawSend = false
  if (input.hasRawSend && !input.paneCompact) {
    const reserveForModel = input.hasModelPill ? slotCost(MODEL_MIN_FULL_VP, gapVp) : 0
    if (width - usedVp - reserveForModel >= slotCost(RAW_SEND_VP, gapVp)) {
      showRawSend = true
      usedVp += slotCost(RAW_SEND_VP, gapVp)
    }
  }

  // Plan pill (YIELDS tier): full pill -> icon-only -> hidden only if ultra-cramped.
  let planPillMode: ComposerPillDisplayMode = 'hidden'
  if (input.hasPlanPill) {
    const reserveForModel = input.hasModelPill ? slotCost(idealModelVp, gapVp) : 0
    if (!input.paneCompact && width - usedVp - reserveForModel >= slotCost(PLAN_FULL_VP, gapVp)) {
      planPillMode = 'full'
      usedVp += slotCost(PLAN_FULL_VP, gapVp)
    } else if (width - usedVp >= slotCost(SECONDARY_CIRCLE_VP, gapVp)) {
      planPillMode = 'icon'
      usedVp += slotCost(SECONDARY_CIRCLE_VP, gapVp)
    }
  }

  // If camera + everything leaves model pill below minimum readable width, move camera into `+` sheet.
  if (input.hasModelPill && showCameraInline) {
    const remainingBeforeDrop = width - usedVp - gapVp
    if (remainingBeforeDrop < MODEL_MIN_FULL_VP) {
      showCameraInline = false
      usedVp -= slotCost(SECONDARY_CIRCLE_VP, gapVp)
    }
  }

  // Effort pill (YIELDS tier): full pill (bars + short label) -> icon-only bars -> hidden if cramped.
  let effortPillMode: ComposerPillDisplayMode = 'hidden'
  if (input.hasEffortPill) {
    const reserveForModel = input.hasModelPill ? slotCost(MODEL_MIN_FULL_VP, gapVp) : 0
    if (!input.paneCompact && width - usedVp - reserveForModel >= slotCost(EFFORT_FULL_VP, gapVp)) {
      effortPillMode = 'full'
      usedVp += slotCost(EFFORT_FULL_VP, gapVp)
    } else if (width - usedVp >= slotCost(EFFORT_ICON_VP, gapVp)) {
      effortPillMode = 'icon'
      usedVp += slotCost(EFFORT_ICON_VP, gapVp)
    }
  }

  // Model pill (FLEXIBLE tier): claim leftover room up to cap, or degrade to icon if < 72vp.
  let modelPillMode: 'full' | 'icon' = 'full'
  let modelMaxWidthVp = 0
  if (input.hasModelPill) {
    const availableForModel = Math.floor(width - usedVp - gapVp)
    if (availableForModel >= MODEL_MIN_FULL_VP) {
      const cap = input.paneCompact ? MODEL_MAX_COMPACT_VP : MODEL_MAX_REGULAR_VP
      modelPillMode = 'full'
      modelMaxWidthVp = Math.min(cap, availableForModel)
    } else {
      modelPillMode = 'icon'
      modelMaxWidthVp = 0
    }
  }

  return {
    gapVp,
    showCameraInline,
    showRawSend,
    planPillMode,
    effortPillMode,
    modelPillMode,
    modelMaxWidthVp
  }
}
