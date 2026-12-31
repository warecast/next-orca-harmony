import { bundleManager } from '@kit.AbilityKit';
import BuildProfile from 'BuildProfile';
import { BUILD_VERSION_CODE, BUILD_VERSION_NAME } from './build-version.generated';
import {
  APP_ICP_FILING,
  CLOUDTEST_SHOWCASE_ENABLED,
  PUSH_GATEWAY_URL
} from './local-build-metadata.generated';
export { APP_ICP_FILING, CLOUDTEST_SHOWCASE_ENABLED, PUSH_GATEWAY_URL };

export const DEFAULT_SELF_HOSTED_PUSH_GATEWAY_URL: string = 'https://push.example.com';
export const HAS_CONFIGURED_PUSH_GATEWAY: boolean = PUSH_GATEWAY_URL.length > 0;
export const EFFECTIVE_PUSH_GATEWAY_URL: string = HAS_CONFIGURED_PUSH_GATEWAY
  ? PUSH_GATEWAY_URL
  : DEFAULT_SELF_HOSTED_PUSH_GATEWAY_URL;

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

function resolveAppBundleName(): string {
  const name = readSelfBundleInfo()?.name?.trim();
  return name && name.length > 0 ? name : BuildProfile.BUNDLE_NAME;
}

export const APP_VERSION: string = resolveAppVersionName();
export const APP_VERSION_CODE: number = resolveAppVersionCode();
export const APP_BUNDLE_NAME: string = resolveAppBundleName();
export const BUILD_MODE_NAME: string = BuildProfile.BUILD_MODE_NAME;
export const IS_DEBUG_BUILD: boolean = BuildProfile.DEBUG;
// Demo Mode is compiled in for local debug builds or explicit local CloudTest showcase builds, and hard-disabled in production releases.
export const DEMO_MODE_AVAILABLE: boolean =
  (BuildProfile.DEBUG && BuildProfile.ENABLE_DEMO_MODE) || CLOUDTEST_SHOWCASE_ENABLED;
export const AUTO_ENABLE_DEMO_SHOWCASE: boolean = CLOUDTEST_SHOWCASE_ENABLED;
export const ORCA_BASELINE = '91b64aca18c7086f604bcd255fb3c7bdadc0087b';
export const HARMONY_API_VERSION = 26;
export const MOBILE_PROTOCOL = 3;
