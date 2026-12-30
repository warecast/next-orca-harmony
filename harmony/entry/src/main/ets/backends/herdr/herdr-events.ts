import {
  asHerdrRecord,
  type HerdrJsonRecord,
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

export function applyHerdrEvent(
  terminals: Map<string, HerdrTerminalInfo>,
  rawEvent: HerdrJsonRecord,
  lastSeq: number
): HerdrEventApplyResult {
  const kind =
    readHerdrString(rawEvent, 'kind') ||
    readHerdrString(rawEvent, 'type') ||
    readHerdrString(rawEvent, 'event')
  const seqVal = rawEvent['seq']
  const hasSeq = typeof seqVal === 'number' && Number.isFinite(seqVal)
  const seq = hasSeq ? Math.floor(seqVal) : lastSeq

  if (kind === 'heartbeat') {
    return { lastSeq, changed: false, missed: false }
  }
  if (kind === 'missed' || kind === 'snapshot') {
    replaceSnapshot(terminals, rawEvent['terminals'])
    return { lastSeq: hasSeq ? seq : lastSeq, changed: true, missed: kind === 'missed' }
  }
  if (hasSeq && seq <= lastSeq) {
    return { lastSeq, changed: false, missed: false }
  }

  const nextSeq = hasSeq ? seq : lastSeq
  const termField = rawEvent['terminal']
  const termObj = asHerdrRecord(termField)
  const addrFromField =
    typeof termField === 'string' ? termField : readHerdrString(rawEvent, 'address')

  if (kind === 'removed') {
    const targetAddr = addrFromField || (termObj ? readHerdrString(termObj, 'address') : '')
    if (targetAddr && terminals.has(targetAddr)) {
      terminals.delete(targetAddr)
      return { lastSeq: nextSeq, changed: true, missed: false }
    }
    return { lastSeq: nextSeq, changed: false, missed: false }
  }
  if (termObj) {
    const parsed = parseHerdrTerminal(termObj)
    if (parsed) {
      terminals.set(parsed.address, parsed)
      return { lastSeq: nextSeq, changed: true, missed: false }
    }
  }
  if (!addrFromField) {
    return { lastSeq: nextSeq, changed: false, missed: false }
  }
  const existing = terminals.get(addrFromField)
  if (!existing) {
    return { lastSeq: nextSeq, changed: false, missed: false }
  }

  const updated: HerdrTerminalInfo = {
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
  if (kind === 'status') {
    updated.status = parseHerdrStatus(rawEvent['status'])
    const ts = readHerdrNumber(rawEvent, 'status_ms') || readHerdrNumber(rawEvent, 'ts_ms')
    if (ts > 0) {
      updated.statusMs = ts
    }
  } else if (kind === 'title') {
    updated.title = readHerdrString(rawEvent, 'title')
  } else if (kind === 'size') {
    const cols = Math.floor(readHerdrNumber(rawEvent, 'cols'))
    const rows = Math.floor(readHerdrNumber(rawEvent, 'rows'))
    if (cols > 0) {
      updated.cols = cols
    }
    if (rows > 0) {
      updated.rows = rows
    }
  } else if (kind === 'finished' || kind === 'lost') {
    updated.isFinished = true
    updated.state = kind
    const finishedMs =
      readHerdrNumber(rawEvent, 'finished_ms') || readHerdrNumber(rawEvent, 'ts_ms')
    if (finishedMs > 0) {
      updated.finishedMs = finishedMs
    }
  } else {
    return { lastSeq: nextSeq, changed: false, missed: false }
  }
  terminals.set(addrFromField, updated)
  return { lastSeq: nextSeq, changed: true, missed: false }
}
