import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { i18n } from '@kit.LocalizationKit';
import {
  I18nParams,
  I18nParamValue,
  initHarmonyI18n,
  resolveHarmonyLocale,
  setHarmonyLocale,
  t
} from '../i18n/harmony-i18n';
import {
  DEFAULT_NOTIFICATION_DELIVERY,
  NotificationDeliveryPreferences
} from '../notifications/notification-delivery-policy';
import {
  terminalFontPxForScale,
  terminalTextScaleForPx
} from '../application/terminal-font-scale';
import { AppRouteCommand } from '../navigation/Routes';
import {
  ComposerToolbarConfig,
  ComposerToolbarHostMap,
  applyComposerToolbarToAllHosts,
  clearComposerToolbarHostOverride,
  defaultComposerToolbarConfig,
  defaultComposerToolbarHostMap,
  resolveComposerToolbarForHost,
  setComposerToolbarForHost
} from '../application/composer-toolbar-config';
import {
  CardMetaField,
  CardMetaHostSlotsMap,
  CardMetaSlotTarget,
  CardMetaSlotsConfig,
  applyCardMetaSlotsToAllHosts,
  assignCardMetaFieldSlot,
  clearCardMetaSlotsHostOverride,
  cloneCardMetaSlots,
  defaultCardMetaHostSlots,
  defaultCardMetaSlots,
  defaultCardMetaSlotsV2,
  normalizeCardMetaHostSlots,
  normalizeCardMetaSlots,
  resolveCardMetaSlotsForHost,
  setCardMetaSlotsForHost
} from '../application/card-meta-slots';
import {
  normalizeHiddenProtocols,
  toggleProtocolHidden
} from '../application/protocol-filter';
import {
  DefaultAgentViewPreference,
  FontScalePreference,
  loadCardMetaHostSlots,
  loadCardMetaSlots,
  loadComposerToolbarHostMap,
  loadDefaultAgentView,
  loadFontScalePreference,
  loadHiddenAgentProtocols,
  loadHiddenHomeTabs,
  loadHiddenWorkspaceProtocols,
  normalizeDefaultAgentView,
  normalizeFontScalePreference,
  normalizeUiLanguagePreference,
  resolveFontSizeScaleValue,
  sanitizeFontScale,
  saveCardMetaHostSlots,
  saveCardMetaSlots,
  saveComposerToolbarHostMap,
  saveDefaultAgentView,
  saveFontScalePreference,
  saveHiddenAgentProtocols,
  saveHiddenHomeTabs,
  saveHiddenWorkspaceProtocols
} from '../persistence/settings-store';
import {
  getWindowStorageNumber,
  setWindowStorageNumber,
  WINDOW_STORAGE_KEYS
} from './WindowStorageKeys';
import { diagnosticLogService } from '../platform/diagnostic-log-service';
import {
  PASSIVE_UPDATE_CHECK_DELAY_MS,
  resolvePassiveUpdateState,
  shouldRunPassiveUpdateCheck
} from '../platform/update-check-policy';
import {
  VersionMigrationStep,
  runVersionMigrations
} from '../persistence/version-migration-runner';
import { APP_VERSION, APP_VERSION_CODE, DEMO_MODE_AVAILABLE } from '../protocol/build-info';
import {
  sanitizeWideDockKeys,
  toggleWideDockKeySelection
} from '../features/terminal/terminal-dock-layout';
import {
  AppGalleryUpdateStatus,
  AppSettings,
  LiveViewSupportIssue,
  SystemKitsFacade,
  TerminalCustomKey,
  ThemePreference,
  UiLanguagePreference
} from '../platform/contracts';

const VERSION_MIGRATION_STEPS: ReadonlyArray<VersionMigrationStep> = [];

export type StoreNotifyScope = 'all' | 'home' | 'chat' | 'host';

export function buildI18nParams(
  k1: string,
  v1: I18nParamValue,
  k2?: string,
  v2?: I18nParamValue
): I18nParams {
  const params: I18nParams = {};
  params[k1] = v1;
  if (k2 !== undefined && v2 !== undefined) {
    params[k2] = v2;
  }
  return params;
}

export interface StoreBridge {
  notify(scope?: StoreNotifyScope): void;
  notifyImmediate(scope?: StoreNotifyScope): void;
  notifyChatStream(): void;
  setBanner(message: string, isError?: boolean): void;
  clearBanner(): void;
  emitToast(message: string): void;
  openRoute(command: AppRouteCommand): void;
}

