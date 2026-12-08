import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { createOfficialE2eeV2Session, OfficialE2eeV2Session } from '../mobile/orca-mobile';
import { t } from '../i18n/harmony-i18n';

export type E2eeTransportKind = 'direct' | 'relay';

function sealAes256GcmNative(
  plaintext: Uint8Array,
  iv: Uint8Array,
  key: Uint8Array,
  aad: Uint8Array
): Uint8Array {
  try {
    const symKey = cryptoFramework.createSymKeyGenerator('AES256').convertKeySync({ data: key });
    const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
    const params: cryptoFramework.GcmParamsSpec = {
      iv: { data: iv },
      aad: { data: aad },
      authTag: { data: new Uint8Array(0) },
      algName: 'GcmParamsSpec'
    };
    cipher.initSync(cryptoFramework.CryptoMode.ENCRYPT_MODE, symKey, params);
    const sealed = cipher.doFinalSync({ data: plaintext }).data;
    const frame = new Uint8Array(12 + sealed.length);
    frame.set(iv, 0);
    frame.set(sealed.slice(sealed.length - 16), 12);
    frame.set(sealed.slice(0, sealed.length - 16), 28);
    return frame;
  } catch (error) {
    throw new Error((error as Error).message || t('transport.security.aesEncryptFailed'));
  }
}

function openAes256GcmNative(
  frame: Uint8Array,
  iv: Uint8Array,
  key: Uint8Array,
  aad: Uint8Array
): Uint8Array | null {
  if (frame.length < 28) {
    return null;
  }
  try {
    const tag = frame.slice(12, 28);
    const ciphertext = frame.slice(28);
    const symKey = cryptoFramework.createSymKeyGenerator('AES256').convertKeySync({ data: key });
    const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
    const params: cryptoFramework.GcmParamsSpec = {
      iv: { data: iv },
      aad: { data: aad },
      authTag: { data: tag },
      algName: 'GcmParamsSpec'
    };
    cipher.initSync(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, params);
    return cipher.doFinalSync({ data: ciphertext }).data;
  } catch {
    return null;
  }
}

export class E2eeV2Codec {
  private readonly session: OfficialE2eeV2Session;
  lastError: string = '';

  private constructor(session: OfficialE2eeV2Session) {
    this.session = session;
  }

  static async create(
    desktopKey: string,
    transport: E2eeTransportKind = 'direct',
    relayHostId?: string
  ): Promise<E2eeV2Codec> {
    if (transport === 'relay' && (!relayHostId || relayHostId.length === 0)) {
      throw new Error(t('transport.security.relayE2eeRequiresHostId'));
    }
    const session = createOfficialE2eeV2Session({
      desktopPublicKeyB64: desktopKey,
      transport: transport,
      relayHostId: relayHostId,
      sealAes256Gcm: sealAes256GcmNative,
      openAes256Gcm: openAes256GcmNative
    });
    return new E2eeV2Codec(session);
  }

  helloText(): string {
    return JSON.stringify(this.session.hello);
  }

  async acceptReady(raw: string): Promise<boolean> {
    try {
      const ready = JSON.parse(raw) as object;
      const accepted = this.session.acceptReady(ready);
      if (!accepted) {
        this.lastError = t('transport.security.handshakeValidationFailed');
      }
      return accepted;
    } catch (error) {
      this.lastError = (error as Error).message;
      return false;
    }
  }

  get transcriptReady(): boolean {
    return this.session.isReady;
  }

  transcriptHashB64(): string {
    return this.session.transcriptHashB64;
  }

  sealText(plaintext: string): string {
    return this.session.sealText(plaintext);
  }

  openBinary(frame: Uint8Array): Uint8Array | null {
    return this.session.openBinary(frame);
  }

  openText(frameB64: string): string | null {
    return this.session.openText(frameB64);
  }

  sealBinary(plaintext: Uint8Array): Uint8Array {
    return this.session.sealBinary(plaintext);
  }
}
