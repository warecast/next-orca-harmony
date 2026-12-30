export type BackendKind = string

export const BACKEND_ORCA: BackendKind = 'orca'
export const BACKEND_HERDR: BackendKind = 'herdr'
export const BACKEND_TMUX: BackendKind = 'tmux'
export const BACKEND_SSH: BackendKind = 'ssh'
export const BACKEND_REX: BackendKind = 'rex'

export type BackendTransportKind = 'orca-e2ee' | 'ssh' | 'custom'

export type BackendCapabilityKey =
  | 'structuredChat'
  | 'terminal'
  | 'paneTopology'
  | 'agentStatus'
  | 'approvals'
  | 'workspaceFiles'
  | 'offlinePush'
  | 'osc7501Status'

export type BackendCapabilities = {
  structuredChat: boolean
  terminal: boolean
  paneTopology: boolean
  agentStatus: boolean
  approvals: boolean
  workspaceFiles: boolean
  offlinePush: boolean
  osc7501Status: boolean
}

export type BackendDescriptor = {
  kind: BackendKind
  displayName: string
  transport: BackendTransportKind
  capabilities: BackendCapabilities
  enabled: boolean
}

export function capabilityFlag(
  capabilities: BackendCapabilities,
  capability: BackendCapabilityKey
): boolean {
  switch (capability) {
    case 'structuredChat':
      return capabilities.structuredChat
    case 'terminal':
      return capabilities.terminal
    case 'paneTopology':
      return capabilities.paneTopology
    case 'agentStatus':
      return capabilities.agentStatus
    case 'approvals':
      return capabilities.approvals
    case 'workspaceFiles':
      return capabilities.workspaceFiles
    case 'offlinePush':
      return capabilities.offlinePush
    case 'osc7501Status':
      return capabilities.osc7501Status
  }
}

export const ORCA_BACKEND_DESCRIPTOR: BackendDescriptor = {
  kind: BACKEND_ORCA,
  displayName: 'Orca',
  transport: 'orca-e2ee',
  capabilities: {
    structuredChat: true,
    terminal: true,
    paneTopology: false,
    agentStatus: true,
    approvals: true,
    workspaceFiles: true,
    offlinePush: true,
    osc7501Status: false
  },
  enabled: true
}

export const HERDR_BACKEND_DESCRIPTOR: BackendDescriptor = {
  kind: BACKEND_HERDR,
  displayName: 'Herdr',
  transport: 'ssh',
  capabilities: {
    structuredChat: false,
    terminal: true,
    paneTopology: false,
    agentStatus: true,
    approvals: false,
    workspaceFiles: false,
    offlinePush: false,
    osc7501Status: true
  },
  enabled: true
}

// Active tmux control-mode (-C) SSH backend.
export const TMUX_BACKEND_DESCRIPTOR: BackendDescriptor = {
  kind: BACKEND_TMUX,
  displayName: 'tmux',
  transport: 'ssh',
  capabilities: {
    structuredChat: false,
    terminal: true,
    paneTopology: true,
    agentStatus: false,
    approvals: false,
    workspaceFiles: false,
    offlinePush: false,
    osc7501Status: true
  },
  enabled: true
}

// Active pure SSH interactive PTY backend (no hc/tmux required on server).
export const SSH_BACKEND_DESCRIPTOR: BackendDescriptor = {
  kind: BACKEND_SSH,
  displayName: 'SSH',
  transport: 'ssh',
  capabilities: {
    structuredChat: false,
    terminal: true,
    paneTopology: false,
    agentStatus: false,
    approvals: false,
    workspaceFiles: false,
    offlinePush: false,
    osc7501Status: true
  },
  enabled: true
}

// Active Rex 1.0.1 backend (SSH Unix-socket bridge -> rex.control.v1 / rex.data.terminal.v1).
export const REX_BACKEND_DESCRIPTOR: BackendDescriptor = {
  kind: BACKEND_REX,
  displayName: 'Rex',
  transport: 'ssh',
  capabilities: {
    structuredChat: false,
    terminal: true,
    paneTopology: true,
    agentStatus: true,
    approvals: false,
    workspaceFiles: false,
    offlinePush: false,
    osc7501Status: true
  },
  enabled: true
}