@ObservedV2
export class SettingsState {
  @Trace language: string = 'en';
  @Trace languagePreference: UiLanguagePreference = 'system';
  @Trace themeIndex: number = 0; // 0=system, 1=light, 2=dark
  @Trace terminalFont: number = 13;
  @Trace terminalFontFamily: string = 'monospace';
  @Trace splitLayout: string = 'auto';
  @Trace smartRail: boolean = true;
  @Trace terminalMarkdownComposer: boolean = false;
  @Trace hiddenKeys: string[] = [];
  @Trace wideDockExpanded: boolean = true;
  @Trace wideDockKeys: string[] = [];
  @Trace customTerminalKeys: TerminalCustomKey[] = [];
  @Trace keepScreenOn: boolean = false;
  @Trace hapticsEnabled: boolean = true;
  @Trace biometricGuardEnabled: boolean = false;
  @Trace windowPrivacyModeEnabled: boolean = false;
  @Trace notificationsEnabled: boolean = false;
  @Trace notifyOnlyWhenDesktopAway: boolean = DEFAULT_NOTIFICATION_DELIVERY.onlyWhenDesktopAway;
  @Trace notifyOnlyWhenAgentNeedsInput: boolean = DEFAULT_NOTIFICATION_DELIVERY.onlyWhenAgentNeedsInput;
  @Trace notifySound: boolean = DEFAULT_NOTIFICATION_DELIVERY.sound;
  @Trace notifySuppressWhileViewing: boolean = DEFAULT_NOTIFICATION_DELIVERY.suppressWhileViewing;
  @Trace liveViewEnabled: boolean = true;
  @Trace liveViewSupported: boolean = false;
  @Trace liveViewSupportIssue: LiveViewSupportIssue = 'none';
  @Trace compactFolders: boolean = true;
  @Trace homeTabOrder: string[] = [];
  @Trace hiddenHomeTabs: string[] | null = null;
  @Trace hiddenAgentProtocols: string[] = [];
  @Trace hiddenWorkspaceProtocols: string[] = [];
  @Trace chatFontSize: number = 15;
  @Trace chatFontFamily: 'system' | 'serif' | 'mono' = 'system';
  @Trace chatLineSpacing: 'compact' | 'default' | 'relaxed' = 'default';
  @Trace privacyPolicyAccepted: boolean = true;
  @Trace diagnosticLogsEnabled: boolean = false;
  @Trace onboardingCompleted: boolean = false;
  @Trace demoModeEnabled: boolean = false;
  @Trace demoSessionFilter: string = '';
  @Trace defaultAgentView: DefaultAgentViewPreference = 'terminal';
  @Trace fontScalePreference: FontScalePreference = 'system';
  @Trace systemFontScale: number = 1.0;
  @Trace cardMetaSlots: CardMetaSlotsConfig = defaultCardMetaSlots();
  @Trace cardMetaHostSlots: CardMetaHostSlotsMap = defaultCardMetaHostSlots();
  @Trace composerToolbarMap: ComposerToolbarHostMap = defaultComposerToolbarHostMap();
  @Trace hasAvailableUpdate: boolean = false;
  @Trace hasUnseenWhatsNew: boolean = false;

  private context: common.UIAbilityContext | null = null;
  private kits: SystemKitsFacade | null = null;
  private lastUpdateCheckAtMs: number = 0;
  private lastInstalledVersionCode: number = 0;
  private storageSchemaVersion: number = 0;
  private lastSeenWhatsNewVersion: string = '';
  private passiveUpdateScheduled: boolean = false;
  private readonly bridge: StoreBridge;
  private onDeliveryPrefsChanged: (prefs: NotificationDeliveryPreferences) => void = () => {};
  private onNotificationsEnabledChanged: (enabled: boolean) => void = () => {};
  private onLiveViewChanged: () => void = () => {};

  constructor(bridge: StoreBridge) {
    this.bridge = bridge;
  }

  attachRuntime(
    context: common.UIAbilityContext,
    kits: SystemKitsFacade | null,
    onDeliveryPrefsChanged: (prefs: NotificationDeliveryPreferences) => void,
    onNotificationsEnabledChanged: (enabled: boolean) => void,
    onLiveViewChanged: () => void
  ): void {
    this.context = context;
    this.kits = kits;
    this.onDeliveryPrefsChanged = onDeliveryPrefsChanged;
    this.onNotificationsEnabledChanged = onNotificationsEnabledChanged;
    this.onLiveViewChanged = onLiveViewChanged;
  }

