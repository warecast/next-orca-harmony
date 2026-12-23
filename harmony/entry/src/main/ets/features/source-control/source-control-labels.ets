import { getHarmonyLocale, I18nParams, tDynamic } from '../../i18n/harmony-i18n';

export function scText(key: string, en: string, zh: string, params?: I18nParams): string {
  const isZh = getHarmonyLocale().toLowerCase().startsWith('zh');
  return tDynamic(key, params, isZh ? zh : en);
}
