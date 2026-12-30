import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { huks } from '@kit.UniversalKeystoreKit';
import { fromBase64, fromUtf8, randomBytes, toBase64, utf8 } from '../../security/byte-codec';
import { parseTmuxHostRecord, TmuxHostRecord } from './tmux-host-config';
import { tmuxNativeGenerateKeypair } from './tmux-native-bridge';

const KEY_ALIAS = 'podpilot.tmux.host-secrets.v1';
const STORE_NAME = 'podpilot_tmux_hosts';
const HOSTS_KEY = 'hosts';
const DEVICE_KEY_META = 'device_key_meta';
const DEVICE_KEY_SECRET = 'device_key_secret';
const DEVICE_KEY_AAD = 'podpilot-tmux-device-ed25519';

export interface TmuxDeviceKeyMeta {
  authorizedKey: string;
  fingerprint: string;
}

/**
 * Persists non-secret tmux host metadata, a HUKS-encrypted device Ed25519 keypair,
 * and optional HUKS-encrypted SSH passwords when key bootstrap is disabled.
 */
export class TmuxHostStore {
  private readonly store: preferences.Preferences | null;
  readonly initError: string;
  private writeQueue: Promise<void> = Promise.resolve();

  constructor(context: common.Context) {
    let resolvedStore: preferences.Preferences | null = null;
    let resolvedError = '';
    try {
      resolvedStore = preferences.getPreferencesSync(context, { name: STORE_NAME });
    } catch (err) {
      resolvedError = err instanceof Error ? err.message : String(err);
    }
    this.store = resolvedStore;
    this.initError = resolvedError;
  }

  private requireStore(): preferences.Preferences {
    if (!this.store) {
      throw new Error(this.initError || 'tmux host store is unavailable.');
    }
    return this.store;
  }

  private enqueueWrite<T>(action: () => Promise<T>): Promise<T> {
    const prev = this.writeQueue;
    const next = prev.catch(() => {}).then(action);
    this.writeQueue = next.then(() => {}, () => {});
    return next;
  }

  listHosts(): TmuxHostRecord[] {
    if (!this.store) {
      return [];
    }
    try {
      const raw = this.store.getSync(HOSTS_KEY, '[]') as string;
      const rows = JSON.parse(raw) as Record<string, Object>[];
      const hosts: TmuxHostRecord[] = [];
      for (let i = 0; i < rows.length; i++) {
        const parsed = parseTmuxHostRecord(rows[i]);
        if (parsed) {
          hosts.push(parsed);
        }
      }
      hosts.sort((a: TmuxHostRecord, b: TmuxHostRecord) => b.lastOpenedAt - a.lastOpenedAt);
      return hosts;
    } catch {
      return [];
    }
  }

  getHost(hostId: string): TmuxHostRecord | undefined {
    return this.listHosts().find((item: TmuxHostRecord) => item.id === hostId);
  }

  async saveHost(record: TmuxHostRecord): Promise<TmuxHostRecord> {
    return this.enqueueWrite(async () => {
      const store = this.requireStore();
      const nextList = this.listHosts().filter((item: TmuxHostRecord) => item.id !== record.id);
      nextList.push(record);
      store.putSync(HOSTS_KEY, JSON.stringify(nextList));
      await store.flush();
      return record;
    });
  }

  async removeHost(hostId: string): Promise<void> {
    if (!this.store) {
      return;
    }
    return this.enqueueWrite(async () => {
      const store = this.requireStore();
      const nextList = this.listHosts().filter((item: TmuxHostRecord) => item.id !== hostId);
      store.putSync(HOSTS_KEY, JSON.stringify(nextList));
      try {
        store.deleteSync(`host_pwd:${hostId}`);
      } catch {
        // Ignore missing password entry
      }
      await store.flush();
    });
  }

  async saveHostPassword(hostId: string, password: string): Promise<void> {
    if (!this.store || !hostId || !password) {
      return;
    }
    return this.enqueueWrite(async () => {
      const store = this.requireStore();
      const aad = `podpilot-tmux-host-password:${hostId}`;
      const encrypted = await this.encryptString(aad, password);
      store.putSync(`host_pwd:${hostId}`, encrypted);
      await store.flush();
    });
  }

  async readHostPassword(hostId: string): Promise<string> {
    if (!this.store || !hostId) {
      return '';
    }
    let encrypted = '';
    try {
      encrypted = this.store.getSync(`host_pwd:${hostId}`, '') as string;
    } catch {
      return '';
    }
    if (!encrypted) {
      return '';
    }
    try {
      return await this.decryptString(`podpilot-tmux-host-password:${hostId}`, encrypted);
    } catch {
      return '';
    }
  }

  async deleteHostPassword(hostId: string): Promise<void> {
    if (!this.store || !hostId) {
      return;
    }
    return this.enqueueWrite(async () => {
      const store = this.requireStore();
      try {
        store.deleteSync(`host_pwd:${hostId}`);
      } catch {
        // Ignore missing password entry
      }
      await store.flush();
    });
  }

