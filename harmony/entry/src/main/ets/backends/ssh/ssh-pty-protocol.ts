import type { UnifiedAttentionBucket, UnifiedInboxItem } from '../../application/unified-inbox'
import { BACKEND_SSH } from '../core/backend-types'

export const PTY_DEFAULT_COLS = 80
export const PTY_DEFAULT_ROWS = 24
export const PTY_MIN_COLS = 20
export const PTY_MAX_COLS = 400
export const PTY_MIN_ROWS = 8
export const PTY_MAX_ROWS = 200
export const PTY_REPLAY_MAX_CHARS = 256 * 1024

export type PtyDimensions = {
  cols: number
  rows: number
}

export type PtyServerControl = {
  type: 'exit' | 'unknown'
}

export type PtyAttentionState = 'needs_you' | 'working' | 'error' | 'done' | 'idle'

export function normalizePtyDimensions(cols: number, rows: number): PtyDimensions {
  const safeCols =
    Number.isFinite(cols) && cols > 0
      ? Math.max(PTY_MIN_COLS, Math.min(PTY_MAX_COLS, Math.round(cols)))
      : PTY_DEFAULT_COLS
  const safeRows =
    Number.isFinite(rows) && rows > 0
      ? Math.max(PTY_MIN_ROWS, Math.min(PTY_MAX_ROWS, Math.round(rows)))
      : PTY_DEFAULT_ROWS
  return { cols: safeCols, rows: safeRows }
}

export function encodePtyResizeControl(cols: number, rows: number): string {
  const dims = normalizePtyDimensions(cols, rows)
  return JSON.stringify({ type: 'resize', cols: dims.cols, rows: dims.rows })
}

export function encodePtyInputControl(data: string): string {
  return JSON.stringify({ type: 'input', data })
}

export function parsePtyServerControl(raw: string): PtyServerControl {
  const trimmed = raw.trim()
  if (trimmed.length === 0) {
    return { type: 'unknown' }
  }
  try {
    // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: checked for non-null plain object before reading type
    const parsed = JSON.parse(trimmed) as Record<string, string | number | boolean | null> | null
    if (
      parsed !== null &&
      typeof parsed === 'object' &&
      !Array.isArray(parsed) &&
      parsed['type'] === 'exit'
    ) {
      return { type: 'exit' }
    }
  } catch {
    return { type: 'unknown' }
  }
  return { type: 'unknown' }
}

export function projectPtyHostToUnified(
  hostId: string,
  hostName: string,
  endpoint: string,
  attention: PtyAttentionState,
  title: string,
  detail: string,
  activityAt: number,
  connected: boolean
): UnifiedInboxItem {
  const bucket: UnifiedAttentionBucket = connected ? attention : 'idle'
  return {
    key: `${BACKEND_SSH}:${hostId}:pty`,
    backend: BACKEND_SSH,
    hostId,
    hostName,
    title: title || hostName || endpoint,
    subtitle: endpoint,
    preview: detail,
    attention: bucket,
    blockedKind: bucket === 'needs_you' ? 'permission' : '',
    activityAt,
    isFinished: bucket === 'idle' || bucket === 'done',
    workspace: '',
    pane: 'pty',
    terminalAddress: 'pty',
    orcaFeedId: ''
  }
}
