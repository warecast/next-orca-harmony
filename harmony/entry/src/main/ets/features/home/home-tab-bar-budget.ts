export type HomeTabBarBudget = {
  smallWidthVp: number
  mediumWidthVp: number
  largeWidthVp: number
  effectiveBarWidthVp: number
  estimatedSlotWidthVp: number
  pillWidthVp: number
  badgeWidthVp: number
  iconSizeVp: number
  pillHeightVp: number
  badgeHeightVp: number
  selectedScale: number
  tabItemHeightVp: number
}

export function computeHomeTabBarBudget(localWidthVp: number, tabCount: number): HomeTabBarBudget {
  const safeTabCount = Math.max(1, Math.min(6, Math.floor(tabCount || 5)))
  let smallWidthVp = 336
  let mediumWidthVp = 400
  let largeWidthVp = 440
  let effectiveBarWidthVp = 336

  if (localWidthVp > 0) {
    const marginVp = localWidthVp <= 320 ? 16 : 24
    const capWidthVp = Math.max(224, Math.floor(localWidthVp) - marginVp)
    smallWidthVp = Math.min(372, capWidthVp)
    mediumWidthVp = Math.min(400, capWidthVp)
    largeWidthVp = Math.min(440, capWidthVp)
    effectiveBarWidthVp =
      localWidthVp >= 840 ? largeWidthVp : localWidthVp >= 600 ? mediumWidthVp : smallWidthVp
  }

  const estimatedSlotWidthVp = effectiveBarWidthVp / safeTabCount
  const pillWidthVp =
    estimatedSlotWidthVp >= 48
      ? 46
      : Math.max(34, Math.min(46, Math.floor(estimatedSlotWidthVp - 4)))
  const badgeWidthVp =
    estimatedSlotWidthVp >= 58
      ? 56
      : Math.max(pillWidthVp + 2, Math.min(56, Math.floor(estimatedSlotWidthVp)))

  return {
    smallWidthVp: smallWidthVp,
    mediumWidthVp: mediumWidthVp,
    largeWidthVp: largeWidthVp,
    effectiveBarWidthVp: effectiveBarWidthVp,
    estimatedSlotWidthVp: estimatedSlotWidthVp,
    pillWidthVp: pillWidthVp,
    badgeWidthVp: badgeWidthVp,
    iconSizeVp: 20,
    pillHeightVp: 28,
    badgeHeightVp: 30,
    selectedScale: 1.08,
    tabItemHeightVp: 52
  }
}
