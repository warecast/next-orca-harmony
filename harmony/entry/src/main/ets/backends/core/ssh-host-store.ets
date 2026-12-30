import { common } from '@kit.AbilityKit';
import { SerializedPreferencesStore } from '../../persistence/serialized-preferences';
import { HuksSecretVault } from '../../security/huks-secret-vault';
import { SecretEnvelopeFormat } from '../../security/secret-envelope';
import { SshHostRecord, SshJsonRecord } from './ssh-host-config';
import { sshNativeGenerateKeypair } from './ssh-native-bridge';

const HOSTS_KEY = 'hosts';
const DEVICE_KEY_META = 'device_key_meta';
const DEVICE_KEY_SECRET = 'device_key_secret';

export interface SshDeviceKeyMeta {
  authorizedKey: string;
  fingerprint: string;
}

export interface SshHostStoreConfig<TRecord extends SshHostRecord> {
  storeName: string;
  keyAlias: string;
  envelopeFormat: SecretEnvelopeFormat;
  deviceKeyAad: string;
  passwordAadPrefix: string;
  unavailableMessage: string;
  parseRecord: (raw: SshJsonRecord) => TRecord | null;
}

export class SshHostStore<TRecord extends SshHostRecord> {
  private readonly prefs: SerializedPreferencesStore;
  private readonly vault: HuksSecretVault;
  private readonly config: SshHostStoreConfig<TRecord>;

  constructor(context: common.Context, config: SshHostStoreConfig<TRecord>) {
    this.config = config;
    this.prefs = new SerializedPreferencesStore(context, config.storeName, config.unavailableMessage);
    this.vault = new HuksSecretVault(config.keyAlias, config.envelopeFormat);
  }

  get initError(): string {
    return this.prefs.initError;
  }

  listHosts(): TRecord[] {
    if (!this.prefs.isAvailable()) {
      return [];
    }
    try {
      const raw = this.prefs.getStringSync(HOSTS_KEY, '[]');
      const rows = JSON.parse(raw) as SshJsonRecord[];
      const hosts: TRecord[] = [];
      for (let i = 0; i < rows.length; i++) {
        const parsed = this.config.parseRecord(rows[i]);
        if (parsed) {
          hosts.push(parsed);
        }
      }
      hosts.sort((a: TRecord, b: TRecord) => b.lastOpenedAt - a.lastOpenedAt);
      return hosts;
    } catch {
      return [];
    }
  }

  getHost(hostId: string): TRecord | undefined {
    return this.listHosts().find((item: TRecord) => item.id === hostId);
  }

  async saveHost(record: TRecord): Promise<TRecord> {
    return this.prefs.enqueueWrite(async () => {
      const nextList = this.listHosts().filter((item: TRecord) => item.id !== record.id);
      nextList.push(record);
      this.prefs.putStringSync(HOSTS_KEY, JSON.stringify(nextList));
      await this.prefs.flush();
      return record;
    });
  }

  async removeHost(hostId: string): Promise<void> {
    if (!this.prefs.isAvailable()) {
      return;
    }
    return this.prefs.enqueueWrite(async () => {
      const nextList = this.listHosts().filter((item: TRecord) => item.id !== hostId);
      this.prefs.putStringSync(HOSTS_KEY, JSON.stringify(nextList));
      this.prefs.deleteSyncSafe(`host_pwd:${hostId}`);
      await this.prefs.flush();
    });
  }

  async saveHostPassword(hostId: string, password: string): Promise<void> {
    if (!this.prefs.isAvailable() || !hostId || !password) {
      return;
    }
    return this.prefs.enqueueWrite(async () => {
      const encrypted = await this.vault.encryptString(`${this.config.passwordAadPrefix}${hostId}`, password);
      this.prefs.putStringSync(`host_pwd:${hostId}`, encrypted);
      await this.prefs.flush();
    });
  }

  async readHostPassword(hostId: string): Promise<string> {
    if (!this.prefs.isAvailable() || !hostId) {
      return '';
    }
    const encrypted = this.prefs.getStringSync(`host_pwd:${hostId}`, '');
    if (!encrypted) {
      return '';
    }
    try {
      return await this.vault.decryptString(`${this.config.passwordAadPrefix}${hostId}`, encrypted);
    } catch {
      return '';
    }
  }

