import {
  asHerdrRecord,
  type HerdrJsonRecord,
  type HerdrStatusState,
  type HerdrTerminalInfo,
  parseHerdrStatus,
  parseHerdrTerminal,
  readHerdrNumber,
  readHerdrString
} from './herdr-state'

export type HerdrEventApplyResult = {
  lastSeq: number
  changed: boolean
  missed: boolean
  changedAddress?: string
}

function statusesEqual(a: HerdrTerminalInfo['status'], b: HerdrTerminalInfo['status']): boolean {
  if (a === b) {
    return true
  }
  if (!a || !b) {
    return false
  }
  return (
    a.state === b.state &&
    a.kind === b.kind &&
    a.title === b.title &&
    a.msg === b.msg &&
    a.app === b.app &&
    a.progress === b.progress
  )
}

function stringLabelsEqual(a: Record<string, string>, b: Record<string, string>): boolean {
  const keysA = Object.keys(a)
  const keysB = Object.keys(b)
  if (keysA.length !== keysB.length) {
    return false
  }
  for (let i = 0; i < keysA.length; i++) {
    const k = keysA[i]
    if (!keysB.includes(k) || a[k] !== b[k]) {
      return false
    }
  }
  return true
}

function replaceSnapshot(
  terminals: Map<string, HerdrTerminalInfo>,
  rawList: object | string | number | boolean | null | undefined
): void {
  terminals.clear()
  if (!Array.isArray(rawList)) {
    return
  }
  for (let i = 0; i < rawList.length; i++) {
    const item = asHerdrRecord(rawList[i])
    if (item) {
      const parsed = parseHerdrTerminal(item)
      if (parsed) {
        terminals.set(parsed.address, parsed)
      }
    }
  }
}

function copyStringLabels(raw: HerdrJsonRecord): Record<string, string> {
  const next: Record<string, string> = {}
  const keys = Object.keys(raw)
  for (let i = 0; i < keys.length; i++) {
    const k = keys[i]
    const v = raw[k]
    if (typeof v === 'string') {
      next[k] = v
    }
  }
  return next
}

function cloneTerminal(existing: HerdrTerminalInfo): HerdrTerminalInfo {
  return {
    address: existing.address,
    name: existing.name,
    title: existing.title,
    cwd: existing.cwd,
    foregroundCwd: existing.foregroundCwd,
    state: existing.state,
    template: existing.template,
    cols: existing.cols,
    rows: existing.rows,
    createdMs: existing.createdMs,
    finishedMs: existing.finishedMs,
    statusMs: existing.statusMs,
    status: existing.status,
    labels: existing.labels,
    machineName: existing.machineName,
    isFinished: existing.isFinished
  }
}

function resolveTurnFallbackState(raw: string): HerdrStatusState | null {
  const s = raw.trim().toLowerCase()
  if (s === 'done' || s === 'completed') {
    return 'done'
  }
  if (s === 'idle' || s === 'error' || s === 'blocked') {
    return s
  }
  return null
}

/**
 * Applies either a live `hc` JSON-RPC 2.0 notification (`method: "event" | "heartbeat" | "missed"`)
 * or a legacy flat event record onto the in-memory terminal map using monotonic `seq`.
 */
