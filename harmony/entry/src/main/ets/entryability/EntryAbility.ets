import { AbilityConstant, appRecovery, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { rpc } from '@kit.IPCKit';
import { pushCommon, pushService } from '@kit.PushKit';
import { registerFallbackUIContext } from '../ui/Feedback';
import { appAccent } from '../ui/AppAccentTheme';
import { diagnosticLogService } from '../platform/diagnostic-log-service';
import { supportsArkWebEvergreen } from '../platform/sdk-capability-guard';
import { systemKits } from '../platform/system-kits-facade';
import { verifyWidgetCallTokenForContext } from '../security/local-action-guard';
import { cancelAgentTurnFromWidget } from '../state/ShellStore';
import { botAvatarRegistry } from '../state/BotAvatarRegistry';
import {
  loadFontScalePreference,
  resolveFontSizeScaleValue,
  sanitizeFontScale
} from '../persistence/settings-store';
import {
  setWindowStorageBoolean,
  setWindowStorageNumber,
  WINDOW_STORAGE_KEYS
} from '../state/WindowStorageKeys';
import { embeddedTailscaleBridge } from '../tailscale/embedded-tailscale-bridge';
import { embeddedTailscaleService } from '../tailscale/embedded-tailscale-service';
import { appLifecycleBus, networkMonitor } from '../transport/network-monitor';
import { networkBoostObserver } from '../transport/network-boost-observer';
import { registerTailscaleBridge } from '../transport/tailscale-bridge';
import { handleIncomingAbilityWant, restoreContinuationFromWant } from './entry-want-router';
import { WindowMetricsController } from './window-metrics-controller';

interface WidgetCancelTurnPayload {
  hostId?: string;
  worktreeId?: string;
  paneKey?: string;
  widgetCallToken?: string;
}

class CalleeVoidParcelable implements rpc.Parcelable {
  marshalling(_dataOut: rpc.MessageSequence): boolean {
    return true;
  }

  unmarshalling(_dataIn: rpc.MessageSequence): boolean {
    return true;
  }
}

interface DeferredStartupStage {
  name: string;
  delayMs: number;
  run: () => void;
}

export default class EntryAbility extends UIAbility {
  private readonly windowMetrics: WindowMetricsController = new WindowMetricsController();
  private currentSystemLanguage: string = '';
  private deferredServicesStarted: boolean = false;
  private deferredServicesDisposed: boolean = false;
  private deferredServicesTimer: number = -1;

  private readonly refreshWidgetCalleeHandler = (data: rpc.MessageSequence): rpc.Parcelable => {
    let widgetCallToken = '';
    try {
      const raw = data.readString();
      if (raw && raw.length > 0) {
        const parsed = JSON.parse(raw) as WidgetCancelTurnPayload;
        if (parsed && typeof parsed === 'object') {
          widgetCallToken = typeof parsed.widgetCallToken === 'string' ? parsed.widgetCallToken : '';
        }
      }
    } catch {
      // Ignore malformed widget refresh payload
    }
    if (!verifyWidgetCallTokenForContext(this.context, widgetCallToken)) {
      diagnosticLogService.warn('OrcaWidget', 'rejected unauthorized refreshWidget callee invocation');
      return new CalleeVoidParcelable();
    }
    diagnosticLogService.info('OrcaWidget', 'callee refreshWidget invoked');
    void systemKits.triggerSilentWidgetRefresh(this.context);
    return new CalleeVoidParcelable();
  };

  private readonly cancelAgentTurnCalleeHandler = (data: rpc.MessageSequence): rpc.Parcelable => {
    let hostId = '';
    let worktreeId = '';
    let paneKey = '';
    let widgetCallToken = '';
    try {
      const raw = data.readString();
      if (raw && raw.length > 0) {
        const parsed = JSON.parse(raw) as WidgetCancelTurnPayload;
        if (parsed && typeof parsed === 'object') {
          hostId = typeof parsed.hostId === 'string' ? parsed.hostId : '';
          worktreeId = typeof parsed.worktreeId === 'string' ? parsed.worktreeId : '';
          paneKey = typeof parsed.paneKey === 'string' ? parsed.paneKey : '';
          widgetCallToken = typeof parsed.widgetCallToken === 'string' ? parsed.widgetCallToken : '';
        }
      }
    } catch {
      // Ignore malformed widget call payload
    }
    if (!verifyWidgetCallTokenForContext(this.context, widgetCallToken)) {
      diagnosticLogService.warn('OrcaWidget', 'rejected unauthorized cancelAgentTurn callee invocation');
      return new CalleeVoidParcelable();
    }
    diagnosticLogService.info(
      'OrcaWidget',
      `callee cancelAgentTurn invoked hostId=${hostId} worktreeId=${worktreeId} paneKey=${paneKey}`
    );
    void cancelAgentTurnFromWidget(hostId, worktreeId, paneKey).then((handled: boolean) => {
      if (!handled) {
        void systemKits.triggerSilentWidgetRefresh(this.context);
      }
    }).catch(() => {
      void systemKits.triggerSilentWidgetRefresh(this.context);
    });
    return new CalleeVoidParcelable();
  };

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    diagnosticLogService.info('OrcaLifecycle', `onCreate launchReason=${launchParam.launchReason}`);
    try {
      // Zero secrets persisted (no onSaveState handler); shared memory avoids background disk churn.
      appRecovery.enableAppRecovery(
        appRecovery.RestartFlag.RESTART_WHEN_JS_CRASH,
        appRecovery.SaveOccasionFlag.SAVE_WHEN_ERROR,
        appRecovery.SaveModeFlag.SAVE_WITH_SHARED_MEMORY
      );
    } catch {
      // Ignore if appRecovery is unavailable in this runtime context
    }
    try {
      this.callee.on('refreshWidget', this.refreshWidgetCalleeHandler);
    } catch {
      // Ignore if callee registration is unavailable
    }
    try {
      this.callee.on('cancelAgentTurn', this.cancelAgentTurnCalleeHandler);
    } catch {
      // Ignore if callee registration is unavailable
    }
    this.registerPushListeners();
    this.configureArkWebEngine();
    if (this.context.cacheDir) {
      botAvatarRegistry.init(this.context.cacheDir);
    }
    const initialColorMode = this.context.config?.colorMode ?? ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
    this.windowMetrics.setColorMode(initialColorMode);
    this.currentSystemLanguage = (this.context.config?.language ?? '').trim();
    const initialSystemFontScale = sanitizeFontScale(this.context.config?.fontSizeScale, 1.0);
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.SYSTEM_FONT_SCALE, initialSystemFontScale);
    const savedFontPref = loadFontScalePreference(this.context);
    const effectiveFontScale = resolveFontSizeScaleValue(savedFontPref, initialSystemFontScale);
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.APP_FONT_SCALE, effectiveFontScale);
    if (savedFontPref !== 'system') {
      try {
        this.context.getApplicationContext().setFontSizeScale(effectiveFontScale);
      } catch {
        // Ignore font scale updates on unsupported contexts
      }
    }
    appAccent.init(
      this.context,
      initialColorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK
    );
    void systemKits.init(this.context).then(() => {
      const updatedMode = this.context.config?.colorMode ?? this.windowMetrics.getColorMode();
      if (updatedMode !== this.windowMetrics.getColorMode()) {
        this.windowMetrics.updateColorMode(updatedMode);
      }
    }).catch(() => {});
    if (launchParam.launchReason === AbilityConstant.LaunchReason.CONTINUATION) {
      restoreContinuationFromWant(this.context, want);
      return;
    }
    handleIncomingAbilityWant(this.context, want);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    if (launchParam.launchReason === AbilityConstant.LaunchReason.CONTINUATION) {
      restoreContinuationFromWant(this.context, want);
      return;
    }
    handleIncomingAbilityWant(this.context, want);
  }

  onContinue(wantParam: Record<string, Object>): AbilityConstant.OnContinueResult {
    return systemKits.continuationState.prepareContinue(this.context, wantParam);
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    if (newConfig.colorMode !== undefined) {
      this.windowMetrics.updateColorMode(newConfig.colorMode);
    }
    if (typeof newConfig.language === 'string') {
      const lang = newConfig.language.trim();
      if (lang.length > 0 && lang !== this.currentSystemLanguage) {
        this.currentSystemLanguage = lang;
        void systemKits.handleSystemLanguageChange(lang);
      }
    }
    if (typeof newConfig.fontSizeScale === 'number' && Number.isFinite(newConfig.fontSizeScale) && newConfig.fontSizeScale > 0) {
      // Only update the cached system baseline when following system so app overrides do not clobber it.
      if (loadFontScalePreference(this.context) === 'system') {
        const cleanScale = sanitizeFontScale(newConfig.fontSizeScale, 1.0);
        setWindowStorageNumber(WINDOW_STORAGE_KEYS.SYSTEM_FONT_SCALE, cleanScale);
        setWindowStorageNumber(WINDOW_STORAGE_KEYS.APP_FONT_SCALE, cleanScale);
      }
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    this.windowMetrics.resetForWindowStageCreate();
    windowStage.getMainWindow().then((mainWindow: window.Window) => {
      systemKits.attachWindow(mainWindow);
      this.windowMetrics.attachWindow(mainWindow);
    }).catch(() => {});
    // Register embedded Tailscale bridge before loading Index so cold-start dials wait for tsnet readiness.
    registerTailscaleBridge(embeddedTailscaleBridge);
    try {
      windowStage.loadContent('pages/Index', () => {
        appAccent.applySystemTheme();
        const loadedWindow = this.windowMetrics.onContentLoaded();
        if (loadedWindow) {
          try {
            registerFallbackUIContext(loadedWindow.getUIContext());
          } catch {
            // Ignore UIContext registration failure
          }
        }
        this.scheduleDeferredServices();
      });
    } catch {
      this.scheduleDeferredServices();
    }
  }

  onWindowStageRestore(windowStage: window.WindowStage): void {
    this.onWindowStageCreate(windowStage);
  }

  onForeground(): void {
    diagnosticLogService.info('OrcaLifecycle', 'onForeground');
    setWindowStorageBoolean(WINDOW_STORAGE_KEYS.APP_FOREGROUND, true);
    this.windowMetrics.onForegroundResync();
    systemKits.continuationState.syncMissionContinueState(this.context);
    networkMonitor.start();
    networkBoostObserver.setLowPowerMode(false);
    appLifecycleBus.notifyForeground();
  }

  onBackground(): void {
    diagnosticLogService.info('OrcaLifecycle', 'onBackground');
    setWindowStorageBoolean(WINDOW_STORAGE_KEYS.APP_FOREGROUND, false);
    networkBoostObserver.setLowPowerMode(true);
    appLifecycleBus.notifyBackground();
    void systemKits.dictation.stopListening().catch(() => {});
  }

  onDestroy(): void {
    diagnosticLogService.info('OrcaLifecycle', 'onDestroy');
    try {
      this.callee.off('refreshWidget');
    } catch {
      // Ignore callee cleanup failure
    }
    try {
      this.callee.off('cancelAgentTurn');
    } catch {
      // Ignore callee cleanup failure
    }
    if (canIUse('SystemCapability.Push.PushService')) {
      try {
        pushService.off('tokenUpdate');
      } catch {
        // Ignore push tokenUpdate listener cleanup failure
      }
    }
    registerFallbackUIContext(null);
    this.deferredServicesDisposed = true;
    if (this.deferredServicesTimer !== -1) {
      clearTimeout(this.deferredServicesTimer);
      this.deferredServicesTimer = -1;
    }
    this.windowMetrics.dispose();
    networkMonitor.stop();
    networkBoostObserver.stop();
    systemKits.continuationState.dispose();
    void systemKits.liveView.stopAll();
    diagnosticLogService.dispose();
  }

  private scheduleDeferredServices(): void {
    if (this.deferredServicesStarted || this.deferredServicesDisposed || this.deferredServicesTimer !== -1) {
      return;
    }
    this.deferredServicesStarted = true;
    const stages: DeferredStartupStage[] = [
      {
        name: 'arkweb-engine',
        delayMs: 0,
        run: (): void => {
          if (canIUse('SystemCapability.Web.Webview.Core')) {
            webview.WebviewController.initializeWebEngine();
          }
        }
      },
      {
        name: 'embedded-tailscale',
        delayMs: 50,
        run: (): void => {
          embeddedTailscaleService.init(this.context);
        }
      },
      {
        name: 'network-observers',
        delayMs: 50,
        run: (): void => {
          networkMonitor.start();
          networkBoostObserver.start(() => {
            networkMonitor.notifyExternalHandover();
          });
        }
      }
    ];
    const sequenceStartMs = Date.now();
    this.runNextDeferredStage(stages, 0, sequenceStartMs);
  }

  private runNextDeferredStage(stages: DeferredStartupStage[], index: number, sequenceStartMs: number): void {
    if (this.deferredServicesDisposed || index >= stages.length) {
      return;
    }
    const stage = stages[index];
    this.deferredServicesTimer = setTimeout(() => {
      this.deferredServicesTimer = -1;
      if (this.deferredServicesDisposed) {
        return;
      }
      const stageStartMs = Date.now();
      try {
        stage.run();
        const elapsedMs = Date.now() - stageStartMs;
        const totalMs = Date.now() - sequenceStartMs;
        diagnosticLogService.info(
          'OrcaStartup',
          `deferred stage=${stage.name} ok elapsed=${elapsedMs}ms total=${totalMs}ms`
        );
      } catch (err) {
        const elapsedMs = Date.now() - stageStartMs;
        const msg = err instanceof Error ? err.message : String(err);
        diagnosticLogService.warn(
          'OrcaStartup',
          `deferred stage=${stage.name} failed elapsed=${elapsedMs}ms err=${msg}`
        );
      }
      this.runNextDeferredStage(stages, index + 1, sequenceStartMs);
    }, stage.delayMs);
  }

  private registerPushListeners(): void {
    if (!canIUse('SystemCapability.Push.PushService')) {
      return;
    }
    try {
      pushService.receiveMessage('BACKGROUND', this, (data: pushCommon.PushPayload) => {
        void systemKits.push.handleBackgroundPushMessage(data.data);
      });
    } catch (err) {
      const error = err as BusinessError;
      diagnosticLogService.warn('OrcaPush', `receiveMessage(BACKGROUND) failed code=${error.code ?? 'unknown'}`);
    }
    try {
      pushService.on('tokenUpdate', this, (token: string) => {
        systemKits.push.handleTokenUpdated(token);
      });
    } catch (err) {
      const error = err as BusinessError;
      diagnosticLogService.warn('OrcaPush', `on(tokenUpdate) failed code=${error.code ?? 'unknown'}`);
    }
  }

  private configureArkWebEngine(): void {
    if (!supportsArkWebEvergreen()) {
      return;
    }
    if (!canIUse('SystemCapability.Web.Webview.Core')) {
      return;
    }
    try {
      webview.WebviewController.setActiveWebEngineVersion(webview.ArkWebEngineVersion.ARKWEB_EVERGREEN);
      diagnosticLogService.info('OrcaWeb', 'ArkWeb active engine set to ARKWEB_EVERGREEN');
    } catch {
      // Ignore if Evergreen engine is unavailable on this device
    }
  }
}
