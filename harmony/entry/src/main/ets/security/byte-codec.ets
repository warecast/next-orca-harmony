import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';

export function utf8(value: string): Uint8Array {
  return value.length ? new util.TextEncoder().encodeInto(value) : new Uint8Array(0);
}

export function fromUtf8(value: Uint8Array): string {
  return util.TextDecoder.create('utf-8', { fatal: true, ignoreBOM: true }).decodeToString(value);
}

const base64 = new util.Base64Helper();

export function toBase64(value: Uint8Array): string {
  return value.length ? base64.encodeToStringSync(value) : '';
}

export function toBase64Url(value: Uint8Array): string {
  return toBase64(value).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

export function fromBase64(value: string): Uint8Array {
  if (!value.length) { return new Uint8Array(0); }
  if (value.length % 4 !== 0 || /[^A-Za-z0-9+/=]/.test(value)) {
    throw new Error('Invalid base64');
  }
  const bytes = base64.decodeSync(value);
  if (toBase64(bytes) !== value) { throw new Error('Invalid base64'); }
  return bytes;
}

export function concat(parts: Uint8Array[]): Uint8Array {
  let length = 0;
  for (let i = 0; i < parts.length; i++) {
    length += parts[i].length;
  }
  const result = new Uint8Array(length);
  let offset = 0;
  for (let i = 0; i < parts.length; i++) {
    result.set(parts[i], offset);
    offset += parts[i].length;
  }
  return result;
}

export function uint32(value: number): Uint8Array {
  const result = new Uint8Array(4);
  new DataView(result.buffer).setUint32(0, value, false);
  return result;
}

export function equalBytes(left: Uint8Array, right: Uint8Array): boolean {
  if (left.length !== right.length) {
    return false;
  }
  let difference = 0;
  for (let i = 0; i < left.length; i++) {
    difference |= left[i] ^ right[i];
  }
  return difference === 0;
}

export function sha256(value: Uint8Array): Uint8Array {
  try {
    const md = cryptoFramework.createMd('SHA256');
    md.updateSync({ data: value });
    return md.digestSync().data;
  } catch (error) {
    throw new Error((error as Error).message || 'SHA-256 computation failed');
  }
}

export function randomBytes(length: number): Uint8Array {
  try {
    return cryptoFramework.createRandom().generateRandomSync(length).data;
  } catch (error) {
    throw new Error((error as Error).message || 'Random byte generation failed');
  }
}

export function hostFingerprint(publicKeyB64: string): string {
  const digest = sha256(fromBase64(publicKeyB64));
  let hex = '';
  for (let i = 0; i < 8; i++) {
    hex += digest[i].toString(16).padStart(2, '0').toUpperCase();
  }
  return `${hex.slice(0, 4)} ${hex.slice(4, 8)} ${hex.slice(8, 12)} ${hex.slice(12, 16)}`;
}

// Match Orca desktop / push-gateway deriveRelayHostId: first 16 base64url chars of SHA-256(publicKey).
export function derivePushHostFingerprint(publicKeyB64: string): string {
  const trimmed = publicKeyB64.trim();
  if (!trimmed) {
    return '';
  }
  try {
    return toBase64Url(sha256(fromBase64(trimmed))).slice(0, 16);
  } catch {
    return '';
  }
}

// Hash serialized bearer text (UTF-8), not decoded random bytes, matching Orca Relay's stored digest.
export function hashRelayCredential(token: string): string {
  return toBase64Url(sha256(utf8(token)));
}

export function mintRelayResumeToken(): string {
  return toBase64Url(randomBytes(32));
}
