import { common } from '@kit.AbilityKit';
import {
  hashRelayCredential as adapterHashRelayCredential,
  MobileRelayCredentialBundle,
  MobileRelayCredentialBundleSchema,
  PendingRelayCredentialEntry,
  RelayCredentialEntry
} from '../mobile/orca-mobile';
import { hostFingerprint } from '../security/byte-codec';
import { HuksSecretVault } from '../security/huks-secret-vault';
import { isCanonicalHttpsOrigin, PairingOffer } from '../security/pairing-codec';
import { ConnectionPreference, MobileRelayEndpoint } from '../protocol/connection-types';
import { t } from '../i18n/harmony-i18n';
import { applyUserDisconnectedFlag } from './host-disconnect-state';
import { SerializedPreferencesStore } from './serialized-preferences';

const KEY_ALIAS = 'orca.harmony.host-secrets.v1';
const STORE_NAME = 'orca-harmony-hosts';
const HOSTS_KEY = 'hosts';
const SECRET_PREFIX = 'secret:';

export interface PairedHost {
  id: string;
  name: string;
  endpoint: string;
  publicKeyB64: string;
  fingerprint: string;
  vpnEndpoint?: string;
  relay?: MobileRelayEndpoint;
  connectionPreference?: ConnectionPreference;
  lastOpenedAt?: number;
  userDisconnected?: boolean;
}

export interface RelayCredentialRecord {
  token: string;
  version: number;
  expiresAt: number;
}

interface StoredSecret {
  token: string;
  relayResumeToken?: string;
  relayResumeHash?: string;
  relayResumeVersion?: number;
  relayResumeExpiresAt?: number;
  relayGrace?: RelayCredentialEntry;
  relayPending?: PendingRelayCredentialEntry;
}

function parseConnectionPreference(value: Object | undefined): ConnectionPreference | undefined {
  if (value === 'auto' || value === 'direct' || value === 'tailscale' || value === 'relay') {
    return value as ConnectionPreference;
  }
  return undefined;
}

function parseStoredRelay(value: Object | undefined): MobileRelayEndpoint | undefined {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    return undefined;
  }
  const rec = value as Record<string, Object>;
  const directorUrl = rec['directorUrl'];
  const cellUrl = rec['cellUrl'];
  const relayHostId = rec['relayHostId'];
  const assignmentEpoch = rec['assignmentEpoch'];
  if (rec['v'] !== 1 || rec['e2eeFraming'] !== 2 ||
    typeof directorUrl !== 'string' || !isCanonicalHttpsOrigin(directorUrl) ||
    typeof cellUrl !== 'string' || !isCanonicalHttpsOrigin(cellUrl) ||
    typeof relayHostId !== 'string' || relayHostId.length === 0 ||
    typeof assignmentEpoch !== 'number' || !Number.isInteger(assignmentEpoch) || assignmentEpoch < 0) {
    return undefined;
  }
  return {
    v: 1,
    directorUrl,
    cellUrl,
    assignmentEpoch,
    relayHostId,
    e2eeFraming: 2
  };
}

export class HostStore {
  private readonly prefs: SerializedPreferencesStore;
  private readonly vault: HuksSecretVault;

  constructor(context: common.Context) {
    this.prefs = new SerializedPreferencesStore(
      context,
      STORE_NAME,
      t('transport.persistence.credentialUnavailable')
    );
    this.vault = new HuksSecretVault(KEY_ALIAS, 'dot', {
      keyGenFailed: t('transport.persistence.huksKeyGenFailed'),
      encryptFailed: t('transport.persistence.huksEncryptFailed'),
      encryptError: t('transport.persistence.huksEncryptError'),
      decryptFailed: t('transport.persistence.huksDecryptFailed'),
      decryptError: t('transport.persistence.huksDecryptError'),
      invalidFormat: t('transport.persistence.credentialInvalid'),
      corruptedPayload: t('transport.persistence.credentialCorrupted')
    });
  }

  get initError(): string {
    return this.prefs.initError;
  }

  private enqueueWrite<T>(action: () => Promise<T>): Promise<T> {
    return this.prefs.enqueueWrite(action);
  }