export function applyHerdrEvent(
  terminals: Map<string, HerdrTerminalInfo>,
  rawEvent: HerdrJsonRecord,
  lastSeq: number
): HerdrEventApplyResult {
  const method = readHerdrString(rawEvent, 'method')
  const params = asHerdrRecord(rawEvent['params'])

  if (method === 'heartbeat') {
    return { lastSeq, changed: false, missed: false }
  }
  if (method === 'missed') {
    const seqVal = params ? params['seq'] : undefined
    const hasSeq = typeof seqVal === 'number' && Number.isFinite(seqVal)
    const nextSeq = hasSeq ? Math.floor(seqVal) : lastSeq
    if (params && Array.isArray(params['terminals'])) {
      replaceSnapshot(terminals, params['terminals'])
    }
    return { lastSeq: nextSeq, changed: true, missed: true }
  }

  const envelope = method === 'event' && params ? params : rawEvent
  const kind =
    readHerdrString(envelope, 'type') ||
    readHerdrString(envelope, 'kind') ||
    readHerdrString(envelope, 'event')
  const seqVal = envelope['seq']
  const hasSeq = typeof seqVal === 'number' && Number.isFinite(seqVal)
  const seq = hasSeq ? Math.floor(seqVal) : lastSeq

  if (kind === 'heartbeat') {
    return { lastSeq, changed: false, missed: false }
  }
  if (kind === 'missed' || kind === 'snapshot') {
    replaceSnapshot(terminals, envelope['terminals'])
    return { lastSeq: hasSeq ? seq : lastSeq, changed: true, missed: kind === 'missed' }
  }
  if (hasSeq && seq <= lastSeq) {
    return { lastSeq, changed: false, missed: false }
  }

  const nextSeq = hasSeq ? seq : lastSeq
  const data = asHerdrRecord(envelope['data']) ?? envelope
  const termField = envelope['terminal']
  const termObj = asHerdrRecord(termField)
  const addrFromField =
    typeof termField === 'string'
      ? termField
      : readHerdrString(envelope, 'address') || readHerdrString(data, 'address')

  if (kind === 'removed') {
    const targetAddr = addrFromField || (termObj ? readHerdrString(termObj, 'address') : '')
    if (targetAddr && terminals.has(targetAddr)) {
      terminals.delete(targetAddr)
      return { lastSeq: nextSeq, changed: true, missed: false, changedAddress: targetAddr }
    }
    return { lastSeq: nextSeq, changed: false, missed: false }
  }

  if (kind === 'created' || kind === 'restarted') {
    const parsed = parseHerdrTerminal(data) ?? (termObj ? parseHerdrTerminal(termObj) : null)
    if (parsed) {
      terminals.set(parsed.address, parsed)
      return { lastSeq: nextSeq, changed: true, missed: false, changedAddress: parsed.address }
    }
    if (kind === 'restarted' && addrFromField) {
      const existing = terminals.get(addrFromField)
      if (existing) {
        const restarted = cloneTerminal(existing)
        restarted.isFinished = false
        restarted.state = 'live'
        restarted.finishedMs = 0
        terminals.set(addrFromField, restarted)
        return { lastSeq: nextSeq, changed: true, missed: false, changedAddress: addrFromField }
      }
    }
    return { lastSeq: nextSeq, changed: false, missed: false }
  }

  if (termObj) {
    const parsed = parseHerdrTerminal(termObj)
    if (parsed) {
      terminals.set(parsed.address, parsed)
      return { lastSeq: nextSeq, changed: true, missed: false, changedAddress: parsed.address }
    }
  }
  if (!addrFromField) {
    return { lastSeq: nextSeq, changed: false, missed: false }
  }
  const existing = terminals.get(addrFromField)
  if (!existing) {
    return { lastSeq: nextSeq, changed: false, missed: false }
  }

  const updated = cloneTerminal(existing)
  if (kind === 'status') {
    const nextStatus = parseHerdrStatus(data['status'])
    if (statusesEqual(existing.status, nextStatus)) {
      return { lastSeq: nextSeq, changed: false, missed: false }
    }
    updated.status = nextStatus
    const ts =
      readHerdrNumber(data, 'status_ms') ||
      readHerdrNumber(envelope, 'status_ms') ||
      readHerdrNumber(envelope, 'ts_ms')
    if (ts > 0) {
      updated.statusMs = ts
    }
  } else if (kind === 'turn') {
    const fallback = resolveTurnFallbackState(readHerdrString(data, 'state'))
    if (fallback && updated.status?.state === 'working') {
      updated.status = {
        state: fallback,
        kind: fallback === 'blocked' ? updated.status.kind : '',
        title: updated.status.title,
        msg: updated.status.msg,
        app: updated.status.app,
        progress: null
      }
    } else {
      return { lastSeq: nextSeq, changed: false, missed: false }
    }
  } else if (kind === 'title') {
    const nextTitle = readHerdrString(data, 'title')
    if (nextTitle === existing.title) {
      return { lastSeq: nextSeq, changed: false, missed: false }
    }
    updated.title = nextTitle
  } else if (kind === 'foreground') {
    if (typeof data['cwd'] !== 'string' || data['cwd'] === existing.foregroundCwd) {
      return { lastSeq: nextSeq, changed: false, missed: false }
    }
    updated.foregroundCwd = data['cwd']
  } else if (kind === 'size') {
    const cols = Math.floor(readHerdrNumber(data, 'cols') || readHerdrNumber(envelope, 'cols'))
    const rows = Math.floor(readHerdrNumber(data, 'rows') || readHerdrNumber(envelope, 'rows'))
    if ((cols <= 0 || cols === existing.cols) && (rows <= 0 || rows === existing.rows)) {
      return { lastSeq: nextSeq, changed: false, missed: false }
    }
    if (cols > 0) {
      updated.cols = cols
    }
    if (rows > 0) {
      updated.rows = rows
    }
  } else if (kind === 'labels') {
    const labelsRaw = asHerdrRecord(data['labels'])
    if (!labelsRaw) {
      return { lastSeq: nextSeq, changed: false, missed: false }
    }
    const nextLabels = copyStringLabels(labelsRaw)
    if (stringLabelsEqual(existing.labels, nextLabels)) {
      return { lastSeq: nextSeq, changed: false, missed: false }
    }
    updated.labels = nextLabels
  } else if (kind === 'finished' || kind === 'lost') {
    if (existing.isFinished && existing.state === kind && existing.status === null) {
      return { lastSeq: nextSeq, changed: false, missed: false }
    }
    updated.isFinished = true
    updated.state = kind
    updated.status = null
    const finishedMs =
      readHerdrNumber(data, 'finished_ms') ||
      readHerdrNumber(envelope, 'finished_ms') ||
      readHerdrNumber(envelope, 'ts_ms')
    if (finishedMs > 0) {
      updated.finishedMs = finishedMs
    }
  } else {
    return { lastSeq: nextSeq, changed: false, missed: false }
  }
  terminals.set(addrFromField, updated)
  return { lastSeq: nextSeq, changed: true, missed: false, changedAddress: addrFromField }
}
