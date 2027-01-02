const HTTP_URL_RE = /^(https?):\/\/(\[[^\]]+\]|[^/:?#\s]+)(?::(\d{1,5}))?(?:[/?#].*)?$/i

function hasControlOrWhitespace(value: string): boolean {
  for (let i = 0; i < value.length; i += 1) {
    const code = value.charCodeAt(i)
    if (code <= 0x20 || code === 0x7f) {
      return true
    }
  }
  return /\s/.test(value)
}

function hasValidHost(rawHost: string): boolean {
  if (!rawHost) {
    return false
  }
  if (rawHost.startsWith('[') && rawHost.endsWith(']')) {
    const inner = rawHost.slice(1, -1)
    return inner.length > 0 && /^[0-9a-f:.]+$/i.test(inner)
  }
  if (
    rawHost.includes('@') ||
    rawHost.includes('\\') ||
    rawHost.startsWith('.') ||
    rawHost.endsWith('.') ||
    rawHost.includes('..')
  ) {
    return false
  }
  return true
}

export function sanitizeExternalHttpUrl(raw: string): string | null {
  const trimmed = raw.trim()
  if (!trimmed || hasControlOrWhitespace(trimmed)) {
    return null
  }
  const match = HTTP_URL_RE.exec(trimmed)
  if (!match || !match[1] || !match[2]) {
    return null
  }
  if (!hasValidHost(match[2])) {
    return null
  }
  if (match[3]) {
    const port = Number(match[3])
    if (!Number.isInteger(port) || port < 1 || port > 65535) {
      return null
    }
  }
  return trimmed
}
