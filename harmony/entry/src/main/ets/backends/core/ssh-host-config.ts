export type SshDialVia = 'direct' | 'tailscale'
export type SshAuthMethod = 'key' | 'password'

export type SshHostRecord = {
  id: string
  name: string
  host: string
  port: number
  username: string
  dialVia: SshDialVia
  authMethod: SshAuthMethod
  hostKeyFingerprint: string
  hostKeyType: string
  remoteCommand: string
  lastOpenedAt: number
  lastCoreVersion: string
}

export type SshHostDraft = {
  id?: string
  name: string
  host: string
  portText: string
  username: string
  dialVia: SshDialVia
  authMethod?: SshAuthMethod
  password?: string
  bootstrapDeviceKey?: boolean
  remoteCommand: string
}

export type SshHostDraftValidation = {
  ok: boolean
  error: string
  name: string
  host: string
  port: number
  username: string
  dialVia: SshDialVia
  authMethod: SshAuthMethod
  remoteCommand: string
}

export type SshJsonRecord = Record<string, object | string | number | boolean | null | undefined>

export function buildSshHostId(
  prefix: string,
  host: string,
  port: number,
  username: string
): string {
  const normalizedPrefix = prefix.trim().toLowerCase() || 'ssh'
  return `${normalizedPrefix}:${username.trim()}@${host.trim().toLowerCase()}:${port}`
}

export function validateSshHostDraft(
  draft: SshHostDraft,
  errorPrefix: string = 'ssh.pair'
): SshHostDraftValidation {
  const host = draft.host.trim()
  const username = draft.username.trim()
  const portRaw = draft.portText.trim()
  const remoteCommand = draft.remoteCommand.trim()
  const dialVia: SshDialVia = draft.dialVia === 'tailscale' ? 'tailscale' : 'direct'
  const authMethod: SshAuthMethod = draft.authMethod === 'password' ? 'password' : 'key'

  if (!host) {
    return {
      ok: false,
      error: `${errorPrefix}.errorHostRequired`,
      name: '',
      host: '',
      port: 22,
      username,
      dialVia,
      authMethod,
      remoteCommand
    }
  }
  if (!username) {
    return {
      ok: false,
      error: `${errorPrefix}.errorUsernameRequired`,
      name: draft.name.trim(),
      host,
      port: 22,
      username: '',
      dialVia,
      authMethod,
      remoteCommand
    }
  }

  let port = 22
  if (portRaw.length > 0) {
    const parsed = Number(portRaw)
    if (!Number.isInteger(parsed) || parsed < 1 || parsed > 65535) {
      return {
        ok: false,
        error: `${errorPrefix}.errorInvalidPort`,
        name: draft.name.trim(),
        host,
        port: 22,
        username,
        dialVia,
        authMethod,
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
    authMethod,
    remoteCommand
  }
}

function readStr(rec: SshJsonRecord, key: string): string {
  const value = rec[key]
  return typeof value === 'string' ? value : ''
}

function readNum(rec: SshJsonRecord, key: string, fallback: number): number {
  const value = rec[key]
  return typeof value === 'number' && Number.isFinite(value) ? value : fallback
}

export function parseSshHostRecord(raw: SshJsonRecord): SshHostRecord | null {
  const id = readStr(raw, 'id').trim()
  const host = readStr(raw, 'host').trim()
  const username = readStr(raw, 'username').trim()
  if (!id || !host || !username) {
    return null
  }
  const rawPort = readNum(raw, 'port', 22)
  const port = Number.isInteger(rawPort) && rawPort >= 1 && rawPort <= 65535 ? rawPort : 22
  const dialVia: SshDialVia = raw['dialVia'] === 'tailscale' ? 'tailscale' : 'direct'
  const authMethod: SshAuthMethod = raw['authMethod'] === 'password' ? 'password' : 'key'
  const rawName = readStr(raw, 'name').trim()
  return {
    id,
    name: rawName.length > 0 ? rawName : host,
    host,
    port,
    username,
    dialVia,
    authMethod,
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

export function abbreviatePath(rawPath: string): string {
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

export function maskSshFingerprint(fingerprint: string): string {
  const trimmed = fingerprint.trim()
  if (!trimmed) {
    return ''
  }
  const colonIdx = trimmed.indexOf(':')
  const prefix = colonIdx !== -1 ? trimmed.slice(0, colonIdx + 1) : ''
  const body = colonIdx !== -1 ? trimmed.slice(colonIdx + 1) : trimmed
  if (body.length <= 4) {
    return `${prefix}••••`
  }
  if (body.length <= 10) {
    return `${prefix}${body.slice(0, 2)}••••${body.slice(-2)}`
  }
  return `${prefix}${body.slice(0, 4)}••••••••${body.slice(-4)}`
}
