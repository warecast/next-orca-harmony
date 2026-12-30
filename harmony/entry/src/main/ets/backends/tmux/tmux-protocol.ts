import { unescapeTmuxOctal } from './tmux-encoding'

export {
  decodeUtf8Bytes,
  encodeTmuxSendKeysHex,
  encodeUtf8String,
  quoteTmuxArg,
  unescapeTmuxOctal,
  unescapeTmuxOctalBytes
} from './tmux-encoding'
export type { TmuxPaneInfo, TmuxPaneRect, TmuxSessionInfo, TmuxWindowInfo } from './tmux-state'
export {
  classifyTmuxPaneAttention,
  computeNormalizedPaneRects,
  parseTmuxPanesOutput,
  parseTmuxSessionsOutput,
  parseTmuxWindowsOutput,
  projectTmuxPaneToUnified,
  sortTmuxPanesForInbox,
  TMUX_LIST_PANES_CMD,
  TMUX_LIST_SESSIONS_CMD,
  TMUX_LIST_WINDOWS_CMD
} from './tmux-state'

export type TmuxCommandBlock = {
  ok: boolean
  timestamp: string
  commandNumber: number
  flags: number
  lines: string[]
}

export type TmuxControlEvent =
  | { type: 'block'; block: TmuxCommandBlock }
  | { type: 'output'; paneId: string; rawEscaped: string; text: string; extended: boolean }
  | { type: 'layout-change'; windowId: string; layout: string }
  | { type: 'window-add'; windowId: string }
  | { type: 'window-close'; windowId: string }
  | { type: 'window-renamed'; windowId: string; name: string }
  | { type: 'window-pane-changed'; windowId: string; paneId: string }
  | { type: 'session-changed'; sessionId: string; name: string }
  | { type: 'sessions-changed' }
  | { type: 'pause'; paneId: string }
  | { type: 'exit'; reason: string }

type PendingBlock = {
  timestamp: string
  commandNumber: number
  flags: number
  lines: string[]
}

export class TmuxControlParser {
  private pending: PendingBlock | null = null

  reset(): void {
    this.pending = null
  }

  feedLine(rawLine: string): TmuxControlEvent[] {
    const line = rawLine.endsWith('\r') ? rawLine.slice(0, -1) : rawLine
    if (this.pending !== null) {
      if (line.startsWith('%end ') || line.startsWith('%error ')) {
        const ok = line.startsWith('%end ')
        const completed = this.pending
        this.pending = null
        return [
          {
            type: 'block',
            block: {
              ok,
              timestamp: completed.timestamp,
              commandNumber: completed.commandNumber,
              flags: completed.flags,
              lines: completed.lines
            }
          }
        ]
      }
      this.pending.lines.push(line)
      return []
    }

    if (line.startsWith('%begin ')) {
      const parts = line.split(' ')
      this.pending = {
        timestamp: parts[1] ?? '',
        commandNumber: Number(parts[2] ?? '0') || 0,
        flags: Number(parts[3] ?? '0') || 0,
        lines: []
      }
      return []
    }

    if (line.startsWith('%extended-output ')) {
      const rest = line.slice('%extended-output '.length)
      const firstSpace = rest.indexOf(' ')
      if (firstSpace <= 0) {
        return []
      }
      const sepIdx = rest.indexOf(' : ', firstSpace)
      if (sepIdx === -1) {
        return []
      }
      const rawEscaped = rest.slice(sepIdx + 3)
      return [
        {
          type: 'output',
          paneId: rest.slice(0, firstSpace),
          rawEscaped,
          text: unescapeTmuxOctal(rawEscaped),
          extended: true
        }
      ]
    }

    if (line.startsWith('%output ')) {
      const rest = line.slice('%output '.length)
      const firstSpace = rest.indexOf(' ')
      if (firstSpace <= 0) {
        return []
      }
      const rawEscaped = rest.slice(firstSpace + 1)
      return [
        {
          type: 'output',
          paneId: rest.slice(0, firstSpace),
          rawEscaped,
          text: unescapeTmuxOctal(rawEscaped),
          extended: false
        }
      ]
    }

    if (line.startsWith('%layout-change ')) {
      const parts = line.split(' ')
      return parts.length >= 3
        ? [{ type: 'layout-change', windowId: parts[1], layout: parts[2] }]
        : []
    }
    if (line.startsWith('%window-add ')) {
      return [{ type: 'window-add', windowId: line.slice('%window-add '.length).trim() }]
    }
    if (line.startsWith('%window-close ')) {
      return [{ type: 'window-close', windowId: line.slice('%window-close '.length).trim() }]
    }
    if (line.startsWith('%window-renamed ')) {
      const rest = line.slice('%window-renamed '.length)
      const sp = rest.indexOf(' ')
      return sp > 0
        ? [{ type: 'window-renamed', windowId: rest.slice(0, sp), name: rest.slice(sp + 1) }]
        : []
    }
    if (line.startsWith('%window-pane-changed ')) {
      const parts = line.split(' ')
      return parts.length >= 3
        ? [{ type: 'window-pane-changed', windowId: parts[1], paneId: parts[2] }]
        : []
    }
    if (line.startsWith('%session-changed ')) {
      const rest = line.slice('%session-changed '.length)
      const sp = rest.indexOf(' ')
      return sp > 0
        ? [{ type: 'session-changed', sessionId: rest.slice(0, sp), name: rest.slice(sp + 1) }]
        : []
    }
    if (line === '%sessions-changed') {
      return [{ type: 'sessions-changed' }]
    }
    if (line.startsWith('%pause ')) {
      return [{ type: 'pause', paneId: line.slice('%pause '.length).trim() }]
    }
    if (line === '%exit' || line.startsWith('%exit ')) {
      return [{ type: 'exit', reason: line.length > 5 ? line.slice(6).trim() : '' }]
    }
    return []
  }
}
