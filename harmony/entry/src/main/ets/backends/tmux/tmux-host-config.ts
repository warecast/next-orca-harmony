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

export type TmuxDialVia = SshDialVia
export type TmuxAuthMethod = SshAuthMethod
export type TmuxHostRecord = SshHostRecord
export type TmuxHostDraft = SshHostDraft
export type TmuxHostDraftValidation = SshHostDraftValidation

export { buildAuthorizedKeysInstallCommand, escapePosixSingleQuoted }

export function buildTmuxHostId(host: string, port: number, username: string): string {
  return buildSshHostId('tmux', host, port, username)
}

export function validateTmuxHostDraft(draft: TmuxHostDraft): TmuxHostDraftValidation {
  return validateSshHostDraft(draft, 'tmux.pair')
}

export function parseTmuxHostRecord(raw: SshJsonRecord): TmuxHostRecord | null {
  return parseSshHostRecord(raw)
}

export function abbreviateTmuxCwd(rawPath: string): string {
  return abbreviatePath(rawPath)
}