  listHosts(): PairedHost[] {
    if (!this.prefs.isAvailable()) {
      return [];
    }
    try {
      const raw = this.prefs.getStringSync(HOSTS_KEY, '[]');
      const rows = JSON.parse(raw) as Record<string, Object>[];
      const hosts: PairedHost[] = [];
      for (let i = 0; i < rows.length; i++) {
        const row = rows[i];
        if (typeof row['id'] === 'string' && typeof row['name'] === 'string' &&
          typeof row['endpoint'] === 'string' && typeof row['publicKeyB64'] === 'string' &&
          typeof row['fingerprint'] === 'string') {
          const host: PairedHost = {
            id: row['id'] as string,
            name: row['name'] as string,
            endpoint: row['endpoint'] as string,
            publicKeyB64: row['publicKeyB64'] as string,
            fingerprint: row['fingerprint'] as string
          };
          if (typeof row['vpnEndpoint'] === 'string' && (row['vpnEndpoint'] as string).length > 0) {
            host.vpnEndpoint = row['vpnEndpoint'] as string;
          }
          const relay = parseStoredRelay(row['relay']);
          if (relay) {
            host.relay = relay;
          }
          const pref = parseConnectionPreference(row['connectionPreference']);
          if (pref) {
            host.connectionPreference = pref;
          }
          if (typeof row['lastOpenedAt'] === 'number' && Number.isFinite(row['lastOpenedAt'] as number)) {
            host.lastOpenedAt = row['lastOpenedAt'] as number;
          }
          if (row['userDisconnected'] === true) {
            host.userDisconnected = true;
          }
          hosts.push(host);
        }
      }
      hosts.sort((a: PairedHost, b: PairedHost) => (b.lastOpenedAt ?? 0) - (a.lastOpenedAt ?? 0));
      return hosts;
    } catch {
      return [];
    }
  }

  async saveHost(offer: PairingOffer, relay?: MobileRelayEndpoint): Promise<PairedHost> {
    return this.enqueueWrite(async () => {
      const fingerprint = hostFingerprint(offer.publicKeyB64);
      const id = `direct:${fingerprint.replace(/ /g, '')}`;
      const existingList = this.listHosts();
      const prev = existingList.find((item: PairedHost) => item.id === id);
      const host: PairedHost = {
        id,
        name: offer.hostName,
        endpoint: offer.endpoint,
        publicKeyB64: offer.publicKeyB64,
        fingerprint
      };
      if (prev?.vpnEndpoint) {
        host.vpnEndpoint = prev.vpnEndpoint;
      }
      if (relay) {
        host.relay = relay;
      } else if (prev?.relay) {
        host.relay = prev.relay;
      }
      if (prev?.connectionPreference) {
        host.connectionPreference = prev.connectionPreference;
      }
      host.lastOpenedAt = prev?.lastOpenedAt ?? Date.now();

      let nextSecret: StoredSecret = { token: offer.deviceToken };
      const prevSecret = await this.readSecretOrNull(id);
      if (prevSecret?.relayResumeToken) {
        nextSecret.relayResumeToken = prevSecret.relayResumeToken;
        nextSecret.relayResumeHash = prevSecret.relayResumeHash;
        nextSecret.relayResumeVersion = prevSecret.relayResumeVersion;
        nextSecret.relayResumeExpiresAt = prevSecret.relayResumeExpiresAt;
        nextSecret.relayGrace = prevSecret.relayGrace;
        nextSecret.relayPending = prevSecret.relayPending;
      }

      const encrypted = await this.encryptSecret(id, nextSecret);
      const hosts = existingList.filter((item: PairedHost) => item.id !== id);
      hosts.push(host);
      this.prefs.putStringSync(SECRET_PREFIX + id, encrypted);
      this.prefs.putStringSync(HOSTS_KEY, JSON.stringify(hosts));
      await this.prefs.flush();
      return host;
    });
  }

  async touchHostOpened(hostId: string): Promise<void> {
    if (!hostId || !this.prefs.isAvailable()) {
      return;
    }
    return this.enqueueWrite(async () => {
      const existing = this.listHosts();
      const idx = existing.findIndex((item: PairedHost) => item.id === hostId);
      if (idx < 0) {
        return;
      }
      const now = Date.now();
      existing[idx].lastOpenedAt = now;
      existing.sort((a: PairedHost, b: PairedHost) => (b.lastOpenedAt ?? 0) - (a.lastOpenedAt ?? 0));
      this.prefs.putStringSync(HOSTS_KEY, JSON.stringify(existing));
      await this.prefs.flush();
    });
  }

