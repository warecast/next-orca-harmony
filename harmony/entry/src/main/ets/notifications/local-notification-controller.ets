import { bundleManager, common, wantAgent } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { notificationManager } from '@kit.NotificationKit';
import { appLog } from '../platform/diagnostic-log-service';
import {
  issueNotificationReplyNonce,
  QUICK_REPLY_NONCE_PARAM
} from '../security/local-action-guard';
import { t } from '../i18n/harmony-i18n';
import {
  AlertEventLike,
  allowsMobilePushDelivery,
  DEFAULT_NOTIFICATION_DELIVERY,
  mobilePushAlertContent,
  NotificationDeliveryPreferences,
  readPushNotificationIdentity,
  reservePhoneAlertCooldown
} from './notification-delivery-policy';
import { WINDOW_STORAGE_KEYS, getWindowStorageBoolean } from '../state/WindowStorageKeys';
import { PairedHost } from '../persistence/host-store';
import {
  NotificationAvatarComposer,
  NotificationSubjectMeta
} from './notification-avatar-composer';
import {
  formatNotificationExpandedBody,
  formatNotificationPreview,
  formatNotificationTitle
} from './notification-text-formatter';
import { isSameNotificationPaneTarget } from './notification-route';

const ERR_NOTIFICATION_DISABLED = 1600004;
const ERR_NOTIFICATION_NOT_FOUND = 1600007;
const DISMISSED_PREFS_NAME = 'orca-harmony-notif-dismissed';
const DISMISSED_PREFS_KEY = 'dismissed_seq_v1';
const DISMISSED_TTL_MS = 24 * 60 * 60 * 1000;
export const QUICK_REPLY_INPUT_KEY = 'orca_quick_reply';

export type NotificationMetadataResolver = (
  hostId: string,
  worktreeId: string,
  paneKey: string,
  event: Record<string, Object>
) => NotificationSubjectMeta | null;

interface PersistedDismissedEntry {
  seq: number;
  ts: number;
}

export class DeliveredPush {
  notificationId: string;
  notificationEpoch: string;
  notificationSeq: number;

  constructor(notificationId: string, notificationEpoch: string, notificationSeq: number) {
    this.notificationId = notificationId;
    this.notificationEpoch = notificationEpoch;
    this.notificationSeq = notificationSeq;
  }
}

class NotificationIdentity {
  key: string;
  systemId: number;
  push: DeliveredPush;

  constructor(key: string, systemId: number, push: DeliveredPush) {
    this.key = key;
    this.systemId = systemId;
    this.push = push;
  }
}

export interface ExternalAttentionNotificationInput {
  key: string;
  backend: string;
  hostId: string;
  hostName: string;
  targetId: string;
  title: string;
  body: string;
}

export class LocalNotificationController {
  private enabled: boolean = false;
  private demoModeSuppressed: boolean = false;
  private deliveryPrefs: NotificationDeliveryPreferences = {
    onlyWhenDesktopAway: DEFAULT_NOTIFICATION_DELIVERY.onlyWhenDesktopAway,
    onlyWhenAgentNeedsInput: DEFAULT_NOTIFICATION_DELIVERY.onlyWhenAgentNeedsInput,
    sound: DEFAULT_NOTIFICATION_DELIVERY.sound,
    suppressWhileViewing: DEFAULT_NOTIFICATION_DELIVERY.suppressWhileViewing
  };
  private viewingHostId: string = '';
  private viewingWorktreeId: string = '';
  private viewingPaneKey: string = '';
  private readonly delivered: Map<string, NotificationIdentity> = new Map();
  private readonly latestSeq: Map<string, number> = new Map();
  private readonly dismissedSeq: Map<string, number> = new Map();
  private readonly dismissedUpdatedAt: Map<string, number> = new Map();
  private readonly recentCooldowns: Map<string, number> = new Map();
  private readonly presenting: Set<string> = new Set();
  private readonly avatarComposer: NotificationAvatarComposer = new NotificationAvatarComposer();
  private metadataResolver: NotificationMetadataResolver | null = null;
  private appContext: common.Context | null = null;
  private dismissedPrefs: preferences.Preferences | null = null;

