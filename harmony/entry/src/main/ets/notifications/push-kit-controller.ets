import { BusinessError } from '@kit.BasicServicesKit';
import { notificationManager } from '@kit.NotificationKit';
import { pushService } from '@kit.PushKit';
import { HarmonyI18nKey, t } from '../i18n/harmony-i18n';
import { PushInitResult, PushKitService } from '../platform/contracts';
import { appLog } from '../platform/diagnostic-log-service';
import { buildI18nParams } from '../state/SettingsState';
import {
  normalizePushTokenUpdate,
  parseRemoteBackgroundDismissFields
} from './push-route-resolution';

/**
 * HarmonyOS Push Kit client controller.
 *
 * Upstream Orca Server Boundary:
 * - Current Orca desktop server (`orca/src/main/mobile/`) delivers notifications over the
 *   encrypted direct WebSocket subscription (`notifications.subscribe` + `notifications.getMissedSince`).
 * - Remote Huawei Push Kit delivery requires:
 *   (1) Huawei AppGallery Connect (AGC) Push Kit entitlement + release signing profile, and
 *   (2) an upstream Orca Push relay / desktop RPC (`notifications.registerPush`) to send
 *       HMS Push REST messages when the WebSocket is suspended.
 * - Under personal debug signing without AGC Push entitlement, `pushService.getToken()` fails
 *   gracefully and falls back to `LocalNotificationController` over the direct WebSocket stream.
 */
export class PushKitController implements PushKitService {
  private cachedToken: string = '';
  private supported: boolean = false;
  private statusKey: HarmonyI18nKey = 'platform.push.unregistered';
  private statusCode: string = '';
  private readonly registeredHostIds: Set<string> = new Set();
  private readonly tokenReadyListeners: Array<(token: string) => void> = [];
  private readonly statusChangeListeners: Array<() => void> = [];

  async initialize(): Promise<PushInitResult> {
    try {
      const token = await pushService.getToken();
      if (token && token.trim().length > 0) {
        this.cachedToken = token.trim();
        this.supported = true;
        this.statusKey = this.registeredHostIds.size > 0
          ? 'platform.push.registered'
          : 'platform.push.tokenObtainedUnregistered';
        this.statusCode = '';
        this.notifyTokenReady(this.cachedToken);
        this.notifyStatusChange();
        return {
          supported: true,
          token: this.cachedToken,
          statusNote: this.getStatusNote()
        };
      }
      this.supported = false;
      this.cachedToken = '';
      this.registeredHostIds.clear();
      this.statusKey = 'platform.push.noTokenFallback';
      this.statusCode = '';
      this.notifyStatusChange();
      return {
        supported: false,
        token: '',
        statusNote: this.getStatusNote()
      };
    } catch (err) {
      const error = err as BusinessError;
      this.supported = false;
      this.cachedToken = '';
      this.registeredHostIds.clear();
      this.statusKey = 'platform.push.unavailableFallback';
      this.statusCode = String(error.code ?? 'debug');
      this.notifyStatusChange();
      return {
        supported: false,
        token: '',
        statusNote: this.getStatusNote()
      };
    }
  }

  getCachedToken(): string {
    return this.cachedToken;
  }

  isSupported(): boolean {
    return this.supported;
  }

  isRegistered(): boolean {
    return this.registeredHostIds.size > 0;
  }

  isRegisteredForHost(hostId: string): boolean {
    return hostId.length > 0 && this.registeredHostIds.has(hostId);
  }

  markRegistered(hostId: string): void {
    if (!hostId) {
      return;
    }
    const had = this.registeredHostIds.has(hostId);
    const prevKey = this.statusKey;
    this.registeredHostIds.add(hostId);
    if (this.cachedToken.length > 0) {
      this.statusKey = 'platform.push.registered';
    }
    if (!had || prevKey !== this.statusKey) {
      this.notifyStatusChange();
    }
  }

