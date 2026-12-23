import type { SharedHostRelayCredential } from '../relay/client/shared-host-relay-connection'
import {
  withoutRefusedCredential,
  type SharedHostLinkEntry
} from '../relay/client/shared-host-relay-link'
import { RemoteRuntimeClientError } from '../remote-runtime-client-error'

/**
 * What a dial presents: the host's invite, the installed resume credential, or a resume credential
 * whose install may have committed before the link dropped (its version unknown until it answers).
 */
export type RelayRuntimeDial = SharedHostRelayCredential | { kind: 'pending-resume'; token: string }

export function relayCredentialToDial(
  entry: SharedHostLinkEntry,
  now: number
): RelayRuntimeDial | null {
  if (entry.resume) {
    return { kind: 'resume', token: entry.resume.token, version: entry.resume.version }
  }
  if (entry.pendingResume) {
    return { kind: 'pending-resume', token: entry.pendingResume.token }
  }
  const invite = entry.offer?.relay
  return invite && invite.inviteExpiresAt > now && invite.inviteToken !== entry.refusedInvite
    ? { kind: 'invite', inviteToken: invite.inviteToken }
    : null
}

/** A refused pending resume never committed: drop it, so the next dial installs on the invite. */
export function withoutRefusedRelayDial(entry: SharedHostLinkEntry, dial: RelayRuntimeDial) {
  return dial.kind === 'pending-resume'
    ? { ...entry, pendingResume: undefined }
    : withoutRefusedCredential(entry, dial)
}

export function relayCredentialUnavailableError(): RemoteRuntimeClientError {
  return new RemoteRuntimeClientError(
    'relay_credential_unavailable',
    'This server can be reached only over Relay, and its pairing has expired. Pair it again.'
  )
}
