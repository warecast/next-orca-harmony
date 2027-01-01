import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { mapAppGalleryCommentErrorCode } from '../entry/src/main/ets/platform/app-gallery-comment-policy.ts'
import {
  detectSpeechSynthesisLanguage,
  prepareSpeechSynthesisText,
  SPEECH_SYNTHESIS_MAX_CHARS
} from '../entry/src/main/ets/platform/speech-synthesis-text.ts'

const WORKTREE_ROOT = resolve(import.meta.dirname, '../..')

// 1. AppGalleryKit commentManager error code mapping
assert.equal(mapAppGalleryCommentErrorCode(1021500006), 'not_signed_in')
assert.equal(mapAppGalleryCommentErrorCode(1021500007), 'already_commented')
assert.equal(mapAppGalleryCommentErrorCode(1021500009), 'already_commented')
assert.equal(mapAppGalleryCommentErrorCode(1021500008), 'limit_reached')
assert.equal(mapAppGalleryCommentErrorCode(1021500001), 'unavailable')
assert.equal(mapAppGalleryCommentErrorCode(undefined), 'unavailable')

// 2. CoreSpeechKit TTS text sanitization & language detection
assert.equal(prepareSpeechSynthesisText(''), '')
assert.equal(
  prepareSpeechSynthesisText(
    '## 标题\n\n请查看 [文档](https://example.com) 并运行 `pnpm test`：\n```ts\nconst x = 1;\n```\n> **完成**'
  ),
  '标题 请查看 文档 并运行 pnpm test： 完成'
)
assert.equal(
  prepareSpeechSynthesisText('![图](a.png) Hello *world* ~~~js\nfoo\n~~~ done'),
  '图 Hello world done'
)
assert.equal(
  prepareSpeechSynthesisText('a'.repeat(SPEECH_SYNTHESIS_MAX_CHARS + 50)).length,
  SPEECH_SYNTHESIS_MAX_CHARS
)
assert.equal(detectSpeechSynthesisLanguage('你好 world'), 'zh-CN')
assert.equal(detectSpeechSynthesisLanguage('Hello PodPilot'), 'en-US')

// 3. Static contracts for gesturesShare, translucent header, and 7-permission floor
const knockShareSource = readFileSync(
  resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/platform/knock-share-context-service.ets'),
  'utf8'
)
assert.match(knockShareSource, /harmonyShare\.on\('knockShare',\s*this\.knockShareHandler\)/)
assert.match(knockShareSource, /harmonyShare\.off\('knockShare',\s*this\.knockShareHandler\)/)
assert.match(knockShareSource, /harmonyShare\.on\('gesturesShare',\s*this\.gesturesShareHandler\)/)
assert.match(knockShareSource, /harmonyShare\.off\('gesturesShare',\s*this\.gesturesShareHandler\)/)

const settingsShellSource = readFileSync(
  resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/ui/AppSettingsShell.ets'),
  'utf8'
)
assert.match(settingsShellSource, /translucent:\s*true/)
assert.match(settingsShellSource, /Stack\(\{\s*alignContent:\s*Alignment\.Top\s*\}\)/)

const statusViewsSource = readFileSync(
  resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/ui/StatusViews.ets'),
  'utf8'
)
assert.match(statusViewsSource, /@Param translucent:\s*boolean\s*=\s*false/)
assert.match(statusViewsSource, /BlurStyle\.COMPONENT_THICK/)

const aboutSettingsSource = readFileSync(
  resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/features/settings/AboutSettings.ets'),
  'utf8'
)
assert.match(aboutSettingsSource, /podpilot_about_rate_app/)
assert.match(aboutSettingsSource, /systemKits\.requestAppGalleryComment\(\)/)

const chatTimelineSource = readFileSync(
  resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/features/session/ChatTimelineRows.ets'),
  'utf8'
)
assert.match(chatTimelineSource, /systemKits\.speech\.isAvailable\(\)/)
assert.match(chatTimelineSource, /systemKits\.speech\.speak\(/)

const moduleJson = readFileSync(
  resolve(WORKTREE_ROOT, 'harmony/entry/src/main/module.json5'),
  'utf8'
)
const permissionNames = [...moduleJson.matchAll(/name:\s*'(ohos\.permission\.[A-Z_]+)'/g)].map(
  (match) => match[1]
)
assert.deepEqual(permissionNames, [
  'ohos.permission.INTERNET',
  'ohos.permission.GET_NETWORK_INFO',
  'ohos.permission.VIBRATE',
  'ohos.permission.ACCESS_BIOMETRIC',
  'ohos.permission.PRIVACY_WINDOW',
  'ohos.permission.DETECT_GESTURE',
  'ohos.permission.MICROPHONE'
])

// 4. Governance checks: FormAbility least privilege, multi-window metadata, appRecovery, brand alignment
assert.match(moduleJson, /name:\s*'OrcaFormAbility'[\s\S]*?exported:\s*false/)
assert.match(moduleJson, /preferMultiWindowOrientation:\s*'landscape_auto'/)
assert.match(moduleJson, /minWindowWidth:\s*360/)
assert.match(moduleJson, /minWindowHeight:\s*480/)

const entryAbilitySource = readFileSync(
  resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/entryability/EntryAbility.ets'),
  'utf8'
)
assert.match(entryAbilitySource, /appRecovery\.enableAppRecovery\(/)
assert.match(entryAbilitySource, /syncMissionContinueState\(/)

const continuationSource = readFileSync(
  resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/platform/continuation-state-service.ets'),
  'utf8'
)
assert.match(continuationSource, /setMissionContinueState\(/)

const insightIntentJson = readFileSync(
  resolve(WORKTREE_ROOT, 'harmony/entry/src/main/resources/base/profile/insight_intent.json'),
  'utf8'
)
assert.match(insightIntentJson, /in PodPilot\./)
assert.doesNotMatch(insightIntentJson, /in Orca\./)

// 5. Phase 3 UX & perf contracts: LockScreen 1x1/1x2 cards, Sheet keyboard avoid, Browser preconnect/dark mode
const formConfigJson = readFileSync(
  resolve(WORKTREE_ROOT, 'harmony/entry/src/main/resources/base/profile/form_config.json'),
  'utf8'
)
assert.match(formConfigJson, /"name":\s*"OrcaLockScreenWidget"/)
assert.match(formConfigJson, /"defaultDimension":\s*"1\*1"/)
assert.match(formConfigJson, /"name":\s*"OrcaLockScreenLGWidget"/)
assert.match(formConfigJson, /"defaultDimension":\s*"1\*2"/)
assert.match(formConfigJson, /"renderingMode":\s*"singleColor"/)

const appSheetSource = readFileSync(
  resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/ui/AppSheet.ets'),
  'utf8'
)
assert.match(appSheetSource, /SheetKeyboardAvoidMode\.TRANSLATE_AND_RESIZE/)
assert.match(appSheetSource, /metrics\.isWideSquareWindow/)

const browserScreenSource = readFileSync(
  resolve(WORKTREE_ROOT, 'harmony/entry/src/main/ets/features/browser/BrowserScreen.ets'),
  'utf8'
)
assert.match(browserScreenSource, /WebDarkMode\.Auto/)
assert.match(browserScreenSource, /prepareForPageLoad/)

console.log('agc-ecosystem-kits-regressions: ALL PASSED')
