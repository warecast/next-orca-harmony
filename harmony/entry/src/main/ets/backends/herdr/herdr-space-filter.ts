export const HERDR_LOCAL_MACHINE_FILTER = '__local__'

export type HerdrFilterableTerminal = {
  labels: Record<string, string>
  isFinished: boolean
  machineName: string
  status: { state: string } | null
}

export function extractHerdrSpaceName(labels: Record<string, string>): string {
  const where = (labels['where'] ?? '').trim()
  if (where.length === 0) {
    return ''
  }
  const sep = where.lastIndexOf(' / ')
  return sep > 0 ? where.slice(0, sep).trim() : where
}

export function extractHerdrSpaceKey(labels: Record<string, string>): string {
  return (labels['herdr.space'] ?? '').trim()
}

export function hostHasHerdrSpaces(terminals: readonly HerdrFilterableTerminal[]): boolean {
  for (let i = 0; i < terminals.length; i++) {
    const labels = terminals[i].labels
    if (extractHerdrSpaceKey(labels).length > 0 || (labels['where'] ?? '').trim().length > 0) {
      return true
    }
  }
  return false
}

export function isHerdrTerminalIdle(term: HerdrFilterableTerminal): boolean {
  if (term.isFinished) {
    return false
  }
  const state = term.status?.state ?? ''
  return state !== 'blocked' && state !== 'error' && state !== 'working' && state !== 'done'
}

export function isHerdrBackgroundCliTerminal(
  term: HerdrFilterableTerminal,
  hasHostSpaces: boolean
): boolean {
  if (!hasHostSpaces || term.isFinished) {
    return false
  }
  if (
    extractHerdrSpaceKey(term.labels).length > 0 ||
    (term.labels['where'] ?? '').trim().length > 0
  ) {
    return false
  }
  return isHerdrTerminalIdle(term)
}

export function filterHerdrHostTerminals<T extends HerdrFilterableTerminal>(
  terminals: readonly T[],
  showAll: boolean,
  agentsOnly: boolean,
  selectedMachine: string
): T[] {
  const hasSpaces = hostHasHerdrSpaces(terminals)
  return terminals.filter((term: T): boolean => {
    if (!showAll && (term.isFinished || isHerdrBackgroundCliTerminal(term, hasSpaces))) {
      return false
    }
    if (agentsOnly && isHerdrTerminalIdle(term)) {
      return false
    }
    if (selectedMachine === HERDR_LOCAL_MACHINE_FILTER) {
      return term.machineName.length === 0
    }
    if (selectedMachine.length > 0) {
      return term.machineName === selectedMachine
    }
    return true
  })
}
