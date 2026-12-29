import { strict as assert } from 'node:assert'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import {
  classifyFilePreviewKind,
  classifyOpenLinkUrl,
  CODE_HIGHLIGHT_MAX_BYTES,
  computeLargeTextPageWindow,
  computeLargeTextTailOffset,
  computePreviewCacheKey,
  extractHtmlRelativeAssetHrefs,
  extractPreviewExtension,
  formatByteSize,
  formatLinkResolutionErrorMessage,
  formatMediaDurationMs,
  inferCodeLanguage,
  inferPreviewMimeType,
  inferPreviewUtd,
  isAllowedInteractiveHtmlRequestUrl,
  isBinaryPreviewKind,
  isLikelyLocalFilePathOrLink,
  LARGE_TEXT_PAGE_BYTES,
  LARGE_TEXT_READ_THRESHOLD_BYTES,
  MAX_AUDIO_PREVIEW_BYTES,
  MAX_IMAGE_PREVIEW_BYTES,
  MAX_OFFICE_PREVIEW_BYTES,
  MAX_PDF_PREVIEW_BYTES,
  MAX_VIDEO_PREVIEW_BYTES,
  maxPreviewBytesForKind,
  needsDownloadConfirmation,
  normalizeWorktreeSelector,
  officeFormatLabel,
  parseOrcaBotDeepLink,
  PREVIEW_CACHE_MAX_BYTES,
  PREVIEW_CACHE_MAX_FILES,
  PREVIEW_CHUNK_BYTES,
  PREVIEW_CONFIRM_THRESHOLD_BYTES,
  resolveSafeWorkspaceRelativeAssetPath,
  selectLruEvictions,
  stripFileSchemeAndLocation,
  stripWorktreeSelectorPrefix
} from '../entry/src/main/ets/features/preview/preview-types.ts'

// 1. Extension extraction
assert.equal(extractPreviewExtension('docs/report.PDF'), '.pdf')
assert.equal(extractPreviewExtension('a\\b\\slides.PPTX'), '.pptx')
assert.equal(extractPreviewExtension('.gitignore'), '')
assert.equal(extractPreviewExtension('Makefile'), '')
assert.equal(extractPreviewExtension('archive.tar.gz'), '.gz')

// 2. Kind classification across all Phase 1 formats
for (const p of ['a.png', 'b.JPG', 'c.jpeg', 'd.webp', 'e.gif', 'f.bmp', 'g.ico']) {
  assert.equal(classifyFilePreviewKind(p), 'image', `expected image for ${p}`)
  assert.equal(isBinaryPreviewKind('image'), true)
}
assert.equal(classifyFilePreviewKind('logo.svg'), 'svg')
assert.equal(isBinaryPreviewKind('svg'), false)

for (const p of ['index.html', 'report.HTM']) {
  assert.equal(classifyFilePreviewKind(p), 'html', `expected html for ${p}`)
  assert.equal(isBinaryPreviewKind('html'), false)
}

assert.equal(classifyFilePreviewKind('spec/manual.pdf'), 'pdf')
assert.equal(isBinaryPreviewKind('pdf'), true)

// All 8 Office suffixes
for (const ext of ['.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx', '.csv', '.ofd']) {
  const sample = `dir/sample${ext}`
  assert.equal(classifyFilePreviewKind(sample), 'office', `expected office for ${sample}`)
  assert.equal(
    classifyFilePreviewKind(sample.toUpperCase()),
    'office',
    `expected office for uppercase ${sample}`
  )
}
assert.equal(isBinaryPreviewKind('office'), true)

// All 8 Audio suffixes
for (const ext of ['.mp3', '.wav', '.m4a', '.aac', '.ogg', '.oga', '.flac', '.opus']) {
  const sample = `audio/clip${ext}`
  assert.equal(classifyFilePreviewKind(sample), 'audio', `expected audio for ${sample}`)
}
assert.equal(isBinaryPreviewKind('audio'), true)

