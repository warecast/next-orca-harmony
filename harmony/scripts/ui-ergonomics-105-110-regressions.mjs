import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'

import { computeComposerBarBudget } from '../entry/src/main/ets/features/composer/composer-bar-budget.ts'
import { resolveApprovalDockMode } from '../entry/src/main/ets/features/session/approval-dock-state.ts'
import {
  computeLiveViewHeaderCounts,
  formatLiveViewCapsuleTitle,
  formatLiveViewExpandedSubtitle,
  formatLiveViewExpandedTitle,
  LIVE_VIEW_DOT_APPROVAL,
  LIVE_VIEW_DOT_DONE,
  LIVE_VIEW_DOT_RUNNING,
  resolveLiveViewCapsuleDotAsset,
  resolveLiveViewCardDensity,
  resolveLiveViewMaxRows
} from '../entry/src/main/ets/liveview/live-view-card-layout.ts'
import {
  beginTerminalPinch,
  clampTerminalFontPx,
  computeFitFontSize,
  computePinchedFontPx,
  TERMINAL_FIT_FLOOR_PX,
  TERMINAL_FONT_MAX_PX,
  TERMINAL_FONT_MIN_PX
} from '../entry/src/main/ets/features/terminal/terminal-viewport-scale.ts'
import {
  COMPACT_DOCK_KEYS,
  COMPACT_KEYBOARD_KEYS,
  resolveTerminalDockLayout
} from '../entry/src/main/ets/features/terminal/terminal-dock-layout.ts'

// #105: Composer toolbar three-tier responsive budget
{
  // Wide tablet/landscape keeps full plan pill, inline camera, and generous model width.
  const wide = computeComposerBarBudget({
    barWidthVp: 520,
    paneCompact: false,
    hasCamera: true,
    hasPermission: true,
    hasModelPill: true,
    modelLabelChars: 18,
    hasContextRing: true,
    hasPlanPill: true,
    hasRawSend: false,
    hasDictation: true
  })
  assert.equal(wide.planPillMode, 'full')
  assert.equal(wide.modelPillMode, 'full')
  assert.ok(wide.modelMaxWidthVp >= 120)
  assert.equal(wide.showCameraInline, true)

  // Mid-width phone with all 8 controls + long model name yields Plan to icon first.
  const midPhone = computeComposerBarBudget({
    barWidthVp: 460,
    paneCompact: false,
    hasCamera: true,
    hasPermission: true,
    hasModelPill: true,
    modelLabelChars: 18,
    hasContextRing: true,
    hasPlanPill: true,
    hasRawSend: false,
    hasDictation: true
  })
  assert.equal(midPhone.planPillMode, 'icon')
  assert.equal(midPhone.modelPillMode, 'full')
  assert.ok(midPhone.modelMaxWidthVp >= 150)

  // Tight phone width yields Plan pill to icon before squeezing model pill below readable threshold.
  const tight = computeComposerBarBudget({
    barWidthVp: 356,
    paneCompact: true,
    hasCamera: true,
    hasPermission: true,
    hasModelPill: true,
    modelLabelChars: 24,
    hasContextRing: true,
    hasPlanPill: true,
    hasRawSend: true,
    hasDictation: true
  })
  assert.equal(tight.showRawSend, false)
  assert.equal(tight.planPillMode, 'icon')
  assert.equal(tight.modelPillMode, 'full')
  assert.ok(tight.modelMaxWidthVp >= 72 && tight.modelMaxWidthVp <= 136)

  // Ultra-narrow floating window (260vp) degrades model pill to icon so Send/Voice never clip.
  const ultraNarrow = computeComposerBarBudget({
    barWidthVp: 260,
    paneCompact: true,
    hasCamera: true,
    hasPermission: true,
    hasModelPill: true,
    modelLabelChars: 24,
    hasContextRing: true,
    hasPlanPill: true,
    hasRawSend: false,
    hasDictation: true
  })
  assert.equal(ultraNarrow.showCameraInline, false)
  assert.equal(ultraNarrow.modelPillMode, 'icon')

  // Standalone Reasoning Effort pill stays full on wide screens and collapses to bars-only on tight phones.
  const wideWithEffort = computeComposerBarBudget({
    barWidthVp: 560,
    paneCompact: false,
    hasCamera: true,
    hasPermission: true,
    hasModelPill: true,
    modelLabelChars: 16,
    hasEffortPill: true,
    hasContextRing: true,
    hasPlanPill: false,
    hasRawSend: false,
    hasDictation: true
  })
  assert.equal(wideWithEffort.effortPillMode, 'full')
  assert.equal(wideWithEffort.modelPillMode, 'full')

  const tightWithEffort = computeComposerBarBudget({
    barWidthVp: 356,
    paneCompact: true,
    hasCamera: false,
    hasPermission: true,
    hasModelPill: true,
    modelLabelChars: 16,
    hasEffortPill: true,
    hasContextRing: true,
    hasPlanPill: false,
    hasRawSend: false,
    hasDictation: true
  })
  assert.equal(tightWithEffort.effortPillMode, 'icon')
}

