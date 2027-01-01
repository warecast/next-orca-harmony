import { strict as assert } from 'node:assert'
import { readdirSync, readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import {
  isTrustedInternalWantCaller,
  readCallerBundleName
} from '../entry/src/main/ets/security/want-caller-guard.ts'
import {
  consumeReplyNonce,
  registerReplyNonce,
  verifyWidgetCallToken
} from '../entry/src/main/ets/security/local-action-nonce.ts'
import {
  isAllowedBrowserNavigationUrl,
  isAllowedHtmlPreviewRequestUrl,
  isAllowedMarkdownImageUrl,
  isAllowedMarkdownSubresourceUrl,
  isAllowedPdfPreviewUrl,
  isAllowedTailscaleAuthUrl,
  isBlockedLoopbackPortUrl,
  normalizeBrowserTargetUrl
} from '../entry/src/main/ets/security/webview-url-guard.ts'
import { normalizePushGatewayUrl, renderLocalBuildMetadata } from './local-build-metadata.mjs'
import { findForbiddenPublicPaths, findImageMetadataMarkers } from './public-boundary-guard.mjs'

const target = {
  hostId: 'direct:abc123',
  worktreeId: 'wt-1',
  paneKey: 'structured-agent-session-s1',
  botId: ''
}
const now = 1_700_000_000_000
const validNonce = '0123456789abcdef0123456789abcdef'

let records = registerReplyNonce([], validNonce, target, now, 60_000)
assert.equal(records.length, 1)

// Missing, short, or wrong nonce is rejected
assert.equal(consumeReplyNonce(records, '', target, now + 1000).accepted, false)
assert.equal(consumeReplyNonce(records, 'short', target, now + 1000).accepted, false)
assert.equal(
  consumeReplyNonce(records, 'fedcba9876543210fedcba9876543210', target, now + 1000).accepted,
  false
)

// Mismatched route tuple is rejected even with valid nonce
assert.equal(
  consumeReplyNonce(records, validNonce, { ...target, paneKey: 'other-pane' }, now + 1000).accepted,
  false
)

// Expired nonce is rejected and pruned
const expired = consumeReplyNonce(records, validNonce, target, now + 60_001)
assert.equal(expired.accepted, false)
assert.equal(expired.nextRecords.length, 0)

// Valid nonce succeeds once, then replay is rejected
const firstUse = consumeReplyNonce(records, validNonce, target, now + 5000)
assert.equal(firstUse.accepted, true)
assert.equal(firstUse.nextRecords.length, 0)
assert.equal(
  consumeReplyNonce(firstUse.nextRecords, validNonce, target, now + 5001).accepted,
  false
)

// Widget call token validation
const token = 'a1b2c3d4e5f60718293a4b5c6d7e8f90'
assert.equal(verifyWidgetCallToken(token, token), true)
assert.equal(verifyWidgetCallToken(token, ''), false)
assert.equal(verifyWidgetCallToken('', token), false)
assert.equal(verifyWidgetCallToken('short', 'short'), false)
assert.equal(verifyWidgetCallToken(token, 'a1b2c3d4e5f60718293a4b5c6d7e8f91'), false)

// Browser WebView URL normalization & interception
assert.equal(normalizeBrowserTargetUrl('localhost:3000'), 'http://localhost:3000')
assert.equal(normalizeBrowserTargetUrl('192.168.1.5:8080'), 'http://192.168.1.5:8080')
assert.equal(normalizeBrowserTargetUrl('example.com/docs'), 'https://example.com/docs')
assert.equal(normalizeBrowserTargetUrl('file:///etc/passwd'), null)
assert.equal(normalizeBrowserTargetUrl('javascript:alert(1)'), null)
assert.equal(normalizeBrowserTargetUrl('data:text/html,hi'), null)

assert.equal(isAllowedBrowserNavigationUrl('https://example.com'), true)
assert.equal(isAllowedBrowserNavigationUrl('http://localhost:3000'), true)
assert.equal(isAllowedBrowserNavigationUrl('about:blank'), true)
assert.equal(isAllowedBrowserNavigationUrl('file:///data/storage/el2/base/secret'), false)
assert.equal(isAllowedBrowserNavigationUrl('javascript:alert(1)'), false)

// PDF preview WebView strict file URI allowlist
const pdfUri = 'file://io.github.warecast.nextorca/data/storage/el2/base/cache/doc.pdf'
assert.equal(isAllowedPdfPreviewUrl(pdfUri, pdfUri), true)
assert.equal(isAllowedPdfPreviewUrl(`${pdfUri}#page=2`, pdfUri), true)
assert.equal(isAllowedPdfPreviewUrl('about:blank', pdfUri), true)
assert.equal(
  isAllowedPdfPreviewUrl(
    'file://io.github.warecast.nextorca/data/storage/el2/base/files/tailscale/tailscaled.state',
    pdfUri
  ),
  false
)
assert.equal(isAllowedPdfPreviewUrl('https://evil.example.com', pdfUri), false)

// HTML preview & Markdown WebView subresource/image allowlists
assert.equal(isAllowedHtmlPreviewRequestUrl('about:blank'), true)
assert.equal(isAllowedHtmlPreviewRequestUrl('data:text/html,<h1>ok</h1>'), true)
assert.equal(isAllowedHtmlPreviewRequestUrl('data:image/png;base64,iVBORw0KGgo='), true)
assert.equal(isAllowedHtmlPreviewRequestUrl('data:image/svg+xml;base64,PHN2Zz4='), false)
assert.equal(isAllowedHtmlPreviewRequestUrl('https://tracker.example.com/pixel.png'), false)
assert.equal(isAllowedHtmlPreviewRequestUrl('file:///etc/passwd'), false)

assert.equal(isAllowedMarkdownSubresourceUrl('resource://rawfile/markdown.html'), true)
assert.equal(isAllowedMarkdownSubresourceUrl('about:blank'), true)
assert.equal(isAllowedMarkdownSubresourceUrl('data:image/jpeg;base64,/9j/'), true)
assert.equal(isAllowedMarkdownSubresourceUrl('file:///data/storage/el2/base/secret'), false)
assert.equal(isAllowedMarkdownSubresourceUrl('https://evil.example.com/x.png'), false)

assert.equal(isAllowedMarkdownImageUrl('https://example.com/a.png'), true)
assert.equal(isAllowedMarkdownImageUrl('http://localhost:3000/a.png'), true)
assert.equal(isAllowedMarkdownImageUrl('data:image/webp;base64,UklGR'), true)
assert.equal(isAllowedMarkdownImageUrl('data:image/svg+xml;base64,PHN2Zz4='), false)
assert.equal(isAllowedMarkdownImageUrl('file:///data/storage/el2/base/secret.png'), false)
assert.equal(isAllowedMarkdownImageUrl('javascript:alert(1)'), false)

// Tailscale auth URL & loopback tunnel port guard
assert.equal(isAllowedTailscaleAuthUrl('https://login.tailscale.com/a/123'), true)
assert.equal(isAllowedTailscaleAuthUrl('http://login.example.com/a/123'), false)
assert.equal(
  isAllowedTailscaleAuthUrl('http://10.0.0.5:8080/register/abc', 'http://10.0.0.5:8080'),
  true
)
assert.equal(
  isAllowedTailscaleAuthUrl('http://10.0.0.6:8080/register/abc', 'http://10.0.0.5:8080'),
  false
)
assert.equal(isAllowedTailscaleAuthUrl('orca://pair?code=evil'), false)
assert.equal(isAllowedTailscaleAuthUrl('tel:123456'), false)

const blockedPorts = new Set([49123, 50456])
assert.equal(isBlockedLoopbackPortUrl('http://127.0.0.1:49123/', blockedPorts), true)
assert.equal(isBlockedLoopbackPortUrl('http://localhost:50456/api', blockedPorts), true)
assert.equal(isBlockedLoopbackPortUrl('http://[::1]:49123/', blockedPorts), true)
assert.equal(isBlockedLoopbackPortUrl('http://127.0.0.1:3000/', blockedPorts), false)
assert.equal(isBlockedLoopbackPortUrl('https://example.com:49123/', blockedPorts), false)

// Build-time metadata hook validation
assert.equal(normalizePushGatewayUrl(''), '')
assert.equal(normalizePushGatewayUrl('https://push.example.com'), 'https://push.example.com')
assert.throws(() => normalizePushGatewayUrl('http://push.example.com'))
assert.throws(() => normalizePushGatewayUrl('https://push.example.com/path'))
assert.throws(() => normalizePushGatewayUrl('https://push.example.com/'))
assert.ok(renderLocalBuildMetadata({}).includes('export const PUSH_GATEWAY_URL = "";'))
assert.ok(
  renderLocalBuildMetadata({}).includes('export const CLOUDTEST_SHOWCASE_ENABLED: boolean = false;')
)
assert.ok(
  renderLocalBuildMetadata({ HARMONY_CLOUDTEST_SHOWCASE: '0' }).includes(
    'export const CLOUDTEST_SHOWCASE_ENABLED: boolean = false;'
  )
)
assert.ok(
  renderLocalBuildMetadata({ HARMONY_CLOUDTEST_SHOWCASE: '1' }).includes(
    'export const CLOUDTEST_SHOWCASE_ENABLED: boolean = true;'
  )
)

// Enforce strict 7-permission ceiling in module.json5
const moduleJson5 = readFileSync(
  resolve(import.meta.dirname, '../entry/src/main/module.json5'),
  'utf8'
)
const permMatches = [...moduleJson5.matchAll(/name:\s*'ohos\.permission\.([A-Z0-9_]+)'/g)].map(
  (m) => m[1]
)
assert.deepEqual(permMatches.sort(), [
  'ACCESS_BIOMETRIC',
  'DETECT_GESTURE',
  'GET_NETWORK_INFO',
  'INTERNET',
  'MICROPHONE',
  'PRIVACY_WINDOW',
  'VIBRATE'
])

// Boundary guard static checks for prebuilt .so & EXIF markers
assert.equal(findForbiddenPublicPaths(['harmony/entry/libs/arm64-v8a/liborca_tsnet.so']).length, 1)
assert.deepEqual(findImageMetadataMarkers(Buffer.from('abcExif\0\0def', 'latin1')), ['EXIF'])
assert.deepEqual(findImageMetadataMarkers(Buffer.from('clean-jpeg-bytes', 'latin1')), [])

// Static ArkWeb hardening invariants on source files
const harmonyRoot = resolve(import.meta.dirname, '..')
const filePreviewSrc = readFileSync(
  resolve(harmonyRoot, 'entry/src/main/ets/features/files/FilePreviewSheet.ets'),
  'utf8'
)
assert.ok(filePreviewSrc.includes('isRequestGesture'))
assert.ok(filePreviewSrc.includes('isAllowedHtmlPreviewRequestUrl'))
assert.ok(filePreviewSrc.includes('.blockNetwork(true)'))

const mdViewSrc = readFileSync(
  resolve(harmonyRoot, 'entry/src/main/ets/features/markdown/MarkdownMessageView.ets'),
  'utf8'
)
assert.ok(mdViewSrc.includes('.fileAccess(false)'))
assert.ok(mdViewSrc.includes('isAllowedMarkdownSubresourceUrl'))

const termViewSrc = readFileSync(
  resolve(harmonyRoot, 'entry/src/main/ets/features/terminal/TerminalSurfaceView.ets'),
  'utf8'
)
assert.ok(termViewSrc.includes('.fileAccess(false)'))
assert.ok(termViewSrc.includes('.allowWindowOpenMethod(false)'))

const mdHtmlSrc = readFileSync(
  resolve(harmonyRoot, 'entry/src/main/resources/rawfile/markdown.html'),
  'utf8'
)
assert.ok(mdHtmlSrc.includes('MAX_RENDER_DEPTH'))
assert.ok(mdHtmlSrc.includes('isSafeImageUrl'))

// Want caller whitelist checks (guards internal Form/Shortcut/focusApproval parameters)
assert.equal(isTrustedInternalWantCaller('', 'io.github.warecast.nextorca'), true)
assert.equal(isTrustedInternalWantCaller(undefined, 'io.github.warecast.nextorca'), true)
assert.equal(
  isTrustedInternalWantCaller('io.github.warecast.nextorca', 'io.github.warecast.nextorca'),
  true
)
assert.equal(
  isTrustedInternalWantCaller('com.ohos.sceneboard', 'io.github.warecast.nextorca'),
  true
)
assert.equal(
  isTrustedInternalWantCaller('com.huawei.hmos.aidispatchservice', 'io.github.warecast.nextorca'),
  true
)
assert.equal(isTrustedInternalWantCaller('com.ohos.systemui', 'io.github.warecast.nextorca'), true)
assert.equal(
  isTrustedInternalWantCaller('com.huawei.hmos.pushservice', 'io.github.warecast.nextorca'),
  true
)
assert.equal(isTrustedInternalWantCaller('com.evil.attacker', 'io.github.warecast.nextorca'), false)
assert.equal(
  readCallerBundleName({ 'ohos.aafwk.param.callerBundleName': '  com.evil.app  ' }),
  'com.evil.app'
)
assert.equal(readCallerBundleName(undefined), '')

const wantRouterSrc = readFileSync(
  resolve(harmonyRoot, 'entry/src/main/ets/entryability/entry-want-router.ets'),
  'utf8'
)
assert.ok(wantRouterSrc.includes('isTrustedInternalWantCaller('))

// Every Web(...) component must declare onSslErrorEventReceive and invoke handleCancel()
function checkWebSslErrorHandlers(files) {
  const violations = []
  for (const [relPath, source] of Object.entries(files)) {
    const webMatches = [...source.matchAll(/\bWeb\s*\(/g)]
    if (webMatches.length === 0) {
      continue
    }
    const handlerMatches = [...source.matchAll(/\.onSslErrorEventReceive\s*\(/g)]
    if (handlerMatches.length < webMatches.length || !source.includes('.handleCancel()')) {
      violations.push(
        `${relPath}: found ${webMatches.length} Web(s) but ${handlerMatches.length} onSslErrorEventReceive handler(s)`
      )
    }
  }
  return violations
}

// Negative self-test (Prove It Fails)
assert.equal(
  checkWebSslErrorHandlers({ 'bad.ets': "Web({ src: 'https://example.com', controller: c })" })
    .length,
  1
)
assert.equal(
  checkWebSslErrorHandlers({
    'good.ets':
      "Web({ src: 'https://example.com', controller: c }).onSslErrorEventReceive((e) => { e.handler.handleCancel() })"
  }).length,
  0
)

const etsRoot = resolve(harmonyRoot, 'entry/src/main/ets')
const etsFiles = {}
function collectEts(dir, prefix = '') {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = resolve(dir, entry.name)
    const rel = prefix ? `${prefix}/${entry.name}` : entry.name
    if (entry.isDirectory()) {
      collectEts(full, rel)
    } else if (entry.name.endsWith('.ets')) {
      etsFiles[rel] = readFileSync(full, 'utf8')
    }
  }
}
collectEts(etsRoot)
assert.deepEqual(checkWebSslErrorHandlers(etsFiles), [])

console.log('security-guard-regressions: all checks passed')
