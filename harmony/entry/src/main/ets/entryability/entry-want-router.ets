import { common, Want } from '@kit.AbilityKit';
import { QUICK_REPLY_INPUT_KEY } from '../notifications/local-notification-controller';
import { nextNotificationTapIntent, notificationRoutes } from '../notifications/notification-route';
import { diagnosticLogService } from '../platform/diagnostic-log-service';
import { systemKits } from '../platform/system-kits-facade';
import {
  consumeNotificationReplyNonce,
  QUICK_REPLY_NONCE_PARAM
} from '../security/local-action-guard';
import { isTrustedInternalWantCaller, readCallerBundleName } from '../security/want-caller-guard';
import { setWindowStorageString, WINDOW_STORAGE_KEYS } from '../state/WindowStorageKeys';

interface FormRouterPayload {
  source?: string;
  backend?: string;
  targetTab?: string;
  targetUri?: string;
  hostId?: string;
  worktreeId?: string;
  paneKey?: string;
}

export function restoreContinuationFromWant(context: common.UIAbilityContext, want: Want): void {
  const restored = systemKits.continuationState.restoreFromWant(context, want);
  if (!restored) {
    return;
  }
  const tab = normalizeTab(restored.activeTab);
  if (tab) {
    publishTabNavigation(tab);
  }
  if (restored.hostId) {
    notificationRoutes.publish({
      hostId: restored.hostId,
      worktreeId: restored.worktreeId,
      paneKey: restored.paneKey,
      tapIntent: nextNotificationTapIntent()
    });
  }
}

export function handleIncomingAbilityWant(context: common.UIAbilityContext, want: Want): void {
  // 1. Direct URI launch (orca://..., https://podpilot.cn/...) remains open to external callers.
  if (typeof want.uri === 'string' && want.uri.length > 0) {
    if (handleOrcaUri(want.uri)) {
      return;
    }
  }

  const parameters = want.parameters;
  if (!parameters) {
    return;
  }

  const callerBundleName = readCallerBundleName(parameters);
  const selfBundleName = context.abilityInfo?.bundleName ?? '';
  if (!isTrustedInternalWantCaller(callerBundleName, selfBundleName)) {
    diagnosticLogService.warn('OrcaWant', `dropped untrusted internal Want parameters from caller=${callerBundleName}`);
    return;
  }

  // 2. Form Kit postCardAction({ action: 'router', params: {...} }) arrives serialized under parameters['params']
  const formPayload = parseFormRouterParams(parameters);
  if (formPayload) {
    if (formPayload.targetUri && handleOrcaUri(formPayload.targetUri)) {
      return;
    }
    const formTab = normalizeTab(formPayload.targetTab);
    if (formTab) {
      publishTabNavigation(formTab);
      return;
    }
    if (formPayload.hostId) {
      const backend = formPayload.backend || '';
      const worktreeId = formPayload.worktreeId || '';
      const paneKey = formPayload.paneKey || '';
      systemKits.updateContinuationState({ hostId: formPayload.hostId, worktreeId, paneKey });
      notificationRoutes.publish({
        backend: backend || undefined,
        hostId: formPayload.hostId,
        worktreeId,
        paneKey,
        tapIntent: nextNotificationTapIntent()
      });
      return;
    }
  }

  // 3. HarmonyOS App Icon Quick Shortcuts (shortcuts_config.json)
  const shortcutUri = readStringParam(parameters, 'targetUri');
  if (shortcutUri && handleOrcaUri(shortcutUri)) {
    return;
  }

  const shortcutAction = readStringParam(parameters, 'shortcutAction');
  if (shortcutAction === 'pair') {
    handleOrcaUri('orca://pair');
    return;
  }

  const directTab = normalizeTab(parameters['targetTab']) || normalizeTab(shortcutAction);
  if (directTab) {
    publishTabNavigation(directTab);
    return;
  }

  // 4. Local Notification / LiveView / Remote Push Kit tap parameters
  const hostId = readStringParam(parameters, 'hostId');
  const hostFingerprint = readStringParam(parameters, 'hostFingerprint');
  if (!hostId && !hostFingerprint) {
    return;
  }
  const backend = readStringParam(parameters, 'backend');
  const worktreeId = readStringParam(parameters, 'worktreeId');
  const paneKey = readStringParam(parameters, 'paneKey');
  const botId = readStringParam(parameters, 'botId');
  const agentState = readStringParam(parameters, 'agentState');
  const focusApproval = readStringParam(parameters, 'focusApproval');
  const paneIntent = readStringParam(parameters, 'paneIntent') || nextNotificationTapIntent();
  const rawReplyText = extractNotificationReplyText(parameters);
  const replyNonce = readStringParam(parameters, QUICK_REPLY_NONCE_PARAM);
  let replyText = '';
  if (rawReplyText.length > 0) {
    const authorized = hostId.length > 0 && consumeNotificationReplyNonce(context, replyNonce, {
      hostId: hostId,
      worktreeId: worktreeId,
      paneKey: paneKey,
      botId: botId
    });
    if (authorized) {
      replyText = rawReplyText;
    } else {
      diagnosticLogService.warn('OrcaNotif', 'dropped unauthorized notification quick-reply Want payload');
    }
  }
  if (focusApproval === '1' && hostId) {
    setWindowStorageString(WINDOW_STORAGE_KEYS.PENDING_FOCUS_APPROVAL, `${hostId}:${paneKey || worktreeId}`);
  }
  if (hostId) {
    systemKits.updateContinuationState({ hostId, worktreeId, paneKey });
  }
  notificationRoutes.publish({
    backend: backend || undefined,
    hostId,
    hostFingerprint: hostFingerprint || undefined,
    worktreeId,
    paneKey,
    botId: botId || undefined,
    agentState: agentState || undefined,
    replyText: replyText || undefined,
    tapIntent: paneIntent
  });
}

