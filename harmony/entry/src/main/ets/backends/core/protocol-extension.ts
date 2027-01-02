import type { BackendKind } from './backend-types'

/**
 * Pure descriptor for protocol-specific optional extensions (e.g. Orca Bots,
 * Orca Usage). Strictly Opt-in & Invisible: rendered only when the owning
 * protocol has at least one paired/active host.
 */
export type ProtocolExtensionContribution = {
  id: string
  backend: BackendKind
  title: string
  subtitle: string
  iconId: string
  badgeCount: number
  routeKey: string
}

export function filterVisibleExtensions(
  contributions: readonly ProtocolExtensionContribution[],
  activeHostCountByBackend: ReadonlyMap<string, number>
): ProtocolExtensionContribution[] {
  return contributions.filter((ext: ProtocolExtensionContribution): boolean => {
    const count = activeHostCountByBackend.get(ext.backend.trim().toLowerCase()) ?? 0
    return count > 0
  })
}
