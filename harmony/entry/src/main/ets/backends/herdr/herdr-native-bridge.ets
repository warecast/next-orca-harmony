import { BACKEND_HERDR } from '../core/backend-types';
import {
  isSshNativeAvailable,
  sshNativeCloseBridge,
  sshNativeGenerateKeypair,
  SshNativeKeypairResult,
  sshNativeOpenBridge
} from '../core/ssh-native-bridge';
import { HerdrDialVia } from './herdr-host-config';

export type HerdrNativeKeypairResult = SshNativeKeypairResult;

export interface HerdrNativeOpenConfig {
  host: string;
  port: number;
  username: string;
  privateKey?: string;
  passphrase?: string;
  password?: string;
  installAuthorizedKey?: string;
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
  authorizedKeyInstalled: boolean;
  authorizedKeyError: string;
  coreVersion: string;
  coreName: string;
  coreId: string;
}

function readStringField(rec: Record<string, Object>, key: string): string {
  const val = rec[key];
  return typeof val === 'string' ? val : '';
}

export function isHerdrNativeAvailable(): boolean {
  return isSshNativeAvailable();
}

export async function herdrNativeGenerateKeypair(): Promise<HerdrNativeKeypairResult> {
  return sshNativeGenerateKeypair();
}

export async function herdrNativeOpenBridge(
  config: HerdrNativeOpenConfig
): Promise<HerdrNativeBridgeOpenResult> {
  const res = await sshNativeOpenBridge({
    mode: BACKEND_HERDR,
    host: config.host,
    port: config.port,
    username: config.username,
    privateKey: config.privateKey,
    passphrase: config.passphrase,
    password: config.password,
    installAuthorizedKey: config.installAuthorizedKey,
    dialVia: config.dialVia,
    expectedHostKeyFingerprint: config.expectedHostKeyFingerprint,
    acceptUnknownHostKey: config.acceptUnknownHostKey,
    remoteCommand: config.remoteCommand,
    dialTimeoutMs: config.dialTimeoutMs,
    keepaliveIntervalMs: config.keepaliveIntervalMs
  });
  let coreVersion = '';
  let coreName = '';
  let coreId = '';
  if (res.hello) {
    coreVersion = readStringField(res.hello, 'version');
    const core = res.hello['core'];
    if (core && typeof core === 'object' && !Array.isArray(core)) {
      const coreRec = core as Record<string, Object>;
      coreName = readStringField(coreRec, 'name');
      coreId = readStringField(coreRec, 'id');
    }
  }
  return {
    ok: res.ok,
    error: res.error,
    errorCode: res.errorCode,
    bridgeId: res.bridgeId,
    localPort: res.localPort,
    localAddr: res.localAddr,
    wsUrl: res.wsUrl,
    wsToken: res.wsToken,
    hostKeyFingerprint: res.hostKeyFingerprint,
    hostKeyType: res.hostKeyType,
    authorizedKeyInstalled: res.authorizedKeyInstalled,
    authorizedKeyError: res.authorizedKeyError,
    coreVersion,
    coreName,
    coreId
  };
}

export async function herdrNativeCloseBridge(bridgeId: string): Promise<void> {
  return sshNativeCloseBridge(bridgeId);
}
