import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import path from 'node:path'

const HARMONY_ROOT = path.resolve(import.meta.dirname, '..')
const ETS_ROOT = path.join(HARMONY_ROOT, 'entry/src/main/ets')
const CONFIG_PATH = path.join(HARMONY_ROOT, 'AppScope/resources/base/profile/configuration.json')

function extractStructBody(src, structName) {
  const re = new RegExp(`(?:export\\s+)?struct\\s+${structName}\\b`)
  const match = re.exec(src)
  if (!match) {
    throw new Error(`Missing struct ${structName}`)
  }
  const start = match.index
  const nextStruct = src.slice(start + 1).search(/\n@ComponentV2\b/)
  return nextStruct === -1 ? src.slice(start) : src.slice(start, start + 1 + nextStruct)
}

export function checkFontScaleConfig(configJson) {
  const violations = []
  const cfg = configJson?.configuration
  if (!cfg || typeof cfg !== 'object') {
    violations.push('configuration.json: missing top-level configuration object')
    return violations
  }
  if (cfg.fontSizeScale !== 'followSystem') {
    violations.push(
      `configuration.json: fontSizeScale must be "followSystem", got ${JSON.stringify(cfg.fontSizeScale)}`
    )
  }
  if (cfg.fontSizeMaxScale !== '2') {
    violations.push(
      `configuration.json: fontSizeMaxScale must be "2" (schema enum), got ${JSON.stringify(cfg.fontSizeMaxScale)}`
    )
  }
  return violations
}

