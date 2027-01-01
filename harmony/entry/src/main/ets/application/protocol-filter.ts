export type ProtocolFilterKind = 'orca' | 'herdr' | 'rex' | 'tmux' | 'ssh'

export const ALL_PROTOCOL_KINDS: ProtocolFilterKind[] = ['orca', 'herdr', 'rex', 'tmux', 'ssh']

const KNOWN_PROTOCOL_KINDS: ReadonlySet<string> = new Set<string>(ALL_PROTOCOL_KINDS)

function normalizeKind(kind: string): string {
  return kind.trim().toLowerCase()
}

export function isKnownProtocolKind(value: string): value is ProtocolFilterKind {
  return KNOWN_PROTOCOL_KINDS.has(value)
}

export function normalizeHiddenProtocols(
  raw: object | string | number | boolean | null | undefined
): string[] {
  if (!Array.isArray(raw)) {
    return []
  }
  const seen = new Set<string>()
  for (let i = 0; i < raw.length; i++) {
    const item: string | number | boolean | object | null | undefined = raw[i]
    if (typeof item !== 'string') {
      continue
    }
    const clean = normalizeKind(item)
    if (isKnownProtocolKind(clean)) {
      seen.add(clean)
    }
  }
  const out: string[] = []
  for (let i = 0; i < ALL_PROTOCOL_KINDS.length; i++) {
    const kind = ALL_PROTOCOL_KINDS[i]
    if (seen.has(kind)) {
      out.push(kind)
    }
  }
  return out
}

export function isProtocolVisible(kind: string, hidden: readonly string[]): boolean {
  if (hidden.length === 0) {
    return true
  }
  const clean = normalizeKind(kind)
  if (clean.length === 0) {
    return true
  }
  for (let i = 0; i < hidden.length; i++) {
    if (normalizeKind(hidden[i]) === clean) {
      return false
    }
  }
  return true
}

export function toggleProtocolHidden(hidden: readonly string[], kind: string): string[] {
  const normalized = normalizeHiddenProtocols(hidden)
  const clean = normalizeKind(kind)
  if (!isKnownProtocolKind(clean)) {
    return normalized
  }
  if (normalized.includes(clean)) {
    return normalized.filter((item: string) => item !== clean)
  }
  return normalizeHiddenProtocols(normalized.concat([clean]))
}