// All 6 Video suffixes
for (const ext of ['.mp4', '.m4v', '.mov', '.webm', '.mkv', '.ts']) {
  const sample = `video/demo${ext}`
  assert.equal(classifyFilePreviewKind(sample), 'video', `expected video for ${sample}`)
}
assert.equal(isBinaryPreviewKind('video'), true)

// Markdown & plain text/code
for (const p of ['README.md', 'doc.mdx', 'notes.MARKDOWN']) {
  assert.equal(classifyFilePreviewKind(p), 'markdown', `expected markdown for ${p}`)
}
for (const p of ['main.ets', 'index.js', 'config.json', 'notes.txt', 'Makefile']) {
  assert.equal(classifyFilePreviewKind(p), 'text', `expected text for ${p}`)
}

// 3. MIME & UTD mapping + Office labels
assert.equal(
  inferPreviewMimeType('a.docx'),
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
)
assert.equal(
  inferPreviewMimeType('a.xlsx'),
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
)
assert.equal(
  inferPreviewMimeType('a.pptx'),
  'application/vnd.openxmlformats-officedocument.presentationml.presentation'
)
assert.equal(inferPreviewMimeType('a.csv'), 'text/csv')
assert.equal(inferPreviewMimeType('a.ofd'), 'application/ofd')
assert.equal(inferPreviewMimeType('a.mp3'), 'audio/mpeg')
assert.equal(inferPreviewMimeType('a.flac'), 'audio/flac')
assert.equal(inferPreviewMimeType('a.mp4'), 'video/mp4')
assert.equal(inferPreviewMimeType('a.mkv'), 'video/x-matroska')

assert.equal(inferPreviewUtd('a.pdf'), 'com.adobe.pdf')
assert.equal(inferPreviewUtd('a.docx'), 'org.openxmlformats.wordprocessingml.document')
assert.equal(inferPreviewUtd('a.ofd'), 'general.ofd')
assert.equal(inferPreviewUtd('a.mp3'), 'general.mp3')
assert.equal(inferPreviewUtd('a.mp4'), 'general.mpeg-4')

assert.equal(officeFormatLabel('a.docx'), 'Word')
assert.equal(officeFormatLabel('a.xlsx'), 'Excel')
assert.equal(officeFormatLabel('a.pptx'), 'PowerPoint')
assert.equal(officeFormatLabel('a.csv'), 'CSV')
assert.equal(officeFormatLabel('a.ofd'), 'OFD')

// 4. Size limits, chunk size, LRU limits & confirmation threshold
assert.equal(PREVIEW_CHUNK_BYTES, 384 * 1024)
assert.equal(PREVIEW_CACHE_MAX_BYTES, 256 * 1024 * 1024)
assert.equal(PREVIEW_CACHE_MAX_FILES, 48)
assert.equal(PREVIEW_CONFIRM_THRESHOLD_BYTES, 20 * 1024 * 1024)
assert.equal(maxPreviewBytesForKind('image'), MAX_IMAGE_PREVIEW_BYTES)
assert.equal(maxPreviewBytesForKind('pdf'), MAX_PDF_PREVIEW_BYTES)
assert.equal(maxPreviewBytesForKind('office'), MAX_OFFICE_PREVIEW_BYTES)
assert.equal(maxPreviewBytesForKind('audio'), MAX_AUDIO_PREVIEW_BYTES)
assert.equal(maxPreviewBytesForKind('video'), MAX_VIDEO_PREVIEW_BYTES)

assert.equal(needsDownloadConfirmation('video', 20 * 1024 * 1024), false)
assert.equal(needsDownloadConfirmation('video', 20 * 1024 * 1024 + 1), true)
assert.equal(needsDownloadConfirmation('pdf', 50 * 1024 * 1024), true)
assert.equal(needsDownloadConfirmation('office', 5 * 1024 * 1024), false)
assert.equal(needsDownloadConfirmation('markdown', 50 * 1024 * 1024), false)

