import { common } from '@kit.AbilityKit';
import { SshDeviceKeyMeta, SshHostStore } from '../core/ssh-host-store';
import { HerdrHostRecord, parseHerdrHostRecord } from './herdr-host-config';

export type HerdrDeviceKeyMeta = SshDeviceKeyMeta;

/**
 * Herdr-configured view over the shared SshHostStore.
 * Preserves legacy preferences store name, HUKS key alias, AAD prefixes, and dot envelope format.
 */
export class HerdrHostStore extends SshHostStore<HerdrHostRecord> {
  constructor(context: common.Context) {
    super(context, {
      storeName: 'podpilot-herdr-hosts',
      keyAlias: 'podpilot.herdr.host-secrets.v1',
      envelopeFormat: 'dot',
      deviceKeyAad: 'podpilot-herdr-device-ed25519',
      passwordAadPrefix: 'podpilot-herdr-host-password:',
      unavailableMessage: 'Herdr host store is unavailable.',
      parseRecord: parseHerdrHostRecord
    });
  }
}