  async offerForHost(host: PairedHost): Promise<PairingOffer> {
    const secret = await this.readSecret(host.id);
    return {
      endpoint: host.endpoint,
      publicKeyB64: host.publicKeyB64,
      deviceToken: secret.token,
      hostName: host.name
    };
  }

  async relayCredentialForHost(host: PairedHost): Promise<RelayCredentialRecord | null> {
    const secret = await this.readSecretOrNull(host.id);
    if (!secret || !secret.relayResumeToken) {
      return null;
    }
    return {
      token: secret.relayResumeToken,
      version: secret.relayResumeVersion ?? 1,
      expiresAt: secret.relayResumeExpiresAt ?? 0
    };
  }

  async getRelayCredentialBundle(host: PairedHost): Promise<MobileRelayCredentialBundle | null> {
    const secret = await this.readSecretOrNull(host.id);
    if (!secret || !secret.relayResumeToken) {
      return null;
    }
    const currentHash = secret.relayResumeHash || adapterHashRelayCredential(secret.relayResumeToken);
    const raw: MobileRelayCredentialBundle = {
      v: 1,
      hostId: host.id,
      deviceToken: secret.token,
      current: {
        token: secret.relayResumeToken,
        hash: currentHash,
        version: secret.relayResumeVersion ?? 1,
        expiresAt: secret.relayResumeExpiresAt ?? 0
      },
      grace: secret.relayGrace,
      pending: secret.relayPending
    };
    try {
      return MobileRelayCredentialBundleSchema.parse(raw as Object);
    } catch {
      return raw;
    }
  }

  async saveRelayCredentialBundle(hostId: string, bundle: MobileRelayCredentialBundle): Promise<void> {
    return this.enqueueWrite(async () => {
      const secret = await this.readSecret(hostId);
      secret.relayResumeToken = bundle.current.token;
      secret.relayResumeHash = bundle.current.hash;
      secret.relayResumeVersion = bundle.current.version;
      secret.relayResumeExpiresAt = bundle.current.expiresAt;
      secret.relayGrace = bundle.grace;
      secret.relayPending = bundle.pending;
      this.prefs.putStringSync(SECRET_PREFIX + hostId, await this.encryptSecret(hostId, secret));
      await this.prefs.flush();
    });
  }

  async saveRelayCredential(
    hostId: string,
    resumeToken: string,
    version: number,
    expiresAt: number
  ): Promise<void> {
    return this.enqueueWrite(async () => {
      const secret = await this.readSecret(hostId);
      secret.relayResumeToken = resumeToken;
      secret.relayResumeHash = adapterHashRelayCredential(resumeToken);
      secret.relayResumeVersion = version;
      secret.relayResumeExpiresAt = expiresAt;
      secret.relayPending = undefined;
      this.prefs.putStringSync(SECRET_PREFIX + hostId, await this.encryptSecret(hostId, secret));
      await this.prefs.flush();
    });
  }

  async setDirectEndpoint(hostId: string, endpoint: string): Promise<void> {
    const trimmed = endpoint.trim();
    if (!trimmed) {
      return;
    }
    return this.enqueueWrite(async () => {
      const hosts = this.listHosts();
      let changed = false;
      for (let i = 0; i < hosts.length; i++) {
        if (hosts[i].id === hostId && hosts[i].endpoint !== trimmed) {
          hosts[i].endpoint = trimmed;
          changed = true;
        }
      }
      if (changed && this.prefs.isAvailable()) {
        this.prefs.putStringSync(HOSTS_KEY, JSON.stringify(hosts));
        await this.prefs.flush();
      }
    });
  }

  async setVpnEndpoint(hostId: string, endpoint: string | undefined): Promise<void> {
    const trimmed = endpoint ? endpoint.trim() : '';
    return this.enqueueWrite(async () => {
      const hosts = this.listHosts();
      let changed = false;
      for (let i = 0; i < hosts.length; i++) {
        if (hosts[i].id === hostId) {
          if (trimmed.length > 0) {
            hosts[i].vpnEndpoint = trimmed;
          } else {
            hosts[i].vpnEndpoint = undefined;
          }
          changed = true;
        }
      }
      if (changed && this.prefs.isAvailable()) {
        this.prefs.putStringSync(HOSTS_KEY, JSON.stringify(hosts));
        await this.prefs.flush();
      }
    });
  }