// 5. Cache key & LRU eviction
const k1 = computePreviewCacheKey('id:wt1', 'docs/a.pdf', 1024, 1700000000)
const k2 = computePreviewCacheKey('id:wt1', 'docs/a.pdf', 1024, 1700000000)
const k3 = computePreviewCacheKey('id:wt1', 'docs/a.pdf', 1024, 1700000001)
const k4 = computePreviewCacheKey('id:wt2', 'docs/a.pdf', 1024, 1700000000)
assert.equal(k1, k2)
assert.notEqual(k1, k3)
assert.notEqual(k1, k4)

assert.deepEqual(
  selectLruEvictions(
    [
      { path: '/c/a', size: 100, mtime: 10 },
      { path: '/c/b', size: 100, mtime: 20 }
    ],
    4,
    500
  ),
  []
)
assert.deepEqual(
  selectLruEvictions(
    [
      { path: '/c/new', size: 200, mtime: 300 },
      { path: '/c/old', size: 150, mtime: 100 },
      { path: '/c/mid', size: 150, mtime: 200 }
    ],
    2,
    1000
  ),
  ['/c/old']
)
assert.deepEqual(
  selectLruEvictions(
    [
      { path: '/c/new', size: 200, mtime: 300 },
      { path: '/c/old', size: 150, mtime: 100 },
      { path: '/c/mid', size: 150, mtime: 200 }
    ],
    10,
    250
  ),
  ['/c/old', '/c/mid']
)

// 6. Formatting & HTML offline interactive URL guard
assert.equal(formatByteSize(512), '512 B')
assert.equal(formatByteSize(2048), '2 KB')
assert.equal(formatByteSize(5 * 1024 * 1024), '5.0 MB')
assert.equal(formatMediaDurationMs(0), '00:00')
assert.equal(formatMediaDurationMs(65_000), '01:05')
assert.equal(formatMediaDurationMs(3_723_000), '1:02:03')

assert.equal(isAllowedInteractiveHtmlRequestUrl('about:blank'), true)
assert.equal(isAllowedInteractiveHtmlRequestUrl('data:text/html,<h1>ok</h1>'), true)
assert.equal(isAllowedInteractiveHtmlRequestUrl('blob:null/1234'), true)
assert.equal(isAllowedInteractiveHtmlRequestUrl('https://evil.example.com/steal'), false)
assert.equal(isAllowedInteractiveHtmlRequestUrl('http://127.0.0.1:8080/'), false)
assert.equal(isAllowedInteractiveHtmlRequestUrl('file:///etc/passwd'), false)
assert.equal(isAllowedInteractiveHtmlRequestUrl('javascript:alert(1)'), false)

// 7. Structural wiring guards (low-intrusion mount points)
const root = resolve(import.meta.dirname, '..')
const filePreviewSheetSrc = readFileSync(
  resolve(root, 'entry/src/main/ets/features/files/FilePreviewSheet.ets'),
  'utf8'
)
assert.equal(filePreviewSheetSrc.includes('UniversalFilePreviewSheet'), true)

const sessionScreenSrc = readFileSync(
  resolve(root, 'entry/src/main/ets/features/session/SessionScreen.ets'),
  'utf8'
)
assert.equal(sessionScreenSrc.includes('UniversalFilePreviewSheet'), true)
assert.equal(sessionScreenSrc.includes('filePreviewAsSource'), false)

const pdfViewerSrc = readFileSync(
  resolve(root, 'entry/src/main/ets/features/preview/PdfNativeViewer.ets'),
  'utf8'
)
assert.equal(pdfViewerSrc.includes('@kit.PDFKit'), true)
assert.equal(pdfViewerSrc.includes('PdfView('), true)
assert.equal(pdfViewerSrc.includes('releaseDocument()'), true)