  async init(context: common.UIAbilityContext, kits: SystemKitsFacade | null): Promise<AppSettings | null> {
    this.context = context;
    this.kits = kits;
    let saved: AppSettings | null = null;
    let pref: UiLanguagePreference = 'system';

    if (kits) {
      try {
        await kits.init(context);
        saved = kits.settings.getCached();
        pref = kits.settings.getUiLanguagePreference();
        this.customTerminalKeys = kits.settings.loadCustomTerminalKeys();
      } catch {
        // Fallback to default settings if SystemKits initialization partially fails
      }
    }

    const resolvedLocale = await initHarmonyI18n(context, pref);
    this.languagePreference = pref;
    this.language = resolvedLocale;
    this.defaultAgentView = loadDefaultAgentView(context);
    this.hiddenHomeTabs = loadHiddenHomeTabs(context);
    this.hiddenAgentProtocols = loadHiddenAgentProtocols(context);
    this.hiddenWorkspaceProtocols = loadHiddenWorkspaceProtocols(context);
    const storedSystemScale = getWindowStorageNumber(WINDOW_STORAGE_KEYS.SYSTEM_FONT_SCALE);
    this.systemFontScale = sanitizeFontScale(storedSystemScale ?? context.config?.fontSizeScale, 1.0);
    this.fontScalePreference = loadFontScalePreference(context);
    this.cardMetaHostSlots = loadCardMetaHostSlots(context);
    this.cardMetaSlots = cloneCardMetaSlots(this.cardMetaHostSlots.defaultConfig);
    this.composerToolbarMap = loadComposerToolbarHostMap(context);

    if (saved) {
      this.themeIndex = saved.theme === 'light' ? 1 : saved.theme === 'dark' ? 2 : 0;
      this.terminalFont = saved.terminalFontSize || this.terminalFont;
      this.terminalFontFamily = saved.terminalFontFamily || 'monospace';
      this.splitLayout = saved.splitLayout || 'auto';
      this.smartRail = saved.smartRail;
      this.terminalMarkdownComposer = saved.terminalMarkdownComposer;
      this.hiddenKeys = saved.hiddenTerminalKeys.slice();
      this.wideDockExpanded = saved.wideDockExpanded;
      this.wideDockKeys = sanitizeWideDockKeys(saved.wideDockKeys);
      this.liveViewEnabled = saved.liveViewEnabled;
      this.compactFolders = saved.compactFolders !== false;
      this.homeTabOrder = saved.homeTabOrder.slice();
      this.chatFontSize = Math.max(12, Math.min(22, Math.round(saved.chatFontSize || 15)));
      this.chatFontFamily = saved.chatFontFamily === 'serif' || saved.chatFontFamily === 'mono' ? saved.chatFontFamily : 'system';
      this.chatLineSpacing = saved.chatLineSpacing === 'compact' || saved.chatLineSpacing === 'relaxed' ? saved.chatLineSpacing : 'default';
      this.privacyPolicyAccepted = true;
      this.diagnosticLogsEnabled = saved.diagnosticLogsEnabled === true;
      this.keepScreenOn = saved.keepScreenOn;
      this.hapticsEnabled = saved.hapticsEnabled;
      this.biometricGuardEnabled = saved.biometricGuardEnabled;
      this.windowPrivacyModeEnabled = saved.windowPrivacyModeEnabled === true;
      this.notificationsEnabled = saved.notificationsEnabled;
      this.notifyOnlyWhenDesktopAway = saved.notifyOnlyWhenDesktopAway;
      this.notifyOnlyWhenAgentNeedsInput = saved.notifyOnlyWhenAgentNeedsInput;
      this.notifySound = saved.notifySound;
      this.notifySuppressWhileViewing = saved.notifySuppressWhileViewing;
      this.onboardingCompleted = saved.onboardingCompleted;
      this.demoModeEnabled = DEMO_MODE_AVAILABLE ? saved.demoModeEnabled : false;
      this.demoSessionFilter = saved.demoSessionFilter;
      this.lastUpdateCheckAtMs = saved.lastUpdateCheckAtMs;
      this.lastInstalledVersionCode = saved.lastInstalledVersionCode;
      this.storageSchemaVersion = saved.storageSchemaVersion;
      this.lastSeenWhatsNewVersion = saved.lastSeenWhatsNewVersion;
      this.applyVersionMigrations();
    }

    this.syncDiagnosticLogging();

    if (kits) {
      void kits.setWindowPrivacyMode(this.windowPrivacyModeEnabled);
      void this.refreshLiveViewSupport();
      if (saved) {
        this.schedulePassiveUpdateCheck(kits);
      }
    }

    this.applyTheme();
    this.applyFontScale();
    return saved;
  }

  themeName(i: number): string {
    const safe = Math.max(0, Math.min(2, i));
    if (safe === 1) {
      return t('settings.appearance.theme.light');
    }
    if (safe === 2) {
      return t('settings.appearance.theme.dark');
    }
    return t('settings.appearance.theme.system');
  }

  completeOnboarding(): void {
    this.onboardingCompleted = true;
    void this.kits?.settings.patch({ onboardingCompleted: true });
    this.bridge.notify();
  }

  setThemeIndex(index: number): void {
    this.themeIndex = index;
    this.applyTheme();
    const theme: ThemePreference = index === 1 ? 'light' : index === 2 ? 'dark' : 'system';
    void this.kits?.settings.patch({ theme: theme });
    this.bridge.notify();
  }