  setMetadataResolver(resolver: NotificationMetadataResolver | null): void {
    this.metadataResolver = resolver;
  }

  initPersistence(context: common.Context): void {
    this.appContext = context;
    try {
      this.dismissedPrefs = preferences.getPreferencesSync(context, { name: DISMISSED_PREFS_NAME });
      const raw = this.dismissedPrefs.getSync(DISMISSED_PREFS_KEY, '') as string;
      if (!raw) {
        return;
      }
      const parsed = JSON.parse(raw) as Record<string, Object>;
      const cutoff = Date.now() - DISMISSED_TTL_MS;
      let pruned = false;
      for (const key of Object.keys(parsed)) {
        const rec = parsed[key] as Record<string, Object> | undefined;
        const seq = rec && typeof rec['seq'] === 'number' ? rec['seq'] as number : -1;
        const ts = rec && typeof rec['ts'] === 'number' ? rec['ts'] as number : 0;
        if (seq >= 0 && ts >= cutoff) {
          this.dismissedSeq.set(key, Math.max(seq, this.dismissedSeq.get(key) ?? -1));
          this.dismissedUpdatedAt.set(key, ts);
        } else {
          pruned = true;
        }
      }
      if (pruned) {
        this.persistDismissedSeq();
      }
    } catch {
      // Ignore corrupt notification watermark cache
    }
  }

  setEnabled(enabled: boolean): void {
    this.enabled = enabled;
  }

  setDemoModeSuppressed(suppressed: boolean): void {
    this.demoModeSuppressed = suppressed;
  }

  setDeliveryPreferences(prefs: NotificationDeliveryPreferences): void {
    this.deliveryPrefs = {
      onlyWhenDesktopAway: prefs.onlyWhenDesktopAway,
      onlyWhenAgentNeedsInput: prefs.onlyWhenAgentNeedsInput,
      sound: prefs.sound,
      suppressWhileViewing: prefs.suppressWhileViewing
    };
  }

  getDeliveryPreferences(): NotificationDeliveryPreferences {
    return {
      onlyWhenDesktopAway: this.deliveryPrefs.onlyWhenDesktopAway,
      onlyWhenAgentNeedsInput: this.deliveryPrefs.onlyWhenAgentNeedsInput,
      sound: this.deliveryPrefs.sound,
      suppressWhileViewing: this.deliveryPrefs.suppressWhileViewing
    };
  }

  setViewingTarget(hostId: string, worktreeId: string, paneKey: string): void {
    this.viewingHostId = hostId;
    this.viewingWorktreeId = worktreeId;
    this.viewingPaneKey = paneKey;
  }

  isSettingEnabled(): boolean {
    return this.enabled;
  }

  async isEnabled(): Promise<boolean> {
    try {
      return await notificationManager.isNotificationEnabled();
    } catch {
      return false;
    }
  }

  async requestPermission(context: common.UIAbilityContext): Promise<boolean> {
    try {
      const enabled = await notificationManager.isNotificationEnabled();
      if (enabled) {
        return true;
      }
      await notificationManager.requestEnableNotification(context);
      return await notificationManager.isNotificationEnabled();
    } catch {
      return false;
    }
  }

