import { bundleManager } from '@kit.AbilityKit';
import { BUILD_VERSION_CODE, BUILD_VERSION_NAME } from './build-version.generated';

function readSelfBundleInfo(): bundleManager.BundleInfo | undefined {
  try {
    return bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
  } catch {
    return undefined;
  }
}

function resolveAppVersionName(): string {
  const versionName = readSelfBundleInfo()?.versionName?.trim();
  return versionName && versionName.length > 0 ? versionName : BUILD_VERSION_NAME;
}

function resolveAppVersionCode(): number {
  const versionCode = readSelfBundleInfo()?.versionCode;
  return typeof versionCode === 'number' && versionCode > 0 ? versionCode : BUILD_VERSION_CODE;
}

export const APP_VERSION: string = resolveAppVersionName();
export const APP_VERSION_CODE: number = resolveAppVersionCode();
export const ORCA_BASELINE = '91b64aca18c7086f604bcd255fb3c7bdadc0087b';
export const HARMONY_API_VERSION = 26;
export const MOBILE_PROTOCOL = 3;
