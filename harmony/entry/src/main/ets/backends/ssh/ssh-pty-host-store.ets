import { common } from '@kit.AbilityKit';
import {
  buildSshHostId,
  parseSshHostRecord,
  SshHostDraft,
  SshHostRecord,
  validateSshHostDraft
} from '../core/ssh-host-config';
import { SshDeviceKeyMeta, SshHostStore } from '../core/ssh-host-store';

export type SshPtyDeviceKeyMeta = SshDeviceKeyMeta;

export function buildSshPtyHostId(host: string, port: number, username: string): string {
  return buildSshHostId('ssh', host, port, username);
}

export function validateSshPtyHostDraft(draft: SshHostDraft) {
  return validateSshHostDraft(draft, 'ssh.pair');
}

/**
 * Pure SSH PTY host store reusing SshHostStore + HuksSecretVault (v1-colon envelope).
 */
export class SshPtyHostStore extends SshHostStore<SshHostRecord> {
  constructor(context: common.Context) {
    super(context, {
      storeName: 'podpilot_ssh_hosts',
      keyAlias: 'podpilot.ssh.host-secrets.v1',
      envelopeFormat: 'v1-colon',
      deviceKeyAad: 'podpilot-ssh-device-ed25519',
      passwordAadPrefix: 'podpilot-ssh-host-password:',
      unavailableMessage: 'SSH host store is unavailable.',
      parseRecord: parseSshHostRecord
    });
  }

  async readPrivateKey(): Promise<string> {
    return this.readDevicePrivateKey();
  }

  async ensureDeviceKeypair(): Promise<SshPtyDeviceKeyMeta> {
    return this.getOrCreateDeviceKeypair();
  }
}