const mediaPlayerSrc = readFileSync(
  resolve(root, 'entry/src/main/ets/features/preview/MediaPlayerView.ets'),
  'utf8'
)
assert.equal(mediaPlayerSrc.includes('@kit.MediaKit'), true)
assert.equal(mediaPlayerSrc.includes('player.release()'), true)

// 8. Phase 2: Code language inference & large-text pagination math
assert.equal(CODE_HIGHLIGHT_MAX_BYTES, 150 * 1024)
assert.equal(LARGE_TEXT_READ_THRESHOLD_BYTES, 512 * 1024)
assert.equal(LARGE_TEXT_PAGE_BYTES, 128 * 1024)
assert.equal(inferCodeLanguage('entry/App.ets'), 'typescript')
assert.equal(inferCodeLanguage('script.py'), 'python')
assert.equal(inferCodeLanguage('server.go'), 'go')
assert.equal(inferCodeLanguage('changes.patch'), 'diff')
assert.equal(inferCodeLanguage('README.txt'), 'text')

const pStart = computeLargeTextPageWindow(1_000_000, 0, 128 * 1024)
assert.equal(pStart.offset, 0)
assert.equal(pStart.length, 128 * 1024)
assert.equal(pStart.hasPrev, false)
assert.equal(pStart.hasNext, true)

const tailOff = computeLargeTextTailOffset(1_000_000, 128 * 1024)
assert.equal(tailOff, 1_000_000 - 128 * 1024)
const pTail = computeLargeTextPageWindow(1_000_000, tailOff, 128 * 1024)
assert.equal(pTail.hasPrev, true)
assert.equal(pTail.hasNext, false)
assert.equal(pTail.offset + pTail.length, 1_000_000)

// 9. Phase 2: HTML relative asset path traversal & scheme guard
assert.equal(
  resolveSafeWorkspaceRelativeAssetPath('reports/q4/index.html', './chart.js'),
  'reports/q4/chart.js'
)
assert.equal(
  resolveSafeWorkspaceRelativeAssetPath('reports/q4/index.html', '../shared/theme.css?v=2#top'),
  'reports/shared/theme.css'
)
assert.equal(
  resolveSafeWorkspaceRelativeAssetPath('reports/q4/index.html', '../../../etc/passwd'),
  null
)
assert.equal(resolveSafeWorkspaceRelativeAssetPath('index.html', '../secret.env'), null)
assert.equal(resolveSafeWorkspaceRelativeAssetPath('index.html', '/etc/passwd'), null)
assert.equal(
  resolveSafeWorkspaceRelativeAssetPath('index.html', 'https://evil.example.com/a.js'),
  null
)
assert.equal(resolveSafeWorkspaceRelativeAssetPath('index.html', 'javascript:alert(1)'), null)
assert.equal(resolveSafeWorkspaceRelativeAssetPath('index.html', '//cdn.evil.com/x.js'), null)
assert.equal(resolveSafeWorkspaceRelativeAssetPath('index.html', 'C:\\Windows\\win.ini'), null)

const extractedAssets = extractHtmlRelativeAssetHrefs(
  '<link rel="stylesheet" href="./style.css"><script src="app.js"></script><img src="img/pic.png"><script src="https://evil.com/x.js"></script>'
)
assert.deepEqual(extractedAssets, ['./style.css', 'app.js', 'img/pic.png', 'https://evil.com/x.js'])

// 10. Phase 2: Terminal/local file link detection & location stripping
assert.equal(isLikelyLocalFilePathOrLink('https://example.com/a.pdf'), false)
assert.equal(isLikelyLocalFilePathOrLink('http://localhost:3000/app.ts'), false)
assert.equal(isLikelyLocalFilePathOrLink('file:///Users/demo/report.pdf#page=2'), true)
assert.equal(isLikelyLocalFilePathOrLink('/var/log/app.log:120:4'), true)
assert.equal(isLikelyLocalFilePathOrLink('./src/main.ets:42'), true)
assert.equal(stripFileSchemeAndLocation('file:///Users/demo/a.ts:15:3'), '/Users/demo/a.ts')
assert.equal(stripFileSchemeAndLocation('src/index.ts:88'), 'src/index.ts')

