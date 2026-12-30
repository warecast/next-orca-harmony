import type { UnifiedAttentionBucket, UnifiedInboxItem } from '../../application/unified-inbox'
export {
  type RexApcEvent,
  type RexFilterResult,
  RexTerminalStreamFilter
} from './rex-stream-filter'

export const REX_API_REVISION = 31
export const REX_CONTROL_SUBPROTOCOL = 'rex.control.v1'
export const REX_DATA_TERMINAL_SUBPROTOCOL = 'rex.data.terminal.v1'
export const REX_TERMINAL_CREATOR = 'com.superlogical.terminal'
export const REX_TERMINAL_DATA_REF = 'terminal'

export const REX_DATA_FRAME_HELLO = 0x01
export const REX_DATA_FRAME_WELCOME = 0x81
export const REX_DATA_FRAME_REJECT = 0x82
export const REX_DATA_TICKET_BYTES = 16
export const REX_DATA_WELCOME_BYTES = 32
export const REX_DATA_REJECT_BYTES = 2

export type RexSessionSummary = {
  sessionId: string
  label: string
  windowCount: number
  blockCount: number
  activeWindowId: string
}

export type RexBlockSummary = {
  sessionId: string
  windowId: string
  windowLabel: string
  blockId: string
  label: string
  creatorName: string
  flavor: string
  title: string
  cwd: string
  focused: boolean
  statusState: string
  statusKind: string
  statusMsg: string
}

export type RexDataWelcome = {
  reconnectTokenHex: string
  resumeMs: number
  channelNonce: string
}

export type RexDataReject = {
  reason: number
  label: string
}

const REJECT_LABELS = [
  'unknown',
  'invalid_hello',
  'invalid_ticket',
  'expired_ticket',
  'subprotocol_mismatch',
  'block_closed',
  'unauthorized',
  'limit_exceeded'
]

export function encodeRexHello(clientName: string = 'PodPilot'): string {
  return JSON.stringify({
    type: 'hello',
    api_revision: REX_API_REVISION,
    client: {
      name: clientName,
      platform: 'harmonyos'
    }
  })
}

export function encodeRexBootstrapRequest(id: string, preferredSessionId: string = ''): string {
  const payload: Record<string, string> = { event_scope: 'all' }
  if (preferredSessionId.trim().length > 0) {
    payload['preferred_session_id'] = preferredSessionId.trim()
  }
  return JSON.stringify({
    type: 'request',
    id,
    method: 'session.bootstrap',
    payload
  })
}

export function encodeRexDataConnectRequest(
  id: string,
  sessionId: string,
  blockId: string,
  dataRefId: string = REX_TERMINAL_DATA_REF,
  subprotocol: string = REX_DATA_TERMINAL_SUBPROTOCOL
): string {
  return JSON.stringify({
    type: 'request',
    id,
    method: 'data.connect',
    payload: {
      session_id: sessionId,
      block_id: blockId,
      data_ref_id: dataRefId,
      subprotocol
    }
  })
}

export function encodeRexBlockMethodRequest(
  id: string,
  sessionId: string,
  blockId: string,
  method: string,
  args: Record<string, string | number | boolean>
): string {
  return JSON.stringify({
    type: 'request',
    id,
    method: 'block.method',
    payload: {
      session_id: sessionId,
      block_id: blockId,
      method,
      args
    }
  })
}

export function decodeBase64Url16(ticket: string): Uint8Array | null {
  const clean = ticket.trim()
  if (clean.length !== 22) {
    return null
  }
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_'
  const out = new Uint8Array(REX_DATA_TICKET_BYTES)
  let acc = 0
  let bits = 0
  let idx = 0
  for (let i = 0; i < clean.length; i++) {
    const val = alphabet.indexOf(clean.charAt(i))
    if (val === -1) {
      return null
    }
    acc = (acc << 6) | val
    bits += 6
    if (bits >= 8) {
      bits -= 8
      if (idx < REX_DATA_TICKET_BYTES) {
        out[idx++] = (acc >> bits) & 0xff
      }
    }
  }
  return idx === REX_DATA_TICKET_BYTES ? out : null
}

