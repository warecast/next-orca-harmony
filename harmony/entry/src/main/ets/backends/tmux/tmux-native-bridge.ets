import { BACKEND_TMUX } from '../core/backend-types';
import {
  isSshNativeAvailable,
  sshNativeCloseBridge,
  sshNativeGenerateKeypair,
  SshNativeKeypairResult,
  sshNativeOpenBridge
} from '../core/ssh-native-bridge';
import { TmuxDialVia } from './tmux-host-config';

export type TmuxNativeKeypairResult = SshNativeKeypairResult;

export interface TmuxNativeOpenConfig {
  host: string;
  port: number;
  username: string;
  privateKey?: string;
  passphrase?: string;
  password?: string;
  installAuthorizedKey?: string;
  dialVia: TmuxDialVia;
  expectedHostKeyFingerprint?: string;
  acceptUnknownHostKey?: boolean;
  remoteCommand?: string;
  dialTimeoutMs?: number;
  keepaliveIntervalMs?: number;
}

export interface TmuxNativeBridgeOpenResult {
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
  initialSession: string;
}

function readStringField(rec: Record<string, Object>, key: string): string {
  const val = rec[key];
  return typeof val === 'string' ? val : '';
}

export function isTmuxNativeAvailable(): boolean {
  return isSshNativeAvailable();
}

export async function tmuxNativeGenerateKeypair(): Promise<TmuxNativeKeypairResult> {
  return sshNativeGenerateKeypair();
}

export async function tmuxNativeOpenBridge(
  config: TmuxNativeOpenConfig
): Promise<TmuxNativeBridgeOpenResult> {
  const res = await sshNativeOpenBridge({
    mode: BACKEND_TMUX,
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
  let initialSession = '';
  if (res.hello) {
    initialSession = readStringField(res.hello, 'initialSession');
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
    initialSession
  };
}

export async function tmuxNativeCloseBridge(bridgeId: string): Promise<void> {
  return sshNativeCloseBridge(bridgeId);
}
