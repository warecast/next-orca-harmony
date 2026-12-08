import { common, Want } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { formBindingData, FormExtensionAbility, formInfo, formProvider } from '@kit.FormKit';
import { setHarmonyLocaleSync, t } from '../i18n/harmony-i18n';
import { SettingsStore } from '../persistence/settings-store';
import { buildI18nParams } from '../state/SettingsState';

const FORM_PREFS_NAME = 'orca_form_widget_store';
const KEY_FORM_IDS = 'pinned_form_ids';
const KEY_FORM_DIMENSIONS = 'pinned_form_dimensions';
const KEY_SUMMARY_JSON = 'widget_summary_json';
const FORM_NOT_EXIST_ERROR = 16501001;

export interface OrcaCardSummaryInput {
  title?: string;
  hostCount: number;
  activeAgents: number;
  pendingApprovals: number;
  statusText?: string;
}

export interface OrcaCardFormData {
  title: string;
  hostCount: number;
  activeAgents: number;
  pendingApprovals: number;
  statusText: string;
  updatedAt: string;
  dimension: number;
  badgePendingLabel: string;
  badgeActiveLabel: string;
  metricComputersShort: string;
  metricComputersPaired: string;
  metricAgents: string;
  metricActiveAgents: string;
  metricApprovals: string;
  pendingItemsLabel: string;
  tabFeedLabel: string;
  tabBotsLabel: string;
  tabAgentsLabel: string;
}

interface PersistedWidgetSummary {
  title: string;
  hostCount: number;
  activeAgents: number;
  pendingApprovals: number;
  customStatusText: string;
  updatedAt: string;
}

function formatClock(): string {
  const now = new Date();
  const h = now.getHours().toString().padStart(2, '0');
  const m = now.getMinutes().toString().padStart(2, '0');
  return `${h}:${m}`;
}

function ensureWidgetLocaleSync(context: common.Context): void {
  try {
    const settings = new SettingsStore();
    settings.init(context);
    setHarmonyLocaleSync(settings.getUiLanguagePreference(), context);
  } catch {
    setHarmonyLocaleSync('system', context);
  }
}

function buildDefaultSummary(): PersistedWidgetSummary {
  return {
    title: '',
    hostCount: 0,
    activeAgents: 0,
    pendingApprovals: 0,
    customStatusText: '',
    updatedAt: formatClock()
  };
}

function buildStatusText(summary: PersistedWidgetSummary): string {
  if (summary.customStatusText.trim().length > 0) {
    return summary.customStatusText.trim();
  }
  if (summary.pendingApprovals > 0) {
    return t('platform.widget.pendingApprovalsStatus', buildI18nParams('count', summary.pendingApprovals));
  }
  if (summary.activeAgents > 0) {
    return t(
      'platform.widget.activeAgentsStatus',
      buildI18nParams('activeAgents', summary.activeAgents, 'hostCount', summary.hostCount)
    );
  }
  if (summary.hostCount > 0) {
    return t('platform.widget.readyHostsStatus', buildI18nParams('hostCount', summary.hostCount));
  }
  return t('platform.widget.unpairedStatus');
}

function loadPrefsSync(context: common.Context): preferences.Preferences | null {
  try {
    return preferences.getPreferencesSync(context, { name: FORM_PREFS_NAME });
  } catch {
    return null;
  }
}

function readSummarySync(prefs: preferences.Preferences | null): PersistedWidgetSummary {
  if (!prefs) {
    return buildDefaultSummary();
  }
  try {
    const raw = prefs.getSync(KEY_SUMMARY_JSON, '') as string;
    if (!raw) {
      return buildDefaultSummary();
    }
    const parsed = JSON.parse(raw) as Record<string, Object>;
    return {
      title: typeof parsed['title'] === 'string' ? (parsed['title'] as string) : '',
      hostCount: typeof parsed['hostCount'] === 'number'
        ? Math.max(0, Math.floor(parsed['hostCount'] as number))
        : 0,
      activeAgents: typeof parsed['activeAgents'] === 'number'
        ? Math.max(0, Math.floor(parsed['activeAgents'] as number))
        : 0,
      pendingApprovals: typeof parsed['pendingApprovals'] === 'number'
        ? Math.max(0, Math.floor(parsed['pendingApprovals'] as number))
        : 0,
      customStatusText: typeof parsed['customStatusText'] === 'string'
        ? (parsed['customStatusText'] as string)
        : '',
      updatedAt: typeof parsed['updatedAt'] === 'string' && (parsed['updatedAt'] as string).length > 0
        ? (parsed['updatedAt'] as string)
        : formatClock()
    };
  } catch {
    return buildDefaultSummary();
  }
}