  markUnregistered(hostId: string): void {
    if (!hostId) {
      return;
    }
    const removed = this.registeredHostIds.delete(hostId);
    const prevKey = this.statusKey;
    if (this.registeredHostIds.size === 0 && this.cachedToken.length > 0) {
      this.statusKey = 'platform.push.tokenObtainedUnregistered';
    }
    if (removed || prevKey !== this.statusKey) {
      this.notifyStatusChange();
    }
  }

  subscribeTokenReady(listener: (token: string) => void): () => void {
    this.tokenReadyListeners.push(listener);
    return () => {
      const idx = this.tokenReadyListeners.indexOf(listener);
      if (idx >= 0) {
        this.tokenReadyListeners.splice(idx, 1);
      }
    };
  }

  subscribeStatusChange(listener: () => void): () => void {
    this.statusChangeListeners.push(listener);
    return () => {
      const idx = this.statusChangeListeners.indexOf(listener);
      if (idx >= 0) {
        this.statusChangeListeners.splice(idx, 1);
      }
    };
  }

  getStatusNote(): string {
    if (this.statusKey === 'platform.push.unavailableFallback') {
      return t('platform.push.unavailableFallback', buildI18nParams('code', this.statusCode || 'debug'));
    }
    return t(this.statusKey);
  }

  async dismissNotification(notificationId: number): Promise<void> {
    try {
      await notificationManager.cancel(notificationId);
    } catch {
      // Ignore if notification was already dismissed
    }
  }

  handleTokenUpdated(token: string): void {
    const nextToken = normalizePushTokenUpdate(this.cachedToken, token);
    if (!nextToken) {
      return;
    }
    this.cachedToken = nextToken;
    this.supported = true;
    this.registeredHostIds.clear();
    this.statusKey = 'platform.push.tokenObtainedUnregistered';
    this.statusCode = '';
    appLog.info('OrcaPush', `tokenUpdate received len=${nextToken.length}; triggering re-registration`);
    this.notifyTokenReady(this.cachedToken);
    this.notifyStatusChange();
  }

  async handleBackgroundPushMessage(payloadData: string): Promise<boolean> {
    const trimmed = payloadData.trim();
    if (!trimmed) {
      return false;
    }
    try {
      let targetObj = JSON.parse(trimmed) as Record<string, Object>;
      if (!targetObj || typeof targetObj !== 'object') {
        return false;
      }
      const wrapped = targetObj['data'];
      if (typeof wrapped === 'string' && wrapped.trim().startsWith('{')) {
        const inner = JSON.parse(wrapped.trim()) as Record<string, Object>;
        if (inner && typeof inner === 'object') {
          targetObj = inner;
        }
      }
      const kind = typeof targetObj['kind'] === 'string' ? targetObj['kind'] as string : '';
      const rawNotifyId = targetObj['notifyId'];
      const notifyIdText = typeof rawNotifyId === 'string'
        ? rawNotifyId
        : (typeof rawNotifyId === 'number' && Number.isFinite(rawNotifyId) ? String(rawNotifyId) : '');
      const hostFingerprint = typeof targetObj['hostFingerprint'] === 'string'
        ? targetObj['hostFingerprint'] as string
        : '';
      const notificationId = typeof targetObj['notificationId'] === 'string'
        ? targetObj['notificationId'] as string
        : '';
      const parsed = parseRemoteBackgroundDismissFields(kind, notifyIdText, hostFingerprint, notificationId);
      if (!parsed) {
        return false;
      }
      await this.dismissNotification(parsed.notifyId);
      appLog.info('OrcaPush', `background dismiss cancelled notifyId=${parsed.notifyId}`);
      return true;
    } catch {
      return false;
    }
  }

  private notifyTokenReady(token: string): void {
    for (let i = 0; i < this.tokenReadyListeners.length; i++) {
      try {
        this.tokenReadyListeners[i](token);
      } catch {
        // Isolate listener failures
      }
    }
  }

  private notifyStatusChange(): void {
    for (let i = 0; i < this.statusChangeListeners.length; i++) {
      try {
        this.statusChangeListeners[i]();
      } catch {
        // Isolate listener failures
      }
    }
  }
}
