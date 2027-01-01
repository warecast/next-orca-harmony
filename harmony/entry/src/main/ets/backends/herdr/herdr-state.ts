import type { UnifiedInboxItem } from '../../application/unified-inbox'
import { BACKEND_HERDR } from '../core/backend-types'
import { abbreviatePath } from '../core/ssh-host-config'
import {
  formatAgentDisplayName,
  isOpaqueTerminalTitle
} from '../../notifications/notification-content-builder'
import {
  extractHerdrSpaceKey,
  extractHerdrSpaceName,
  isHerdrBackgroundCliTerminal
} from './herdr-space-filter'

export type HerdrStatusState = 'idle' | 'working' | 'done' | 'blocked' | 'error'
export type HerdrBlockedKind = 'permission' | 'question' | 'auth' | ''
export type HerdrAttentionBucket = 'needs_you' | 'working' | 'error' | 'done' | 'idle'
export type HerdrLiveBadgeState = 'working' | 'needs_you' | 'completed' | 'error' | 'idle'

export type HerdrStatusRecord = {
  state: HerdrStatusState
  kind: HerdrBlockedKind
  title: string
  msg: string
  app: string
  progress: number | null
}

export type HerdrTerminalInfo = {
  address: string
  name: string
  title: string
  cwd: string
  foregroundCwd: string
  state: string
  template: string
  cols: number
  rows: number
  createdMs: number
  finishedMs: number
  statusMs: number
  status: HerdrStatusRecord | null
  labels: Record<string, string>
  machineName: string
  isFinished: boolean
}

export type HerdrTemplateInfo = {
  name: string
  description: string
}

export type HerdrMachineInfo = {
  name: string
  host: string
  status: string
}

export type HerdrJsonRecord = Record<string, object | string | number | boolean | null | undefined>

export function asHerdrRecord(
  value: object | string | number | boolean | null | undefined
): HerdrJsonRecord | null {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    return null
  }
  // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: verified non-null non-array plain JSON object above.
  return value as HerdrJsonRecord
}

export function readHerdrString(rec: HerdrJsonRecord, key: string): string {
  const value = rec[key]
  return typeof value === 'string' ? value : ''
}

export function readHerdrNumber(rec: HerdrJsonRecord, key: string): number {
  const value = rec[key]
  return typeof value === 'number' && Number.isFinite(value) ? value : 0
}

const STATUS_STATE_MAP: Record<string, HerdrStatusState> = {
  working: 'working',
  running: 'working',
  done: 'done',
  completed: 'done',
  blocked: 'blocked',
  error: 'error',
  failed: 'error'
}

function normalizeStatusState(raw: string): HerdrStatusState {
  return STATUS_STATE_MAP[raw.trim().toLowerCase()] ?? 'idle'
}

function normalizeBlockedKind(raw: string): HerdrBlockedKind {
  const s = raw.trim().toLowerCase()
  return s === 'permission' || s === 'question' || s === 'auth' ? s : ''
}

export function parseHerdrStatus(
  raw: object | string | number | boolean | null | undefined
): HerdrStatusRecord | null {
  const rec = asHerdrRecord(raw)
  if (!rec) {
    return null
  }
  const rawState = readHerdrString(rec, 'state')
  if (!rawState) {
    return null
  }
  const rawProgress = rec['progress']
  const progress =
    typeof rawProgress === 'number' && Number.isFinite(rawProgress)
      ? Math.max(0, Math.min(100, Math.round(rawProgress)))
      : null
  return {
    state: normalizeStatusState(rawState),
    kind: normalizeBlockedKind(readHerdrString(rec, 'kind')),
    title: readHerdrString(rec, 'title'),
    msg: readHerdrString(rec, 'msg'),
    app: readHerdrString(rec, 'app'),
    progress
  }
}

export function extractHerdrMachineName(address: string): string {
  const slashIdx = address.indexOf('/')
  return slashIdx <= 0 ? '' : address.slice(0, slashIdx)
}

export function parseHerdrTerminal(raw: HerdrJsonRecord): HerdrTerminalInfo | null {
  const address = readHerdrString(raw, 'address').trim()
  if (!address) {
    return null
  }
  const foreground = asHerdrRecord(raw['foreground'])
  const foregroundCwd = foreground ? readHerdrString(foreground, 'cwd') : ''
  const state = readHerdrString(raw, 'state').trim().toLowerCase()
  const finishedMs = readHerdrNumber(raw, 'finished_ms')
  const isFinished =
    finishedMs > 0 || state === 'finished' || state === 'exited' || state === 'dead'
  const labels: Record<string, string> = {}
  const labelsRaw = asHerdrRecord(raw['labels'])
  if (labelsRaw) {
    for (const k of Object.keys(labelsRaw)) {
      const v = labelsRaw[k]
      if (typeof v === 'string') {
        labels[k] = v
      }
    }
  }
  return {
    address,
    name: readHerdrString(raw, 'name'),
    title: readHerdrString(raw, 'title'),
    cwd: readHerdrString(raw, 'cwd'),
    foregroundCwd,
    state: state || (isFinished ? 'finished' : 'running'),
    template: readHerdrString(raw, 'template'),
    cols: Math.max(0, Math.floor(readHerdrNumber(raw, 'cols'))),
    rows: Math.max(0, Math.floor(readHerdrNumber(raw, 'rows'))),
    createdMs: readHerdrNumber(raw, 'created_ms'),
    finishedMs,
    statusMs: readHerdrNumber(raw, 'status_ms'),
    status: parseHerdrStatus(raw['status']),
    labels,
    machineName: extractHerdrMachineName(address),
    isFinished
  }
}

export function parseHerdrTemplate(raw: HerdrJsonRecord): HerdrTemplateInfo | null {
  const name = readHerdrString(raw, 'name').trim()
  return name ? { name, description: readHerdrString(raw, 'description') } : null
}

