export function isLocalDevOriginUrl(url: string): boolean {
  const match = url
    .trim()
    .toLowerCase()
    .match(/^https?:\/\/(\[[^\]]+\]|[^/:?#]+)/)
  if (!match || !match[1]) {
    return false
  }
  const host = match[1].replace(/^\[|\]$/g, '')
  if (host === 'localhost' || host === '127.0.0.1' || host === '::1') {
    return true
  }
  if (host.startsWith('10.') || host.startsWith('192.168.') || host.startsWith('100.')) {
    return true
  }
  const parts = host.split('.')
  if (parts.length === 4 && parts[0] === '172') {
    const second = Number(parts[1])
    return second >= 16 && second <= 31
  }
  return false
}

export function isAllowedBrowserNavigationUrl(url: string): boolean {
  const trimmed = url.trim()
  if (!trimmed) {
    return false
  }
  const lower = trimmed.toLowerCase()
  return lower === 'about:blank' || lower.startsWith('http://') || lower.startsWith('https://')
}

export function normalizeBrowserTargetUrl(raw: string): string | null {
  const trimmed = raw.trim()
  if (!trimmed) {
    return null
  }
  const lower = trimmed.toLowerCase()
  if (lower.startsWith('http://') || lower.startsWith('https://')) {
    return trimmed
  }
  // Reject explicit non-HTTP(S) schemes such as file://, javascript:, data:, blob:, content://.
  if (/^[a-z][a-z0-9+.-]*:/i.test(trimmed) && !/^[a-z0-9.-]+:\d+(?:\/|$)/i.test(trimmed)) {
    return null
  }
  const probeHttp = `http://${trimmed}`
  if (isLocalDevOriginUrl(probeHttp)) {
    return probeHttp
  }
  return `https://${trimmed}`
}

export function isAllowedPdfPreviewUrl(requestUrl: string, expectedFileUri: string): boolean {
  const req = requestUrl.trim()
  if (!req || req === 'about:blank') {
    return true
  }
  const expected = expectedFileUri.trim()
  if (!expected) {
    return false
  }
  const reqBase = req.split('#')[0]
  const expectedBase = expected.split('#')[0]
  return reqBase === expectedBase
}

const SAFE_DATA_IMAGE_BASE64_RE = /^data:image\/(?:png|jpeg|jpg|gif|webp|bmp);base64,/i

export function isAllowedHtmlPreviewRequestUrl(url: string): boolean {
  const req = url.trim()
  if (!req || req === 'about:blank') {
    return true
  }
  const lower = req.toLowerCase()
  if (lower.startsWith('data:text/html')) {
    return true
  }
  return SAFE_DATA_IMAGE_BASE64_RE.test(req)
}

export function isAllowedMarkdownSubresourceUrl(url: string): boolean {
  const req = url.trim()
  if (!req || req === 'about:blank') {
    return true
  }
  if (req.startsWith('resource://rawfile/markdown.html')) {
    return true
  }
  return SAFE_DATA_IMAGE_BASE64_RE.test(req)
}

export function isAllowedMarkdownImageUrl(url: string): boolean {
  const req = url.trim()
  if (!req) {
    return false
  }
  const lower = req.toLowerCase()
  if (lower.startsWith('https://') || lower.startsWith('http://')) {
    return true
  }
  return SAFE_DATA_IMAGE_BASE64_RE.test(req)
}

function parseHttpOrigin(
  raw: string
): { scheme: string; host: string; port: number; origin: string } | null {
  const match = raw.trim().match(/^(https?):\/\/(\[[^\]]+\]|[^/:?#]+)(?::(\d{1,5}))?(?:[/?#]|$)/i)
  if (!match || !match[1] || !match[2]) {
    return null
  }
  const scheme = match[1].toLowerCase()
  const host = match[2].toLowerCase()
  const port = match[3] ? Number(match[3]) : scheme === 'https' ? 443 : 80
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    return null
  }
  const isDefaultPort = (scheme === 'https' && port === 443) || (scheme === 'http' && port === 80)
  return {
    scheme,
    host,
    port,
    origin: isDefaultPort ? `${scheme}://${host}` : `${scheme}://${host}:${port}`
  }
}

function hasWhitespaceOrControl(value: string): boolean {
  for (let i = 0; i < value.length; i++) {
    const code = value.charCodeAt(i)
    if (code <= 0x20 || code === 0x7f) {
      return true
    }
  }
  return /\s/.test(value)
}

export function isAllowedTailscaleAuthUrl(url: string, configuredControlUrl: string = ''): boolean {
  const trimmed = url.trim()
  if (!trimmed || hasWhitespaceOrControl(trimmed)) {
    return false
  }
  const target = parseHttpOrigin(trimmed)
  if (!target) {
    return false
  }
  if (target.scheme === 'https') {
    return true
  }
  if (target.scheme === 'http' && configuredControlUrl.trim().length > 0) {
    const control = parseHttpOrigin(configuredControlUrl)
    return control !== null && control.scheme === 'http' && control.origin === target.origin
  }
  return false
}

export function isBlockedLoopbackPortUrl(url: string, blockedPorts: ReadonlySet<number>): boolean {
  if (blockedPorts.size === 0) {
    return false
  }
  const parsed = parseHttpOrigin(url)
  if (!parsed) {
    return false
  }
  const bareHost = parsed.host.replace(/^\[|\]$/g, '')
  if (bareHost !== '127.0.0.1' && bareHost !== 'localhost' && bareHost !== '::1') {
    return false
  }
  return blockedPorts.has(parsed.port)
}
