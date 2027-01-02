import tsnetNapi from 'libtsnet_napi.so';
import { SshDialVia } from './ssh-host-config';

export interface SshNativeKeypairResult {
  ok: boolean;
  error: string;
  privateKeyOpenSSH: string;
  authorizedKey: string;
  fingerprint: string;
}

export interface SshNativeOpenConfig {
  mode: string;
  host: string;
  port: number;
  username: string;
  privateKey?: string;
  passphrase?: string;
  password?: string;
  installAuthorizedKey?: string;
  dialVia: SshDialVia;
  expectedHostKeyFingerprint?: string;
  acceptUnknownHostKey?: boolean;
  remoteCommand?: string;
  dialTimeoutMs?: number;
  keepaliveIntervalMs?: number;
  cols?: number;
  rows?: number;
}

export interface SshNativeBridgeOpenResult {
  ok: boolean;
  error: string;
  errorCode: string;
  mode: string;
  bridgeId: string;
  localPort: number;
  localAddr: string;
  wsUrl: string;
  wsToken: string;
  hostKeyFingerprint: string;
  hostKeyType: string;
  authorizedKeyInstalled: boolean;
  authorizedKeyError: string;
  hello: Record<string, Object> | null;
}

export interface SshNativeGitReadRequest {
  bridgeId: string;
  cwd: string;
  args: string[];
  timeoutMs?: number;
  maxOutputBytes?: number;
}

export interface SshNativeGitReadResult {
  ok: boolean;
  error: string;
  errorCode: string;
  stdout: string;
  stderr: string;
  exitCode: number;
  truncated: boolean;
}

function readStringField(rec: Record<string, Object>, key: string): string {
  const val = rec[key];
  return typeof val === 'string' ? val : '';
}

function readNumberField(rec: Record<string, Object>, key: string): number {
  const val = rec[key];
  return typeof val === 'number' && Number.isFinite(val) ? val : 0;
}

function hasSshGitReadNapi(): boolean {
  try {
    return tsnetNapi !== undefined &&
      tsnetNapi !== null &&
      typeof tsnetNapi.sshGitRead === 'function';
  } catch {
    return false;
  }
}

export function isSshGitReadAvailable(): boolean {
  return hasSshGitReadNapi();
}

function hasGenericSshNapi(): boolean {
  try {
    return tsnetNapi !== undefined &&
      tsnetNapi !== null &&
      typeof tsnetNapi.sshGenerateKeypair === 'function' &&
      typeof tsnetNapi.sshOpenBridge === 'function' &&
      typeof tsnetNapi.sshCloseBridge === 'function';
  } catch {
    return false;
  }
}

function hasLegacyHerdrNapi(): boolean {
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

export function isSshNativeAvailable(): boolean {
  return hasGenericSshNapi() || hasLegacyHerdrNapi();
}

export async function sshNativeGenerateKeypair(): Promise<SshNativeKeypairResult> {
  const useGeneric = hasGenericSshNapi();
  if (!useGeneric && !hasLegacyHerdrNapi()) {
    return {
      ok: false,
      error: 'Native SSH bridge is unavailable in this build.',
      privateKeyOpenSSH: '',
      authorizedKey: '',
      fingerprint: ''
    };
  }
  try {
    const rawText = useGeneric
      ? await tsnetNapi.sshGenerateKeypair()
      : await tsnetNapi.herdrGenerateKeypair();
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

export async function sshNativeOpenBridge(
  config: SshNativeOpenConfig
): Promise<SshNativeBridgeOpenResult> {
  const useGeneric = hasGenericSshNapi();
  if (!useGeneric && !hasLegacyHerdrNapi()) {
    return {
      ok: false,
      error: 'Native SSH bridge is unavailable in this build.',
      errorCode: 'dial_failed',
      mode: config.mode,
      bridgeId: '',
      localPort: 0,
      localAddr: '',
      wsUrl: '',
      wsToken: '',
      hostKeyFingerprint: '',
      hostKeyType: '',
      authorizedKeyInstalled: false,
      authorizedKeyError: '',
      hello: null
    };
  }
  try {
    const payload = JSON.stringify(config);
    const rawText = useGeneric
      ? await tsnetNapi.sshOpenBridge(payload)
      : await tsnetNapi.herdrOpenBridge(payload);
    const rec = JSON.parse(rawText) as Record<string, Object>;
    const rawHello = rec['hello'];
    const hello =
      rawHello && typeof rawHello === 'object' && !Array.isArray(rawHello)
        ? (rawHello as Record<string, Object>)
        : null;
    return {
      ok: rec['ok'] === true,
      error: readStringField(rec, 'error'),
      errorCode: readStringField(rec, 'errorCode'),
      mode: readStringField(rec, 'mode') || config.mode,
      bridgeId: readStringField(rec, 'bridgeId'),
      localPort: readNumberField(rec, 'localPort'),
      localAddr: readStringField(rec, 'localAddr'),
      wsUrl: readStringField(rec, 'wsUrl'),
      wsToken: readStringField(rec, 'wsToken'),
      hostKeyFingerprint: readStringField(rec, 'hostKeyFingerprint'),
      hostKeyType: readStringField(rec, 'hostKeyType'),
      authorizedKeyInstalled: rec['authorizedKeyInstalled'] === true,
      authorizedKeyError: readStringField(rec, 'authorizedKeyError'),
      hello
    };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : String(err),
      errorCode: 'dial_failed',
      mode: config.mode,
      bridgeId: '',
      localPort: 0,
      localAddr: '',
      wsUrl: '',
      wsToken: '',
      hostKeyFingerprint: '',
      hostKeyType: '',
      authorizedKeyInstalled: false,
      authorizedKeyError: '',
      hello: null
    };
  }
}

export async function sshNativeCloseBridge(bridgeId: string): Promise<void> {
  if (!bridgeId) {
    return;
  }
  const useGeneric = hasGenericSshNapi();
  if (!useGeneric && !hasLegacyHerdrNapi()) {
    return;
  }
  try {
    if (useGeneric) {
      await tsnetNapi.sshCloseBridge(bridgeId);
    } else {
      await tsnetNapi.herdrCloseBridge(bridgeId);
    }
  } catch {
    // Ignore teardown errors
  }
}

export async function sshNativeGitRead(
  request: SshNativeGitReadRequest
): Promise<SshNativeGitReadResult> {
  if (!hasSshGitReadNapi()) {
    return {
      ok: false,
      error: 'Native SSH git read bridge is unavailable in this build.',
      errorCode: 'unsupported',
      stdout: '',
      stderr: '',
      exitCode: -1,
      truncated: false
    };
  }
  try {
    const payload = JSON.stringify(request);
    const rawText = await tsnetNapi.sshGitRead(payload);
    const rec = JSON.parse(rawText) as Record<string, Object>;
    const ok = rec['ok'] === true;
    const rawExit = rec['exitCode'];
    const exitCode = typeof rawExit === 'number' && Number.isFinite(rawExit) ? rawExit : (ok ? 0 : -1);
    return {
      ok,
      error: readStringField(rec, 'error'),
      errorCode: readStringField(rec, 'errorCode'),
      stdout: readStringField(rec, 'stdout'),
      stderr: readStringField(rec, 'stderr'),
      exitCode,
      truncated: rec['truncated'] === true
    };
  } catch (err) {
    return {
      ok: false,
      error: err instanceof Error ? err.message : String(err),
      errorCode: 'exec_failed',
      stdout: '',
      stderr: '',
      exitCode: -1,
      truncated: false
    };
  }
}