// 11. Phase 2: Entry points, fullscreen route, and Settings cache wiring guards
const routesSrc = readFileSync(resolve(root, 'entry/src/main/ets/navigation/Routes.ets'), 'utf8')
assert.equal(routesSrc.includes("ROUTE_FILE_PREVIEW: string = 'file-preview'"), true)

const scSrc = readFileSync(
  resolve(root, 'entry/src/main/ets/features/source-control/SourceControlScreen.ets'),
  'utf8'
)
assert.equal(scSrc.includes("kind: 'file-preview'"), true)

const botGroupSrc = readFileSync(
  resolve(root, 'entry/src/main/ets/features/bots/BotGroupRoomScreen.ets'),
  'utf8'
)
assert.equal(botGroupSrc.includes('UniversalFilePreviewSheet'), true)
assert.equal(botGroupSrc.includes('onPreviewAttachment'), true)
assert.equal(botGroupSrc.includes('onOpenLink'), true)

const settingsSrc = readFileSync(
  resolve(root, 'entry/src/main/ets/features/settings/SettingsMenuSections.ets'),
  'utf8'
)
assert.equal(settingsSrc.includes('getPreviewCacheStats'), true)
assert.equal(settingsSrc.includes('clearPreviewCache'), true)

const attachStripSrc = readFileSync(
  resolve(root, 'entry/src/main/ets/features/composer/AttachmentStrip.ets'),
  'utf8'
)
assert.equal(attachStripSrc.includes('onPreview'), true)

// 12. Sub-session hyperlink resolution: worktree selector normalization
assert.equal(normalizeWorktreeSelector(''), '')
assert.equal(normalizeWorktreeSelector('bot:abc-123'), '')
assert.equal(normalizeWorktreeSelector('id:bot:abc-123'), '')
assert.equal(normalizeWorktreeSelector('global-floating-terminal'), '')
assert.equal(normalizeWorktreeSelector('folder:home-1'), 'folder:home-1')
assert.equal(normalizeWorktreeSelector('id:folder:home-1'), 'folder:home-1')
assert.equal(normalizeWorktreeSelector('repo-1::/Users/demo/wt'), 'id:repo-1::/Users/demo/wt')
assert.equal(normalizeWorktreeSelector('id:repo-1::/Users/demo/wt'), 'id:repo-1::/Users/demo/wt')
assert.equal(stripWorktreeSelectorPrefix('id:repo-1::/Users/demo/wt'), 'repo-1::/Users/demo/wt')
assert.equal(stripWorktreeSelectorPrefix('folder:home-1'), 'folder:home-1')

// 13. Sub-session hyperlink resolution: file://, file://localhost, Windows, sandbox, spaces, line anchors
assert.equal(
  stripFileSchemeAndLocation(
    'file:///Users/demo/orca/workspaces/AI%20Wiki/knifefish/report.md#L10-L20'
  ),
  '/Users/demo/orca/workspaces/AI Wiki/knifefish/report.md'
)
assert.equal(
  stripFileSchemeAndLocation('<file:///Users/demo/orca/workspaces/AI Wiki/notes.md?raw=1#L5C2>'),
  '/Users/demo/orca/workspaces/AI Wiki/notes.md'
)
assert.equal(
  stripFileSchemeAndLocation('file://localhost/Users/demo/Work/app.ets:42:8'),
  '/Users/demo/Work/app.ets'
)
assert.equal(
  stripFileSchemeAndLocation('file:///C:/Users/demo/docs/spec.pdf#page=3'),
  'C:/Users/demo/docs/spec.pdf'
)
assert.equal(
  stripFileSchemeAndLocation('sandbox:///Users/demo/scratch/output.html#top'),
  '/Users/demo/scratch/output.html'
)