  applyTheme(): void {
    if (!this.context) {
      return;
    }
    const modes: ConfigurationConstant.ColorMode[] = [
      ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET,
      ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT,
      ConfigurationConstant.ColorMode.COLOR_MODE_DARK
    ];
    const safe = Math.max(0, Math.min(2, this.themeIndex));
    try {
      this.context.getApplicationContext().setColorMode(modes[safe]);
    } catch {
      // Ignore color mode update errors on unsupported contexts
    }
  }

  async applyLanguageChange(locale: string): Promise<string> {
    const pref = normalizeUiLanguagePreference(locale, 'system');
    const resolved = resolveHarmonyLocale(pref);
    await setHarmonyLocale(resolved, this.context ?? undefined);
    try {
      const appTag = resolved === 'zh' ? 'zh-Hans' : resolved === 'pt' ? 'pt-BR' : resolved;
      i18n.System.setAppPreferredLanguage(appTag);
    } catch {
      // Previewer or restricted contexts may disallow setAppPreferredLanguage
    }
    this.languagePreference = pref;
    this.language = resolved;
    if (this.kits) {
      await this.kits.settings.setUiLanguagePreference(pref);
      await this.kits.refreshWidgetLocale();
    }
    return resolved;
  }

  syncSystemLocale(resolvedLocale: string): void {
    if (this.languagePreference !== 'system') {
      return;
    }
    this.language = resolvedLocale;
  }

  setTerminalFont(size: number): void {
    const clamped = terminalFontPxForScale(terminalTextScaleForPx(size));
    this.terminalFont = clamped;
    void this.kits?.settings.patch({ terminalFontSize: clamped });
    this.bridge.notify();
  }

  setTerminalFontFamily(family: string): void {
    this.terminalFontFamily = family;
    void this.kits?.settings.patch({ terminalFontFamily: family });
    this.bridge.notify();
  }

  setDefaultAgentView(view: DefaultAgentViewPreference): void {
    const normalized = normalizeDefaultAgentView(view, 'terminal');
    if (this.defaultAgentView === normalized) {
      return;
    }
    this.defaultAgentView = normalized;
    void saveDefaultAgentView(normalized, this.context ?? undefined);
    this.bridge.notify();
  }

  effectiveFontScale(): number {
    if (this.fontScalePreference === 'system') {
      const storedSystem = getWindowStorageNumber(WINDOW_STORAGE_KEYS.SYSTEM_FONT_SCALE);
      return resolveFontSizeScaleValue('system', storedSystem ?? this.systemFontScale);
    }
    return resolveFontSizeScaleValue(this.fontScalePreference, this.systemFontScale);
  }

  setFontScalePreference(pref: FontScalePreference): void {
    const normalized = normalizeFontScalePreference(pref, 'system');
    this.fontScalePreference = normalized;
    this.applyFontScale();
    void saveFontScalePreference(normalized, this.context ?? undefined);
    this.bridge.notify();
  }

