export const CALLER_BUNDLE_PARAM_KEY = 'ohos.aafwk.param.callerBundleName'

export const TRUSTED_SYSTEM_WANT_CALLERS: readonly string[] = [
  'com.ohos.sceneboard',
  'com.huawei.hmos.aidispatchservice',
  'com.ohos.systemui',
  'com.huawei.hmos.pushservice'
]

export function readCallerBundleName(
  parameters: Record<string, string | number | boolean | object | null | undefined> | undefined
): string {
  if (!parameters) {
    return ''
  }
  const raw = parameters[CALLER_BUNDLE_PARAM_KEY]
  return typeof raw === 'string' ? raw.trim() : ''
}

/**
 * AMS overwrites `ohos.aafwk.param.callerBundleName` for external `startAbility` callers.
 * An empty caller is accepted for system/CLI launches; non-empty third-party callers are rejected.
 */
export function isTrustedInternalWantCaller(
  callerBundleName: string | undefined,
  selfBundleName: string
): boolean {
  const caller = (callerBundleName ?? '').trim()
  if (!caller) {
    return true
  }
  const self = selfBundleName.trim()
  if (self.length > 0 && caller === self) {
    return true
  }
  return TRUSTED_SYSTEM_WANT_CALLERS.includes(caller)
}