// #106: Approval dock state transitions
{
  assert.equal(
    resolveApprovalDockMode({
      readOnlyOffline: true,
      approvalCount: 2,
      questionCount: 0,
      pairedAskCount: 0,
      hasUsageLimit: false,
      followChat: false,
      dockForceExpanded: false,
      keyboardVisible: false
    }),
    'hidden'
  )
  assert.equal(
    resolveApprovalDockMode({
      readOnlyOffline: false,
      approvalCount: 1,
      questionCount: 0,
      pairedAskCount: 0,
      hasUsageLimit: false,
      followChat: false,
      dockForceExpanded: false,
      keyboardVisible: false
    }),
    'compactDock'
  )
  assert.equal(
    resolveApprovalDockMode({
      readOnlyOffline: false,
      approvalCount: 1,
      questionCount: 0,
      pairedAskCount: 0,
      hasUsageLimit: false,
      followChat: false,
      dockForceExpanded: true,
      keyboardVisible: false
    }),
    'full'
  )
  assert.equal(
    resolveApprovalDockMode({
      readOnlyOffline: false,
      approvalCount: 0,
      questionCount: 1,
      pairedAskCount: 0,
      hasUsageLimit: false,
      followChat: true,
      dockForceExpanded: false,
      keyboardVisible: false
    }),
    'full'
  )
}

// #107: Live View adaptive density, Heeler-style capsule count+dot & expanded summary
{
  assert.equal(resolveLiveViewCardDensity(1, 80), 'single')
  assert.equal(resolveLiveViewCardDensity(2, 80), 'twoLine')
  assert.equal(resolveLiveViewCardDensity(2, 54), 'compactOneLine')
  assert.equal(resolveLiveViewCardDensity(3, 96), 'compactOneLine')
  assert.equal(resolveLiveViewMaxRows('compactOneLine', 96), 3)
  assert.equal(resolveLiveViewMaxRows('compactOneLine', 48), 2)

  const zhLabels = {
    done: '完成',
    unfinished: '未完成',
    approval: '待审批',
    running: '进行中',
    error: '异常'
  }

  const mixedCounts = computeLiveViewHeaderCounts(
    [{ p: 'approval' }, { p: 'running' }, { p: 'completed' }, { p: 'completed' }],
    'approval',
    4
  )
  assert.equal(mixedCounts.approvalCount, 1)
  assert.equal(mixedCounts.runningCount, 1)
  assert.equal(mixedCounts.completedCount, 2)
  assert.equal(mixedCounts.unfinishedCount, 2)
  assert.equal(formatLiveViewCapsuleTitle(mixedCounts), '✓2 ○2')
  assert.equal(resolveLiveViewCapsuleDotAsset(mixedCounts, 'approval'), LIVE_VIEW_DOT_APPROVAL)
  assert.equal(formatLiveViewExpandedTitle(mixedCounts, zhLabels), '完成 2 · 未完成 2')
  assert.equal(formatLiveViewExpandedSubtitle(mixedCounts, zhLabels), '待审批 1 · 进行中 1')

  const doneOnly = computeLiveViewHeaderCounts([{ p: 'completed' }], 'completed', 1)
  assert.equal(formatLiveViewCapsuleTitle(doneOnly), '✓1')
  assert.equal(resolveLiveViewCapsuleDotAsset(doneOnly, 'completed'), LIVE_VIEW_DOT_DONE)
  assert.equal(formatLiveViewExpandedTitle(doneOnly, zhLabels), '完成 1')

  const singleRunning = computeLiveViewHeaderCounts([{ p: 'running' }], 'running', 1)
  assert.equal(formatLiveViewCapsuleTitle(singleRunning), '○1')
  assert.equal(resolveLiveViewCapsuleDotAsset(singleRunning, 'running'), LIVE_VIEW_DOT_RUNNING)
  assert.equal(formatLiveViewExpandedTitle(singleRunning, zhLabels), '未完成 1')
  assert.equal(
    formatLiveViewExpandedSubtitle(singleRunning, zhLabels, 'Demo Workstation'),
    '进行中 · Demo Workstation'
  )
}

