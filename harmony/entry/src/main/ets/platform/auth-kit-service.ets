import { userAuth } from '@kit.UserAuthenticationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { t } from '../i18n/harmony-i18n';
import { randomBytes } from '../security/byte-codec';
import { buildI18nParams } from '../state/SettingsState';
import {
  AuthAvailability,
  AuthKitService,
  AuthPromptOptions,
  AuthResult,
  BiometricKind
} from './contracts';

interface ResolvedAuthTarget {
  authTypes: userAuth.UserAuthType[];
  trustLevel: userAuth.AuthTrustLevel;
}

export class HarmonyAuthKitService implements AuthKitService {
  async isAvailable(): Promise<AuthAvailability> {
    const supportedKinds: BiometricKind[] = [];
    this.probeKind(userAuth.UserAuthType.FACE, 'face', supportedKinds);
    this.probeKind(userAuth.UserAuthType.FINGERPRINT, 'fingerprint', supportedKinds);
    this.probeKind(userAuth.UserAuthType.PIN, 'pin', supportedKinds);
    if (supportedKinds.length === 0) {
      return {
        available: false,
        supportedKinds: ['none'],
        message: t('platform.auth.notEnrolled')
      };
    }
    return {
      available: true,
      supportedKinds,
      message: t('platform.auth.ready')
    };
  }

  async authenticate(options: AuthPromptOptions): Promise<AuthResult> {
    const target = this.resolveAuthTarget(options.allowPinFallback !== false);
    if (!target) {
      const availability = await this.isAvailable();
      return {
        authenticated: false,
        cancelled: false,
        message: availability.available ? t('platform.auth.noMethods') : availability.message
      };
    }

    const authParam: userAuth.AuthParam = {
      challenge: randomBytes(16),
      authType: target.authTypes,
      authTrustLevel: target.trustLevel
    };
    const widgetParam: userAuth.WidgetParam = {
      title: options.title || t('platform.auth.verifyIdentity')
    };

    return new Promise<AuthResult>((resolve) => {
      try {
        const instance = userAuth.getUserAuthInstance(authParam, widgetParam);
        instance.on('result', {
          onResult: (result: userAuth.UserAuthResult) => {
            try {
              instance.off('result');
            } catch {
              // ignore cleanup errors
            }
            if (result.result === userAuth.UserAuthResultCode.SUCCESS) {
              resolve({
                authenticated: true,
                cancelled: false,
                message: t('platform.auth.passed'),
                code: result.result
              });
              return;
            }
            const cancelled = result.result === userAuth.UserAuthResultCode.CANCELED ||
              result.result === userAuth.UserAuthResultCode.CANCELED_FROM_WIDGET;
            resolve({
              authenticated: false,
              cancelled,
              message: cancelled
                ? t('platform.auth.cancelled')
                : t('platform.auth.failed', buildI18nParams('code', result.result)),
              code: result.result
            });
          }
        });
        instance.start();
      } catch (err) {
        const error = err as BusinessError;
        resolve({
          authenticated: false,
          cancelled: false,
          message: error.message || t('platform.auth.startFailed'),
          code: error.code
        });
      }
    });
  }

  private resolveAuthTarget(allowPinFallback: boolean): ResolvedAuthTarget | null {
    const levels: userAuth.AuthTrustLevel[] = [
      userAuth.AuthTrustLevel.ATL3,
      userAuth.AuthTrustLevel.ATL2
    ];
    for (let i = 0; i < levels.length; i++) {
      const level = levels[i];
      const types: userAuth.UserAuthType[] = [];
      if (this.supportsTypeAtLevel(userAuth.UserAuthType.FACE, level)) {
        types.push(userAuth.UserAuthType.FACE);
      }
      if (this.supportsTypeAtLevel(userAuth.UserAuthType.FINGERPRINT, level)) {
        types.push(userAuth.UserAuthType.FINGERPRINT);
      }
      if (allowPinFallback && this.supportsTypeAtLevel(userAuth.UserAuthType.PIN, level)) {
        types.push(userAuth.UserAuthType.PIN);
      }
      if (types.length > 0) {
        return { authTypes: types, trustLevel: level };
      }
    }
    return null;
  }

  private supportsTypeAtLevel(type: userAuth.UserAuthType, level: userAuth.AuthTrustLevel): boolean {
    try {
      userAuth.getAvailableStatus(type, level);
      return true;
    } catch {
      return false;
    }
  }

  private probeKind(
    type: userAuth.UserAuthType,
    kind: BiometricKind,
    out: BiometricKind[]
  ): void {
    if (
      this.supportsTypeAtLevel(type, userAuth.AuthTrustLevel.ATL3) ||
      this.supportsTypeAtLevel(type, userAuth.AuthTrustLevel.ATL2)
    ) {
      out.push(kind);
    }
  }
}