export function checkThemeContracts(themeSrc) {
  const violations = []
  const minTargetMatch = /MIN_TARGET:\s*number\s*=\s*(\d+)/.exec(themeSrc)
  if (!minTargetMatch || Number(minTargetMatch[1]) < 48) {
    violations.push('AppTheme.ets: AppTouch.MIN_TARGET must be >= 48')
  }
  if (!/export\s+function\s+minTouchResponseInset\s*\(/.test(themeSrc)) {
    violations.push('AppTheme.ets: missing minTouchResponseInset() helper')
  }
  const chromeScaleMatch = /MAX_CHROME_SCALE:\s*number\s*=\s*([0-9.]+)/.exec(themeSrc)
  const chromeScale = chromeScaleMatch ? Number(chromeScaleMatch[1]) : Number.NaN
  if (!Number.isFinite(chromeScale) || chromeScale < 1.35 || chromeScale > 1.5) {
    violations.push(
      `AppTheme.ets: MAX_CHROME_SCALE must be in [1.35, 1.5], got ${chromeScaleMatch?.[1]}`
    )
  }
  return violations
}

export function checkStructContract(label, body, requirements) {
  const violations = []
  for (const snippet of requirements.mustInclude ?? []) {
    if (!body.includes(snippet)) {
      violations.push(`${label}: missing required "${snippet}"`)
    }
  }
  for (const pattern of requirements.mustMatch ?? []) {
    if (!pattern.test(body)) {
      violations.push(`${label}: failed pattern ${pattern}`)
    }
  }
  for (const snippet of requirements.mustNotInclude ?? []) {
    if (body.includes(snippet)) {
      violations.push(`${label}: contains forbidden "${snippet}"`)
    }
  }
  return violations
}

export function checkMaxChromeScaleUsage(label, body, expectedOccurrences = 1) {
  const matches =
    body.match(/\.maxFontScale\((?:AppTypography\.MAX_CHROME_SCALE|1\.(?:15|2|3|35|4|45|5))\)/g) ??
    []
  if (matches.length < expectedOccurrences) {
    return [
      `${label}: expected >= ${expectedOccurrences} bounded .maxFontScale() caps, found ${matches.length}`
    ]
  }
  return []
}

function runSelfTests() {
  // Prove It Fails: each validator must catch its corresponding counterexample.
  assert.ok(
    checkFontScaleConfig({
      configuration: { fontSizeScale: 'followSystem', fontSizeMaxScale: '1.75' }
    }).length === 1,
    'Self-test: fontSizeMaxScale "1.75" must fail'
  )
  assert.ok(
    checkFontScaleConfig({
      configuration: { fontSizeScale: 'followSystem', fontSizeMaxScale: '2.0' }
    }).length === 1,
    'Self-test: schema-invalid fontSizeMaxScale "2.0" must fail'
  )
  assert.ok(
    checkFontScaleConfig({
      configuration: { fontSizeScale: 'nonFollowSystem', fontSizeMaxScale: '2' }
    }).length === 1,
    'Self-test: non-followSystem fontSizeScale must fail'
  )
  assert.ok(
    checkThemeContracts('export class AppTouch { static readonly MIN_TARGET: number = 44; }')
      .length >= 2,
    'Self-test: MIN_TARGET < 48 and missing MAX_CHROME_SCALE must fail'
  )
  assert.ok(
    checkThemeContracts(
      'export class AppTouch { static readonly MIN_TARGET: number = 48; } export function minTouchResponseInset(v: number) { return 0; } export class AppTypography { static readonly MAX_CHROME_SCALE: number = 2.0; }'
    ).length === 1,
    'Self-test: MAX_CHROME_SCALE > 1.5 must fail'
  )
  assert.ok(
    checkStructContract(
      'SyntheticIconBtn',
      'Button() { SymbolGlyph(s) }.responseRegion({ width: 44, height: 44 })',
      {
        mustInclude: [
          '.accessibilityRole(AccessibilityRoleType.BUTTON)',
          ".accessibilityLevel('no')",
          'AppTouch.MIN_TARGET'
        ]
      }
    ).length === 3,
    'Self-test: unannotated 44vp icon button must fail all 3 checks'
  )
  assert.ok(
    checkStructContract(
      'SyntheticGroupedCard',
      'Column() { this.content() }.accessibilityGroup(true)',
      {
        mustNotInclude: ['.accessibilityGroup(true)']
      }
    ).length === 1,
    'Self-test: AppGroupedCard with accessibilityGroup(true) must fail'
  )
  assert.ok(
    checkMaxChromeScaleUsage('SyntheticHeader', 'Text(title).fontSize(18)', 1).length === 1,
    'Self-test: uncapped header text must fail maxFontScale check'
  )
  assert.ok(
    checkMaxChromeScaleUsage('SyntheticHeaderBadCap', 'Text(title).maxFontScale(2.0)', 1).length ===
      1,
    'Self-test: 2.0 maxFontScale on chrome text must fail'
  )
}

export function runAccessibilityUxRegressions() {
  runSelfTests()

  const readEts = (relPath) => readFileSync(path.join(ETS_ROOT, relPath), 'utf8')
  const config = JSON.parse(readFileSync(CONFIG_PATH, 'utf8'))

  const themeSrc = readEts('ui/AppTheme.ets')
  const primitivesSrc = readEts('ui/AppPrimitives.ets')
  const formRowsSrc = readEts('ui/AppFormRows.ets')
  const settingsShellSrc = readEts('ui/AppSettingsShell.ets')
  const statusViewsSrc = readEts('ui/StatusViews.ets')
  const swipeRowsSrc = readEts('ui/SwipeRows.ets')
  const homeSrc = readEts('features/home/HomeScreen.ets')
  const sessionSrc = readEts('features/session/SessionScreen.ets')
  const terminalPaneSrc = readEts('features/terminal/TerminalPane.ets')

  const violations = [
    ...checkFontScaleConfig(config),
    ...checkThemeContracts(themeSrc),

    // AppPrimitives.ets
    ...checkStructContract('AppGroupedCard', extractStructBody(primitivesSrc, 'AppGroupedCard'), {
      // Grouping a generic container swallows interactive child rows in ScreenReader.
      mustNotInclude: ['.accessibilityGroup(true)']
    }),
    ...checkStructContract(
      'AppPrimaryButton',
      extractStructBody(primitivesSrc, 'AppPrimaryButton'),
      {
        mustInclude: [
          '.accessibilityRole(AccessibilityRoleType.BUTTON)',
          ".accessibilityLevel('no')",
          '.accessibilityText(this.a11yLabel || this.label)'
        ]
      }
    ),
    ...checkMaxChromeScaleUsage(
      'AppPrimaryButton',
      extractStructBody(primitivesSrc, 'AppPrimaryButton'),
      1
    ),
    ...checkStructContract(
      'AppSecondaryButton',
      extractStructBody(primitivesSrc, 'AppSecondaryButton'),
      {
        mustInclude: [
          '.accessibilityRole(AccessibilityRoleType.BUTTON)',
          ".accessibilityLevel('no')",
          '.accessibilityText(this.a11yLabel || this.label)'
        ]
      }
    ),
    ...checkMaxChromeScaleUsage(
      'AppSecondaryButton',
      extractStructBody(primitivesSrc, 'AppSecondaryButton'),
      1
    ),
    ...checkStructContract('AppIconButton', extractStructBody(primitivesSrc, 'AppIconButton'), {
      mustInclude: [
        '.accessibilityRole(AccessibilityRoleType.BUTTON)',
        ".accessibilityLevel('no')",
        'minTouchResponseInset(this.buttonSize)',
        'AppTouch.MIN_TARGET'
      ]
    }),
    ...checkStructContract('AppStatusPill', extractStructBody(primitivesSrc, 'AppStatusPill'), {
      mustInclude: [
        '.accessibilityGroup(true)',
        '.accessibilityText(this.label)',
        ".accessibilityLevel('no')"
      ]
    }),
    ...checkMaxChromeScaleUsage(
      'AppStatusPill',
      extractStructBody(primitivesSrc, 'AppStatusPill'),
      1
    ),
    ...checkStructContract('AppTextField', extractStructBody(primitivesSrc, 'AppTextField'), {
      mustInclude: [
        '.accessibilityRole(AccessibilityRoleType.BUTTON)',
        ".accessibilityLevel('no')",
        'minTouchResponseInset(24)',
        'AppTouch.MIN_TARGET',
        '.accessibilityDescription(this.errorText)'
      ]
    }),
    ...checkMaxChromeScaleUsage(
      'AppTextField',
      extractStructBody(primitivesSrc, 'AppTextField'),
      1
    ),
    ...checkStructContract('AppTextArea', extractStructBody(primitivesSrc, 'AppTextArea'), {
      mustInclude: [
        '.accessibilityDescription(this.errorText)',
        '.accessibilityText(this.label || this.placeholder)'
      ]
    }),
    ...checkMaxChromeScaleUsage('AppTextArea', extractStructBody(primitivesSrc, 'AppTextArea'), 1),
    ...checkStructContract('AppFilterChip', extractStructBody(primitivesSrc, 'AppFilterChip'), {
      mustInclude: [
        '.accessibilityRole(AccessibilityRoleType.BUTTON)',
        '.accessibilitySelected(this.selected)',
        ".accessibilityLevel('no')",
        'minTouchResponseInset(this.chipHeight)',
        'AppTouch.MIN_TARGET'
      ]
    }),
    ...checkMaxChromeScaleUsage(
      'AppFilterChip',
      extractStructBody(primitivesSrc, 'AppFilterChip'),
      2
    ),
    ...checkStructContract(
      'AppBadgeIconButton',
      extractStructBody(primitivesSrc, 'AppBadgeIconButton'),
      {
        mustInclude: ['this.resolvedA11yLabel()', ".accessibilityLevel('no')"]
      }
    ),
    ...checkMaxChromeScaleUsage(
      'AppBadgeIconButton',
      extractStructBody(primitivesSrc, 'AppBadgeIconButton'),
      1
    ),
    ...checkStructContract('AppSkeletonRow', extractStructBody(primitivesSrc, 'AppSkeletonRow'), {
      mustInclude: [".accessibilityLevel('no-hide-descendants')"]
    }),
    ...checkStructContract('AppSkeletonCard', extractStructBody(primitivesSrc, 'AppSkeletonCard'), {
      mustInclude: ['.accessibilityGroup(true)', ".accessibilityLevel('no-hide-descendants')"]
    }),

    // AppFormRows.ets
    ...checkStructContract(
      'FormRowLeadingBadge',
      extractStructBody(formRowsSrc, 'FormRowLeadingBadge'),
      {
        mustInclude: [".accessibilityLevel('no')"]
      }
    ),
    ...checkStructContract('AppToggleRow', extractStructBody(formRowsSrc, 'AppToggleRow'), {
      mustInclude: [
        '.accessibilityGroup(true)',
        '.accessibilityRole(AccessibilityRoleType.SWITCH)',
        '.accessibilityChecked(this.isOn)'
      ]
    }),
    ...checkStructContract('AppSelectRow', extractStructBody(formRowsSrc, 'AppSelectRow'), {
      mustInclude: [
        '.accessibilityGroup(true)',
        '.accessibilityRole(AccessibilityRoleType.BUTTON)',
        '.accessibilitySelected(this.selected)',
        ".accessibilityLevel('no')"
      ]
    }),
    ...checkStructContract('AppInlineBanner', extractStructBody(formRowsSrc, 'AppInlineBanner'), {
      mustInclude: [
        '.accessibilityRole(AccessibilityRoleType.BUTTON)',
        ".accessibilityLevel('no')",
        'height: AppTouch.MIN_TARGET',
        'width: AppTouch.MIN_TARGET'
      ],
      mustNotInclude: ['height: AppTouch.ICON_BUTTON']
    }),
    ...checkMaxChromeScaleUsage(
      'AppInlineBanner',
      extractStructBody(formRowsSrc, 'AppInlineBanner'),
      1
    ),
    ...checkStructContract('AppLoadingBanner', extractStructBody(formRowsSrc, 'AppLoadingBanner'), {
      mustInclude: [
        '.accessibilityGroup(true)',
        '.accessibilityRole(AccessibilityRoleType.LOADING_PROGRESS)',
        ".accessibilityLevel('no')"
      ]
    }),

    // AppSettingsShell.ets
    ...checkMaxChromeScaleUsage(
      'AppSettingsSection',
      extractStructBody(settingsShellSrc, 'AppSettingsSection'),
      1
    ),

    // StatusViews.ets
    ...checkStructContract('StatusDot', extractStructBody(statusViewsSrc, 'StatusDot'), {
      mustInclude: [".accessibilityLevel('no')"]
    }),
    ...checkStructContract('OfflineBanner', extractStructBody(statusViewsSrc, 'OfflineBanner'), {
      mustInclude: [
        ".accessibilityLevel('no')",
        '.accessibilityRole(AccessibilityRoleType.BUTTON)',
        'height: AppTouch.MIN_TARGET'
      ]
    }),
    ...checkMaxChromeScaleUsage(
      'OfflineBanner',
      extractStructBody(statusViewsSrc, 'OfflineBanner'),
      1
    ),
    ...checkStructContract(
      'SectionHeaderView',
      extractStructBody(statusViewsSrc, 'SectionHeaderView'),
      {
        mustInclude: [
          ".accessibilityLevel('no')",
          '.accessibilityRole(AccessibilityRoleType.BUTTON)',
          'height: AppTouch.MIN_TARGET'
        ],
        mustNotInclude: ['height: AppTouch.ICON_BUTTON']
      }
    ),
    ...checkMaxChromeScaleUsage(
      'SectionHeaderView',
      extractStructBody(statusViewsSrc, 'SectionHeaderView'),
      3
    ),
    ...checkStructContract('PageHeaderBar', extractStructBody(statusViewsSrc, 'PageHeaderBar'), {
      mustInclude: ['.accessibilityRole(AccessibilityRoleType.TITLE_BAR)']
    }),
    ...checkMaxChromeScaleUsage(
      'PageHeaderBar',
      extractStructBody(statusViewsSrc, 'PageHeaderBar'),
      2
    ),
    ...checkStructContract(
      'AppSearchHeader',
      extractStructBody(statusViewsSrc, 'AppSearchHeader'),
      {
        mustInclude: [
          '.accessibilityRole(AccessibilityRoleType.TITLE_BAR)',
          '.accessibilityRole(AccessibilityRoleType.BUTTON)',
          'height: AppTouch.MIN_TARGET'
        ],
        mustNotInclude: ['height: AppTouch.ICON_BUTTON']
      }
    ),
    ...checkMaxChromeScaleUsage(
      'AppSearchHeader',
      extractStructBody(statusViewsSrc, 'AppSearchHeader'),
      2
    ),

    // SwipeRows.ets
    ...checkStructContract('SettingsRowItem', extractStructBody(swipeRowsSrc, 'SettingsRowItem'), {
      mustInclude: [
        '.accessibilityGroup(true)',
        '.accessibilityRole(AccessibilityRoleType.BUTTON)',
        '.accessibilityDescription(this.trailingValue || this.subtitle)',
        ".accessibilityLevel('no')"
      ]
    }),
    ...checkStructContract('SwipeActionPill', extractStructBody(swipeRowsSrc, 'SwipeActionPill'), {
      mustInclude: [
        '.accessibilityRole(AccessibilityRoleType.BUTTON)',
        '.accessibilityText(this.label)',
        'height: AppTouch.MIN_TARGET'
      ]
    }),
    ...checkMaxChromeScaleUsage(
      'SwipeActionPill',
      extractStructBody(swipeRowsSrc, 'SwipeActionPill'),
      1
    ),
    ...checkStructContract(
      'AppSwipeActionButton',
      extractStructBody(swipeRowsSrc, 'AppSwipeActionButton'),
      {
        mustInclude: [
          '.accessibilityRole(AccessibilityRoleType.BUTTON)',
          ".accessibilityLevel('no')",
          'minHeight: 48'
        ]
      }
    ),
    ...checkMaxChromeScaleUsage(
      'AppSwipeActionButton',
      extractStructBody(swipeRowsSrc, 'AppSwipeActionButton'),
      1
    ),

    // Feature screens
    ...checkStructContract('HomeScreen', homeSrc, {
      mustInclude: [
        '.accessibilityGroup(true)',
        '.accessibilityRole(AccessibilityRoleType.TAB_BAR)',
        '.accessibilitySelected(this.activeTab === tab.index)',
        ".accessibilityLevel('no')",
        '.maxFontScale(1.15)'
      ]
    }),
    ...checkStructContract('SessionScreen', sessionSrc, {
      mustInclude: [
        '.accessibilityRole(AccessibilityRoleType.BUTTON)',
        ".accessibilityLevel('no')",
        'height: AppTouch.MIN_TARGET'
      ]
    }),
    ...checkMaxChromeScaleUsage('SessionScreen', sessionSrc, 5),
    ...checkStructContract('TerminalPane', terminalPaneSrc, {
      mustInclude: [
        '.accessibilityRole(AccessibilityRoleType.BUTTON)',
        ".accessibilityLevel('no')",
        'width: AppTouch.MIN_TARGET',
        'height: AppTouch.MIN_TARGET'
      ],
      mustNotInclude: ['height: AppTouch.ICON_BUTTON']
    }),
    ...checkMaxChromeScaleUsage('TerminalPane', terminalPaneSrc, 5)
  ]

  assert.deepEqual(
    violations,
    [],
    `Accessibility & UX regressions detected:\n${violations.join('\n')}`
  )
  console.log(
    'Accessibility & UX regressions passed (fontScale 2.0, roles, decorative suppression, 48vp targets, maxFontScale guards, Prove-It-Fails self-tests).'
  )
}

runAccessibilityUxRegressions()
