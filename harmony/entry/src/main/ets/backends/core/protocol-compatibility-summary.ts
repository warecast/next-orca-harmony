import type { BackendCapabilities, BackendKind } from './backend-types'

/**
 * Pure TypeScript summaries describing the upstream wire protocol and
 * supported capability flags for each registered backend.
 * Zero `@kit.*` or concrete backend imports.
 */
export function resolveProtocolWireSummary(kind: BackendKind): string {
  const normalized = kind.trim().toLowerCase()
  switch (normalized) {
    case 'orca':
      return 'E2EE WS · Orca RPC'
    case 'herdr':
      return 'SSH · OpenRPC (hc framed)'
    case 'rex':
      return 'SSH · rex.control.v1 + terminal.v1'
    case 'tmux':
      return 'SSH · tmux -C control mode'
    case 'ssh':
      return 'SSH · interactive PTY'
    default:
      return 'Custom protocol'
  }
}

export function resolveProtocolCapabilityLabels(
  caps: BackendCapabilities,
  isZh: boolean
): string[] {
  const labels: string[] = []
  if (caps.terminal) {
    labels.push(isZh ? '终端' : 'Terminal')
  }
  if (caps.agentStatus) {
    labels.push(isZh ? 'Agent 状态' : 'Agent Status')
  }
  if (caps.osc7501Status) {
    labels.push('OSC 7501')
  }
  if (caps.paneTopology) {
    labels.push(isZh ? '窗格拓扑' : 'Panes')
  }
  if (caps.structuredChat) {
    labels.push(isZh ? '结构化对话' : 'Chat')
  }
  if (caps.approvals) {
    labels.push(isZh ? '快捷审批' : 'Approvals')
  }
  if (caps.workspaceFiles) {
    labels.push(isZh ? '工作区文件' : 'Files')
  }
  if (caps.offlinePush) {
    labels.push(isZh ? '离线推送' : 'Push')
  }
  return labels
}
