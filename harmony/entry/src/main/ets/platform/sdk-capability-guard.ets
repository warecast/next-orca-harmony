import { deviceInfo } from '@kit.BasicServicesKit';

/**
 * Checks whether the current runtime supports at least `minApi`.
 * Prefers `deviceInfo.apiAvailable` when present, falling back to `sdkApiVersion`.
 */
export function isSdkApiAtLeast(minApi: number): boolean {
  try {
    if (typeof deviceInfo.apiAvailable === 'function') {
      return deviceInfo.apiAvailable(minApi);
    }
    return (deviceInfo.sdkApiVersion ?? 0) >= minApi;
  } catch {
    try {
      return (deviceInfo.sdkApiVersion ?? 0) >= minApi;
    } catch {
      return false;
    }
  }
}

export function supportsArkWebEvergreen(): boolean {
  return isSdkApiAtLeast(23);
}

export function supportsServiceCollaborationApi(): boolean {
  return isSdkApiAtLeast(23);
}
