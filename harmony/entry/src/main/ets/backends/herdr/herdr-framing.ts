export const HERDR_FRAME_HEADER_BYTES = 9
export const HERDR_MAX_PAYLOAD_BYTES = 16 * 1024 * 1024

export const HERDR_KIND_DATA = 0
export const HERDR_KIND_CREDIT = 1
export const HERDR_KIND_CLOSE = 2
export const HERDR_KIND_RESIZE = 3
export const HERDR_KIND_FOCUS = 4
export const HERDR_KIND_FACTS = 5
export const HERDR_KIND_AUTOMATIC_INPUT = 6
export const HERDR_KIND_SIZE_CONTROL = 7

export type HerdrDecodedFrame = {
  channel: number
  kind: number
  payload: Uint8Array
}

export type HerdrGridSize = {
  cols: number
  rows: number
}

export function encodeHerdrFrame(channel: number, kind: number, payload: Uint8Array): Uint8Array {
  if (payload.byteLength > HERDR_MAX_PAYLOAD_BYTES) {
    throw new Error(`Herdr frame payload exceeds 16 MiB limit: ${payload.byteLength}`)
  }
  const out = new Uint8Array(HERDR_FRAME_HEADER_BYTES + payload.byteLength)
  const view = new DataView(out.buffer, out.byteOffset, out.byteLength)
  view.setUint32(0, channel >>> 0, true)
  out[4] = kind & 0xff
  view.setUint32(5, payload.byteLength >>> 0, true)
  if (payload.byteLength > 0) {
    out.set(payload, HERDR_FRAME_HEADER_BYTES)
  }
  return out
}

export function decodeHerdrFrame(raw: Uint8Array): HerdrDecodedFrame | null {
  if (raw.byteLength < HERDR_FRAME_HEADER_BYTES) {
    return null
  }
  const view = new DataView(raw.buffer, raw.byteOffset, raw.byteLength)
  const channel = view.getUint32(0, true)
  const kind = raw[4]
  const length = view.getUint32(5, true)
  if (length > HERDR_MAX_PAYLOAD_BYTES) {
    return null
  }
  if (raw.byteLength !== HERDR_FRAME_HEADER_BYTES + length) {
    return null
  }
  const payload = raw.subarray(HERDR_FRAME_HEADER_BYTES, raw.byteLength)
  return { channel, kind, payload }
}

export function encodeHerdrResizePayload(cols: number, rows: number): Uint8Array {
  const safeCols = Math.max(1, Math.min(65535, Math.floor(cols)))
  const safeRows = Math.max(1, Math.min(65535, Math.floor(rows)))
  const buf = new Uint8Array(4)
  const view = new DataView(buf.buffer)
  view.setUint16(0, safeCols, true)
  view.setUint16(2, safeRows, true)
  return buf
}

export function decodeHerdrResizePayload(payload: Uint8Array): HerdrGridSize | null {
  if (payload.byteLength < 4) {
    return null
  }
  const view = new DataView(payload.buffer, payload.byteOffset, payload.byteLength)
  const cols = view.getUint16(0, true)
  const rows = view.getUint16(2, true)
  if (cols <= 0 || rows <= 0) {
    return null
  }
  return { cols, rows }
}

export function encodeHerdrCreditPayload(bytes: number): Uint8Array {
  const safeBytes = Math.max(0, Math.min(0xffffffff, Math.floor(bytes)))
  const buf = new Uint8Array(4)
  new DataView(buf.buffer).setUint32(0, safeBytes >>> 0, true)
  return buf
}

export function encodeHerdrFocusPayload(focused: boolean): Uint8Array {
  const buf = new Uint8Array(1)
  buf[0] = focused ? 1 : 0
  return buf
}

export class SingleFlightGenerationGuard {
  private current = 0

  next(): number {
    this.current += 1
    return this.current
  }

  isCurrent(generation: number): boolean {
    return generation > 0 && generation === this.current
  }

  invalidate(): void {
    this.current += 1
  }
}