export function encodeRexDataHello(ticket: string): Uint8Array | null {
  const raw = decodeBase64Url16(ticket)
  if (!raw) {
    return null
  }
  const frame = new Uint8Array(1 + REX_DATA_TICKET_BYTES)
  frame[0] = REX_DATA_FRAME_HELLO
  frame.set(raw, 1)
  return frame
}

function uint64LeToDecimal(bytes: Uint8Array, offset: number): string {
  // Exact decimal conversion without BigInt so ArkTS/JS runtimes stay consistent.
  const digits: number[] = [0]
  for (let i = offset + 7; i >= offset; i--) {
    let carry = bytes[i] & 0xff
    for (let j = 0; j < digits.length; j++) {
      const val = digits[j] * 256 + carry
      digits[j] = val % 10
      carry = Math.floor(val / 10)
    }
    while (carry > 0) {
      digits.push(carry % 10)
      carry = Math.floor(carry / 10)
    }
  }
  let out = ''
  for (let j = digits.length - 1; j >= 0; j--) {
    out += String(digits[j])
  }
  return out
}

export function parseRexDataWelcome(frame: Uint8Array): RexDataWelcome | null {
  if (frame.byteLength !== REX_DATA_WELCOME_BYTES || frame[0] !== REX_DATA_FRAME_WELCOME) {
    return null
  }
  let tokenHex = ''
  for (let i = 1; i <= 16; i++) {
    tokenHex += frame[i].toString(16).padStart(2, '0')
  }
  const resumeMs = (frame[20] | (frame[21] << 8) | (frame[22] << 16) | (frame[23] << 24)) >>> 0
  return {
    reconnectTokenHex: tokenHex,
    resumeMs,
    channelNonce: uint64LeToDecimal(frame, 24)
  }
}

export function parseRexDataReject(frame: Uint8Array): RexDataReject | null {
  if (frame.byteLength !== REX_DATA_REJECT_BYTES || frame[0] !== REX_DATA_FRAME_REJECT) {
    return null
  }
  const reason = frame[1] & 0xff
  const label = reason < REJECT_LABELS.length ? REJECT_LABELS[reason] : 'unknown'
  return { reason, label }
}

export function classifyRexAttention(block: RexBlockSummary): UnifiedAttentionBucket {
  const s = block.statusState.trim().toLowerCase()
  if (
    s === 'blocked' ||
    s === 'waiting' ||
    s === 'permission' ||
    s === 'needs-input' ||
    s === 'needs_you'
  ) {
    return 'needs_you'
  }
  if (s === 'working' || s === 'running' || s === 'busy') {
    return 'working'
  }
  if (s === 'error' || s === 'failed') {
    return 'error'
  }
  if (s === 'done' || s === 'completed') {
    return 'done'
  }
  return 'idle'
}

export function projectRexBlockToUnified(
  hostId: string,
  hostName: string,
  block: RexBlockSummary,
  activityAt: number
): UnifiedInboxItem {
  const attention = classifyRexAttention(block)
  return {
    key: `rex:${hostId}:${block.sessionId}/${block.blockId}`,
    backend: 'rex',
    hostId,
    hostName,
    title: block.title || block.label || block.blockId,
    subtitle: block.windowLabel || block.sessionId,
    preview: block.statusMsg || block.cwd || '',
    attention,
    blockedKind: block.statusKind,
    activityAt,
    isFinished: false,
    workspace: block.sessionId,
    pane: block.blockId,
    terminalAddress: `${block.sessionId}/${block.blockId}`,
    orcaFeedId: '',
    agentType: block.flavor || '',
    cwd: block.cwd || ''
  }
}
