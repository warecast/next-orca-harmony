export const TERMINAL_BASE_FONT_PX = 13
export const TERMINAL_MIN_FONT_PX = 8
export const TERMINAL_MAX_FONT_PX = 26

export function terminalFontPxForScale(scale: number): number {
  const px = Math.round(TERMINAL_BASE_FONT_PX * scale)
  return Number.isFinite(px)
    ? Math.min(TERMINAL_MAX_FONT_PX, Math.max(TERMINAL_MIN_FONT_PX, px))
    : TERMINAL_BASE_FONT_PX
}

export function terminalTextScaleForPx(px: number): number {
  return terminalFontPxForScale(px / TERMINAL_BASE_FONT_PX) / TERMINAL_BASE_FONT_PX
}

export function snapTerminalTextScale(scale: number): number {
  return terminalFontPxForScale(scale) / TERMINAL_BASE_FONT_PX
}

/** Requires a full point of delta before snapping so resting two-finger touches don't jitter. */
export function pinchedTerminalTextScale(current: number, pinched: number): number {
  return Math.abs(pinched - current) * TERMINAL_BASE_FONT_PX < 1
    ? current
    : snapTerminalTextScale(pinched)
}
