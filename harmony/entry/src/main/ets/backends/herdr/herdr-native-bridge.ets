import tsnetNapi from 'libtsnet_napi.so';
import { HerdrDialVia } from './herdr-host-config';

export interface HerdrNativeKeypairResult {
  ok: boolean;
  error: string;
  privateKeyOpenSSH: string;
  authorizedKey: string;
  fingerprint: string;
}

export interface HerdrNativeOpenConfig {
  host: string;
  port: number;
  username: string;
  privateKey: string;
  passphrase?: string;
  dialVia: HerdrDialVia;
  expectedHostKeyFingerprint?: string;
  acceptUnknownHostKey?: boolean;
  remoteCommand?: string;
  dialTimeoutMs?: number;
  keepaliveIntervalMs?: number;
}

export interface HerdrNativeBridgeOpenResult {
  ok: boolean;
  error: string;
  errorCode: string;
  bridgeId: string;
  localPort: number;
  localAddr: string;
  wsUrl: string;
  wsToken: string;
  hostKeyFingerprint: string;
  hostKeyType: string;
  coreVersion: string;
  coreName: string;
  coreId: string;
}

function readStringField(rec: Record<string, Object>, key: string): string {
  const val = rec[key];
  return typeof val === 'string' ? val : '';
}

function readNumberField(rec: Record<string, Object>, key: string): number {
  const val = rec[key];
  return typeof val === 'number' && Number.isFinite(val) ? val : 0;
}

export function isHerdrNativeAvailable(): boolean {
  try {
    return tsnetNapi !== undefined &&
      tsnetNapi !== null &&
      typeof tsnetNapi.herdrGenerateKeypair === 'function' &&
      typeof tsnetNapi.herdrOpenBridge === 'function' &&
      typeof tsnetNapi.herdrCloseBridge === 'function';
  } catch {
    return false;
  }
}

export async function herdrNativeGenerateKeypair(): Promise<HerdrNativeKeypairResult> {
  if (!isHerdrNativeAvailable()) {
    return {
      ok: false,
      error: 'Native Herdr SSH bridge is unavailable in this build.',
      privateKeyOpenSSH: '',
      authorizedKey: '',
      fingerprint: ''
    };
  }
  try {
    const rawText = await tsnetNapi.herdrGenerateKeypair();
    const rec = JSON.parse(rawText) as Record<string, Object>;
    return {
      ok: rec['ok'] === true,
      error: readStringField(rec, 'error'),
      privateKeyOpenSSH: readStringField(rec, 'privateKeyOpenSSH'),
      authorizedKey: readStringField(rec, 'authorizedKey'),
      fingerprint: readStringField(rec, 'fingerprint')
    };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : String(err),
      privateKeyOpenSSH: '',
      authorizedKey: '',
      fingerprint: ''
    };
  }
}

export async function herdrNativeOpenBridge(config: HerdrNativeOpenConfig): Promise<HerdrNativeBridgeOpenResult> {
  if (!isHerdrNativeAvailable()) {
    return {
      ok: false,
      error: 'Native Herdr SSH bridge is unavailable in this build.',
      errorCode: 'dial_failed',
      bridgeId: '',
      localPort: 0,
      localAddr: '',
      wsUrl: '',
      wsToken: '',
      hostKeyFingerprint: '',
      hostKeyType: '',
      coreVersion: '',
      coreName: '',
      coreId: ''
    };
  }
  try {
    const payload = JSON.stringify(config);
    const rawText = await tsnetNapi.herdrOpenBridge(payload);
    const rec = JSON.parse(rawText) as Record<string, Object>;
    let coreVersion = '';
    let coreName = '';
    let coreId = '';
    const hello = rec['hello'];
    if (hello && typeof hello === 'object' && !Array.isArray(hello)) {
      const helloRec = hello as Record<string, Object>;
      coreVersion = readStringField(helloRec, 'version');
      const core = helloRec['core'];
      if (core && typeof core === 'object' && !Array.isArray(core)) {
        const coreRec = core as Record<string, Object>;
        coreName = readStringField(coreRec, 'name');
        coreId = readStringField(coreRec, 'id');
      }
    }
    return {
      ok: rec['ok'] === true,
      error: readStringField(rec, 'error'),
      errorCode: readStringField(rec, 'errorCode'),
      bridgeId: readStringField(rec, 'bridgeId'),
      localPort: readNumberField(rec, 'localPort'),
      localAddr: readStringField(rec, 'localAddr'),
      wsUrl: readStringField(rec, 'wsUrl'),
      wsToken: readStringField(rec, 'wsToken'),
      hostKeyFingerprint: readStringField(rec, 'hostKeyFingerprint'),
      hostKeyType: readStringField(rec, 'hostKeyType'),
      coreVersion,
      coreName,
      coreId
    };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : String(err),
      errorCode: 'dial_failed',
      bridgeId: '',
      localPort: 0,
      localAddr: '',
      wsUrl: '',
      wsToken: '',
      hostKeyFingerprint: '',
      hostKeyType: '',
      coreVersion: '',
      coreName: '',
      coreId: ''
    };
  }
}

export async function herdrNativeCloseBridge(bridgeId: string): Promise<void> {
  if (!bridgeId || !isHerdrNativeAvailable()) {
    return;
  }
  try {
    await tsnetNapi.herdrCloseBridge(bridgeId);
  } catch {
    // Ignore teardown errors
  }
}