// Launcher shortcuts: dedicated high-res icons & localized pair label
{
  const shortcutsPath = resolve(
    import.meta.dirname,
    '../entry/src/main/resources/base/profile/shortcuts_config.json'
  )
  const shortcutsCfg = JSON.parse(readFileSync(shortcutsPath, 'utf8'))
  assert.ok(Array.isArray(shortcutsCfg.shortcuts) && shortcutsCfg.shortcuts.length === 3)
  const byId = new Map(shortcutsCfg.shortcuts.map((s) => [s.shortcutId, s]))
  assert.equal(byId.get('shortcut_pair')?.icon, '$media:shortcut_pair')
  assert.equal(byId.get('shortcut_pair')?.label, '$string:shortcut_pair_label')
  assert.equal(byId.get('shortcut_bots')?.icon, '$media:shortcut_bots')
  assert.equal(byId.get('shortcut_agents')?.icon, '$media:shortcut_agents')
}

// #108: Quick Launch widget registration in form_config.json
{
  const formCfgPath = resolve(
    import.meta.dirname,
    '../entry/src/main/resources/base/profile/form_config.json'
  )
  const formCfg = JSON.parse(readFileSync(formCfgPath, 'utf8'))
  assert.ok(Array.isArray(formCfg.forms))
  const quickForm = formCfg.forms.find((f) => f.name === 'OrcaQuickLaunchWidget')
  assert.ok(quickForm, 'OrcaQuickLaunchWidget must be registered in form_config.json')
  assert.deepEqual(quickForm.supportDimensions, ['2*2', '2*4'])
  assert.equal(quickForm.src, './ets/formability/OrcaQuickLaunchCard.ets')
}

// #109: Terminal pinch zoom & readable Fit floor (9px)
{
  assert.equal(clampTerminalFontPx(4), TERMINAL_FONT_MIN_PX)
  assert.equal(clampTerminalFontPx(40), TERMINAL_FONT_MAX_PX)
  assert.equal(computePinchedFontPx(12, 1.5), 18)

  // 200-column desktop pane on 360vp phone must clamp at 9px floor, never shrink to ~3px.
  const wideFit = computeFitFontSize(200, 360)
  assert.equal(wideFit.sizePx, TERMINAL_FIT_FLOOR_PX)
  assert.equal(wideFit.clampedToFloor, true)

  // Normal 50-column pane on 360vp phone fits comfortably without clamping.
  const normalFit = computeFitFontSize(50, 360)
  assert.equal(normalFit.clampedToFloor, false)
  assert.ok(normalFit.sizePx >= 11 && normalFit.sizePx <= 12)

  // Pinching while in Fit mode switches to Original starting from the fitted size.
  const pinchStart = beginTerminalPinch('fit', 15, 10)
  assert.equal(pinchStart.nextMode, 'original')
  assert.equal(pinchStart.startFontPx, 10)
}

// #110: Compact phone keyboard terminal dock layout
{
  const phoneKeyboard = resolveTerminalDockLayout(360, true, undefined, [], true)
  assert.equal(phoneKeyboard.compactKeyboardRow, true)
  assert.equal(phoneKeyboard.showSmartRailInline, false)
  assert.deepEqual(phoneKeyboard.stripKeys, COMPACT_KEYBOARD_KEYS)

  const phoneNoKeyboard = resolveTerminalDockLayout(360, true, undefined, [], false)
  assert.equal(phoneNoKeyboard.compactKeyboardRow, false)
  assert.equal(phoneNoKeyboard.showSmartRailInline, true)
  assert.deepEqual(phoneNoKeyboard.stripKeys, COMPACT_DOCK_KEYS)

  // Tablet wide dock stays unaffected even when soft keyboard is open.
  const tabletWide = resolveTerminalDockLayout(900, true, undefined, [], true)
  assert.equal(tabletWide.isWideDock, true)
  assert.equal(tabletWide.compactKeyboardRow, false)
  assert.equal(tabletWide.showSmartRailInline, true)
}

console.log('UI ergonomics (#105-#110) regressions passed')
