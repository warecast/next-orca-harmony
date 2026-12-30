function isOctalDigit(code: number): boolean {
  return code >= 0x30 && code <= 0x37
}

export function encodeUtf8String(text: string): Uint8Array {
  const bytes: number[] = []
  for (let i = 0; i < text.length; i++) {
    let code = text.charCodeAt(i)
    if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length) {
      const next = text.charCodeAt(i + 1)
      if (next >= 0xdc00 && next <= 0xdfff) {
        code = 0x10000 + ((code - 0xd800) << 10) + (next - 0xdc00)
        i += 1
      }
    }
    if (code <= 0x7f) {
      bytes.push(code)
    } else if (code <= 0x7ff) {
      bytes.push(0xc0 | (code >> 6), 0x80 | (code & 0x3f))
    } else if (code <= 0xffff) {
      bytes.push(0xe0 | (code >> 12), 0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f))
    } else {
      bytes.push(
        0xf0 | (code >> 18),
        0x80 | ((code >> 12) & 0x3f),
        0x80 | ((code >> 6) & 0x3f),
        0x80 | (code & 0x3f)
      )
    }
  }
  return new Uint8Array(bytes)
}

export function decodeUtf8Bytes(bytes: Uint8Array): string {
  let out = ''
  let i = 0
  while (i < bytes.length) {
    const b0 = bytes[i]
    if (b0 < 0x80) {
      out += String.fromCharCode(b0)
      i += 1
      continue
    }
    if ((b0 & 0xe0) === 0xc0 && i + 1 < bytes.length) {
      const b1 = bytes[i + 1]
      if ((b1 & 0xc0) === 0x80) {
        out += String.fromCharCode(((b0 & 0x1f) << 6) | (b1 & 0x3f))
        i += 2
        continue
      }
    }
    if ((b0 & 0xf0) === 0xe0 && i + 2 < bytes.length) {
      const b1 = bytes[i + 1]
      const b2 = bytes[i + 2]
      if ((b1 & 0xc0) === 0x80 && (b2 & 0xc0) === 0x80) {
        out += String.fromCharCode(((b0 & 0x0f) << 12) | ((b1 & 0x3f) << 6) | (b2 & 0x3f))
        i += 3
        continue
      }
    }
    if ((b0 & 0xf8) === 0xf0 && i + 3 < bytes.length) {
      const b1 = bytes[i + 1]
      const b2 = bytes[i + 2]
      const b3 = bytes[i + 3]
      if ((b1 & 0xc0) === 0x80 && (b2 & 0xc0) === 0x80 && (b3 & 0xc0) === 0x80) {
        const cp =
          ((b0 & 0x07) << 18) | ((b1 & 0x3f) << 12) | ((b2 & 0x3f) << 6) | ((b3 & 0x3f) - 0x10000)
        out += String.fromCharCode(0xd800 + (cp >> 10), 0xdc00 + (cp & 0x3ff))
        i += 4
        continue
      }
    }
    out += '\ufffd'
    i += 1
  }
  return out
}

export function unescapeTmuxOctalBytes(escaped: string): Uint8Array {
  const out: number[] = []
  let i = 0
  while (i < escaped.length) {
    const ch = escaped.charCodeAt(i)
    if (
      ch === 0x5c &&
      i + 3 < escaped.length &&
      isOctalDigit(escaped.charCodeAt(i + 1)) &&
      isOctalDigit(escaped.charCodeAt(i + 2)) &&
      isOctalDigit(escaped.charCodeAt(i + 3))
    ) {
      const value =
        (escaped.charCodeAt(i + 1) - 0x30) * 64 +
        (escaped.charCodeAt(i + 2) - 0x30) * 8 +
        (escaped.charCodeAt(i + 3) - 0x30)
      out.push(value & 0xff)
      i += 4
      continue
    }
    if (ch <= 0x7f) {
      out.push(ch)
    } else {
      const encoded = encodeUtf8String(escaped[i])
      for (let j = 0; j < encoded.length; j++) {
        out.push(encoded[j])
      }
    }
    i += 1
  }
  return new Uint8Array(out)
}

export function unescapeTmuxOctal(escaped: string): string {
  return decodeUtf8Bytes(unescapeTmuxOctalBytes(escaped))
}

function toHexPair(byte: number): string {
  return (byte & 0xff).toString(16).padStart(2, '0')
}

export function encodeTmuxSendKeysHex(
  paneId: string,
  text: string,
  maxBytesPerCmd: number = 128
): string[] {
  if (text.length === 0 || paneId.trim().length === 0) {
    return []
  }
  const bytes = encodeUtf8String(text)
  const chunkSize = Math.max(1, maxBytesPerCmd)
  const cmds: string[] = []
  const target = paneId.trim()
  for (let i = 0; i < bytes.length; i += chunkSize) {
    const end = Math.min(bytes.length, i + chunkSize)
    const pairs: string[] = []
    for (let j = i; j < end; j++) {
      pairs.push(toHexPair(bytes[j]))
    }
    cmds.push(`send-keys -H -t ${target} ${pairs.join(' ')}`)
  }
  return cmds
}

/** Strips control chars and single-quotes an argument safely for tmux control-mode commands. */
export function quoteTmuxArg(value: string): string {
  const cleaned = value.replace(/[\r\n\0]/g, '').trim()
  return `'${cleaned.replace(/'/g, "'\\''")}'`
}