function readFormIdsSync(prefs: preferences.Preferences | null): string[] {
  if (!prefs) {
    return [];
  }
  try {
    const raw = prefs.getSync(KEY_FORM_IDS, '[]') as string;
    const parsed = JSON.parse(raw) as string[];
    if (!Array.isArray(parsed)) {
      return [];
    }
    return parsed.filter((id: string) => typeof id === 'string' && id.length > 0);
  } catch {
    return [];
  }
}

function readDimensionsSync(prefs: preferences.Preferences | null): Record<string, number> {
  if (!prefs) {
    return {};
  }
  try {
    const raw = prefs.getSync(KEY_FORM_DIMENSIONS, '{}') as string;
    const parsed = JSON.parse(raw) as Record<string, number>;
    return parsed && typeof parsed === 'object' ? parsed : {};
  } catch {
    return {};
  }
}

function toCardFormData(summary: PersistedWidgetSummary, dimension: number): OrcaCardFormData {
  const status = buildStatusText(summary);
  return {
    title: summary.title.trim().length > 0 ? summary.title.trim() : t('platform.widget.title'),
    hostCount: summary.hostCount,
    activeAgents: summary.activeAgents,
    pendingApprovals: summary.pendingApprovals,
    statusText: status || t('platform.widget.defaultStatus'),
    updatedAt: summary.updatedAt,
    dimension,
    badgePendingLabel: t('platform.widget.badgePending', buildI18nParams('count', summary.pendingApprovals)),
    badgeActiveLabel: t('platform.widget.badgeActive', buildI18nParams('count', summary.activeAgents)),
    metricComputersShort: t('platform.widget.metricComputersShort'),
    metricComputersPaired: t('platform.widget.metricComputersPaired'),
    metricAgents: t('platform.widget.metricAgents'),
    metricActiveAgents: t('platform.widget.metricActiveAgents'),
    metricApprovals: t('platform.widget.metricApprovals'),
    pendingItemsLabel: t('platform.widget.pendingItems', buildI18nParams('count', summary.pendingApprovals)),
    tabFeedLabel: t('platform.widget.tabFeed'),
    tabBotsLabel: t('platform.widget.tabBots'),
    tabAgentsLabel: t('platform.widget.tabAgents')
  };
}

async function pushSummaryToAllForms(
  prefs: preferences.Preferences,
  summary: PersistedWidgetSummary
): Promise<number> {
  const formIds = readFormIdsSync(prefs);
  if (formIds.length === 0) {
    return 0;
  }

  const dimensions = readDimensionsSync(prefs);
  const staleIds: Set<string> = new Set();
  let updatedCount = 0;

  for (let i = 0; i < formIds.length; i++) {
    const formId = formIds[i];
    const dim = typeof dimensions[formId] === 'number'
      ? dimensions[formId]
      : formInfo.FormDimension.Dimension_2_4;
    const payload = toCardFormData(summary, dim);
    try {
      await formProvider.updateForm(formId, formBindingData.createFormBindingData(payload));
      updatedCount += 1;
    } catch (err) {
      const error = err as BusinessError;
      if (error.code === FORM_NOT_EXIST_ERROR) {
        staleIds.add(formId);
      }
    }
  }

  if (staleIds.size > 0) {
    const remaining = formIds.filter((id: string) => !staleIds.has(id));
    try {
      prefs.putSync(KEY_FORM_IDS, JSON.stringify(remaining));
      await prefs.flush();
    } catch {
      // Ignore cleanup error
    }
  }

  return updatedCount;
}

/**
 * Persist live Orca workspace metrics and refresh all pinned Form Kit widgets.
 * Safe no-op when no widgets are pinned; automatically prunes stale form IDs.
 */