// 14. Sub-session hyperlink resolution: protocol classification (item:, bot-chat:, bot:, conversation://, dispatch:, orca://bot, strict external-scheme allowlist)
const itemLink = classifyOpenLinkUrl('item:91')
assert.equal(itemLink.kind, 'bot-item')
assert.equal(itemLink.targetId, '91')
assert.equal(classifyOpenLinkUrl('item://64').kind, 'bot-item')
assert.equal(classifyOpenLinkUrl('item://64').targetId, '64')

const botChatLink = classifyOpenLinkUrl('bot-chat:b1/c7f3c9a21')
assert.equal(botChatLink.kind, 'bot-chat')
assert.equal(botChatLink.targetId, 'b1')
assert.equal(botChatLink.secondaryId, 'c7f3c9a21')

const bareBotChat = classifyOpenLinkUrl('bot-chat:chat_only_123')
assert.equal(bareBotChat.kind, 'bot-chat')
assert.equal(bareBotChat.targetId, '')
assert.equal(bareBotChat.secondaryId, 'chat_only_123')

const convLink = classifyOpenLinkUrl('conversation://b22b3073-4d6a-4c6d-8584-f1a81ba13bda')
assert.equal(convLink.kind, 'conversation')
assert.equal(convLink.targetId, 'b22b3073-4d6a-4c6d-8584-f1a81ba13bda')
assert.equal(convLink.secondaryId, 'conversation')
assert.equal(isLikelyLocalFilePathOrLink('conversation://b22b3073.md'), false)

assert.equal(classifyOpenLinkUrl('session://sess_1').kind, 'conversation')
assert.equal(classifyOpenLinkUrl('chat:c_99').kind, 'conversation')
assert.equal(classifyOpenLinkUrl('thread:th_7').kind, 'conversation')
assert.equal(classifyOpenLinkUrl('dispatch:ctx_8ab6b261b459').kind, 'conversation')
assert.equal(classifyOpenLinkUrl('dispatch:ctx_8ab6b261b459').targetId, 'ctx_8ab6b261b459')
assert.equal(classifyOpenLinkUrl('worker:w_42').kind, 'conversation')
assert.equal(classifyOpenLinkUrl('agent-session:as_99').kind, 'conversation')

const wtLink = classifyOpenLinkUrl('worktree:repo-1::/Users/demo/wt')
assert.equal(wtLink.kind, 'worktree')
assert.equal(wtLink.targetId, 'id:repo-1::/Users/demo/wt')
assert.equal(classifyOpenLinkUrl('folder:bot-home-1').kind, 'worktree')
assert.equal(classifyOpenLinkUrl('folder:bot-home-1').targetId, 'folder:bot-home-1')

const orcaLink = classifyOpenLinkUrl('orca://session?hostId=h1&worktreeId=wt1&paneKey=chat:s1')
assert.equal(orcaLink.kind, 'orca')

const parsedOrcaBot = parseOrcaBotDeepLink(
  'orca://bot/pilot?conversation=slack%3AT1%3AC1%3A1.0&botItem=737'
)
assert.deepEqual(parsedOrcaBot, {
  botIdOrHandle: 'pilot',
  conversation: 'slack:T1:C1:1.0',
  botItemNumber: 737
})
assert.equal(parseOrcaBotDeepLink('orca://session?hostId=h1'), null)

const botLink = classifyOpenLinkUrl('bot:bot-42')
assert.equal(botLink.kind, 'bot')
assert.equal(botLink.targetId, 'bot-42')
const remoteBotLink = classifyOpenLinkUrl('bot:bot-42@client:inst-99')
assert.equal(remoteBotLink.kind, 'bot')
assert.equal(remoteBotLink.targetId, 'bot-42')
assert.equal(remoteBotLink.secondaryId, 'client:inst-99')

