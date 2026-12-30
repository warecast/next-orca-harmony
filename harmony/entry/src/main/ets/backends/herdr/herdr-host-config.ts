export type HerdrDialVia = 'direct' | 'tailscale'

export type HerdrHostRecord = {
  id: string
  name: string
  host: string
  port: number
  username: string
  dialVia: HerdrDialVia
  hostKeyFingerprint: string
  hostKeyType: string
  remoteCommand: string
  lastOpenedAt: number
  lastCoreVersion: string
}

export type HerdrHostDraft = {
  id?: string
  name: string
  host: string
  portText: string
  username: string
  dialVia: HerdrDialVia
  remoteCommand: string
}

export type HerdrHostDraftValidation = {
  ok: boolean
  error: string
  name: string
  host: string
  port: number
  username: string
  dialVia: HerdrDialVia
  remoteCommand: string
}

type JsonRecord = Record<string, object | string | number | boolean | null | undefined>

export function buildHerdrHostId(host: string, port: number, username: string): string {
  return `herdr:${username.trim()}@${host.trim().toLowerCase()}:${port}`
}

export function validateHerdrHostDraft(draft: HerdrHostDraft): HerdrHostDraftValidation {
  const host = draft.host.trim()
  const username = draft.username.trim()
  const portRaw = draft.portText.trim()
  const remoteCommand = draft.remoteCommand.trim()
  const dialVia: HerdrDialVia = draft.dialVia === 'tailscale' ? 'tailscale' : 'direct'

  if (!host) {
    return {
      ok: false,
      error: 'herdr.pair.errorHostRequired',
      name: '',
      host: '',
      port: 22,
      username,
      dialVia,
      remoteCommand
    }
  }
  if (!username) {
    return {
      ok: false,
      error: 'herdr.pair.errorUsernameRequired',
      name: draft.name.trim(),
      host,
      port: 22,
      username: '',
      dialVia,
      remoteCommand
    }
  }

  let port = 22
  if (portRaw.length > 0) {
    const parsed = Number(portRaw)
    if (!Number.isInteger(parsed) || parsed < 1 || parsed > 65535) {
      return {
        ok: false,
        error: 'herdr.pair.errorInvalidPort',
        name: draft.name.trim(),
        host,
        port: 22,
        username,
        dialVia,
        remoteCommand
      }
    }
    port = parsed
  }

  const name = draft.name.trim() || host
  return {
    ok: true,
    error: '',
    name,
    host,
    port,
    username,
    dialVia,
    remoteCommand
  }
}

function readStr(rec: JsonRecord, key: string): string {
  const value = rec[key]
  return typeof value === 'string' ? value : ''
}

function readNum(rec: JsonRecord, key: string, fallback: number): number {
  const value = rec[key]
  return typeof value === 'number' && Number.isFinite(value) ? value : fallback
}

export function parseHerdrHostRecord(raw: JsonRecord): HerdrHostRecord | null {
  const id = readStr(raw, 'id').trim()
  const host = readStr(raw, 'host').trim()
  const username = readStr(raw, 'username').trim()
  if (!id || !host || !username) {
    return null
  }
  const rawPort = readNum(raw, 'port', 22)
  const port = Number.isInteger(rawPort) && rawPort >= 1 && rawPort <= 65535 ? rawPort : 22
  const dialVia: HerdrDialVia = raw['dialVia'] === 'tailscale' ? 'tailscale' : 'direct'
  const rawName = readStr(raw, 'name').trim()
  return {
    id,
    name: rawName.length > 0 ? rawName : host,
    host,
    port,
    username,
    dialVia,
    hostKeyFingerprint: readStr(raw, 'hostKeyFingerprint'),
    hostKeyType: readStr(raw, 'hostKeyType'),
    remoteCommand: readStr(raw, 'remoteCommand'),
    lastOpenedAt: readNum(raw, 'lastOpenedAt', 0),
    lastCoreVersion: readStr(raw, 'lastCoreVersion')
  }
}

export function escapePosixSingleQuoted(value: string): string {
  return value.replace(/'/g, "'\\''")
}

export function buildAuthorizedKeysInstallCommand(authorizedKey: string): string {
  const trimmed = authorizedKey.trim()
  if (!trimmed) {
    return ''
  }
  const escaped = escapePosixSingleQuoted(trimmed)
  return `mkdir -p ~/.ssh && chmod 700 ~/.ssh && printf '%s\\n' '${escaped}' >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys`
}

export function abbreviateHerdrCwd(rawPath: string): string {
  const trimmed = rawPath.trim()
  if (!trimmed) {
    return ''
  }
  const parts = trimmed.split('/').filter((segment: string) => segment.length > 0)
  if (parts.length <= 2) {
    return trimmed
  }
  return `…/${parts.slice(-2).join('/')}`
}
