export type SecretEnvelopeFormat = 'dot' | 'v1-colon'

export type SecretEnvelopeParts = {
  nonceB64: string
  cipherAndTagB64: string
}

export function encodeSecretEnvelope(
  format: SecretEnvelopeFormat,
  nonceB64: string,
  cipherAndTagB64: string
): string {
  if (format === 'v1-colon') {
    return `v1:${nonceB64}:${cipherAndTagB64}`
  }
  return `${nonceB64}.${cipherAndTagB64}`
}

export function parseSecretEnvelope(
  format: SecretEnvelopeFormat,
  encoded: string
): SecretEnvelopeParts | null {
  if (encoded.length === 0) {
    return null
  }
  if (format === 'v1-colon') {
    const parts = encoded.split(':')
    if (parts.length !== 3 || parts[0] !== 'v1' || parts[1].length === 0 || parts[2].length === 0) {
      return null
    }
    return { nonceB64: parts[1], cipherAndTagB64: parts[2] }
  }
  const parts = encoded.split('.')
  if (parts.length !== 2 || parts[0].length === 0 || parts[1].length === 0) {
    return null
  }
  return { nonceB64: parts[0], cipherAndTagB64: parts[1] }
}
