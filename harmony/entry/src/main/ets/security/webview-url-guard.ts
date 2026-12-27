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
