export type ParsedPreferencesJson<T> = {
  value: T
  corrupted: boolean
}

/**
 * Parses a JSON string stored in Preferences without throwing.
 * Empty strings return `{ value: fallback, corrupted: false }` so unset keys are not treated as corrupt.
 */
export function parsePreferencesJsonSafe<T>(raw: string, fallback: T): ParsedPreferencesJson<T> {
  const trimmed = raw.trim()
  if (trimmed.length === 0) {
    return { value: fallback, corrupted: false }
  }
  try {
    // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: JSON.parse returns untyped data; callers supply the expected preference shape and fallback.
    const parsed = JSON.parse(trimmed) as T
    if (parsed === null || parsed === undefined) {
      return { value: fallback, corrupted: false }
    }
    return { value: parsed, corrupted: false }
  } catch {
    return { value: fallback, corrupted: true }
  }
}
