export type TerminalWidthMode = 'fit' | 'original'

export const TERMINAL_FONT_MIN_PX = 8
export const TERMINAL_FONT_MAX_PX = 24
export const TERMINAL_FIT_FLOOR_PX = 9
export const TERMINAL_STANDARD_FONT_PX = 13
export const DEFAULT_CHAR_WIDTH_RATIO = 0.62

export type TerminalFitResult = {
  sizePx: number
  clampedToFloor: boolean
}

export type TerminalPinchStartResult = {
  nextMode: TerminalWidthMode
  startFontPx: number
}

export function clampTerminalFontPx(size: number): number {
  if (!Number.isFinite(size) || size <= 0) {
    return TERMINAL_STANDARD_FONT_PX
  }
  const rounded = Math.round(size)
  return Math.max(TERMINAL_FONT_MIN_PX, Math.min(TERMINAL_FONT_MAX_PX, rounded))
}

export function computePinchedFontPx(baseSizePx: number, scale: number): number {
  if (!Number.isFinite(scale) || scale <= 0) {
    return clampTerminalFontPx(baseSizePx)
  }
  const safeBase =
    Number.isFinite(baseSizePx) && baseSizePx > 0 ? baseSizePx : TERMINAL_STANDARD_FONT_PX
  return clampTerminalFontPx(safeBase * scale)
}

export function stepTerminalFontPx(currentSizePx: number, delta: number): number {
  const safeCurrent = clampTerminalFontPx(currentSizePx)
  const step = delta > 0 ? 1 : delta < 0 ? -1 : 0
  return clampTerminalFontPx(safeCurrent + step)
}

/**
 * Computes a readable font size that fits `columns` across `viewportWidthVp`,
 * enforcing a strict 9px floor so wide desktop panes (160-200 cols) never shrink
 * into illegible micro-text on phones; when clamped, horizontal pan remains usable.
 */
export function computeFitFontSize(
  columns: number,
  viewportWidthVp: number,
  charWidthRatio: number = DEFAULT_CHAR_WIDTH_RATIO
): TerminalFitResult {
  if (
    !Number.isFinite(columns) ||
    columns <= 0 ||
    !Number.isFinite(viewportWidthVp) ||
    viewportWidthVp <= 0 ||
    !Number.isFinite(charWidthRatio) ||
    charWidthRatio <= 0
  ) {
    return { sizePx: TERMINAL_STANDARD_FONT_PX, clampedToFloor: false }
  }
  const exact = viewportWidthVp / (columns * charWidthRatio)
  if (exact < TERMINAL_FIT_FLOOR_PX) {
    return { sizePx: TERMINAL_FIT_FLOOR_PX, clampedToFloor: true }
  }
  if (exact > TERMINAL_FONT_MAX_PX) {
    return { sizePx: TERMINAL_FONT_MAX_PX, clampedToFloor: false }
  }
  return { sizePx: Math.floor(exact), clampedToFloor: false }
}

/**
 * Pinching while in Fit mode seamlessly transitions to Original mode starting
 * from the currently fitted font size rather than snapping back to an old setting.
 */
export function beginTerminalPinch(
  mode: TerminalWidthMode,
  currentFontPx: number,
  fittedFontPx: number
): TerminalPinchStartResult {
  if (mode === 'fit') {
    return {
      nextMode: 'original',
      startFontPx: clampTerminalFontPx(fittedFontPx)
    }
  }
  return {
    nextMode: mode,
    startFontPx: clampTerminalFontPx(currentFontPx)
  }
}
