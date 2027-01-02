export type TerminalImmersiveOverlayInsets = {
  readonly topVp: number
  readonly rightVp: number
}

function sanitizeNonNegative(value: number): number {
  return Number.isFinite(value) && value > 0 ? value : 0
}

export function computeTerminalOverlayInsets(
  immersive: boolean,
  statusBarHeightVp: number,
  paneTopGlobalYVp: number,
  cutoutRightVp: number,
  baseMarginVp: number = 8,
  immersiveBreathingVp: number = 6
): TerminalImmersiveOverlayInsets {
  const safeBase = sanitizeNonNegative(baseMarginVp)
  const safeBreathing = sanitizeNonNegative(immersiveBreathingVp)
  const safeStatusBar = sanitizeNonNegative(statusBarHeightVp)
  const safeTopY = sanitizeNonNegative(paneTopGlobalYVp)
  const safeCutoutRight = sanitizeNonNegative(cutoutRightVp)

  const statusOverlap = immersive ? Math.max(0, safeStatusBar - safeTopY) : 0
  const topVp = statusOverlap > 0 ? statusOverlap + safeBase + safeBreathing : safeBase
  const rightVp = safeBase + (immersive ? safeCutoutRight : 0)

  return { topVp, rightVp }
}
