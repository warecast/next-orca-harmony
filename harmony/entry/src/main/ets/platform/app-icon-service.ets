import { bundleManager } from '@kit.AbilityKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import {
  AlternateIconStateLike,
  APP_ICON_DEFAULT_ID,
  findAppIconOption,
  isAlreadyDefaultIconError,
  resolveActiveAppIconId
} from './app-icon-catalog';

export interface AppIconApplyResult {
  ok: boolean;
  activeId: string;
  error: string;
}

export function appIconPreviewResource(iconId: string): Resource {
  switch (iconId) {
    case 'daylight':
      return $r('app.media.app_icon_daylight');
    case 'lagoon':
      return $r('app.media.app_icon_lagoon');
    case 'aurora':
      return $r('app.media.app_icon_aurora');
    case 'sunrise':
      return $r('app.media.app_icon_sunrise');
    case 'graphite':
      return $r('app.media.app_icon_graphite');
    default:
      return $r('app.media.app_icon_midnight');
  }
}

export function isAlternateIconSupported(): boolean {
  try {
    return (
      deviceInfo.sdkApiVersion >= 26 &&
      typeof bundleManager.getAlternateIcons === 'function' &&
      typeof bundleManager.setAlternateIcon === 'function'
    );
  } catch {
    return false;
  }
}

export async function getActiveAppIconId(): Promise<string> {
  if (!isAlternateIconSupported()) {
    return APP_ICON_DEFAULT_ID;
  }
  try {
    const icons = await bundleManager.getAlternateIcons();
    const states: AlternateIconStateLike[] = [];
    for (let i = 0; i < icons.length; i++) {
      states.push({
        iconName: icons[i].iconName,
        enabled: icons[i].enabled
      });
    }
    return resolveActiveAppIconId(states);
  } catch {
    return APP_ICON_DEFAULT_ID;
  }
}

export async function applyAppIcon(iconId: string): Promise<AppIconApplyResult> {
  if (!isAlternateIconSupported()) {
    return {
      ok: false,
      activeId: APP_ICON_DEFAULT_ID,
      error: 'Alternate icons require HarmonyOS API 26 or later.'
    };
  }
  const option = findAppIconOption(iconId);
  if (!option) {
    return {
      ok: false,
      activeId: '',
      error: `Unknown app icon: ${iconId}`
    };
  }
  try {
    await bundleManager.setAlternateIcon(option.alternateName);
    return {
      ok: true,
      activeId: option.id,
      error: ''
    };
  } catch (err) {
    const bErr = err as BusinessError;
    if (option.alternateName.length === 0 && isAlreadyDefaultIconError(bErr?.code)) {
      return {
        ok: true,
        activeId: APP_ICON_DEFAULT_ID,
        error: ''
      };
    }
    return {
      ok: false,
      activeId: '',
      error: bErr?.message || String(err)
    };
  }
}