  async setRelayEndpoint(hostId: string, relay: MobileRelayEndpoint | undefined): Promise<void> {
    return this.enqueueWrite(async () => {
      const hosts = this.listHosts();
      let changed = false;
      for (let i = 0; i < hosts.length; i++) {
        if (hosts[i].id === hostId) {
          hosts[i].relay = relay;
          changed = true;
        }
      }
      if (changed && this.prefs.isAvailable()) {
        this.prefs.putStringSync(HOSTS_KEY, JSON.stringify(hosts));
        await this.prefs.flush();
      }
    });
  }

  async setConnectionPreference(hostId: string, pref: ConnectionPreference): Promise<void> {
    return this.enqueueWrite(async () => {
      const hosts = this.listHosts();
      let changed = false;
      for (let i = 0; i < hosts.length; i++) {
        if (hosts[i].id === hostId) {
          hosts[i].connectionPreference = pref;
          changed = true;
        }
      }
      if (changed && this.prefs.isAvailable()) {
        this.prefs.putStringSync(HOSTS_KEY, JSON.stringify(hosts));
        await this.prefs.flush();
      }
    });
  }

  async setUserDisconnected(hostId: string, disconnected: boolean): Promise<void> {
    if (!hostId || !this.prefs.isAvailable()) {
      return;
    }
    return this.enqueueWrite(async () => {
      if (!this.prefs.isAvailable()) {
        return;
      }
      const hosts = this.listHosts();
      if (!applyUserDisconnectedFlag(hosts, hostId, disconnected)) {
        return;
      }
      this.prefs.putStringSync(HOSTS_KEY, JSON.stringify(hosts));
      await this.prefs.flush();
    });
  }

  async replaceToken(host: PairedHost, token: string): Promise<void> {
    return this.enqueueWrite(async () => {
      const prev = await this.readSecretOrNull(host.id);
      const next: StoredSecret = { token };
      if (prev?.relayResumeToken) {
        next.relayResumeToken = prev.relayResumeToken;
        next.relayResumeHash = prev.relayResumeHash;
        next.relayResumeVersion = prev.relayResumeVersion;
        next.relayResumeExpiresAt = prev.relayResumeExpiresAt;
        next.relayGrace = prev.relayGrace;
        next.relayPending = prev.relayPending;
      }
      this.prefs.putStringSync(SECRET_PREFIX + host.id, await this.encryptSecret(host.id, next));
      await this.prefs.flush();
    });
  }

  async removeHost(host: PairedHost): Promise<void> {
    if (!this.prefs.isAvailable()) {
      return;
    }
    return this.enqueueWrite(async () => {
      if (!this.prefs.isAvailable()) {
        return;
      }
      this.prefs.deleteSyncSafe(SECRET_PREFIX + host.id);
      this.prefs.putStringSync(HOSTS_KEY, JSON.stringify(this.listHosts().filter((item: PairedHost) => item.id !== host.id)));
      await this.prefs.flush();
    });
  }

  private async readSecret(hostId: string): Promise<StoredSecret> {
    if (!this.prefs.isAvailable()) {
      throw new Error(t('transport.persistence.credentialUnavailable'));
    }
    const encrypted = this.prefs.getStringSync(SECRET_PREFIX + hostId, '');
    if (!encrypted) {
      throw new Error(t('transport.persistence.credentialUnavailable'));
    }
    return this.decryptSecret(hostId, encrypted);
  }

  private async readSecretOrNull(hostId: string): Promise<StoredSecret | null> {
    if (!this.prefs.isAvailable()) {
      return null;
    }
    const encrypted = this.prefs.getStringSync(SECRET_PREFIX + hostId, '');
    if (!encrypted) {
      return null;
    }
    try {
      return await this.decryptSecret(hostId, encrypted);
    } catch {
      return null;
    }
  }

  private async encryptSecret(hostId: string, secret: StoredSecret): Promise<string> {
    return this.vault.encryptString(hostId, JSON.stringify(secret));
  }

  private async decryptSecret(hostId: string, encoded: string): Promise<StoredSecret> {
    const plaintext = await this.vault.decryptString(hostId, encoded);
    return JSON.parse(plaintext) as StoredSecret;
  }
}
