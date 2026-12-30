import { BusinessError } from '@kit.BasicServicesKit';
import { huks } from '@kit.UniversalKeystoreKit';
import { fromBase64, fromUtf8, randomBytes, toBase64, utf8 } from './byte-codec';
import { encodeSecretEnvelope, parseSecretEnvelope, SecretEnvelopeFormat } from './secret-envelope';

const HUKS_ITEM_NOT_EXIST_CODE = 12000011;
const GCM_NONCE_BYTES = 12;
const GCM_TAG_BYTES = 16;

export interface HuksSecretVaultMessages {
  keyGenFailed?: string;
  encryptFailed?: string;
  encryptError?: string;
  decryptFailed?: string;
  decryptError?: string;
  invalidFormat?: string;
  corruptedPayload?: string;
}

export class HuksSecretVault {
  readonly keyAlias: string;
  readonly envelopeFormat: SecretEnvelopeFormat;
  private readonly messages: HuksSecretVaultMessages;

  constructor(
    keyAlias: string,
    envelopeFormat: SecretEnvelopeFormat = 'dot',
    messages: HuksSecretVaultMessages = {}
  ) {
    this.keyAlias = keyAlias;
    this.envelopeFormat = envelopeFormat;
    this.messages = messages;
  }

  async ensureKey(): Promise<void> {
    const options: huks.HuksOptions = { properties: [] };
    try {
      if (await huks.isKeyItemExist(this.keyAlias, options)) {
        return;
      }
    } catch (error) {
      if ((error as BusinessError).code !== HUKS_ITEM_NOT_EXIST_CODE) {
        throw error as Error;
      }
    }
    try {
      await huks.generateKeyItem(this.keyAlias, {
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
    } catch (error) {
      throw new Error((error as Error).message || this.messages.keyGenFailed || 'HUKS key generation failed.');
    }
  }

  async encryptString(aad: string, plaintext: string): Promise<string> {
    await this.ensureKey();
    const nonce = randomBytes(GCM_NONCE_BYTES);
    const properties = this.cryptoProperties(huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT, nonce, aad);
    const options: huks.HuksOptions = {
      properties,
      inData: utf8(plaintext)
    };
    let handleId: number | null = null;
    try {
      const handle = await huks.initSession(this.keyAlias, options);
      handleId = handle.handle;
      const result = await huks.finishSession(handle.handle, options);
      handleId = null;
      if (!result.outData) {
        throw new Error(this.messages.encryptFailed || 'HUKS encrypt returned empty output.');
      }
      return encodeSecretEnvelope(this.envelopeFormat, toBase64(nonce), toBase64(result.outData));
    } catch (error) {
      if (handleId !== null) {
        try {
          await huks.abortSession(handleId, options);
        } catch {
          // Ignore abort cleanup errors
        }
      }
      throw new Error((error as Error).message || this.messages.encryptError || 'HUKS encrypt error.');
    }
  }

  async decryptString(aad: string, encoded: string): Promise<string> {
    const parts = parseSecretEnvelope(this.envelopeFormat, encoded);
    if (!parts) {
      throw new Error(this.messages.invalidFormat || 'Stored key format invalid.');
    }
    const nonce = fromBase64(parts.nonceB64);
    const encrypted = fromBase64(parts.cipherAndTagB64);
    if (encrypted.length < GCM_TAG_BYTES) {
      throw new Error(this.messages.corruptedPayload || 'Stored key payload truncated.');
    }
    const tag = encrypted.slice(encrypted.length - GCM_TAG_BYTES);
    const properties = this.cryptoProperties(huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT, nonce, aad);
    properties.push({ tag: huks.HuksTag.HUKS_TAG_AE_TAG, value: tag });
    const options: huks.HuksOptions = {
      properties,
      inData: encrypted.slice(0, encrypted.length - GCM_TAG_BYTES)
    };
    let handleId: number | null = null;
    try {
      const handle = await huks.initSession(this.keyAlias, options);
      handleId = handle.handle;
      const result = await huks.finishSession(handle.handle, options);
      handleId = null;
      if (!result.outData) {
        throw new Error(this.messages.decryptFailed || 'HUKS decrypt returned empty output.');
      }
      return fromUtf8(result.outData);
    } catch (error) {
      if (handleId !== null) {
        try {
          await huks.abortSession(handleId, options);
        } catch {
          // Ignore abort cleanup errors
        }
      }
      throw new Error((error as Error).message || this.messages.decryptError || 'HUKS decrypt error.');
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
