import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { createOfficialE2eeV2Session, OfficialE2eeV2Session } from '../mobile/orca-mobile';
import { t, tDynamic } from '../i18n/harmony-i18n';
import { equalBytes, fromBase64 } from './byte-codec';

export type E2eeTransportKind = 'direct' | 'relay';
export type E2eeReadyVerdict = 'accepted' | 'invalid' | 'host_key_mismatch' | 'unexpected';

export const HOST_KEY_MISMATCH_REASON: string = 'host_key_mismatch';
const MOBILE_E2EE_V2_PROTOCOL: string = 'orca-mobile-e2ee';
const BASE64URL_16_PATTERN: RegExp = /^[A-Za-z0-9_-]{16}$/;
const DEFAULT_HOST_KEY_MISMATCH_MESSAGE: string =
  'Remote Orca runtime identity does not match the pinned host key. If the server was reinitialized or replaced, generate a new pairing code on the server and re-pair this client.';
const DEFAULT_INVALID_FRAME_MESSAGE: string =
  'Remote Orca runtime returned an invalid E2EE handshake frame.';
const DEFAULT_UNEXPECTED_FRAME_MESSAGE: string =
  'Remote Orca runtime returned an unexpected E2EE handshake frame.';

export class E2eeHostKeyMismatchError extends Error {
  readonly reason: string = HOST_KEY_MISMATCH_REASON;
  readonly pairingStage: string = 'host-identity';

  constructor(message?: string) {
    super(message && message.length > 0
      ? message
      : tDynamic('transport.security.hostKeyMismatch', undefined, DEFAULT_HOST_KEY_MISMATCH_MESSAGE));
    this.name = 'E2eeHostKeyMismatchError';
  }
}

function isPlainRecord(value: Object | undefined): boolean {
  return value !== undefined && typeof value === 'object' && value !== null && !Array.isArray(value);
}

function hasExactKeys(record: Record<string, Object>, expected: string[]): boolean {
  const actual = Object.keys(record).sort();
  const sortedExpected = expected.slice().sort();
  if (actual.length !== sortedExpected.length) {
    return false;
  }
  for (let i = 0; i < actual.length; i++) {
    if (actual[i] !== sortedExpected[i]) {
      return false;
    }
  }
  return true;
}

function isValidCipher(value: Object | undefined): boolean {
  return value === 'xsalsa20-poly1305' || value === 'aes-256-gcm';
}

function isTextBinaryPayloadKinds(value: Object | undefined): boolean {
  if (!Array.isArray(value)) {
    return false;
  }
  const items = value as Object[];
  return items.length === 2 && items[0] === 'text' && items[1] === 'binary';
}

function hasMatchingSelection(helloCaps: Record<string, Object>, selectionVal: Object | undefined): boolean {
  if (!isPlainRecord(selectionVal)) {
    return false;
  }
  const selection = selectionVal as Record<string, Object>;
  const ciphersVal = helloCaps['ciphers'];
  const hasCiphers = ciphersVal !== undefined;
  const expectedKeys = hasCiphers ? ['framing', 'payloadKinds', 'cipher'] : ['framing', 'payloadKinds'];
  if (!hasExactKeys(selection, expectedKeys)) {
    return false;
  }
  if (selection['framing'] !== 2 || !isTextBinaryPayloadKinds(selection['payloadKinds'])) {
    return false;
  }
  if (!hasCiphers) {
    return true;
  }
  const cipher = selection['cipher'];
  if (!Array.isArray(ciphersVal) || typeof cipher !== 'string' || !isValidCipher(cipher)) {
    return false;
  }
  const offered = ciphersVal as Object[];
  return offered.includes(cipher);
}

function parseV2Context(value: Object | undefined): Record<string, Object> | null {
  if (!isPlainRecord(value)) {
    return null;
  }
  const rec = value as Record<string, Object>;
  const transport = rec['transport'];
  const keys = transport === 'relay'
    ? ['protocol', 'initiator', 'responder', 'transport', 'relayHostId']
    : ['protocol', 'initiator', 'responder', 'transport'];
  if (!hasExactKeys(rec, keys)) {
    return null;
  }
  if (
    rec['protocol'] !== MOBILE_E2EE_V2_PROTOCOL ||
    rec['initiator'] !== 'mobile' ||
    rec['responder'] !== 'desktop' ||
    (transport !== 'direct' && transport !== 'relay')
  ) {
    return null;
  }
  if (transport === 'relay') {
    const relayHostId = rec['relayHostId'];
    if (typeof relayHostId !== 'string' || !BASE64URL_16_PATTERN.test(relayHostId)) {
      return null;
    }
  }
  return rec;
}