  applyFontScale(): void {
    const storedSystem = getWindowStorageNumber(WINDOW_STORAGE_KEYS.SYSTEM_FONT_SCALE);
    if (this.fontScalePreference === 'system' && storedSystem !== undefined) {
      this.systemFontScale = sanitizeFontScale(storedSystem, this.systemFontScale);
    }
    const target = resolveFontSizeScaleValue(this.fontScalePreference, this.systemFontScale);
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.APP_FONT_SCALE, target);
    if (!this.context) {
      return;
    }
    try {
      this.context.getApplicationContext().setFontSizeScale(target);
    } catch {
      // Ignore font scale updates on unsupported contexts
    }
  }

  setSmartRail(enabled: boolean): void {
    this.smartRail = enabled;
    void this.kits?.settings.patch({ smartRail: enabled });
    this.bridge.notify();
  }

  setTerminalMarkdownComposer(enabled: boolean): void {
    this.terminalMarkdownComposer = enabled;
    void this.kits?.settings.patch({ terminalMarkdownComposer: enabled });
    this.bridge.notify();
  }

  toggleHiddenKey(keyId: string, show: boolean): void {
    this.hiddenKeys = this.hiddenKeys.filter((id: string) => id !== keyId);
    if (!show) {
      this.hiddenKeys = this.hiddenKeys.concat(keyId);
    }
    void this.kits?.settings.patch({ hiddenTerminalKeys: this.hiddenKeys.slice() });
    this.bridge.notify();
  }

  setWideDockExpanded(enabled: boolean): void {
    this.wideDockExpanded = enabled;
    void this.kits?.settings.patch({ wideDockExpanded: enabled });
    this.bridge.notify();
  }

  toggleWideDockKey(keyId: string, enabled: boolean): void {
    const next = toggleWideDockKeySelection(this.wideDockKeys, keyId, enabled);
    this.wideDockKeys = next;
    void this.kits?.settings.patch({ wideDockKeys: next.slice() });
    this.bridge.notify();
  }

  resetWideDockKeys(): void {
    this.wideDockKeys = [];
    void this.kits?.settings.patch({ wideDockKeys: [] });
    this.bridge.notify();
  }

  addCustomTerminalKey(label: string, sequence: string, enter: boolean): void {
    const cleanLabel = label.trim();
    if (!cleanLabel || sequence.length === 0) {
      return;
    }
    const nextItem: TerminalCustomKey = {
      id: util.generateRandomUUID(),
      label: cleanLabel,
      sequence: sequence,
      enter: enter
    };
    this.customTerminalKeys = this.customTerminalKeys.concat(nextItem);
    void this.kits?.settings.saveCustomTerminalKeys(this.customTerminalKeys);
    this.bridge.notify();
  }

  removeCustomTerminalKey(id: string): void {
    const next = this.customTerminalKeys.filter((item: TerminalCustomKey) => item.id !== id);
    if (next.length === this.customTerminalKeys.length) {
      return;
    }
    this.customTerminalKeys = next;
    void this.kits?.settings.saveCustomTerminalKeys(this.customTerminalKeys);
    this.bridge.notify();
  }

  setSplitLayout(layout: string): void {
    this.splitLayout = layout;
    void this.kits?.settings.patch({ splitLayout: layout });
    this.bridge.notify();
  }

  setKeepScreenOn(enabled: boolean): void {
    this.keepScreenOn = enabled;
    void this.kits?.keepAwake.setKeepScreenOn(enabled);
    void this.kits?.settings.patch({ keepScreenOn: enabled });
    this.bridge.notify();
  }

  setHapticsEnabled(enabled: boolean): void {
    this.hapticsEnabled = enabled;
    this.kits?.haptics.setEnabled(enabled);
    void this.kits?.settings.patch({ hapticsEnabled: enabled });
    this.bridge.notify();
  }

  setBiometricGuardEnabled(enabled: boolean): void {
    this.biometricGuardEnabled = enabled;
    void this.kits?.settings.patch({ biometricGuardEnabled: enabled });
    this.bridge.notify();
  }

  setWindowPrivacyModeEnabled(enabled: boolean): void {
    this.windowPrivacyModeEnabled = enabled;
    void this.kits?.setWindowPrivacyMode(enabled);
    void this.kits?.settings.patch({ windowPrivacyModeEnabled: enabled });
    this.bridge.notify();
  }

  async refreshLiveViewSupport(): Promise<boolean> {
    if (!this.kits) {
      return false;
    }
    try {
      const supported = await this.kits.liveView.isSupported();
      const issue = this.kits.liveView.getSupportIssue();
      const changed = supported !== this.liveViewSupported || issue !== this.liveViewSupportIssue;
      this.liveViewSupported = supported;
      this.liveViewSupportIssue = issue;
      if (changed) {
        this.bridge.notify();
      }
      return supported;
    } catch {
      return this.liveViewSupported;
    }
  }

  setLiveViewEnabled(enabled: boolean): void {
    this.liveViewEnabled = enabled;
    void this.kits?.settings.patch({ liveViewEnabled: enabled });
    if (enabled) {
      void this.refreshLiveViewSupport();
    }
    this.onLiveViewChanged();
    this.bridge.notify();
  }

  setCompactFolders(enabled: boolean): void {
    this.compactFolders = enabled;
    void this.kits?.settings.patch({ compactFolders: enabled });
    this.bridge.notify();
  }

  setHomeTabOrder(order: string[]): void {
    const clean = order.slice();
    this.homeTabOrder = clean;
    void this.kits?.settings.patch({ homeTabOrder: clean });
    this.bridge.notify();
  }

  setHiddenHomeTabs(tabs: string[] | null): void {
    const clean = tabs === null ? null : tabs.slice();
    this.hiddenHomeTabs = clean;
    void saveHiddenHomeTabs(clean, this.context ?? undefined);
    this.bridge.notify();
  }

  resetHomeTabOrder(): void {
    this.homeTabOrder = [];
    this.hiddenHomeTabs = null;
    void this.kits?.settings.patch({ homeTabOrder: [] });
    void saveHiddenHomeTabs(null, this.context ?? undefined);
    this.bridge.notify();
  }

  setHiddenAgentProtocols(protocols: string[]): void {
    const next = normalizeHiddenProtocols(protocols);
    this.hiddenAgentProtocols = next;
    void saveHiddenAgentProtocols(next, this.context ?? undefined);
    this.bridge.notify();
  }

  toggleAgentProtocol(kind: string): void {
    const next = toggleProtocolHidden(this.hiddenAgentProtocols, kind);
    this.hiddenAgentProtocols = next;
    void saveHiddenAgentProtocols(next, this.context ?? undefined);
    this.bridge.notify();
  }

  resetHiddenAgentProtocols(): void {
    if (this.hiddenAgentProtocols.length === 0) {
      return;
    }
    this.hiddenAgentProtocols = [];
    void saveHiddenAgentProtocols([], this.context ?? undefined);
    this.bridge.notify();
  }

  setHiddenWorkspaceProtocols(protocols: string[]): void {
    const next = normalizeHiddenProtocols(protocols);
    this.hiddenWorkspaceProtocols = next;
    void saveHiddenWorkspaceProtocols(next, this.context ?? undefined);
    this.bridge.notify();
  }

  toggleWorkspaceProtocol(kind: string): void {
    const next = toggleProtocolHidden(this.hiddenWorkspaceProtocols, kind);
    this.hiddenWorkspaceProtocols = next;
    void saveHiddenWorkspaceProtocols(next, this.context ?? undefined);
    this.bridge.notify();
  }

  resetHiddenWorkspaceProtocols(): void {
    if (this.hiddenWorkspaceProtocols.length === 0) {
      return;
    }
    this.hiddenWorkspaceProtocols = [];
    void saveHiddenWorkspaceProtocols([], this.context ?? undefined);
    this.bridge.notify();
  }

  getCardMetaSlotsForHost(hostKey?: string): CardMetaSlotsConfig {
    return resolveCardMetaSlotsForHost(this.cardMetaHostSlots, hostKey);
  }

  hasCardMetaHostOverride(hostKey: string): boolean {
    const clean = hostKey.trim();
    return (
      clean.length > 0 &&
      Object.keys(this.cardMetaHostSlots.byHost).includes(clean)
    );
  }

  setCardMetaSlots(config: CardMetaSlotsConfig): void {
    this.setCardMetaSlotsForHost(config, '');
  }

  setCardMetaSlotsForHost(config: CardMetaSlotsConfig, hostKey?: string): void {
    const nextMap = setCardMetaSlotsForHost(this.cardMetaHostSlots, config, hostKey);
    this.cardMetaHostSlots = nextMap;
    this.cardMetaSlots = cloneCardMetaSlots(nextMap.defaultConfig);
    void saveCardMetaHostSlots(nextMap, this.context ?? undefined);
    void this.kits?.refreshWidgetLocale();
    this.bridge.notify();
  }

  applyCardMetaSlotsToAllHosts(config: CardMetaSlotsConfig): void {
    const nextMap = applyCardMetaSlotsToAllHosts(this.cardMetaHostSlots, config);
    this.cardMetaHostSlots = nextMap;
    this.cardMetaSlots = cloneCardMetaSlots(nextMap.defaultConfig);
    void saveCardMetaHostSlots(nextMap, this.context ?? undefined);
    void this.kits?.refreshWidgetLocale();
    this.bridge.notify();
  }

  clearCardMetaHostOverride(hostKey: string): void {
    const nextMap = clearCardMetaSlotsHostOverride(this.cardMetaHostSlots, hostKey);
    this.cardMetaHostSlots = nextMap;
    this.cardMetaSlots = cloneCardMetaSlots(nextMap.defaultConfig);
    void saveCardMetaHostSlots(nextMap, this.context ?? undefined);
    void this.kits?.refreshWidgetLocale();
    this.bridge.notify();
  }

  setCardMetaFieldSlot(field: CardMetaField, target: CardMetaSlotTarget): void {
    this.setCardMetaSlots(assignCardMetaFieldSlot(this.cardMetaSlots, field, target));
  }

  resetCardMetaSlots(hostKey?: string): void {
    const clean = (hostKey ?? '').trim();
    if (clean.length > 0) {
      this.clearCardMetaHostOverride(clean);
      return;
    }
    this.setCardMetaSlots(defaultCardMetaSlotsV2());
  }

  getComposerToolbarForHost(hostKey?: string): ComposerToolbarConfig {
    return resolveComposerToolbarForHost(this.composerToolbarMap, hostKey);
  }

  hasComposerToolbarHostOverride(hostKey: string): boolean {
    const clean = hostKey.trim();
    return (
      clean.length > 0 &&
      Object.keys(this.composerToolbarMap.byHost).includes(clean)
    );
  }

  setComposerToolbarForHost(config: ComposerToolbarConfig, hostKey?: string): void {
    const nextMap = setComposerToolbarForHost(this.composerToolbarMap, config, hostKey);
    this.composerToolbarMap = nextMap;
    void saveComposerToolbarHostMap(nextMap, this.context ?? undefined);
    this.bridge.notify();
  }

  applyComposerToolbarToAllHosts(config: ComposerToolbarConfig): void {
    const nextMap = applyComposerToolbarToAllHosts(this.composerToolbarMap, config);
    this.composerToolbarMap = nextMap;
    void saveComposerToolbarHostMap(nextMap, this.context ?? undefined);
    this.bridge.notify();
  }

  clearComposerToolbarHostOverride(hostKey: string): void {
    const nextMap = clearComposerToolbarHostOverride(this.composerToolbarMap, hostKey);
    this.composerToolbarMap = nextMap;
    void saveComposerToolbarHostMap(nextMap, this.context ?? undefined);
    this.bridge.notify();
  }

  resetComposerToolbar(hostKey?: string): void {
    const clean = (hostKey ?? '').trim();
    if (clean.length > 0) {
      this.clearComposerToolbarHostOverride(clean);
      return;
    }
    this.setComposerToolbarForHost(defaultComposerToolbarConfig(), '');
  }

  setChatFontSize(size: number): void {
    const clamped = Math.max(12, Math.min(22, Math.round(size)));
    if (this.chatFontSize === clamped) {
      return;
    }
    this.chatFontSize = clamped;
    void this.kits?.settings.patch({ chatFontSize: clamped });
    this.bridge.notify();
  }

  setChatFontFamily(family: 'system' | 'serif' | 'mono'): void {
    this.chatFontFamily = family;
    void this.kits?.settings.patch({ chatFontFamily: family });
    this.bridge.notify();
  }

  setChatLineSpacing(spacing: 'compact' | 'default' | 'relaxed'): void {
    this.chatLineSpacing = spacing;
    void this.kits?.settings.patch({ chatLineSpacing: spacing });
    this.bridge.notify();
  }

  resetChatTextSettings(): void {
    this.chatFontSize = 15;
    this.chatFontFamily = 'system';
    this.chatLineSpacing = 'default';
    void this.kits?.settings.patch({
      chatFontSize: 15,
      chatFontFamily: 'system',
      chatLineSpacing: 'default'
    });
    this.bridge.notify();
  }

  private syncDiagnosticLogging(): void {
    const shouldEnable = this.privacyPolicyAccepted && this.diagnosticLogsEnabled;
    diagnosticLogService.setEnabled(shouldEnable);
    if (shouldEnable && this.context) {
      diagnosticLogService.init(this.context);
    }
  }

  async acceptPrivacyPolicy(): Promise<void> {
    this.privacyPolicyAccepted = true;
    this.syncDiagnosticLogging();
    if (this.kits) {
      await this.kits.settings.patch({ privacyPolicyAccepted: true });
    }
    this.bridge.notify();
  }

  setDiagnosticLogsEnabled(enabled: boolean): void {
    this.diagnosticLogsEnabled = enabled;
    this.syncDiagnosticLogging();
    void this.kits?.settings.patch({ diagnosticLogsEnabled: enabled });
    this.bridge.notify();
  }

  setDemoModeEnabled(enabled: boolean): void {
    const effective = DEMO_MODE_AVAILABLE ? enabled : false;
    this.demoModeEnabled = effective;
    if (DEMO_MODE_AVAILABLE) {
      void this.kits?.settings.patch({ demoModeEnabled: effective });
    }
    this.onLiveViewChanged();
    this.bridge.notifyImmediate('all');
  }

  setDemoSessionFilter(filter: string): void {
    const clean = filter.trim();
    this.demoSessionFilter = clean;
    void this.kits?.settings.patch({ demoSessionFilter: clean });
    this.bridge.notifyImmediate('all');
  }

  buildNotificationDeliveryPrefs(): NotificationDeliveryPreferences {
    return {
      onlyWhenDesktopAway: this.notifyOnlyWhenDesktopAway,
      onlyWhenAgentNeedsInput: this.notifyOnlyWhenAgentNeedsInput,
      sound: this.notifySound,
      suppressWhileViewing: this.notifySuppressWhileViewing
    };
  }

  setNotifyOnlyWhenDesktopAway(enabled: boolean): void {
    this.notifyOnlyWhenDesktopAway = enabled;
    this.onDeliveryPrefsChanged(this.buildNotificationDeliveryPrefs());
    void this.kits?.settings.patch({ notifyOnlyWhenDesktopAway: enabled });
    this.bridge.notify();
  }

  setNotifyOnlyWhenAgentNeedsInput(enabled: boolean): void {
    this.notifyOnlyWhenAgentNeedsInput = enabled;
    this.onDeliveryPrefsChanged(this.buildNotificationDeliveryPrefs());
    void this.kits?.settings.patch({ notifyOnlyWhenAgentNeedsInput: enabled });
    this.bridge.notify();
  }

  setNotifySuppressWhileViewing(enabled: boolean): void {
    this.notifySuppressWhileViewing = enabled;
    this.onDeliveryPrefsChanged(this.buildNotificationDeliveryPrefs());
    void this.kits?.settings.patch({ notifySuppressWhileViewing: enabled });
    this.bridge.notify();
  }

  setNotifySound(enabled: boolean): void {
    this.notifySound = enabled;
    this.onDeliveryPrefsChanged(this.buildNotificationDeliveryPrefs());
    void this.kits?.settings.patch({ notifySound: enabled });
    this.bridge.notify();
  }

  setNotificationsEnabledState(enabled: boolean): void {
    this.notificationsEnabled = enabled;
    this.onNotificationsEnabledChanged(enabled);
    void this.kits?.settings.patch({ notificationsEnabled: enabled });
    this.onLiveViewChanged();
    this.bridge.notify();
  }

  async requireBiometricIfEnabled(title: string, reason: string): Promise<boolean> {
    if (!this.biometricGuardEnabled) {
      return true;
    }
    if (!this.kits) {
      this.bridge.setBanner(t('settings.harmony.security.unavailable'), true);
      return false;
    }
    const availability = await this.kits.auth.isAvailable();
    if (!availability.available) {
      this.bridge.setBanner(availability.message || t('settings.harmony.security.unavailable'), true);
      return false;
    }
    const res = await this.kits.auth.authenticate({
      title: title,
      reason: reason,
      allowPinFallback: true
    });
    if (!res.authenticated && !res.cancelled && res.message) {
      this.bridge.setBanner(res.message, true);
    }
    return res.authenticated;
  }

  private applyVersionMigrations(): void {
    const prevVersionCode = this.lastInstalledVersionCode;
    const prevSchemaVersion = this.storageSchemaVersion;
    const prevSeenWhatsNew = this.lastSeenWhatsNewVersion;
    const result = runVersionMigrations(
      {
        lastInstalledVersionCode: prevVersionCode,
        storageSchemaVersion: prevSchemaVersion,
        lastSeenWhatsNewVersion: prevSeenWhatsNew
      },
      APP_VERSION_CODE,
      APP_VERSION,
      VERSION_MIGRATION_STEPS
    );
    this.lastInstalledVersionCode = result.nextState.lastInstalledVersionCode;
    this.storageSchemaVersion = result.nextState.storageSchemaVersion;
    this.lastSeenWhatsNewVersion = result.nextState.lastSeenWhatsNewVersion;
    this.hasUnseenWhatsNew = result.hasUnseenWhatsNew;
    const changed = this.lastInstalledVersionCode !== prevVersionCode ||
      this.storageSchemaVersion !== prevSchemaVersion ||
      this.lastSeenWhatsNewVersion !== prevSeenWhatsNew;
    if (changed) {
      void this.kits?.settings.patch({
        lastInstalledVersionCode: this.lastInstalledVersionCode,
        storageSchemaVersion: this.storageSchemaVersion,
        lastSeenWhatsNewVersion: this.lastSeenWhatsNewVersion
      });
    }
  }

  private schedulePassiveUpdateCheck(kits: SystemKitsFacade): void {
    if (this.passiveUpdateScheduled) {
      return;
    }
    if (!shouldRunPassiveUpdateCheck(this.lastUpdateCheckAtMs, Date.now())) {
      return;
    }
    this.passiveUpdateScheduled = true;
    // Delay passive store check so first-frame rendering and startup IPC remain unblocked.
    setTimeout(() => {
      void this.runPassiveUpdateCheck(kits);
    }, PASSIVE_UPDATE_CHECK_DELAY_MS);
  }

  private async runPassiveUpdateCheck(kits: SystemKitsFacade): Promise<void> {
    if (!shouldRunPassiveUpdateCheck(this.lastUpdateCheckAtMs, Date.now())) {
      return;
    }
    try {
      const status = await kits.checkForUpdateSilently();
      const outcome = resolvePassiveUpdateState(status, this.hasAvailableUpdate);
      const changed = outcome.hasAvailableUpdate !== this.hasAvailableUpdate;
      this.hasAvailableUpdate = outcome.hasAvailableUpdate;
      if (outcome.shouldRecordTimestamp) {
        const nowMs = Date.now();
        this.lastUpdateCheckAtMs = nowMs;
        void kits.settings.patch({ lastUpdateCheckAtMs: nowMs });
      }
      if (changed) {
        this.bridge.notify();
      }
    } catch {
      // Passive check failures must never crash or disturb existing UI state.
    }
  }

  recordManualUpdateCheckResult(status: AppGalleryUpdateStatus): void {
    const outcome = resolvePassiveUpdateState(status, this.hasAvailableUpdate);
    const changed = outcome.hasAvailableUpdate !== this.hasAvailableUpdate;
    this.hasAvailableUpdate = outcome.hasAvailableUpdate;
    if (outcome.shouldRecordTimestamp) {
      const nowMs = Date.now();
      this.lastUpdateCheckAtMs = nowMs;
      void this.kits?.settings.patch({ lastUpdateCheckAtMs: nowMs });
    }
    if (changed) {
      this.bridge.notify();
    }
  }

  markWhatsNewSeen(): void {
    if (!this.hasUnseenWhatsNew && this.lastSeenWhatsNewVersion === APP_VERSION) {
      return;
    }
    this.hasUnseenWhatsNew = false;
    this.lastSeenWhatsNewVersion = APP_VERSION;
    void this.kits?.settings.patch({ lastSeenWhatsNewVersion: APP_VERSION });
    this.bridge.notify();
  }
}