export async function syncOrcaWidgetSummary(
  context: common.Context,
  input: OrcaCardSummaryInput
): Promise<number> {
  ensureWidgetLocaleSync(context);
  const prefs = loadPrefsSync(context);
  if (!prefs) {
    return 0;
  }

  const summary: PersistedWidgetSummary = {
    title: input.title && input.title.trim().length > 0 ? input.title.trim() : '',
    hostCount: Math.max(0, Math.floor(input.hostCount)),
    activeAgents: Math.max(0, Math.floor(input.activeAgents)),
    pendingApprovals: Math.max(0, Math.floor(input.pendingApprovals)),
    customStatusText: input.statusText && input.statusText.trim().length > 0 ? input.statusText.trim() : '',
    updatedAt: formatClock()
  };

  try {
    prefs.putSync(KEY_SUMMARY_JSON, JSON.stringify(summary));
    await prefs.flush();
  } catch {
    // Best-effort persistence
  }

  return await pushSummaryToAllForms(prefs, summary);
}

/**
 * Re-render all pinned Form Kit widgets in the current active locale without changing metrics.
 */
export async function refreshOrcaWidgetLocale(context: common.Context): Promise<number> {
  ensureWidgetLocaleSync(context);
  const prefs = loadPrefsSync(context);
  if (!prefs) {
    return 0;
  }
  const summary = readSummarySync(prefs);
  return await pushSummaryToAllForms(prefs, summary);
}

/**
 * HarmonyOS 7 Form Kit desktop widget provider (`2x2` & `2x4` adaptive cards).
 */
export default class OrcaFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    ensureWidgetLocaleSync(this.context);
    const formId = this.extractFormId(want);
    const dimension = this.extractDimension(want);
    const prefs = loadPrefsSync(this.context);

    if (prefs && formId) {
      const formIds = readFormIdsSync(prefs);
      if (formIds.indexOf(formId) < 0) {
        formIds.push(formId);
      }
      const dimensions = readDimensionsSync(prefs);
      dimensions[formId] = dimension;
      try {
        prefs.putSync(KEY_FORM_IDS, JSON.stringify(formIds));
        prefs.putSync(KEY_FORM_DIMENSIONS, JSON.stringify(dimensions));
        prefs.flush().catch(() => {});
      } catch {
        // Ignore preference write failure
      }
    }

    const summary = readSummarySync(prefs);
    const data = toCardFormData(summary, dimension);
    return formBindingData.createFormBindingData(data);
  }

  onUpdateForm(formId: string): void {
    this.pushLatestToForm(formId);
  }

  onFormEvent(formId: string, _message: string): void {
    this.pushLatestToForm(formId);
  }

  onRemoveForm(formId: string): void {
    const prefs = loadPrefsSync(this.context);
    if (!prefs || !formId) {
      return;
    }
    try {
      const remaining = readFormIdsSync(prefs).filter((id: string) => id !== formId);
      prefs.putSync(KEY_FORM_IDS, JSON.stringify(remaining));
      prefs.flush().catch(() => {});
    } catch {
      // Ignore cleanup error
    }
  }

  onAcquireFormState(_want: Want): formInfo.FormState {
    return formInfo.FormState.READY;
  }

  private pushLatestToForm(formId: string): void {
    if (!formId) {
      return;
    }
    ensureWidgetLocaleSync(this.context);
    const prefs = loadPrefsSync(this.context);
    const summary = readSummarySync(prefs);
    const dimensions = readDimensionsSync(prefs);
    const dim = typeof dimensions[formId] === 'number'
      ? dimensions[formId]
      : formInfo.FormDimension.Dimension_2_4;
    const data = toCardFormData(summary, dim);
    try {
      formProvider.updateForm(formId, formBindingData.createFormBindingData(data)).catch(() => {});
    } catch {
      // Never crash form extension on update errors
    }
  }

  private extractFormId(want: Want): string {
    const params = want.parameters;
    if (!params) {
      return '';
    }
    const raw = params[formInfo.FormParam.IDENTITY_KEY];
    if (typeof raw === 'string') {
      return raw;
    }
    if (typeof raw === 'number') {
      return String(raw);
    }
    return '';
  }

  private extractDimension(want: Want): number {
    const params = want.parameters;
    if (!params) {
      return formInfo.FormDimension.Dimension_2_4;
    }
    const raw = params[formInfo.FormParam.DIMENSION_KEY];
    if (typeof raw === 'number') {
      return raw;
    }
    return formInfo.FormDimension.Dimension_2_4;
  }
}
