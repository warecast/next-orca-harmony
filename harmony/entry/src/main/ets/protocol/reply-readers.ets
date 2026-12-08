import { hostStatusSchema } from '../mobile/orca-mobile';
import { t } from '../i18n/harmony-i18n';

export class RpcFailure {
  code: string = '';
  message: string = '';
  data?: Object;
}

export class RpcResponse {
  id: string = '';
  ok: boolean = false;
  result?: Object;
  error?: RpcFailure;
  streaming?: boolean;
}

export class RpcRefusal extends Error {
  readonly code: string;
  readonly deliveryUnknown: boolean;

  constructor(message: string, code: string = 'refused', deliveryUnknown: boolean = false) {
    super(message);
    this.code = code;
    this.deliveryUnknown = deliveryUnknown;
  }
}

export function readResult(response: RpcResponse): Record<string, Object> {
  if (!response.ok) {
    throw new RpcRefusal(response.error?.message || t('transport.reply.desktopRefused'), response.error?.code || 'refused');
  }
  if (!response.result || typeof response.result !== 'object') {
    throw new RpcRefusal(t('transport.reply.invalidReply'), 'invalid_reply');
  }
  const result = response.result as Record<string, Object>;
  if (result['ok'] === false) {
    const inner = result['error'] as Record<string, Object>;
    const message = inner && typeof inner['message'] === 'string'
      ? inner['message'] as string
      : t('transport.reply.notAccepted');
    const code = inner && typeof inner['code'] === 'string' ? inner['code'] as string : 'refused';
    throw new RpcRefusal(message, code);
  }
  return result;
}

export function readStatus(response: RpcResponse): Record<string, Object> {
  const raw = readResult(response);
  try {
    return hostStatusSchema.parse(raw) as Record<string, Object>;
  } catch {
    return raw;
  }
}

export function readTerminalAccepted(response: RpcResponse): boolean {
  const result = readResult(response);
  const send = result['send'] as Record<string, Object>;
  return !!send && send['accepted'] === true;
}

export function readWorktrees(response: RpcResponse): Record<string, Object>[] {
  const result = readResult(response);
  const rows = result['worktrees'];
  if (!Array.isArray(rows)) {
    throw new RpcRefusal(t('transport.reply.missingWorktrees'), 'invalid_reply');
  }
  const accepted: Record<string, Object>[] = [];
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i] as Record<string, Object>;
    if (row && typeof row['worktreeId'] === 'string') {
      accepted.push(row);
    }
  }
  return accepted;
}

export function readSessions(response: RpcResponse): Record<string, Object>[] {
  const result = readResult(response);
  const tabs = result['tabs'];
  if (!Array.isArray(tabs)) {
    throw new RpcRefusal(t('transport.reply.missingTabs'), 'invalid_reply');
  }
  const accepted: Record<string, Object>[] = [];
  for (let i = 0; i < tabs.length; i++) {
    const tab = tabs[i] as Record<string, Object>;
    if (tab && ((tab['type'] === 'terminal' && typeof tab['terminal'] === 'string') ||
      (tab['type'] === 'agent-session' && typeof tab['sessionId'] === 'string'))) {
      accepted.push(tab);
    }
  }
  return accepted;
}
