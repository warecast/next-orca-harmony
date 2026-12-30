import { common } from '@kit.AbilityKit';
import {
  buildSshHostId,
  parseSshHostRecord,
  SshHostDraft,
  SshHostRecord,
  validateSshHostDraft
} from '../core/ssh-host-config';
import { SshDeviceKeyMeta, SshHostStore } from '../core/ssh-host-store';

export type RexDeviceKeyMeta = SshDeviceKeyMeta;

export function buildRexHostId(host: string, port: number, username: string): string {
  return buildSshHostId('rex', host, port, username);
}

export function validateRexHostDraft(draft: SshHostDraft) {
  return validateSshHostDraft(draft, 'rex.pair');
}

/**
 * Rex host store reusing SshHostStore + HuksSecretVault (v1-colon envelope).
 */
export class RexHostStore extends SshHostStore<SshHostRecord> {
  constructor(context: common.Context) {
    super(context, {
      storeName: 'podpilot_rex_hosts',
      keyAlias: 'podpilot.rex.host-secrets.v1',
      envelopeFormat: 'v1-colon',
      deviceKeyAad: 'podpilot-rex-device-ed25519',
      passwordAadPrefix: 'podpilot-rex-host-password:',
      unavailableMessage: 'Rex host store is unavailable.',
      parseRecord: parseSshHostRecord
    });
  }

  async readPrivateKey(): Promise<string> {
    return this.readDevicePrivateKey();
  }

  async ensureDeviceKeypair(): Promise<RexDeviceKeyMeta> {
    return this.getOrCreateDeviceKeypair();
  }
}
