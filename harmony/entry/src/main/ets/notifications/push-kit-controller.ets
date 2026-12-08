import { BusinessError } from '@kit.BasicServicesKit';
import { notificationManager } from '@kit.NotificationKit';
import { pushService } from '@kit.PushKit';
import { HarmonyI18nKey, t } from '../i18n/harmony-i18n';
import { PushInitResult, PushKitService } from '../platform/contracts';
import { buildI18nParams } from '../state/SettingsState';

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

  async initialize(): Promise<PushInitResult> {
    try {
      const token = await pushService.getToken();
      if (token && token.trim().length > 0) {
        this.cachedToken = token.trim();
        this.supported = false;
        this.statusKey = 'platform.push.tokenObtainedUnregistered';
        this.statusCode = '';
        return {
          supported: false,
          token: this.cachedToken,
          statusNote: this.getStatusNote()
        };
      }
      this.supported = false;
      this.statusKey = 'platform.push.noTokenFallback';
      this.statusCode = '';
      return {
        supported: false,
        token: '',
        statusNote: this.getStatusNote()
      };
    } catch (err) {
      const error = err as BusinessError;
      this.supported = false;
      this.cachedToken = '';
      this.statusKey = 'platform.push.unavailableFallback';
      this.statusCode = String(error.code ?? 'debug');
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
}