  readDeviceKeyMeta(): TmuxDeviceKeyMeta | null {
    if (!this.store) {
      return null;
    }
    try {
      const raw = this.store.getSync(DEVICE_KEY_META, '') as string;
      if (!raw) {
        return null;
      }
      const rec = JSON.parse(raw) as Record<string, Object>;
      const authorizedKey = typeof rec['authorizedKey'] === 'string' ? (rec['authorizedKey'] as string) : '';
      const fingerprint = typeof rec['fingerprint'] === 'string' ? (rec['fingerprint'] as string) : '';
      if (!authorizedKey || !fingerprint) {
        return null;
      }
      return { authorizedKey, fingerprint };
    } catch {
      return null;
    }
  }

  async readPrivateKey(): Promise<string> {
    if (!this.store) {
      return '';
    }
    try {
      const wrapped = this.store.getSync(DEVICE_KEY_SECRET, '') as string;
      if (!wrapped) {
        return '';
      }
      return await this.decryptString(DEVICE_KEY_AAD, wrapped);
    } catch {
      return '';
    }
  }

  async ensureDeviceKeypair(): Promise<TmuxDeviceKeyMeta> {
    const existingMeta = this.readDeviceKeyMeta();
    if (existingMeta) {
      const existingPriv = await this.readPrivateKey();
      if (existingPriv.length > 0) {
        return existingMeta;
      }
    }
    const generated = await tmuxNativeGenerateKeypair();
    if (!generated.ok || !generated.privateKeyOpenSSH || !generated.authorizedKey) {
      throw new Error(generated.error || 'Failed to generate Ed25519 SSH keypair.');
    }
    const meta: TmuxDeviceKeyMeta = {
      authorizedKey: generated.authorizedKey,
      fingerprint: generated.fingerprint
    };
    await this.enqueueWrite(async () => {
      const store = this.requireStore();
      const encrypted = await this.encryptString(DEVICE_KEY_AAD, generated.privateKeyOpenSSH);
      store.putSync(DEVICE_KEY_SECRET, encrypted);
      store.putSync(DEVICE_KEY_META, JSON.stringify(meta));
      await store.flush();
    });
    return meta;
  }

  private async ensureHuksKey(): Promise<void> {
    try {
      await huks.isKeyItemExist(KEY_ALIAS, { properties: [] });
      return;
    } catch (err) {
      const code = (err as BusinessError).code;
      if (code !== huks.HuksExceptionErrCode.HUKS_ERR_CODE_ITEM_NOT_EXIST) {
        throw err as Error;
      }
    }
    const props: huks.HuksParam[] = [
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
      { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
      {
        tag: huks.HuksTag.HUKS_TAG_PURPOSE,
        value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT | huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT
      },
      { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
      { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE }
    ];
    await huks.generateKeyItem(KEY_ALIAS, { properties: props });
  }

  private async encryptString(aad: string, plaintext: string): Promise<string> {
    await this.ensureHuksKey();
    const nonce = randomBytes(12);
    const props: huks.HuksParam[] = [
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
      { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT },
      { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
      { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
      { tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce },
      { tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: utf8(aad) }
    ];
    const initRes = await huks.initSession(KEY_ALIAS, { properties: props });
    const handle = initRes.handle;
    try {
      const finishRes = await huks.finishSession(handle, {
        properties: props,
        inData: utf8(plaintext)
      });
      const out = finishRes.outData ?? new Uint8Array(0);
      return `v1:${toBase64(nonce)}:${toBase64(out)}`;
    } catch (err) {
      try {
        await huks.abortSession(handle, { properties: props });
      } catch {
        // Ignore abort error
      }
      throw err as Error;
    }
  }

  private async decryptString(aad: string, wrapped: string): Promise<string> {
    const parts = wrapped.split(':');
    if (parts.length !== 3 || parts[0] !== 'v1') {
      throw new Error('Unsupported encrypted secret format.');
    }
    const nonce = fromBase64(parts[1]);
    const cipherAndTag = fromBase64(parts[2]);
    if (cipherAndTag.length < 16) {
      throw new Error('Invalid encrypted secret payload.');
    }
    const cipherBody = cipherAndTag.slice(0, cipherAndTag.length - 16);
    const aeTag = cipherAndTag.slice(cipherAndTag.length - 16);
    const props: huks.HuksParam[] = [
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
      { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT },
      { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
      { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
      { tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce },
      { tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: utf8(aad) },
      { tag: huks.HuksTag.HUKS_TAG_AE_TAG, value: aeTag }
    ];
    const initRes = await huks.initSession(KEY_ALIAS, { properties: props });
    const handle = initRes.handle;
    try {
      const finishRes = await huks.finishSession(handle, {
        properties: props,
        inData: cipherBody
      });
      return fromUtf8(finishRes.outData ?? new Uint8Array(0));
    } catch (err) {
      try {
        await huks.abortSession(handle, { properties: props });
      } catch {
        // Ignore abort error
      }
      throw err as Error;
    }
  }
}
