import { ConfigurationConstant } from '@kit.AbilityKit';
import { display, KeyboardAvoidMode, window } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { computeBreakpoint } from '../navigation/Routes';
import { diagnosticLogService } from '../platform/diagnostic-log-service';
import {
  setWindowBreakpointStorage,
  setWindowStorageBoolean,
  setWindowStorageNumber,
  WINDOW_STORAGE_KEYS
} from '../state/WindowStorageKeys';

const FLOATING_DECOR_FALLBACK_VP = 40;
const FULLSCREEN_STATUS_BAR_FALLBACK_VP = 38;
const WINDOW_INSET_RESYNC_DELAY_MS = 150;

export class WindowMetricsController {
  private mainWin: window.Window | null = null;
  private currentColorMode: ConfigurationConstant.ColorMode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
  private foldListenerRegistered: boolean = false;
  private insetResyncTimer: number = -1;
  private rawStatusBarHeightVp: number = 0;
  private lastKnownFullscreenStatusBarHeightVp: number = 0;
  private currentWindowStatus: window.WindowStatusType = window.WindowStatusType.UNDEFINED;
  private currentDecorHeightVp: number = 0;
  private layoutFullScreenActive: boolean = false;
  private lastLoggedEffectiveStatusBarVp: number = -1;

  private readonly foldStatusHandler = (status: display.FoldStatus): void => {
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.FOLD_STATUS, status);
  };

  private readonly avoidAreaHandler = (data: window.AvoidAreaOptions): void => {
    if (!this.mainWin) {
      return;
    }
    if (data.type === window.AvoidAreaType.TYPE_SYSTEM) {
      this.rawStatusBarHeightVp = this.pxToVp(this.mainWin, data.area.topRect.height);
      this.syncEffectiveStatusBarHeight();
    } else if (data.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
      setWindowStorageNumber(
        WINDOW_STORAGE_KEYS.NAV_INDICATOR_HEIGHT_VP,
        this.pxToVp(this.mainWin, data.area.bottomRect.height)
      );
    } else if (data.type === window.AvoidAreaType.TYPE_CUTOUT) {
      setWindowStorageNumber(
        WINDOW_STORAGE_KEYS.CUTOUT_LEFT_VP,
        this.pxToVp(this.mainWin, data.area.leftRect.width)
      );
      setWindowStorageNumber(
        WINDOW_STORAGE_KEYS.CUTOUT_RIGHT_VP,
        this.pxToVp(this.mainWin, data.area.rightRect.width)
      );
    }
  };

  private readonly windowSizeHandler = (size: window.Size): void => {
    if (!this.mainWin) {
      return;
    }
    const widthVp = this.pxToVp(this.mainWin, size.width);
    const heightVp = this.pxToVp(this.mainWin, size.height);
    const ratio = heightVp > 0 ? widthVp / heightVp : 0;
    const isWideSquare = widthVp > 0 && widthVp < 840 && ratio >= 0.8 && ratio <= 1.25;
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.WINDOW_WIDTH_VP, widthVp);
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.WINDOW_HEIGHT_VP, heightVp);
    setWindowStorageBoolean(WINDOW_STORAGE_KEYS.WINDOW_HEIGHT_COMPACT, heightVp > 0 && heightVp < 500);
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.WINDOW_ASPECT_RATIO, ratio);
    setWindowStorageBoolean(WINDOW_STORAGE_KEYS.IS_WIDE_SQUARE_WINDOW, isWideSquare);
    setWindowBreakpointStorage(computeBreakpoint(widthVp));
    this.syncAvoidAreas(this.mainWin);
    this.syncKeyboardAvoidMode(this.mainWin);
  };

  private readonly windowStatusHandler = (status: window.WindowStatusType): void => {
    if (!this.mainWin) {
      return;
    }
    this.applyWindowStatus(this.mainWin, status, true);
    this.syncAvoidAreas(this.mainWin);
    this.syncWindowMetrics(this.mainWin);
    this.scheduleInsetResync();
  };

  getColorMode(): ConfigurationConstant.ColorMode {
    return this.currentColorMode;
  }

  setColorMode(colorMode: ConfigurationConstant.ColorMode): void {
    this.currentColorMode = colorMode;
    setWindowStorageBoolean(
      WINDOW_STORAGE_KEYS.IS_DARK_MODE,
      this.currentColorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK
    );
  }

  updateColorMode(colorMode: ConfigurationConstant.ColorMode): void {
    this.setColorMode(colorMode);
    this.applySystemBarAppearance();
  }

  resetForWindowStageCreate(): void {
    this.rawStatusBarHeightVp = 0;
    this.lastKnownFullscreenStatusBarHeightVp = 0;
    this.currentWindowStatus = window.WindowStatusType.UNDEFINED;
    this.currentDecorHeightVp = 0;
    this.layoutFullScreenActive = false;
    this.lastLoggedEffectiveStatusBarVp = -1;
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.STATUS_BAR_HEIGHT_VP, 0);
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.NAV_INDICATOR_HEIGHT_VP, 0);
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.CUTOUT_LEFT_VP, 0);
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.CUTOUT_RIGHT_VP, 0);
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.WINDOW_WIDTH_VP, 0);
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.WINDOW_HEIGHT_VP, 0);
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.WINDOW_ASPECT_RATIO, 0);
    setWindowStorageBoolean(WINDOW_STORAGE_KEYS.IS_WIDE_SQUARE_WINDOW, false);
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.WINDOW_STATUS, window.WindowStatusType.UNDEFINED);
    setWindowStorageBoolean(WINDOW_STORAGE_KEYS.IS_FLOATING_WINDOW, false);
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.DECOR_HEIGHT_VP, 0);
    setWindowBreakpointStorage('sm');
    setWindowStorageBoolean(WINDOW_STORAGE_KEYS.IS_FOLDABLE, false);
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.FOLD_STATUS, 0);
    setWindowStorageBoolean(WINDOW_STORAGE_KEYS.IS_2IN1, this.is2in1Device());
    this.syncFoldableState();
  }

  attachWindow(mainWindow: window.Window): void {
    this.mainWin = mainWindow;
    if (this.is2in1Device()) {
      this.apply2in1WindowPolicy(mainWindow);
      this.syncWindowStatus(mainWindow);
      this.syncAvoidAreas(mainWindow);
      this.syncWindowMetrics(mainWindow);
    } else {
      this.enableLandscapeMultiWindow(mainWindow);
      this.syncWindowStatus(mainWindow, true);
      this.syncAvoidAreas(mainWindow);
      this.syncWindowMetrics(mainWindow);
    }
    this.applySystemBarAppearance();
    this.syncWindowStatus(mainWindow);
    this.syncAvoidAreas(mainWindow);
    this.syncWindowMetrics(mainWindow);
    try {
      mainWindow.on('avoidAreaChange', this.avoidAreaHandler);
    } catch {
      // Ignore if avoidAreaChange listener registration fails
    }
    try {
      mainWindow.on('windowSizeChange', this.windowSizeHandler);
    } catch {
      // Ignore if windowSizeChange listener registration fails
    }
    try {
      mainWindow.on('windowStatusChange', this.windowStatusHandler);
    } catch {
      // Ignore if windowStatusChange listener registration fails
    }
  }

  onContentLoaded(): window.Window | null {
    if (!this.mainWin) {
      return null;
    }
    if (this.is2in1Device()) {
      this.apply2in1WindowPolicy(this.mainWin);
    }
    this.syncWindowStatus(this.mainWin);
    this.syncAvoidAreas(this.mainWin);
    this.syncWindowMetrics(this.mainWin);
    this.syncKeyboardAvoidMode(this.mainWin);
    return this.mainWin;
  }

  onForegroundResync(): void {
    if (!this.mainWin) {
      return;
    }
    this.syncWindowStatus(this.mainWin, true);
    this.syncAvoidAreas(this.mainWin);
    this.syncWindowMetrics(this.mainWin);
    this.scheduleInsetResync();
  }

  applySystemBarAppearance(): void {
    if (!this.mainWin || this.is2in1Device()) {
      return;
    }
    const isDark = this.currentColorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    const contentColor = isDark ? '#E5FFFFFF' : '#E5000000';
    try {
      void this.mainWin.setWindowSystemBarProperties({
        statusBarColor: '#00000000',
        navigationBarColor: '#00000000',
        statusBarContentColor: contentColor,
        navigationBarContentColor: contentColor
      });
    } catch {
      // Ignore if system bar properties update fails
    }
  }

  dispose(): void {
    if (this.insetResyncTimer !== -1) {
      clearTimeout(this.insetResyncTimer);
      this.insetResyncTimer = -1;
    }
    if (this.foldListenerRegistered) {
      try {
        display.off('foldStatusChange', this.foldStatusHandler);
      } catch {
        // Ignore cleanup failure
      }
      this.foldListenerRegistered = false;
    }
    if (this.mainWin) {
      try {
        this.mainWin.off('avoidAreaChange', this.avoidAreaHandler);
      } catch {
        // Ignore cleanup failure
      }
      try {
        this.mainWin.off('windowSizeChange', this.windowSizeHandler);
      } catch {
        // Ignore cleanup failure
      }
      try {
        this.mainWin.off('windowStatusChange', this.windowStatusHandler);
      } catch {
        // Ignore cleanup failure
      }
      this.mainWin = null;
    }
  }

  private enableLandscapeMultiWindow(win: window.Window): void {
    // Keep canIUse directly in its own if-condition for DevEco SyscapChecker.
    if (canIUse('SystemCapability.Window.SessionManager')) {
      try {
        void win.enableLandscapeMultiWindow().catch(() => {});
      } catch {
        // Ignore if landscape multi-window rotation is unavailable
      }
    }
  }

  private is2in1Device(): boolean {
    try {
      return deviceInfo.deviceType === '2in1';
    } catch {
      return false;
    }
  }

  private vpToPx(win: window.Window, vpValue: number): number {
    if (vpValue <= 0) {
      return 0;
    }
    try {
      return Math.round(win.getUIContext().vp2px(vpValue));
    } catch {
      try {
        const density = display.getDefaultDisplaySync().densityPixels;
        return Math.round(density > 0 ? vpValue * density : vpValue * 3);
      } catch {
        return Math.round(vpValue * 3);
      }
    }
  }

  private apply2in1WindowPolicy(win: window.Window): void {
    try {
      win.setWindowDecorVisible(true);
    } catch {
      // Ignore if window decor control is unavailable
    }
    try {
      const limits: window.WindowLimits = {
        minWidth: this.vpToPx(win, 600),
        minHeight: this.vpToPx(win, 400)
      };
      void win.setWindowLimits(limits).catch(() => {});
    } catch {
      // Ignore if window limits API is unavailable
    }
  }

  private pxToVp(win: window.Window, pxValue: number): number {
    if (pxValue <= 0) {
      return 0;
    }
    try {
      return win.getUIContext().px2vp(pxValue);
    } catch {
      try {
        const density = display.getDefaultDisplaySync().densityPixels;
        return density > 0 ? pxValue / density : pxValue / 3;
      } catch {
        return pxValue / 3;
      }
    }
  }

  private syncKeyboardAvoidMode(win: window.Window): void {
    try {
      win.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    } catch {
      // Ignore if UI context is not ready or keyboard avoid mode is unavailable
    }
  }

  private syncEffectiveStatusBarHeight(): void {
    const isFloating = this.currentWindowStatus === window.WindowStatusType.FLOATING;
    let effective = this.rawStatusBarHeightVp;
    if (!this.is2in1Device()) {
      if (isFloating) {
        effective = this.layoutFullScreenActive
          ? Math.max(this.rawStatusBarHeightVp, this.currentDecorHeightVp)
          : 0;
      } else if (this.rawStatusBarHeightVp > 0) {
        this.lastKnownFullscreenStatusBarHeightVp = this.rawStatusBarHeightVp;
        effective = this.rawStatusBarHeightVp;
      } else if (
        this.currentWindowStatus === window.WindowStatusType.FULL_SCREEN ||
        this.currentWindowStatus === window.WindowStatusType.UNDEFINED
      ) {
        effective = this.lastKnownFullscreenStatusBarHeightVp > 0
          ? this.lastKnownFullscreenStatusBarHeightVp
          : FULLSCREEN_STATUS_BAR_FALLBACK_VP;
      } else {
        effective = 0;
      }
    }
    if (effective !== this.lastLoggedEffectiveStatusBarVp) {
      this.lastLoggedEffectiveStatusBarVp = effective;
      diagnosticLogService.info(
        'OrcaWindow',
        `statusBarVp=${effective} raw=${this.rawStatusBarHeightVp} status=${this.currentWindowStatus} fullScreen=${this.layoutFullScreenActive}`
      );
    }
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.STATUS_BAR_HEIGHT_VP, effective);
  }

  private applyLayoutFullScreenPolicy(win: window.Window, shouldFullScreen: boolean): void {
    if (this.is2in1Device()) {
      return;
    }
    void win.setWindowLayoutFullScreen(shouldFullScreen).then(() => {
      if (this.mainWin !== win) {
        return;
      }
      this.layoutFullScreenActive = shouldFullScreen;
      this.syncAvoidAreas(win);
      this.syncWindowMetrics(win);
    }).catch(() => {
      if (this.mainWin !== win) {
        return;
      }
      this.syncAvoidAreas(win);
    });
  }

  private scheduleInsetResync(): void {
    if (this.insetResyncTimer !== -1) {
      clearTimeout(this.insetResyncTimer);
      this.insetResyncTimer = -1;
    }
    this.insetResyncTimer = setTimeout(() => {
      this.insetResyncTimer = -1;
      if (!this.mainWin) {
        return;
      }
      this.syncWindowStatus(this.mainWin);
      this.syncAvoidAreas(this.mainWin);
      this.syncWindowMetrics(this.mainWin);
    }, WINDOW_INSET_RESYNC_DELAY_MS);
  }

  private queryDecorHeightVp(win: window.Window, isFloating: boolean): number {
    try {
      const decorVp = win.getWindowDecorHeight();
      if (decorVp > 0) {
        return decorVp;
      }
    } catch {
      // Fall back below when getWindowDecorHeight is unavailable before loadContent or on this device
    }
    return isFloating ? FLOATING_DECOR_FALLBACK_VP : 0;
  }

  private applyWindowStatus(
    win: window.Window,
    status: window.WindowStatusType,
    forceLayoutPolicy: boolean = false
  ): void {
    const statusChanged = this.currentWindowStatus !== status;
    this.currentWindowStatus = status;
    const isFloating = status === window.WindowStatusType.FLOATING;
    this.currentDecorHeightVp = isFloating ? this.queryDecorHeightVp(win, true) : 0;
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.WINDOW_STATUS, status);
    setWindowStorageBoolean(WINDOW_STORAGE_KEYS.IS_FLOATING_WINDOW, isFloating);
    setWindowStorageNumber(WINDOW_STORAGE_KEYS.DECOR_HEIGHT_VP, this.currentDecorHeightVp);
    if (!this.is2in1Device() && (forceLayoutPolicy || statusChanged)) {
      this.applyLayoutFullScreenPolicy(win, !isFloating);
    }
    this.syncEffectiveStatusBarHeight();
  }

  private syncWindowStatus(win: window.Window, forceLayoutPolicy: boolean = false): void {
    try {
      const status = win.getWindowStatus();
      this.applyWindowStatus(win, status, forceLayoutPolicy);
    } catch {
      if (forceLayoutPolicy) {
        this.applyLayoutFullScreenPolicy(win, true);
      }
    }
  }

  private syncAvoidAreas(win: window.Window): void {
    try {
      const sysArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      this.rawStatusBarHeightVp = this.pxToVp(win, sysArea.topRect.height);
      this.syncEffectiveStatusBarHeight();
    } catch {
      // Ignore if TYPE_SYSTEM avoid area is unavailable
    }
    try {
      const navArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      setWindowStorageNumber(
        WINDOW_STORAGE_KEYS.NAV_INDICATOR_HEIGHT_VP,
        this.pxToVp(win, navArea.bottomRect.height)
      );
    } catch {
      // Ignore if TYPE_NAVIGATION_INDICATOR avoid area is unavailable
    }
    try {
      const cutoutArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
      setWindowStorageNumber(WINDOW_STORAGE_KEYS.CUTOUT_LEFT_VP, this.pxToVp(win, cutoutArea.leftRect.width));
      setWindowStorageNumber(WINDOW_STORAGE_KEYS.CUTOUT_RIGHT_VP, this.pxToVp(win, cutoutArea.rightRect.width));
    } catch {
      // Ignore if TYPE_CUTOUT avoid area is unavailable
    }
  }

  private syncFoldableState(): void {
    try {
      const foldable = display.isFoldable();
      setWindowStorageBoolean(WINDOW_STORAGE_KEYS.IS_FOLDABLE, foldable);
      if (foldable) {
        setWindowStorageNumber(WINDOW_STORAGE_KEYS.FOLD_STATUS, display.getFoldStatus());
        if (!this.foldListenerRegistered) {
          display.on('foldStatusChange', this.foldStatusHandler);
          this.foldListenerRegistered = true;
        }
      }
    } catch {
      // Ignore if foldable display API is unavailable on this device
    }
  }

  private syncWindowMetrics(win: window.Window): void {
    try {
      const rect = win.getWindowProperties().windowRect;
      const widthVp = this.pxToVp(win, rect.width);
      const heightVp = this.pxToVp(win, rect.height);
      if (widthVp > 0) {
        const ratio = heightVp > 0 ? widthVp / heightVp : 0;
        const isWideSquare = widthVp < 840 && ratio >= 0.8 && ratio <= 1.25;
        setWindowStorageNumber(WINDOW_STORAGE_KEYS.WINDOW_WIDTH_VP, widthVp);
        setWindowStorageNumber(WINDOW_STORAGE_KEYS.WINDOW_HEIGHT_VP, heightVp);
        setWindowStorageBoolean(WINDOW_STORAGE_KEYS.WINDOW_HEIGHT_COMPACT, heightVp > 0 && heightVp < 500);
        setWindowStorageNumber(WINDOW_STORAGE_KEYS.WINDOW_ASPECT_RATIO, ratio);
        setWindowStorageBoolean(WINDOW_STORAGE_KEYS.IS_WIDE_SQUARE_WINDOW, isWideSquare);
        setWindowBreakpointStorage(computeBreakpoint(widthVp));
      }
    } catch {
      // Ignore if window properties are unavailable
    }
  }
}
