import { evaluateProtocolCompat } from '../mobile/orca-mobile';

export const MOBILE_PROTOCOL_VERSION: number = 3;
export const MIN_COMPATIBLE_DESKTOP_VERSION: number = 2;

export interface CompatVerdict {
  compatible: boolean;
  reason: string;
}

export function evaluateCompat(desktopVersion: number, minimumMobileVersion: number): CompatVerdict {
  const verdict = evaluateProtocolCompat({
    desktopProtocolVersion: desktopVersion,
    desktopMinCompatibleMobileVersion: minimumMobileVersion
  });
  return {
    compatible: verdict.kind === 'ok',
    reason: verdict.reason ?? 'ok'
  };
}
