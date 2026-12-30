import type { UnifiedAttentionBucket, UnifiedInboxItem } from '../../application/unified-inbox'
import { BACKEND_TMUX } from '../core/backend-types'
import { abbreviatePath } from '../core/ssh-host-config'
import { osc7501StateToAttention, type Osc7501StatusEvent } from '../core/terminal-osc-parse'

export const TMUX_LIST_SESSIONS_CMD =
  "list-sessions -F '#{session_id}\t#{session_name}\t#{session_windows}\t#{session_attached}'"
export const TMUX_LIST_WINDOWS_CMD =
  "list-windows -a -F '#{session_id}\t#{window_id}\t#{window_index}\t#{window_name}\t#{window_active}\t#{window_bell_flag}\t#{window_activity_flag}\t#{window_silence_flag}\t#{window_layout}'"
export const TMUX_LIST_PANES_CMD =
  "list-panes -a -F '#{session_id}\t#{window_id}\t#{pane_id}\t#{pane_index}\t#{pane_title}\t#{pane_current_command}\t#{pane_current_path}\t#{pane_width}\t#{pane_height}\t#{pane_left}\t#{pane_top}\t#{pane_active}'"

export type TmuxSessionInfo = {
  sessionId: string
  name: string
  windows: number
  attached: boolean
}

export type TmuxWindowInfo = {
  sessionId: string
  windowId: string
  index: number
  name: string
  active: boolean
  bellFlag: boolean
  activityFlag: boolean
  silenceFlag: boolean
  layout: string
}

export type TmuxPaneInfo = {
  sessionId: string
  windowId: string
  paneId: string
  index: number
  title: string
  currentCommand: string
  currentPath: string
  width: number
  height: number
  left: number
  top: number
  active: boolean
  status: Osc7501StatusEvent | null
}

export type TmuxPaneRect = {
  paneId: string
  index: number
  command: string
  x: number
  y: number
  w: number
  h: number
  active: boolean
  attention: UnifiedAttentionBucket
}

export function parseTmuxSessionsOutput(lines: readonly string[]): TmuxSessionInfo[] {
  const out: TmuxSessionInfo[] = []
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim()
    if (line.length === 0) {
      continue
    }
    const cols = line.split('\t')
    if (cols.length < 4 || cols[0].length === 0) {
      continue
    }
    out.push({
      sessionId: cols[0],
      name: cols[1] || cols[0],
      windows: Number(cols[2]) || 0,
      attached: cols[3] === '1'
    })
  }
  return out
}

export function parseTmuxWindowsOutput(lines: readonly string[]): TmuxWindowInfo[] {
  const out: TmuxWindowInfo[] = []
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim()
    if (line.length === 0) {
      continue
    }
    const cols = line.split('\t')
    if (cols.length < 9 || cols[1].length === 0) {
      continue
    }
    out.push({
      sessionId: cols[0],
      windowId: cols[1],
      index: Number(cols[2]) || 0,
      name: cols[3] || cols[1],
      active: cols[4] === '1',
      bellFlag: cols[5] === '1',
      activityFlag: cols[6] === '1',
      silenceFlag: cols[7] === '1',
      layout: cols[8]
    })
  }
  return out
}

export function parseTmuxPanesOutput(lines: readonly string[]): TmuxPaneInfo[] {
  const out: TmuxPaneInfo[] = []
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim()
    if (line.length === 0) {
      continue
    }
    const cols = line.split('\t')
    if (cols.length < 12 || cols[2].length === 0) {
      continue
    }
    out.push({
      sessionId: cols[0],
      windowId: cols[1],
      paneId: cols[2],
      index: Number(cols[3]) || 0,
      title: cols[4] || '',
      currentCommand: cols[5] || '',
      currentPath: cols[6] || '',
      width: Math.max(1, Number(cols[7]) || 80),
      height: Math.max(1, Number(cols[8]) || 24),
      left: Math.max(0, Number(cols[9]) || 0),
      top: Math.max(0, Number(cols[10]) || 0),
      active: cols[11] === '1',
      status: null
    })
  }
  return out
}

