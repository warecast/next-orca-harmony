import { strict as assert } from 'node:assert'
import {
  consumeReplyNonce,
  registerReplyNonce,
  verifyWidgetCallToken
} from '../entry/src/main/ets/security/local-action-nonce.ts'
import {
  isAllowedBrowserNavigationUrl,
  isAllowedPdfPreviewUrl,
  normalizeBrowserTargetUrl
} from '../entry/src/main/ets/security/webview-url-guard.ts'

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

console.log('security-guard-regressions: all checks passed')
