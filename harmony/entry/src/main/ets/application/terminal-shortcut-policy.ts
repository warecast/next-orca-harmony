export type TerminalShortcutAction =
  | 'find'
  | 'copy'
  | 'paste'
  | 'scroll_top'
  | 'scroll_bottom'
  | 'prev_prompt'
  | 'next_prompt'
  | 'select_all'
  | 'snapshot_reader'
  | 'zoom_in'
  | 'zoom_out'
  | 'zoom_reset'

/**
 * Prevents app-level global shortcuts from stealing terminal-native keys
 * such as tmux prefix (`Ctrl+B`) and shell reverse-i-search (`Ctrl+R`).
 */
export function shouldAppHandleGlobalShortcut(
  key: string,
  ctrl: boolean,
  shift: boolean,
  meta: boolean,
  route: string
): boolean {
  if (route === 'session' && ctrl && !shift && !meta) {
    const normalized = key.trim().toLowerCase()
    if (normalized === 'b' || normalized === 'r') {
      return false
    }
  }
  return true
}

export function resolveTerminalShortcut(
  key: string,
  ctrl: boolean,
  shift: boolean,
  meta: boolean
): TerminalShortcutAction | null {
  if (!ctrl || meta) {
    return null
  }
  const normalized = key.trim().toLowerCase()

  if (shift) {
    switch (normalized) {
      case 'f':
        return 'find'
      case 'c':
        return 'copy'
      case 'v':
        return 'paste'
      case 'home':
        return 'scroll_top'
      case 'end':
        return 'scroll_bottom'
      case 'arrowup':
        return 'prev_prompt'
      case 'arrowdown':
        return 'next_prompt'
      case 'a':
        return 'select_all'
      case 's':
        return 'snapshot_reader'
      case '+':
      case '=':
        return 'zoom_in'
      default:
        return null
    }
  }

  switch (normalized) {
    case '=':
    case '+':
      return 'zoom_in'
    case '-':
      return 'zoom_out'
    case '0':
      return 'zoom_reset'
    default:
      return null
  }
}
