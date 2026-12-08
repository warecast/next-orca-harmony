import { bundleManager, common, wantAgent } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AGENT_ICONS } from '../mobile/agent-icons';
import { BOT_MASCOTS } from '../mobile/bot-mascots';
import {
  allowsMobilePushDelivery,
  DEFAULT_NOTIFICATION_DELIVERY,
  mobilePushAlertContent,
  NotificationDeliveryPreferences,
  readPushNotificationIdentity,
  reserveNotificationCooldown
} from '../mobile/orca-mobile';
import { WINDOW_STORAGE_KEYS, getWindowStorageBoolean } from '../state/WindowStorageKeys';
import { PairedHost } from '../persistence/host-store';

const MAX_ICON_CACHE_ENTRIES = 32;

const ERR_NOTIFICATION_DISABLED = 1600004;
const ERR_NOTIFICATION_NOT_FOUND = 1600007;
const DISMISSED_PREFS_NAME = 'orca-harmony-notif-dismissed';
const DISMISSED_PREFS_KEY = 'dismissed_seq_v1';
const DISMISSED_TTL_MS = 24 * 60 * 60 * 1000;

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
  private readonly iconCache: Map<string, image.PixelMap> = new Map();
  private appContext: common.Context | null = null;
  private dismissedPrefs: preferences.Preferences | null = null;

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
    const pushEvent: Record<string, object> = event as Record<string, object>;
    if (!allowsMobilePushDelivery(this.deliveryPrefs, pushEvent)) {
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
        (paneKey.length > 0 && paneKey === this.viewingPaneKey) ||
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
    const dedupeKey = `${host.id}:${content.source}:${paneKey || worktreeId || id}`;
    if (!reserveNotificationCooldown(this.recentCooldowns, dedupeKey, Date.now())) {
      return;
    }
    this.presenting.add(key);
    const systemId = notificationNumber(key);
    try {
      const agent = await wantAgent.getWantAgent({
        wants: [{
          bundleName: bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).name,
          abilityName: 'EntryAbility',
          parameters: {
            hostId: host.id,
            worktreeId: worktreeId,
            paneKey: paneKey
          }
        }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: systemId,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      });
      if ((this.dismissedSeq.get(key) ?? -1) >= seq) {
        return;
      }
      const notificationIcon = await this.resolveNotificationIcon(event, content.source);
      const request: notificationManager.NotificationRequest = {
        id: systemId,
        notificationSlotType: this.deliveryPrefs.sound
          ? notificationManager.SlotType.SOCIAL_COMMUNICATION
          : notificationManager.SlotType.SERVICE_INFORMATION,
        isAlertOnce: !this.deliveryPrefs.sound,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: content.title,
            text: content.body,
            additionalText: host.name
          }
        },
        wantAgent: agent
      };
      if (notificationIcon !== null) {
        request.largeIcon = notificationIcon;
        request.overlayIcon = notificationIcon;
      }
      try {
        await notificationManager.publish(request);
      } catch (publishErr) {
        const err = publishErr as BusinessError;
        if (err.code !== ERR_NOTIFICATION_DISABLED) {
          hilog.warn(0x0001, 'OrcaNotif', 'notification publish failed code=%{public}d msg=%{public}s',
            err.code ?? 0, err.message ?? '');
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
      hilog.warn(0x0001, 'OrcaNotif', 'notification present failed code=%{public}d msg=%{public}s',
        bizErr.code ?? 0, bizErr.message ?? '');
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

  private async resolveNotificationIcon(
    event: Record<string, Object>,
    source: string
  ): Promise<image.PixelMap | null> {
    if (!this.appContext) {
      return null;
    }
    const lowerSource = (source || '').trim().toLowerCase();
    const botId = typeof event['botId'] === 'string' ? (event['botId'] as string).trim() : '';
    const mascot = typeof event['mascot'] === 'string' ? (event['mascot'] as string).trim() : '';
    const isBotEvent = lowerSource.includes('bot') || botId.length > 0 || mascot.length > 0;

    let cacheKey = '';
    let resource: Resource | null = null;
    if (isBotEvent) {
      if (mascot && BOT_MASCOTS[mascot]) {
        cacheKey = `bot:mascot:${mascot}`;
        resource = BOT_MASCOTS[mascot];
      } else {
        cacheKey = 'bot:default';
        resource = $r('app.media.orca_bot');
      }
    } else {
      const rawAgent = this.readFirstString(event, ['agentType', 'agent', 'agentId', 'provider']);
      const normalizedAgent = rawAgent.trim().toLowerCase();
      if (normalizedAgent && AGENT_ICONS[normalizedAgent]) {
        cacheKey = `agent:${normalizedAgent}`;
        resource = AGENT_ICONS[normalizedAgent];
      } else if (lowerSource.includes('agent') || lowerSource.includes('chat') || lowerSource.includes('session')) {
        cacheKey = 'agent:default';
        resource = $r('app.media.orca_chat');
      }
    }

    if (!cacheKey || resource === null) {
      return null;
    }
    const cached = this.iconCache.get(cacheKey);
    if (cached) {
      return cached;
    }
    try {
      const bytes = await this.appContext.resourceManager.getMediaContent(resource.id);
      const imageSource = image.createImageSource(bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
      try {
        const pixelMap = await imageSource.createPixelMap({
          desiredSize: { width: 96, height: 96 }
        });
        if (this.iconCache.size >= MAX_ICON_CACHE_ENTRIES) {
          const oldestKey = this.iconCache.keys().next().value as string | undefined;
          if (oldestKey) {
            this.iconCache.delete(oldestKey);
          }
        }
        this.iconCache.set(cacheKey, pixelMap);
        return pixelMap;
      } finally {
        imageSource.release().catch(() => {});
      }
    } catch {
      return null;
    }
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

  private async safeCancel(systemId: number): Promise<void> {
    try {
      await notificationManager.cancel(systemId);
    } catch (err) {
      const bizErr = err as BusinessError;
      if (bizErr.code !== ERR_NOTIFICATION_NOT_FOUND) {
        hilog.warn(0x0001, 'OrcaNotif', 'notification cancel failed id=%{public}d code=%{public}d msg=%{public}s',
          systemId, bizErr.code ?? 0, bizErr.message ?? '');
      }
    }
  }
}

function notificationNumber(value: string): number {
  let hash = 2166136261;
  for (let i = 0; i < value.length; i++) {
    hash = Math.imul(hash ^ value.charCodeAt(i), 16777619);
  }
  return (hash >>> 0) % 2147483647 + 1;
}