function handleOrcaUri(uri: string): boolean {
  const trimmed = uri.trim();
  if (!trimmed) {
    return false;
  }

  // Support orca://quick/new | orca://quick/voice | orca://quick/terminal
  const quickMatch = trimmed.match(/^orca:\/\/quick\/(new|voice|terminal)/i);
  if (quickMatch && quickMatch[1]) {
    const action = quickMatch[1].toLowerCase();
    publishTabNavigation(action === 'terminal' ? 'agents' : 'feed');
    setWindowStorageString(WINDOW_STORAGE_KEYS.PENDING_QUICK_ACTION, action);
    return true;
  }

  // Support orca://tab/feed | orca://tab/bots | orca://tab/agents
  const tabMatch = trimmed.match(/^orca:\/\/tab\/([a-zA-Z0-9_-]+)/i);
  if (tabMatch && tabMatch[1]) {
    const normalized = normalizeTab(tabMatch[1]);
    if (normalized) {
      publishTabNavigation(normalized);
      return true;
    }
  }

  const deepLink = systemKits.appLinking.parseDeepLink(trimmed);
  if (!deepLink) {
    return false;
  }
  systemKits.appLinking.publishDeepLink(deepLink);
  if (deepLink.hostId) {
    systemKits.updateContinuationState({
      hostId: deepLink.hostId,
      worktreeId: deepLink.worktreeId,
      paneKey: deepLink.paneKey
    });
  }
  return true;
}

function publishTabNavigation(tab: string): void {
  setWindowStorageString(WINDOW_STORAGE_KEYS.PENDING_TAB, tab);
  systemKits.updateContinuationState({ activeTab: tab });
}

function parseFormRouterParams(parameters: Record<string, Object>): FormRouterPayload | null {
  const raw = parameters['params'];
  if (typeof raw !== 'string' || raw.length === 0) {
    return null;
  }
  try {
    const parsed = JSON.parse(raw) as FormRouterPayload;
    if (parsed && typeof parsed === 'object') {
      return parsed;
    }
  } catch {
    // Not JSON form params
  }
  return null;
}

function normalizeTab(value: Object | undefined): string {
  if (typeof value !== 'string') {
    return '';
  }
  const lower = value.trim().toLowerCase();
  if (lower === 'feed' || lower === 'bots' || lower === 'agents') {
    return lower;
  }
  return '';
}

function extractNotificationReplyText(parameters: Record<string, Object>): string {
  const direct = parameters[QUICK_REPLY_INPUT_KEY];
  if (typeof direct === 'string' && direct.trim().length > 0) {
    return direct.trim();
  }
  const nested = parameters['ohos.notification.userInput'];
  if (nested && typeof nested === 'object' && !Array.isArray(nested)) {
    const inputMap = nested as Record<string, Object>;
    const nestedValue = inputMap[QUICK_REPLY_INPUT_KEY];
    if (typeof nestedValue === 'string' && nestedValue.trim().length > 0) {
      return nestedValue.trim();
    }
  }
  return '';
}

function readStringParam(parameters: Record<string, Object>, key: string): string {
  const value = parameters[key];
  return typeof value === 'string' ? value : '';
}