export function classifyTmuxPaneAttention(
  pane: TmuxPaneInfo,
  win?: TmuxWindowInfo
): UnifiedAttentionBucket {
  if (pane.status !== null) {
    return osc7501StateToAttention(pane.status.state)
  }
  if (win && win.bellFlag) {
    return 'needs_you'
  }
  if (win && win.activityFlag) {
    return 'working'
  }
  return 'idle'
}

export function computeNormalizedPaneRects(
  panes: readonly TmuxPaneInfo[],
  win?: TmuxWindowInfo
): TmuxPaneRect[] {
  if (panes.length === 0) {
    return []
  }
  let maxRight = 1
  let maxBottom = 1
  for (let i = 0; i < panes.length; i++) {
    const p = panes[i]
    maxRight = Math.max(maxRight, p.left + p.width)
    maxBottom = Math.max(maxBottom, p.top + p.height)
  }
  const rects: TmuxPaneRect[] = []
  for (let i = 0; i < panes.length; i++) {
    const p = panes[i]
    rects.push({
      paneId: p.paneId,
      index: p.index,
      command: p.currentCommand || p.title || p.paneId,
      x: p.left / maxRight,
      y: p.top / maxBottom,
      w: p.width / maxRight,
      h: p.height / maxBottom,
      active: p.active,
      attention: classifyTmuxPaneAttention(p, win)
    })
  }
  return rects
}

export function projectTmuxPaneToUnified(
  hostId: string,
  hostName: string,
  pane: TmuxPaneInfo,
  win?: TmuxWindowInfo,
  session?: TmuxSessionInfo
): UnifiedInboxItem {
  const sessionLabel = session ? session.name : pane.sessionId
  const winLabel = win ? `${win.index}:${win.name}` : pane.windowId
  const cwdShort = abbreviatePath(pane.currentPath)
  const subtitleBase = `${sessionLabel} · ${winLabel} · ${pane.paneId}`
  const subtitle = cwdShort.length > 0 ? `${subtitleBase} · ${cwdShort}` : subtitleBase
  const preview =
    pane.status && pane.status.msg.length > 0
      ? pane.status.msg
      : win && win.bellFlag
        ? 'bell'
        : win && win.activityFlag
          ? 'activity'
          : ''
  return {
    key: `tmux:${hostId}:${pane.paneId}`,
    backend: BACKEND_TMUX,
    hostId,
    hostName,
    title: pane.currentCommand || pane.title || pane.paneId,
    subtitle,
    preview,
    attention: classifyTmuxPaneAttention(pane, win),
    blockedKind: pane.status ? pane.status.kind : win && win.bellFlag ? 'bell' : '',
    activityAt: pane.status ? pane.status.observedAt : 0,
    isFinished: false,
    workspace: sessionLabel,
    pane: pane.paneId,
    terminalAddress: pane.paneId,
    orcaFeedId: '',
    agentType: pane.currentCommand || '',
    cwd: cwdShort
  }
}

function attentionRank(bucket: UnifiedAttentionBucket): number {
  if (bucket === 'needs_you') {
    return 0
  }
  if (bucket === 'working') {
    return 1
  }
  if (bucket === 'error') {
    return 2
  }
  if (bucket === 'done') {
    return 3
  }
  return 4
}

export function sortTmuxPanesForInbox(
  panes: readonly TmuxPaneInfo[],
  windowsById: Map<string, TmuxWindowInfo>
): TmuxPaneInfo[] {
  const copy = panes.slice()
  copy.sort((a: TmuxPaneInfo, b: TmuxPaneInfo): number => {
    const ra = attentionRank(classifyTmuxPaneAttention(a, windowsById.get(a.windowId)))
    const rb = attentionRank(classifyTmuxPaneAttention(b, windowsById.get(b.windowId)))
    if (ra !== rb) {
      return ra - rb
    }
    if (a.active !== b.active) {
      return a.active ? -1 : 1
    }
    const ta = a.status ? a.status.observedAt : 0
    const tb = b.status ? b.status.observedAt : 0
    if (tb !== ta) {
      return tb - ta
    }
    return a.paneId < b.paneId ? -1 : a.paneId > b.paneId ? 1 : 0
  })
  return copy
}