  async deleteHostPassword(hostId: string): Promise<void> {
    if (!this.prefs.isAvailable() || !hostId) {
      return;
    }
    return this.prefs.enqueueWrite(async () => {
      this.prefs.deleteSyncSafe(`host_pwd:${hostId}`);
      await this.prefs.flush();
    });
  }

  async updateHostKeyPin(hostId: string, fingerprint: string, keyType: string): Promise<void> {
    if (!this.prefs.isAvailable() || !hostId || !fingerprint) {
      return;
    }
    return this.prefs.enqueueWrite(async () => {
      const list = this.listHosts();
      const idx = list.findIndex((item: TRecord) => item.id === hostId);
      if (idx < 0) {
        return;
      }
      const prev = list[idx];
      const next = this.cloneWithUpdates(prev, fingerprint, keyType, prev.lastOpenedAt, prev.lastCoreVersion);
      list[idx] = next;
      this.prefs.putStringSync(HOSTS_KEY, JSON.stringify(list));
      await this.prefs.flush();
    });
  }

  async touchHostOpened(hostId: string, coreVersion?: string): Promise<void> {
    if (!this.prefs.isAvailable() || !hostId) {
      return;
    }
    return this.prefs.enqueueWrite(async () => {
      const list = this.listHosts();
      const idx = list.findIndex((item: TRecord) => item.id === hostId);
      if (idx < 0) {
        return;
      }
      const prev = list[idx];
      const nextVersion = coreVersion && coreVersion.length > 0 ? coreVersion : prev.lastCoreVersion;
      list[idx] = this.cloneWithUpdates(prev, prev.hostKeyFingerprint, prev.hostKeyType, Date.now(), nextVersion);
      this.prefs.putStringSync(HOSTS_KEY, JSON.stringify(list));
      await this.prefs.flush();
    });
  }

  readDeviceKeyMeta(): SshDeviceKeyMeta | null {
    if (!this.prefs.isAvailable()) {
      return null;
    }
    try {
      const raw = this.prefs.getStringSync(DEVICE_KEY_META, '');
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

  async readDevicePrivateKey(): Promise<string> {
    if (!this.prefs.isAvailable()) {
      return '';
    }
    const encrypted = this.prefs.getStringSync(DEVICE_KEY_SECRET, '');
    if (!encrypted) {
      return '';
    }
    try {
      return await this.vault.decryptString(this.config.deviceKeyAad, encrypted);
    } catch {
      return '';
    }
  }

  async getOrCreateDeviceKeypair(): Promise<SshDeviceKeyMeta> {
    const existingMeta = this.readDeviceKeyMeta();
    if (existingMeta) {
      const existingPriv = await this.readDevicePrivateKey();
      if (existingPriv.length > 0) {
        return existingMeta;
      }
    }
    return this.prefs.enqueueWrite(async () => {
      const recheckMeta = this.readDeviceKeyMeta();
      if (recheckMeta) {
        const recheckPriv = await this.readDevicePrivateKey();
        if (recheckPriv.length > 0) {
          return recheckMeta;
        }
      }
      const generated = await sshNativeGenerateKeypair();
      if (!generated.ok || !generated.privateKeyOpenSSH || !generated.authorizedKey) {
        throw new Error(generated.error || 'Failed to generate device SSH keypair.');
      }
      const encrypted = await this.vault.encryptString(this.config.deviceKeyAad, generated.privateKeyOpenSSH);
      const meta: SshDeviceKeyMeta = {
        authorizedKey: generated.authorizedKey,
        fingerprint: generated.fingerprint
      };
      this.prefs.putStringSync(DEVICE_KEY_SECRET, encrypted);
      this.prefs.putStringSync(DEVICE_KEY_META, JSON.stringify(meta));
      await this.prefs.flush();
      return meta;
    });
  }

  private cloneWithUpdates(
    prev: TRecord,
    hostKeyFingerprint: string,
    hostKeyType: string,
    lastOpenedAt: number,
    lastCoreVersion: string
  ): TRecord {
    const cloned: SshHostRecord = {
      id: prev.id,
      name: prev.name,
      host: prev.host,
      port: prev.port,
      username: prev.username,
      dialVia: prev.dialVia,
      authMethod: prev.authMethod,
      hostKeyFingerprint,
      hostKeyType,
      remoteCommand: prev.remoteCommand,
      lastOpenedAt,
      lastCoreVersion
    };
    return cloned as TRecord;
  }
}
