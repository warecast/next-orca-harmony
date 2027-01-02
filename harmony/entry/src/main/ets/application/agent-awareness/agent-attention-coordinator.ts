import type { AgentSnapshot, NeedYouAction } from './agent-awareness-types'

export type SubmissionTicket = {
  agentKey: string
  actionId: string
  revision: number
  generation: number
}

export type ReminderDecision = {
  shouldNotify: boolean
  reason:
    | 'deliver'
    | 'suppressed_viewing'
    | 'suppressed_state'
    | 'suppressed_cooldown'
    | 'suppressed_disabled'
}

/**
 * Single-flight generation guard for structured Need-You submissions.
 * Prevents double-tap, stale request revision, host-switch leakage, and
 * strictly refuses direct submission for terminal-only actions.
 */
export class AgentSubmissionGuard {
  private nextGen: number = 1
  private readonly inFlightByKey = new Map<string, SubmissionTicket>()
  private readonly resolvedRevisions = new Map<string, number>()

  begin(agentKey: string, action: NeedYouAction | null): SubmissionTicket | null {
    if (!action || !action.canSubmitDirectly) {
      return null
    }
    if (this.inFlightByKey.has(agentKey)) {
      return null
    }
    const lastResolved = this.resolvedRevisions.get(agentKey) ?? 0
    if (action.revision > 0 && lastResolved >= action.revision) {
      return null
    }
    const ticket: SubmissionTicket = {
      agentKey,
      actionId: action.actionId,
      revision: action.revision,
      generation: this.nextGen
    }
    this.nextGen += 1
    this.inFlightByKey.set(agentKey, ticket)
    return ticket
  }

  complete(ticket: SubmissionTicket, accepted: boolean): boolean {
    const active = this.inFlightByKey.get(ticket.agentKey)
    if (!active || active.generation !== ticket.generation) {
      return false
    }
    this.inFlightByKey.delete(ticket.agentKey)
    if (accepted && ticket.revision > 0) {
      this.resolvedRevisions.set(ticket.agentKey, ticket.revision)
    }
    return true
  }

  cancelForAgent(agentKey: string): void {
    this.inFlightByKey.delete(agentKey)
  }

  isPending(agentKey: string): boolean {
    return this.inFlightByKey.has(agentKey)
  }
}

export class ReminderNoiseBudget {
  private readonly lastNotifiedAt = new Map<string, number>()
  private readonly cooldownMs: number

  constructor(cooldownMs: number = 15_000) {
    this.cooldownMs = cooldownMs
  }

  evaluate(
    snapshot: AgentSnapshot,
    options: {
      enabled: boolean
      viewingBackend?: string
      viewingHostId?: string
      viewingTargetId?: string
      nowMs?: number
    }
  ): ReminderDecision {
    if (!options.enabled) {
      return { shouldNotify: false, reason: 'suppressed_disabled' }
    }
    if (snapshot.state !== 'needs_you' && snapshot.state !== 'error') {
      return { shouldNotify: false, reason: 'suppressed_state' }
    }
    if (
      options.viewingBackend === snapshot.backend &&
      options.viewingHostId === snapshot.hostId &&
      options.viewingTargetId &&
      options.viewingTargetId === snapshot.targetId
    ) {
      return { shouldNotify: false, reason: 'suppressed_viewing' }
    }
    const now = options.nowMs ?? Date.now()
    const dedupKey = `${snapshot.key}:${snapshot.needYou?.actionId ?? snapshot.state}`
    const prev = this.lastNotifiedAt.get(dedupKey) ?? 0
    if (prev > 0 && now - prev < this.cooldownMs) {
      return { shouldNotify: false, reason: 'suppressed_cooldown' }
    }
    this.lastNotifiedAt.set(dedupKey, now)
    return { shouldNotify: true, reason: 'deliver' }
  }

  clearForAgent(agentKey: string): void {
    for (const k of this.lastNotifiedAt.keys()) {
      if (k.startsWith(`${agentKey}:`)) {
        this.lastNotifiedAt.delete(k)
      }
    }
  }
}
