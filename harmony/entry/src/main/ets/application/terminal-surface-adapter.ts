import type { TerminalRendererEngine } from './terminal-renderer-engine'

/**
 * Narrow surface backend identifier covering:
 * - `arkweb`: WebView/xterm.js baseline and automatic safety fallback
 * - `ghostty`: Route B (`libghostty-ohos` native XComponent)
 * - `ghostty-vt-next`: Future Route C (`podpilot-ghostty-vt`) drop-in seam
 */
export type TerminalSurfaceKind = 'arkweb' | 'ghostty' | 'ghostty-vt-next'

/**
 * Protocol-agnostic split pane descriptor shared across Orca, Herdr, tmux, Rex, and SSH.
 */
// oxlint-disable-next-line typescript/consistent-type-definitions -- ArkTS requires interface for `class SessionTab implements TerminalSplitTab`.
export interface TerminalSplitTab {
  readonly id: string
  readonly title: string
  readonly terminal: string
  // oxlint-disable-next-line typescript/no-wrapper-object-types -- Matches ArkTS `Record<string, Object>` on SessionTab and terminal surface views.
  readonly terminalTheme?: Record<string, Object>
}

export type TerminalSurfaceCapabilities = {
  readonly nativeXComponent: boolean
  readonly directPasteboardRead: false
  readonly eventDrivenLinks: boolean
  readonly subpixelScroll: boolean
  readonly fallbackEngine: 'arkweb' | null
}

/**
 * Narrow imperative seam implemented by each terminal rendering backend.
 * Zero `@kit.*` or concrete protocol dependencies.
 */
export type TerminalSurfaceAdapter = {
  readonly kind: TerminalSurfaceKind
  readonly capabilities: TerminalSurfaceCapabilities
  writeOutput(chunk: string): void
  scrollToBottom(): void
  selectAll(): void
  cancelSelect(): void
  clearBuffer(): void
  resetZoom(): void
  reload(): void
  dispose(): void
}

export function resolveTerminalSurfaceAdapterKind(
  engine: TerminalRendererEngine,
  fallbackToArkWeb: boolean
): TerminalSurfaceKind {
  if (fallbackToArkWeb || engine !== 'ghostty') {
    return 'arkweb'
  }
  return 'ghostty'
}

export function isNativeTerminalSurface(kind: TerminalSurfaceKind): boolean {
  return kind === 'ghostty' || kind === 'ghostty-vt-next'
}

export function getTerminalSurfaceCapabilities(
  kind: TerminalSurfaceKind
): TerminalSurfaceCapabilities {
  if (kind === 'ghostty') {
    return {
      nativeXComponent: true,
      directPasteboardRead: false,
      eventDrivenLinks: true,
      subpixelScroll: true,
      fallbackEngine: 'arkweb'
    }
  }
  if (kind === 'ghostty-vt-next') {
    return {
      nativeXComponent: true,
      directPasteboardRead: false,
      eventDrivenLinks: true,
      subpixelScroll: true,
      fallbackEngine: 'arkweb'
    }
  }
  return {
    nativeXComponent: false,
    directPasteboardRead: false,
    eventDrivenLinks: false,
    subpixelScroll: true,
    fallbackEngine: null
  }
}
