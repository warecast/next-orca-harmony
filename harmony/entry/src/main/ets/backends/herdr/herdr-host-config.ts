import {
  abbreviatePath,
  buildAuthorizedKeysInstallCommand,
  buildSshHostId,
  escapePosixSingleQuoted,
  parseSshHostRecord,
  type SshAuthMethod,
  type SshDialVia,
  type SshHostDraft,
  type SshHostDraftValidation,
  type SshHostRecord,
  type SshJsonRecord,
  validateSshHostDraft
} from '../core/ssh-host-config'

export type HerdrDialVia = SshDialVia
export type HerdrAuthMethod = SshAuthMethod
export type HerdrHostRecord = SshHostRecord
export type HerdrHostDraft = SshHostDraft
export type HerdrHostDraftValidation = SshHostDraftValidation

export { buildAuthorizedKeysInstallCommand, escapePosixSingleQuoted }

export function buildHerdrHostId(host: string, port: number, username: string): string {
  return buildSshHostId('herdr', host, port, username)
}

export function validateHerdrHostDraft(draft: HerdrHostDraft): HerdrHostDraftValidation {
  return validateSshHostDraft(draft, 'herdr.pair')
}

export function parseHerdrHostRecord(raw: SshJsonRecord): HerdrHostRecord | null {
  return parseSshHostRecord(raw)
}

export function abbreviateHerdrCwd(rawPath: string): string {
  return abbreviatePath(rawPath)
}
