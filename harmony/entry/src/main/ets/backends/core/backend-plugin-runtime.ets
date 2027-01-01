import { common } from '@kit.AbilityKit';
import { WidgetFocusItemLike } from '../../application/multi-backend-widget-summary';
import { TerminalStreamDriver } from '../../application/terminal-stream-driver';
import { UnifiedInboxItem } from '../../application/unified-inbox';
import {
  BackendPluginCore,
  BackendPluginHooks,
  BackendSshKeyMeta,
  BackendSshPairConfig
} from './backend-plugin';
import { SshHostDraft, SshHostRecord } from './ssh-host-config';
import { SshHostKeyChallenge } from './ssh-session-store-helpers';
import { SourceControlPort } from './source-control-port-runtime';

export interface SshPairSubmitResult {
  ok: boolean;
  hostId: string;
  error: string;
  errorCode: string;
  challenge: SshHostKeyChallenge | null;
  keyBootstrapped?: boolean;
}

export interface SshPairActionsPort {
  getHost(hostId: string): SshHostRecord | undefined;
  readDeviceKeyMeta(): BackendSshKeyMeta | null;
  ensureDeviceKeypair(): Promise<BackendSshKeyMeta>;
  testAndTrustHost(
    draft: SshHostDraft,
    expectedHostKeyFingerprint: string,
    acceptUnknownHostKey: boolean
  ): Promise<SshPairSubmitResult>;
}

export interface SshTerminalPaneChip {
  targetId: string;
  label: string;
  active: boolean;
  needsYou: boolean;
  working: boolean;
}

export interface SshTerminalHeaderSnapshot {
  title: string;
  subtitle: string;
  hostName?: string;
  cwdPath?: string;
  badgeText: string;
  badgeTone: 'question' | 'working' | 'destructive' | 'done' | 'muted';
  liveState: 'needs_you' | 'working' | 'error' | 'completed' | 'idle';
  siblingTargets: SshTerminalPaneChip[];
  canInterrupt: boolean;
  canKill: boolean;
  canUploadFile: boolean;
}

export interface SshTerminalActionsPort {
  getSnapshot(hostId: string, targetId: string): SshTerminalHeaderSnapshot;
  interrupt?(hostId: string, targetId: string): Promise<void>;
  kill?(hostId: string, targetId: string): Promise<void>;
  uploadFile?(hostId: string, targetId: string, fileName: string, base64Data: string): Promise<string>;
}

export interface BackendExecResult {
  exitCode: number;
  stdout: string;
  stderr: string;
}

export interface BackendPlugin extends BackendPluginCore<UnifiedInboxItem, WidgetFocusItemLike> {
  init(context: common.Context, hooks: BackendPluginHooks): void;
  getTerminalDriver?(hostId: string): TerminalStreamDriver | null;
  readDeviceKeyMeta?(): BackendSshKeyMeta | null;
  ensureDeviceKeypair?(): Promise<BackendSshKeyMeta>;
  getSshPairConfig?(): BackendSshPairConfig | null;
  getSshPairActions?(): SshPairActionsPort | null;
  getSshTerminalActions?(): SshTerminalActionsPort | null;
  setClipboardListener?(listener: ((text: string) => void) | null): void;
  acceptHostKeyAndReconnect?(hostId: string, fingerprint: string, keyType: string): Promise<void>;
  refreshAllHosts?(): Promise<void>;
  canOpenSourceControl?(hostId: string, targetId: string): boolean;
  createSourceControlPort?(hostId: string, targetId: string): SourceControlPort | null;
  canExecCommand?(hostId: string): boolean;
  execCommand?(
    hostId: string,
    argv: string[],
    cwd: string,
    timeoutMs?: number
  ): Promise<BackendExecResult>;
}
