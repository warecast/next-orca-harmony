export type OscNotificationEvent = {
  code: '9' | '99' | '777'
  title: string
  body: string
  urgency: 'normal' | 'critical'
  observedAt: number
}

const MAX_OSC_TITLE_CHARS = 256
const MAX_OSC_NOTIFY_CHARS = 512

export function parseOscNotificationPayload(
  code: '9' | '99' | '777',
  body: string,
  nowMs: number = 0
): OscNotificationEvent | null {
  const trimmed = body.trim()
  if (trimmed.length === 0) {
    return null
  }
  if (code === '9') {
    // Ignore iTerm2 progress sequences (9;4;...)
    if (trimmed.startsWith('4;')) {
      return null
    }
    return {
      code: '9',
      title: '',
      body: trimmed.slice(0, MAX_OSC_NOTIFY_CHARS),
      urgency: 'normal',
      observedAt: nowMs
    }
  }
  if (code === '777') {
    // Format: notify;<title>;<body>
    const parts = trimmed.split(';')
    if (parts.length < 2 || parts[0].trim().toLowerCase() !== 'notify') {
      return null
    }
    const title = (parts[1] ?? '').trim().slice(0, MAX_OSC_TITLE_CHARS)
    const msg = parts.slice(2).join(';').trim().slice(0, MAX_OSC_NOTIFY_CHARS)
    if (title.length === 0 && msg.length === 0) {
      return null
    }
    return {
      code: '777',
      title,
      body: msg,
      urgency: 'normal',
      observedAt: nowMs
    }
  }
  // OSC 99 (kitty desktop notification): <meta>;<payload>
  const sep = trimmed.indexOf(';')
  if (sep === -1) {
    return {
      code: '99',
      title: '',
      body: trimmed.slice(0, MAX_OSC_NOTIFY_CHARS),
      urgency: 'normal',
      observedAt: nowMs
    }
  }
  const meta = trimmed.slice(0, sep)
  const payload = trimmed
    .slice(sep + 1)
    .trim()
    .slice(0, MAX_OSC_NOTIFY_CHARS)
  if (payload.length === 0) {
    return null
  }
  const isTitle = /(?:^|:)p=title(?:$|:)/.test(meta)
  const isCritical = /(?:^|:)u=2(?:$|:)/.test(meta)
  return {
    code: '99',
    title: isTitle ? payload.slice(0, MAX_OSC_TITLE_CHARS) : '',
    body: isTitle ? '' : payload,
    urgency: isCritical ? 'critical' : 'normal',
    observedAt: nowMs
  }
}
