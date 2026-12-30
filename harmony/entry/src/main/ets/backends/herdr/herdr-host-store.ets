import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { huks } from '@kit.UniversalKeystoreKit';
import { fromBase64, fromUtf8, randomBytes, toBase64, utf8 } from '../../security/byte-codec';
import { HerdrHostRecord, parseHerdrHostRecord } from './herdr-host-config';
import { herdrNativeGenerateKeypair } from './herdr-native-bridge';

const KEY_ALIAS = 'podpilot.herdr.host-secrets.v1';
const STORE_NAME = 'podpilot-herdr-hosts';
const HOSTS_KEY = 'hosts';
const DEVICE_KEY_META = 'device_key_meta';
const DEVICE_KEY_SECRET = 'device_key_secret';
const DEVICE_KEY_AAD = 'podpilot-herdr-device-ed25519';

export interface HerdrDeviceKeyMeta {
  authorizedKey: string;
  fingerprint: string;
}

export class HerdrHostStore {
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
      throw new Error(this.initError || 'Herdr host store is unavailable.');
    }
    return this.store;
  }

  private enqueueWrite<T>(action: () => Promise<T>): Promise<T> {
    const prev = this.writeQueue;
    const next = prev.catch(() => {}).then(action);
    this.writeQueue = next.then(() => {}, () => {});
    return next;
  }

  listHosts(): HerdrHostRecord[] {
    if (!this.store) {
      return [];
    }
    try {
      const raw = this.store.getSync(HOSTS_KEY, '[]') as string;
      const rows = JSON.parse(raw) as Record<string, Object>[];
      const hosts: HerdrHostRecord[] = [];
      for (let i = 0; i < rows.length; i++) {
        const parsed = parseHerdrHostRecord(rows[i]);
        if (parsed) {
          hosts.push(parsed);
        }
      }
      hosts.sort((a: HerdrHostRecord, b: HerdrHostRecord) => b.lastOpenedAt - a.lastOpenedAt);
      return hosts;
    } catch {
      return [];
    }
  }

  getHost(hostId: string): HerdrHostRecord | undefined {
    return this.listHosts().find((item: HerdrHostRecord) => item.id === hostId);
  }

  async saveHost(record: HerdrHostRecord): Promise<HerdrHostRecord> {
    return this.enqueueWrite(async () => {
      const store = this.requireStore();
      const nextList = this.listHosts().filter((item: HerdrHostRecord) => item.id !== record.id);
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
      const nextList = this.listHosts().filter((item: HerdrHostRecord) => item.id !== hostId);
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
      const aad = `podpilot-herdr-host-password:${hostId}`;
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
      return await this.decryptString(`podpilot-herdr-host-password:${hostId}`, encrypted);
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

  async updateHostKeyPin(hostId: string, fingerprint: string, keyType: string): Promise<void> {
    if (!this.store || !hostId || !fingerprint) {
      return;
    }
    return this.enqueueWrite(async () => {
      const store = this.requireStore();
      const list = this.listHosts();
      const idx = list.findIndex((item: HerdrHostRecord) => item.id === hostId);
      if (idx < 0) {
        return;
      }
      const prev = list[idx];
      list[idx] = {
        id: prev.id,
        name: prev.name,
        host: prev.host,
        port: prev.port,
        username: prev.username,
        dialVia: prev.dialVia,
        authMethod: prev.authMethod,
        hostKeyFingerprint: fingerprint,
        hostKeyType: keyType,
        remoteCommand: prev.remoteCommand,
        lastOpenedAt: prev.lastOpenedAt,
        lastCoreVersion: prev.lastCoreVersion
      };
      store.putSync(HOSTS_KEY, JSON.stringify(list));
      await store.flush();
    });
  }

  async touchHostOpened(hostId: string, coreVersion?: string): Promise<void> {
    if (!this.store || !hostId) {
      return;
    }
    return this.enqueueWrite(async () => {
      const store = this.requireStore();
      const list = this.listHosts();
      const idx = list.findIndex((item: HerdrHostRecord) => item.id === hostId);
      if (idx < 0) {
        return;
      }
      const prev = list[idx];
      list[idx] = {
        id: prev.id,
        name: prev.name,
        host: prev.host,
        port: prev.port,
        username: prev.username,
        dialVia: prev.dialVia,
        authMethod: prev.authMethod,
        hostKeyFingerprint: prev.hostKeyFingerprint,
        hostKeyType: prev.hostKeyType,
        remoteCommand: prev.remoteCommand,
        lastOpenedAt: Date.now(),
        lastCoreVersion: coreVersion && coreVersion.length > 0 ? coreVersion : prev.lastCoreVersion
      };
      store.putSync(HOSTS_KEY, JSON.stringify(list));
      await store.flush();
    });
  }

  readDeviceKeyMeta(): HerdrDeviceKeyMeta | null {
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

  async getOrCreateDeviceKeypair(): Promise<HerdrDeviceKeyMeta> {
    const existingMeta = this.readDeviceKeyMeta();
    if (existingMeta) {
      const existingPriv = await this.readDevicePrivateKey();
      if (existingPriv.length > 0) {
        return existingMeta;
      }
    }
    return this.enqueueWrite(async () => {
      const recheckMeta = this.readDeviceKeyMeta();
      if (recheckMeta) {
        const recheckPriv = await this.readDevicePrivateKey();
        if (recheckPriv.length > 0) {
          return recheckMeta;
        }
      }
      const generated = await herdrNativeGenerateKeypair();
      if (!generated.ok || !generated.privateKeyOpenSSH || !generated.authorizedKey) {
        throw new Error(generated.error || 'Failed to generate device SSH keypair.');
      }
      const store = this.requireStore();
      const encrypted = await this.encryptString(DEVICE_KEY_AAD, generated.privateKeyOpenSSH);
      const meta: HerdrDeviceKeyMeta = {
        authorizedKey: generated.authorizedKey,
        fingerprint: generated.fingerprint
      };
      store.putSync(DEVICE_KEY_SECRET, encrypted);
      store.putSync(DEVICE_KEY_META, JSON.stringify(meta));
      await store.flush();
      return meta;
    });
  }

  async readDevicePrivateKey(): Promise<string> {
    if (!this.store) {
      return '';
    }
    let encrypted = '';
    try {
      encrypted = this.store.getSync(DEVICE_KEY_SECRET, '') as string;
    } catch {
      return '';
    }
    if (!encrypted) {
      return '';
    }
    try {
      return await this.decryptString(DEVICE_KEY_AAD, encrypted);
    } catch {
      return '';
    }
  }

  private async ensureKey(): Promise<void> {
    const options: huks.HuksOptions = { properties: [] };
    try {
      if (await huks.isKeyItemExist(KEY_ALIAS, options)) {
        return;
      }
    } catch (error) {
      if ((error as BusinessError).code !== 12000011) {
        throw error as Error;
      }
    }
    await huks.generateKeyItem(KEY_ALIAS, {
      properties: [
        { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
        { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
        {
          tag: huks.HuksTag.HUKS_TAG_PURPOSE,
          value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT | huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT
        },
        { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
        { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE }
      ]
    });
  }

  private async encryptString(aad: string, plaintext: string): Promise<string> {
    await this.ensureKey();
    const nonce = randomBytes(12);
    const options: huks.HuksOptions = {
      properties: this.cryptoProperties(huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT, nonce, aad),
      inData: utf8(plaintext)
    };
    let handleId: number | null = null;
    try {
      const handle = await huks.initSession(KEY_ALIAS, options);
      handleId = handle.handle;
      const result = await huks.finishSession(handle.handle, options);
      handleId = null;
      if (!result.outData) {
        throw new Error('HUKS encrypt returned empty output.');
      }
      return toBase64(nonce) + '.' + toBase64(result.outData);
    } catch (error) {
      if (handleId !== null) {
        try {
          await huks.abortSession(handleId, options);
        } catch {
          // Ignore abort cleanup error
        }
      }
      throw error as Error;
    }
  }

  private async decryptString(aad: string, encoded: string): Promise<string> {
    const parts = encoded.split('.');
    if (parts.length !== 2) {
      throw new Error('Stored key format invalid.');
    }
    const nonce = fromBase64(parts[0]);
    const encrypted = fromBase64(parts[1]);
    if (encrypted.length < 16) {
      throw new Error('Stored key payload truncated.');
    }
    const tag = encrypted.slice(encrypted.length - 16);
    const properties = this.cryptoProperties(huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT, nonce, aad);
    properties.push({ tag: huks.HuksTag.HUKS_TAG_AE_TAG, value: tag });
    const options: huks.HuksOptions = {
      properties,
      inData: encrypted.slice(0, encrypted.length - 16)
    };
    let handleId: number | null = null;
    try {
      const handle = await huks.initSession(KEY_ALIAS, options);
      handleId = handle.handle;
      const result = await huks.finishSession(handle.handle, options);
      handleId = null;
      if (!result.outData) {
        throw new Error('HUKS decrypt returned empty output.');
      }
      return fromUtf8(result.outData);
    } catch (error) {
      if (handleId !== null) {
        try {
          await huks.abortSession(handleId, options);
        } catch {
          // Ignore abort cleanup error
        }
      }
      throw error as Error;
    }
  }

  private cryptoProperties(purpose: huks.HuksKeyPurpose, nonce: Uint8Array, aad: string): huks.HuksParam[] {
    return [
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
      { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
      { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: purpose },
      { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
      { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
      { tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce },
      { tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: utf8(aad) }
    ];
  }
}
