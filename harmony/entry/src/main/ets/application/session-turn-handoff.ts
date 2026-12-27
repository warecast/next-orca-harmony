// A host can reuse another host's provider ID. Never address a pending action by its label.
export function conversationKey(hostId: string, sessionId: string): string {
  return JSON.stringify([hostId, sessionId])
}

export type PendingTurnStop = {
  scope: string
  turnId: string
  fence: number
  answered: boolean
}

// Only live memory is needed. A reconnect must not send a second cancel or settle another turn.
export class SessionTurnStops {
  private readonly pending = new Map<string, PendingTurnStop>()

  begin(scope: string, turnId: string, fence: number): PendingTurnStop | null {
    if (fence < 0 || this.pending.has(scope)) {
      return null
    }
    const ticket: PendingTurnStop = { scope, turnId, fence, answered: false }
    this.pending.set(scope, ticket)
    return ticket
  }

  waiting(scope: string): boolean {
    return this.pending.has(scope)
  }

  reply(ticket: PendingTurnStop, rejected: boolean): void {
    if (this.pending.get(ticket.scope) !== ticket) {
      return
    }
    if (rejected) {
      this.pending.delete(ticket.scope)
    } else {
      ticket.answered = true
    }
  }

  // Called only for an authoritative, ready snapshot. An ack alone never proves completion.
  observe(scope: string, turnId: string, fence: number): boolean {
    const ticket = this.pending.get(scope)
    if (!ticket) {
      return false
    }
    if (fence >= ticket.fence && (ticket.turnId ? ticket.turnId !== turnId : ticket.answered)) {
      this.pending.delete(scope)
      return false
    }
    return true
  }
}

// A fresh projection can reuse both the item ID and the revision. Only accept its own card.
export function livePrompt<T>(
  cards: T[],
  card: T,
  expires: number | undefined,
  now: number
): boolean {
  return cards.includes(card) && (expires === undefined || expires > now)
}