function contextsEqual(left: Record<string, Object>, right: Record<string, Object>): boolean {
  return left['protocol'] === right['protocol'] &&
    left['initiator'] === right['initiator'] &&
    left['responder'] === right['responder'] &&
    left['transport'] === right['transport'] &&
    left['relayHostId'] === right['relayHostId'];
}

function decodeCanonicalKeyOrNonce32(value: Object | undefined): Uint8Array | null {
  if (typeof value !== 'string' || value.length !== 44) {
    return null;
  }
  try {
    const bytes = fromBase64(value);
    return bytes.length === 32 ? bytes : null;
  } catch {
    return null;
  }
}

function isValidReadyWithDifferentHostKey(
  helloObj: object,
  readyObj: object,
  pinnedDesktopKey: Uint8Array | null
): boolean {
  if (!pinnedDesktopKey || !isPlainRecord(helloObj as Object) || !isPlainRecord(readyObj as Object)) {
    return false;
  }
  const hello = helloObj as Record<string, Object>;
  const ready = readyObj as Record<string, Object>;
  if (
    !hasExactKeys(hello, ['type', 'v', 'clientPublicKeyB64', 'clientNonceB64', 'capabilities', 'context']) ||
    !hasExactKeys(ready, ['type', 'v', 'desktopPublicKeyB64', 'clientNonceB64', 'desktopNonceB64', 'selection', 'context'])
  ) {
    return false;
  }
  if (
    hello['type'] !== 'e2ee_hello' ||
    hello['v'] !== 2 ||
    ready['type'] !== 'e2ee_ready' ||
    ready['v'] !== 2 ||
    ready['clientNonceB64'] !== hello['clientNonceB64']
  ) {
    return false;
  }
  const helloCapsVal = hello['capabilities'];
  if (!isPlainRecord(helloCapsVal) || !hasMatchingSelection(helloCapsVal as Record<string, Object>, ready['selection'])) {
    return false;
  }
  const helloContext = parseV2Context(hello['context']);
  const readyContext = parseV2Context(ready['context']);
  if (!helloContext || !readyContext || !contextsEqual(helloContext, readyContext)) {
    return false;
  }
  const desktopPublicKey = decodeCanonicalKeyOrNonce32(ready['desktopPublicKeyB64']);
  const desktopNonce = decodeCanonicalKeyOrNonce32(ready['desktopNonceB64']);
  const clientPublicKey = decodeCanonicalKeyOrNonce32(hello['clientPublicKeyB64']);
  const clientNonce = decodeCanonicalKeyOrNonce32(hello['clientNonceB64']);
  if (!desktopPublicKey || !desktopNonce || !clientPublicKey || !clientNonce) {
    return false;
  }
  return !equalBytes(desktopPublicKey, pinnedDesktopKey);
}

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
  private readonly pinnedDesktopPublicKey: Uint8Array | null;
  lastError: string = '';
  lastVerdict: E2eeReadyVerdict = 'unexpected';

  private constructor(session: OfficialE2eeV2Session, pinnedDesktopPublicKey: Uint8Array | null) {
    this.session = session;
    this.pinnedDesktopPublicKey = pinnedDesktopPublicKey;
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
    const pinnedKey = decodeCanonicalKeyOrNonce32(desktopKey.trim());
    return new E2eeV2Codec(session, pinnedKey);
  }

  helloText(): string {
    return JSON.stringify(this.session.hello);
  }

  async acceptReadyWithVerdict(raw: string): Promise<E2eeReadyVerdict> {
    let ready: object;
    try {
      ready = JSON.parse(raw) as object;
    } catch {
      this.lastVerdict = 'invalid';
      this.lastError = tDynamic('transport.security.handshakeInvalidFrame', undefined, DEFAULT_INVALID_FRAME_MESSAGE);
      return 'invalid';
    }
    try {
      const accepted = this.session.acceptReady(ready);
      if (accepted) {
        this.lastVerdict = 'accepted';
        this.lastError = '';
        return 'accepted';
      }
      if (isValidReadyWithDifferentHostKey(this.session.hello, ready, this.pinnedDesktopPublicKey)) {
        this.lastVerdict = 'host_key_mismatch';
        this.lastError = tDynamic('transport.security.hostKeyMismatch', undefined, DEFAULT_HOST_KEY_MISMATCH_MESSAGE);
        return 'host_key_mismatch';
      }
      this.lastVerdict = 'unexpected';
      this.lastError = tDynamic('transport.security.handshakeUnexpectedFrame', undefined, DEFAULT_UNEXPECTED_FRAME_MESSAGE);
      return 'unexpected';
    } catch (error) {
      this.lastVerdict = 'unexpected';
      this.lastError = (error as Error).message || t('transport.security.handshakeValidationFailed');
      return 'unexpected';
    }
  }

  async acceptReady(raw: string): Promise<boolean> {
    return (await this.acceptReadyWithVerdict(raw)) === 'accepted';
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