  async present(host: PairedHost, event: Record<string, Object>): Promise<void> {
    if (!this.enabled || this.demoModeSuppressed) {
      return;
    }
    const pushEvent: AlertEventLike = {
      type: typeof event['type'] === 'string' ? event['type'] as string : '',
      source: typeof event['source'] === 'string' ? event['source'] as string : undefined,
      agentState: typeof event['agentState'] === 'string' ? event['agentState'] as string : undefined,
      desktopAllowed: typeof event['desktopAllowed'] === 'boolean' ? event['desktopAllowed'] as boolean : undefined,
      desktopAway: typeof event['desktopAway'] === 'boolean' ? event['desktopAway'] as boolean : undefined,
      notificationSeq: typeof event['notificationSeq'] === 'number' ? event['notificationSeq'] as number : undefined,
      notificationEpoch: typeof event['notificationEpoch'] === 'string' ? event['notificationEpoch'] as string : undefined,
      title: typeof event['title'] === 'string' ? event['title'] as string : undefined,
      body: typeof event['body'] === 'string' ? event['body'] as string : undefined
    };
    if (!allowsMobilePushDelivery(this.deliveryPrefs, pushEvent)) {
      appLog.info(
        'OrcaNotif',
        `present skipped reason=policy desktopAllowed=${String(event['desktopAllowed'])} desktopAway=${String(event['desktopAway'])} source=${String(event['source'] ?? '')} state=${String(event['agentState'] ?? '')}`
      );
      return;
    }
    const content = mobilePushAlertContent(pushEvent);
    if (!content) {
      return;
    }
    const worktreeId = typeof event['worktreeId'] === 'string' ? event['worktreeId'] as string : '';
    const paneKey = typeof event['paneKey'] === 'string' ? event['paneKey'] as string : '';
    const isForeground = getWindowStorageBoolean(WINDOW_STORAGE_KEYS.APP_FOREGROUND) !== false;
    if (
      this.deliveryPrefs.suppressWhileViewing &&
      isForeground &&
      this.viewingHostId === host.id &&
      (
        (paneKey.length > 0 && isSameNotificationPaneTarget(this.viewingPaneKey, paneKey)) ||
        (!paneKey && worktreeId.length > 0 && worktreeId === this.viewingWorktreeId)
      )
    ) {
      return;
    }
    const seq = content.notificationSeq;
    const epoch = content.notificationEpoch;
    const id = typeof event['notificationId'] === 'string' ? event['notificationId'] as string : `seq-${seq}`;
    const key = `${host.id}:${epoch}:${id}`;
    if ((this.latestSeq.get(key) ?? -1) >= seq || (this.dismissedSeq.get(key) ?? -1) >= seq ||
      this.presenting.has(key)) {
      return;
    }
    const workspaceKey = `${host.id}:${worktreeId || id}`;
    const reservedSlots = reservePhoneAlertCooldown(
      this.recentCooldowns,
      workspaceKey,
      {
        paneKey: paneKey || undefined,
        source: content.source,
        agentState: content.agentState ?? undefined
      },
      Date.now()
    );
    if (!reservedSlots) {
      return;
    }
    this.presenting.add(key);
    const deliveryKey = buildNotificationAppMessageId(key, seq);
    const previousIdentity = this.delivered.get(key);
    const systemId = notificationNumber(deliveryKey);
    try {
      const catalogSubject = this.metadataResolver
        ? this.metadataResolver(host.id, worktreeId, paneKey, event)
        : null;
      const subject = catalogSubject ?? this.fallbackSubjectMeta(event, content.source, content.title);
      const resolvedBotId = subject?.botId ?? '';
      const bundleName = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).name;
      const openAgent = await wantAgent.getWantAgent({
        wants: [{
          bundleName: bundleName,
          abilityName: 'EntryAbility',
          parameters: {
            hostId: host.id,
            worktreeId: worktreeId,
            paneKey: paneKey,
            botId: resolvedBotId
          }
        }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: systemId,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      });
      if ((this.dismissedSeq.get(key) ?? -1) >= seq) {
        return;
      }

      const actionButtons: Array<notificationManager.NotificationActionButton> = [
        {
          title: t('application.feedAction.viewChat'),
          wantAgent: openAgent
        }
      ];
      if (content.agentState === 'needs-input' && (paneKey.length > 0 || worktreeId.length > 0 || resolvedBotId.length > 0)) {
        const replyNonce = issueNotificationReplyNonce(this.appContext, {
          hostId: host.id,
          worktreeId: worktreeId,
          paneKey: paneKey,
          botId: resolvedBotId
        });
        const replyParams: Record<string, Object> = {
          'hostId': host.id,
          'worktreeId': worktreeId,
          'paneKey': paneKey,
          'botId': resolvedBotId,
          'notificationAction': 'reply'
        };
        replyParams[QUICK_REPLY_NONCE_PARAM] = replyNonce;
        const replyAgent = await wantAgent.getWantAgent({
          wants: [{
            bundleName: bundleName,
            abilityName: 'EntryAbility',
            parameters: replyParams
          }],
          actionType: wantAgent.OperationType.START_ABILITY,
          requestCode: (systemId % 2147483646) + 1,
          actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
        });
        actionButtons.push({
          title: t('bots.harmony.detailScreen.reply'),
          wantAgent: replyAgent,
          userInput: {
            inputKey: QUICK_REPLY_INPUT_KEY
          }
        });
      }

      const notificationIcon: image.PixelMap | null = (this.appContext && subject)
        ? await this.avatarComposer.compose(this.appContext, subject)
        : null;
      const safeTitle = formatNotificationTitle(content.title, subject?.name ?? 'PodPilot', 40);
      const previewText = formatNotificationPreview(content.body || safeTitle, 48);
      const expandedText = formatNotificationExpandedBody(content.body || safeTitle, 4, 160);
      const isLongText = expandedText.length > 42 || expandedText.includes('\n');
      const notificationContent: notificationManager.NotificationContent = isLongText
        ? {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_LONG_TEXT,
          longText: {
            title: safeTitle,
            text: previewText,
            additionalText: host.name || 'PodPilot',
            briefText: host.name || 'PodPilot',
            expandedTitle: safeTitle,
            longText: expandedText
          }
        }
        : {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: safeTitle,
            text: previewText,
            additionalText: host.name || 'PodPilot'
          }
        };
      const slotType = (content.agentState === 'needs-input' || this.deliveryPrefs.sound)
        ? notificationManager.SlotType.SOCIAL_COMMUNICATION
        : notificationManager.SlotType.SERVICE_INFORMATION;
      const request: notificationManager.NotificationRequest = {
        id: systemId,
        notificationSlotType: slotType,
        isAlertOnce: false,
        groupName: `host:${host.id}`,
        appMessageId: deliveryKey,
        content: notificationContent,
        wantAgent: openAgent,
        actionButtons: actionButtons
      };
      if (notificationIcon !== null) {
        request.largeIcon = notificationIcon;
      }
      if (previousIdentity && previousIdentity.systemId !== systemId) {
        await this.safeCancel(previousIdentity.systemId);
      }
      try {
        await notificationManager.publish(request);
        appLog.info(
          'OrcaNotif',
          `present published id=${systemId} seq=${seq} source=${content.source} state=${content.agentState ?? '-'}`
        );
      } catch (publishErr) {
        const err = publishErr as BusinessError;
        if (err.code !== ERR_NOTIFICATION_DISABLED) {
          appLog.warn('OrcaNotif', `notification publish failed code=${err.code ?? 0} msg=${err.message ?? ''}`);
        }
        return;
      }
      if ((this.dismissedSeq.get(key) ?? -1) >= seq) {
        await this.safeCancel(systemId);
        return;
      }
      this.latestSeq.set(key, seq);
      this.delivered.set(key, new NotificationIdentity(key, systemId, new DeliveredPush(id, epoch, seq)));
    } catch (err) {
      const bizErr = err as BusinessError;
      appLog.warn('OrcaNotif', `notification present failed code=${bizErr.code ?? 0} msg=${bizErr.message ?? ''}`);
    } finally {
      this.presenting.delete(key);
    }
  }

  async dismiss(host: PairedHost, event: Record<string, Object>): Promise<void> {
    const rawDelivery = event['dismissedDelivery'];
    const target = (rawDelivery && typeof rawDelivery === 'object' && !Array.isArray(rawDelivery))
      ? rawDelivery as Record<string, Object>
      : event;
    const parsedIdentity = readPushNotificationIdentity(target as object);
    const id = parsedIdentity?.notificationId ??
      (typeof target['notificationId'] === 'string' ? target['notificationId'] as string : '');
    if (!id) {
      return;
    }
    const epoch = parsedIdentity?.notificationEpoch ??
      (typeof target['notificationEpoch'] === 'string' ? target['notificationEpoch'] as string : '');
    const seq = parsedIdentity?.notificationSeq ??
      (typeof target['notificationSeq'] === 'number' ? target['notificationSeq'] as number : -1);
    if (epoch) {
      const key = `${host.id}:${epoch}:${id}`;
      this.dismissedSeq.set(key, Math.max(seq, this.dismissedSeq.get(key) ?? -1));
      this.dismissedUpdatedAt.set(key, Date.now());
      this.persistDismissedSeq();
    }
    const removals: NotificationIdentity[] = [];
    this.delivered.forEach((identity: NotificationIdentity) => {
      if (identity.push.notificationId === id && identity.key.startsWith(`${host.id}:`) &&
        (!epoch || identity.push.notificationEpoch === epoch) &&
        (seq < 0 || identity.push.notificationSeq <= seq)) {
        removals.push(identity);
      }
    });
    for (let i = 0; i < removals.length; i++) {
      this.delivered.delete(removals[i].key);
      await this.safeCancel(removals[i].systemId);
    }
  }

  deliveredPushes(host: PairedHost): DeliveredPush[] {
    const pushes: DeliveredPush[] = [];
    this.delivered.forEach((identity: NotificationIdentity) => {
      if (identity.key.startsWith(`${host.id}:`)) {
        pushes.push(identity.push);
      }
    });
    return pushes;
  }

  async reconcile(host: PairedHost, result: Record<string, Object>): Promise<void> {
    const rows = result['dismissedPushes'];
    if (!Array.isArray(rows)) {
      return;
    }
    for (let i = 0; i < rows.length; i++) {
      const row = rows[i] as Record<string, Object>;
      if (row) {
        await this.dismiss(host, row);
      }
    }
  }

  async removeHost(host: PairedHost): Promise<void> {
    const removals: NotificationIdentity[] = [];
    this.delivered.forEach((identity: NotificationIdentity) => {
      if (identity.key.startsWith(`${host.id}:`)) {
        removals.push(identity);
      }
    });
    for (let i = 0; i < removals.length; i++) {
      this.delivered.delete(removals[i].key);
      await this.safeCancel(removals[i].systemId);
    }
  }

  private persistDismissedSeq(): void {
    if (!this.dismissedPrefs) {
      return;
    }
    const cutoff = Date.now() - DISMISSED_TTL_MS;
    const payload: Record<string, PersistedDismissedEntry> = {};
    this.dismissedSeq.forEach((seq: number, key: string) => {
      const ts = this.dismissedUpdatedAt.get(key) ?? Date.now();
      if (ts >= cutoff) {
        payload[key] = { seq: seq, ts: ts };
      } else {
        this.dismissedSeq.delete(key);
        this.dismissedUpdatedAt.delete(key);
      }
    });
    try {
      this.dismissedPrefs.putSync(DISMISSED_PREFS_KEY, JSON.stringify(payload));
      this.dismissedPrefs.flush().catch(() => {});
    } catch {
      // Ignore prefs flush error
    }
  }

  private fallbackSubjectMeta(
    event: Record<string, Object>,
    source: string,
    title: string
  ): NotificationSubjectMeta | null {
    const lowerSource = (source || '').trim().toLowerCase();
    const botId = this.readFirstString(event, ['botId']).trim();
    const mascot = this.readFirstString(event, ['mascot']).trim();
    const avatarColor = this.readFirstString(event, ['avatarColor']).trim();
    const avatarUri = this.readFirstString(event, ['avatarUri']).trim();
    const rawAgent = this.readFirstString(event, ['agentType', 'agent', 'agentId', 'provider']).trim();
    if (lowerSource.includes('bot') || botId.length > 0 || mascot.length > 0) {
      return {
        kind: 'bot',
        name: title || 'Bot',
        botId: botId || undefined,
        mascot: mascot || undefined,
        avatarColor: avatarColor || undefined,
        avatarUri: avatarUri || undefined,
        agentType: rawAgent || undefined
      };
    }
    if (
      rawAgent.length > 0 ||
      lowerSource.includes('agent') ||
      lowerSource.includes('chat') ||
      lowerSource.includes('session') ||
      lowerSource.includes('terminal') ||
      lowerSource === 'test'
    ) {
      return {
        kind: 'agent',
        name: title || 'Agent',
        agentType: rawAgent || undefined
      };
    }
    return null;
  }

  private readFirstString(record: Record<string, Object>, keys: ReadonlyArray<string>): string {
    for (let i = 0; i < keys.length; i++) {
      const value = record[keys[i]];
      if (typeof value === 'string' && value.trim().length > 0) {
        return value;
      }
    }
    return '';
  }

  async publishExternalAttention(input: ExternalAttentionNotificationInput): Promise<void> {
    if (!this.enabled || this.demoModeSuppressed || !input.hostId || !input.targetId) {
      return;
    }
    const now = Date.now();
    const lastTs = this.recentCooldowns.get(input.key) ?? 0;
    if (now - lastTs < 30000) {
      return;
    }
    this.recentCooldowns.set(input.key, now);
    try {
      const bundleName = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).name;
      const systemId = notificationNumber(`ext:${input.backend}:${input.hostId}:${input.targetId}`);
      const openAgent = await wantAgent.getWantAgent({
        wants: [{
          bundleName: bundleName,
          abilityName: 'EntryAbility',
          parameters: {
            backend: input.backend,
            hostId: input.hostId,
            worktreeId: '',
            paneKey: input.targetId
          }
        }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: systemId % 2147483646,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      });
      const safeTitle = formatNotificationTitle(input.title, input.hostName || input.backend, 40);
      const previewText = formatNotificationPreview(input.body || safeTitle, 64);
      const request: notificationManager.NotificationRequest = {
        id: systemId,
        notificationSlotType: this.deliveryPrefs.sound
          ? notificationManager.SlotType.SOCIAL_COMMUNICATION
          : notificationManager.SlotType.SERVICE_INFORMATION,
        isAlertOnce: false,
        groupName: `${input.backend}:${input.hostId}`,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: safeTitle,
            text: previewText,
            additionalText: input.hostName || input.backend
          }
        },
        wantAgent: openAgent
      };
      await notificationManager.publish(request);
    } catch (err) {
      const bizErr = err as BusinessError;
      if (bizErr.code !== ERR_NOTIFICATION_DISABLED) {
        appLog.warn(
          'OrcaNotif',
          `external attention publish failed backend=${input.backend} code=${bizErr.code ?? 0} msg=${bizErr.message ?? ''}`
        );
      }
    }
  }

  private async safeCancel(systemId: number): Promise<void> {
    try {
      await notificationManager.cancel(systemId);
    } catch (err) {
      const bizErr = err as BusinessError;
      if (bizErr.code !== ERR_NOTIFICATION_NOT_FOUND) {
        appLog.warn(
          'OrcaNotif',
          `notification cancel failed id=${systemId} code=${bizErr.code ?? 0} msg=${bizErr.message ?? ''}`
        );
      }
    }
  }
}

export function buildNotificationAppMessageId(key: string, seq: number): string {
  const suffix = `:${seq}`;
  const maxPrefix = Math.max(0, 200 - suffix.length);
  return `${key.slice(0, maxPrefix)}${suffix}`;
}

function notificationNumber(value: string): number {
  let hash = 2166136261;
  for (let i = 0; i < value.length; i++) {
    hash = Math.imul(hash ^ value.charCodeAt(i), 16777619);
  }
  return (hash >>> 0) % 2147483647 + 1;
}
