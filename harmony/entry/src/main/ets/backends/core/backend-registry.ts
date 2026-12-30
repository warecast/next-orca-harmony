import {
  type BackendCapabilityKey,
  type BackendDescriptor,
  type BackendKind,
  capabilityFlag,
  HERDR_BACKEND_DESCRIPTOR,
  ORCA_BACKEND_DESCRIPTOR,
  REX_BACKEND_DESCRIPTOR,
  SSH_BACKEND_DESCRIPTOR,
  TMUX_BACKEND_DESCRIPTOR
} from './backend-types'

function normalizeKind(kind: BackendKind): string {
  return kind.trim().toLowerCase()
}

export class BackendRegistry {
  private readonly descriptors = new Map<string, BackendDescriptor>()

  register(descriptor: BackendDescriptor): void {
    const key = normalizeKind(descriptor.kind)
    if (key.length === 0) {
      return
    }
    this.descriptors.set(key, descriptor)
  }

  get(kind: BackendKind): BackendDescriptor | undefined {
    return this.descriptors.get(normalizeKind(kind))
  }

  has(kind: BackendKind): boolean {
    return this.descriptors.has(normalizeKind(kind))
  }

  list(): BackendDescriptor[] {
    return Array.from(this.descriptors.values())
  }

  listEnabled(): BackendDescriptor[] {
    const out: BackendDescriptor[] = []
    this.descriptors.forEach((descriptor: BackendDescriptor) => {
      if (descriptor.enabled) {
        out.push(descriptor)
      }
    })
    return out
  }

  enabledKinds(): BackendKind[] {
    const out: BackendKind[] = []
    this.descriptors.forEach((descriptor: BackendDescriptor) => {
      if (descriptor.enabled) {
        out.push(descriptor.kind)
      }
    })
    return out
  }

  supports(kind: BackendKind, capability: BackendCapabilityKey): boolean {
    const descriptor = this.get(kind)
    if (!descriptor || !descriptor.enabled) {
      return false
    }
    return capabilityFlag(descriptor.capabilities, capability)
  }
}

export function createDefaultBackendRegistry(): BackendRegistry {
  const registry = new BackendRegistry()
  registry.register(ORCA_BACKEND_DESCRIPTOR)
  registry.register(HERDR_BACKEND_DESCRIPTOR)
  registry.register(TMUX_BACKEND_DESCRIPTOR)
  registry.register(SSH_BACKEND_DESCRIPTOR)
  registry.register(REX_BACKEND_DESCRIPTOR)
  return registry
}

export const defaultBackendRegistry: BackendRegistry = createDefaultBackendRegistry()