export function parseHerdrMachine(raw: HerdrJsonRecord): HerdrMachineInfo | null {
  const name = readHerdrString(raw, 'name').trim()
  if (!name) {
    return null
  }
  const statusVal = raw['status']
  let status = ''
  if (typeof statusVal === 'string') {
    status = statusVal
  } else {
    const statusObj = asHerdrRecord(statusVal)
    if (statusObj) {
      status = readHerdrString(statusObj, 'state')
    }
  }
  return { name, host: readHerdrString(raw, 'host'), status }
}

export function classifyHerdrAttention(term: HerdrTerminalInfo): HerdrAttentionBucket {
  const st = term.status?.state
  if (st === 'blocked' && !term.isFinished) {
    return 'needs_you'
  }
  if (st === 'error') {
    return 'error'
  }
  if (st === 'working' && !term.isFinished) {
    return 'working'
  }
  return st === 'done' || term.isFinished ? 'done' : 'idle'
}

const HERDR_BUCKET_RANK: Record<HerdrAttentionBucket, number> = {
  needs_you: 0,
  working: 1,
  error: 2,
  done: 3,
  idle: 4
}
const HERDR_LIVE_STATE: Record<HerdrAttentionBucket, HerdrLiveBadgeState> = {
  needs_you: 'needs_you',
  working: 'working',
  error: 'error',
  done: 'completed',
  idle: 'idle'
}

export function herdrBucketRank(bucket: HerdrAttentionBucket): number {
  return HERDR_BUCKET_RANK[bucket]
}

export function herdrLiveStateForTerminal(term: HerdrTerminalInfo): HerdrLiveBadgeState {
  return HERDR_LIVE_STATE[classifyHerdrAttention(term)]
}

export function herdrDisplayTitle(term: HerdrTerminalInfo): string {
  const cwd = herdrDisplayCwd(term).trim()
  const dirMatch = cwd.match(/([^\\/]+)[\\/]*$/)
  const dir = dirMatch ? dirMatch[1] : ''
  const candidates = [term.name, term.title, term.status?.title ?? '', term.template, dir]
  for (let i = 0; i < candidates.length; i++) {
    const val = candidates[i]
    if (val.length > 0 && !isOpaqueTerminalTitle(val)) {
      return val
    }
  }
  return formatAgentDisplayName(term.status?.app ?? '') || term.name || term.title || term.address
}

export function herdrDisplayCwd(term: HerdrTerminalInfo): string {
  return term.foregroundCwd.length > 0 ? term.foregroundCwd : term.cwd
}

export function sortHerdrTerminalsForInbox(list: HerdrTerminalInfo[]): HerdrTerminalInfo[] {
  const copy = list.slice()
  copy.sort((a: HerdrTerminalInfo, b: HerdrTerminalInfo): number => {
    const rankDiff =
      herdrBucketRank(classifyHerdrAttention(a)) - herdrBucketRank(classifyHerdrAttention(b))
    if (rankDiff !== 0) {
      return rankDiff
    }
    const timeA = a.statusMs > 0 ? a.statusMs : a.finishedMs > 0 ? a.finishedMs : a.createdMs
    const timeB = b.statusMs > 0 ? b.statusMs : b.finishedMs > 0 ? b.finishedMs : b.createdMs
    if (timeB !== timeA) {
      return timeB - timeA
    }
    if (a.address < b.address) {
      return -1
    }
    if (a.address > b.address) {
      return 1
    }
    return 0
  })
  return copy
}

export function projectHerdrTerminalToUnified(
  hostId: string,
  hostName: string,
  term: HerdrTerminalInfo,
  hasHostSpaces: boolean = false
): UnifiedInboxItem {
  const cwd = abbreviatePath(herdrDisplayCwd(term))
  const where = (term.labels['where'] ?? '').trim()
  const spaceName = extractHerdrSpaceName(term.labels)
  const spaceKey = extractHerdrSpaceKey(term.labels)
  const lead = where.length > 0 ? where : term.address
  const subtitle = cwd.length > 0 ? `${lead} · ${cwd}` : lead
  const activityAt =
    term.statusMs > 0 ? term.statusMs : term.finishedMs > 0 ? term.finishedMs : term.createdMs
  const rawCwd = herdrDisplayCwd(term)
  const dirMatch = rawCwd.trim().match(/([^\\/]+)[\\/]*$/)
  const tags = Object.keys(term.labels)
    .filter((k: string) => k !== 'where' && term.labels[k].trim().length > 0)
    .map((k: string) => term.labels[k].trim())
  return {
    key: `herdr:${hostId}:${term.address}`,
    backend: BACKEND_HERDR,
    hostId,
    hostName,
    title: herdrDisplayTitle(term),
    subtitle,
    preview: term.status?.msg ?? '',
    attention: classifyHerdrAttention(term),
    blockedKind: term.status?.kind ?? '',
    activityAt,
    isFinished: term.isFinished,
    workspace: rawCwd,
    pane: '',
    terminalAddress: term.address,
    orcaFeedId: '',
    agentType: term.status?.app || term.template || '',
    cwd,
    directory: dirMatch ? dirMatch[1] : undefined,
    repo: spaceName.length > 0 ? spaceName : undefined,
    paneTitle: term.name || undefined,
    terminalTitle: term.title || undefined,
    preset: term.template || undefined,
    tags: tags.length > 0 ? tags : undefined,
    groupName: spaceName.length > 0 ? spaceName : undefined,
    groupKey: spaceKey.length > 0 ? spaceKey : undefined,
    isBackgroundCli: isHerdrBackgroundCliTerminal(term, hasHostSpaces) ? true : undefined
  }
}