assert.equal(classifyOpenLinkUrl('#section-2').kind, 'anchor')
assert.equal(classifyOpenLinkUrl('mailto:team@example.com').kind, 'external-scheme')
assert.equal(classifyOpenLinkUrl('tel:+1234567890').kind, 'external-scheme')
assert.equal(classifyOpenLinkUrl('sms:+1234567890').kind, 'external-scheme')

// Strict guard: unknown/internal custom schemes MUST NEVER classify as external-scheme (prevents OS "No options to open with")
for (const blockedScheme of [
  'javascript:alert(1)',
  'task:123',
  'custom-scheme://foo',
  'vscode://file/a',
  'obsidian://open'
]) {
  assert.notEqual(
    classifyOpenLinkUrl(blockedScheme).kind,
    'external-scheme',
    `must not dispatch ${blockedScheme} to OS openLink`
  )
}
assert.equal(classifyOpenLinkUrl('README.md:42').kind, 'local-file')
assert.equal(classifyOpenLinkUrl('<file:///Users/demo/AI Wiki/doc.md#L1-L5>').kind, 'local-file')
assert.equal(classifyOpenLinkUrl('sandbox:///tmp/artifact.pdf').kind, 'local-file')
assert.equal(classifyOpenLinkUrl('https://docs.example.com/guide').kind, 'http')

assert.equal(formatLinkResolutionErrorMessage('Permission denied'), 'Permission denied')
assert.equal(formatLinkResolutionErrorMessage('workspace_selector_not_found'), '')
assert.equal(formatLinkResolutionErrorMessage('Error\n  at foo (node:internal:1:2)'), '')

// 15. Structural wiring guards for sub-session hyperlinks & in-app Bot item/chat navigation
assert.equal(sessionScreenSrc.includes('filePreviewWorktreeSelector'), true)
assert.equal(sessionScreenSrc.includes('resolveWorktreeAnchorForHostAsync'), true)
assert.equal(sessionScreenSrc.includes('resolveTerminalLinkDetailed'), true)
assert.equal(sessionScreenSrc.includes('nativeChatContext'), true)
assert.equal(sessionScreenSrc.includes('openBotItemLinkAsync'), true)
assert.equal(sessionScreenSrc.includes('openBotChatLinkAsync'), true)
assert.equal(sessionScreenSrc.includes('openConversationLinkAsync'), true)
assert.equal(sessionScreenSrc.includes('openOrcaDeepLinkAsync'), true)
assert.equal(sessionScreenSrc.includes('onNavigateTarget'), true)

const botItemsSheetSrc = readFileSync(
  resolve(root, 'entry/src/main/ets/features/bots/BotItemsSheet.ets'),
  'utf8'
)
assert.equal(botItemsSheetSrc.includes('consumePendingOpenItemUid'), true)

const universalPreviewSrc = readFileSync(
  resolve(root, 'entry/src/main/ets/features/preview/UniversalFilePreviewSheet.ets'),
  'utf8'
)
assert.equal(universalPreviewSrc.includes("@Monitor('worktreeSelector'"), true)
assert.equal(universalPreviewSrc.includes('resolveTerminalLinkDetailed'), true)
assert.equal(universalPreviewSrc.includes('openBotItemLinkAsync'), true)
assert.equal(universalPreviewSrc.includes('openBotChatLinkAsync'), true)
assert.equal(universalPreviewSrc.includes('onNavigateTarget'), true)

assert.equal(botGroupSrc.includes('normalizeWorktreeSelector'), true)
assert.equal(botGroupSrc.includes('resolveTerminalLinkDetailed'), true)
assert.equal(botGroupSrc.includes('openBotItemLinkAsync'), true)
assert.equal(botGroupSrc.includes('openBotChatLinkAsync'), true)
assert.equal(botGroupSrc.includes('onNavigateTarget'), true)

const markdownHtmlSrc = readFileSync(
  resolve(root, 'entry/src/main/resources/rawfile/markdown.html'),
  'utf8'
)
assert.equal(markdownHtmlSrc.includes('<([^>\\n]+)>'), true)

console.log('preview-regressions: all checks passed')
