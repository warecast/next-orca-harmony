const PAIRING_CODE_ONLY = /^(?:orca:\/\/pair\/?(?:\?code=|#)|eyJ)[\w+/-]+={0,2}$/i

/** Strips surrounding quotes, backticks, or angle brackets from copied pairing codes. */
export function stripOuterWrappers(value: string): string {
  let start = 0
  while (start < value.length && `'"\`<`.includes(value.charAt(start))) {
    start += 1
  }
  let end = value.length
  while (end > start && `'"\`>`.includes(value.charAt(end - 1))) {
    end -= 1
  }
  return value.slice(start, end)
}

/** Drops line breaks, spaces, quotes, and `<...>` only when the input is solely a pairing code. */
export function cleanPastedPairingCode(input: string): string {
  const cleaned = stripOuterWrappers(input.replace(/\s+/g, ''))
  return PAIRING_CODE_ONLY.test(cleaned) ? cleaned : input
}
