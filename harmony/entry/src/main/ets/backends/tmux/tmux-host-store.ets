import { common } from '@kit.AbilityKit';
import { SshDeviceKeyMeta, SshHostStore } from '../core/ssh-host-store';
import { parseTmuxHostRecord, TmuxHostRecord } from './tmux-host-config';

export type TmuxDeviceKeyMeta = SshDeviceKeyMeta;

/**
 * tmux-configured view over the shared SshHostStore.
 * Preserves legacy preferences store name, HUKS key alias, AAD prefixes, and v1-colon envelope format.
 */
export class TmuxHostStore extends SshHostStore<TmuxHostRecord> {
  constructor(context: common.Context) {
    super(context, {
      storeName: 'podpilot_tmux_hosts',
      keyAlias: 'podpilot.tmux.host-secrets.v1',
      envelopeFormat: 'v1-colon',
      deviceKeyAad: 'podpilot-tmux-device-ed25519',
      passwordAadPrefix: 'podpilot-tmux-host-password:',
      unavailableMessage: 'tmux host store is unavailable.',
      parseRecord: parseTmuxHostRecord
    });
  }

  async readPrivateKey(): Promise<string> {
    return this.readDevicePrivateKey();
  }

  async ensureDeviceKeypair(): Promise<TmuxDeviceKeyMeta> {
    return this.getOrCreateDeviceKeypair();
  }
}
