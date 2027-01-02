import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { KeyCode } from '@kit.InputKit';
import {
  ComposerActionCapabilities,
  ComposerToolbarConfig,
  DEFAULT_COMPOSER_TOOLBAR_CONFIG
} from '../../application/composer-toolbar-config';
import { terminalColorThemeStore } from '../../application/terminal-color-theme-store';
import { terminalOverviewCache } from '../../application/terminal-overview-cache';
import { resolveTerminalShortcut } from '../../application/terminal-shortcut-policy';
import {
  resolveTerminalSurfaceAdapterKind,
  TerminalSplitTab
} from '../../application/terminal-surface-adapter';
import {
  DEFAULT_TERMINAL_COLOR_THEME_ID,
  resolveTerminalBackdropHex,
  TerminalColorThemeId
} from './terminal-color-themes';
import { TerminalRendererEngine } from '../../application/terminal-renderer-engine';
import { terminalRendererEngineStore } from '../../application/terminal-renderer-engine-store';
import { TerminalStreamDriver, TerminalStreamState } from '../../application/terminal-stream-driver';
import { getHarmonyLocale, I18nParams, t, tDynamic } from '../../i18n/harmony-i18n';
import { encodeTerminalKeyForModes, SmartKey, terminalPaneDirection } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { TerminalCustomKey } from '../../persistence/settings-store';
import { systemKits } from '../../platform/system-kits-facade';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { AppLoadingBanner } from '../../ui/AppFormRows';
import { AppIcons } from '../../ui/AppIcons';
import {
  BANNER_TRANSITION,
  CONTROL_SWAP_TRANSITION,
  TOP_BANNER_TRANSITION
} from '../../ui/AppMotion';
import { AppIconButton } from '../../ui/AppPrimitives';
import { appSheetOptions } from '../../ui/AppSheet';
import { AppLiveState } from '../../ui/AppStatusIndicator';
import { showToastMessage } from '../../ui/Feedback';
import { StatusDot } from '../../ui/StatusViews';
import { AppIconSize, AppRadius, AppShadow, AppSpacing, AppTouch, AppTypography } from '../../ui/AppTheme';
import { AgentTuiActionBar } from './AgentTuiActionBar';
import {
  TerminalScrollbarState,
  TerminalSearchStatus,
  TerminalSurfaceController
} from './terminal-bridge';
import { GhosttyTerminalSurfaceView } from './GhosttyTerminalSurfaceView';
import { TerminalFindBar } from './TerminalFindBar';
import { encodeHarmonyHardwareKey } from './terminal-hardware-keyboard';
import { TerminalKeyDock } from './TerminalKeyDock';
import { TerminalScrollRail } from './TerminalScrollRail';
import { TerminalSnapshotSheet } from './TerminalSnapshotSheet';
import { TerminalModesState, TerminalSurfaceView } from './TerminalSurfaceView';
import {
  beginTerminalPinch,
  computeFitFontSize,
  computePinchedFontPx,
  TerminalWidthMode
} from './terminal-viewport-scale';
import {
  computeTerminalOverlayInsets,
  TerminalImmersiveOverlayInsets
} from './terminal-immersive-insets';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct TerminalPane {
  @Param stream: TerminalStreamDriver | undefined = undefined;
  @Param splitStream: TerminalStreamDriver | undefined = undefined;
  @Param hostId: string = '';
  @Param hostPlatform: string = '';
  @Param handle: string = '';
  @Param epoch: number = 0;
  @Param fontSize: number = 13;
  @Param fontFamily: string = 'system';
  @Param lineHeight: number = 1.0;
  @Param fontWeight: number = 400;
  @Param isDark: boolean = true;
  @Param terminalTheme: Record<string, Object> | undefined = undefined;

  @Param splitSession: TerminalSplitTab | undefined = undefined;
  @Param splitLayout: string = 'auto';

  @Param agentId: string = '';
  @Param agentType: string = '';
  @Param needYouKind: string = '';
  @Param smartKeys: SmartKey[] = [];
  @Param showSmartRail: boolean = true;
  @Param markdownComposerEnabled: boolean = false;
  @Param draftText: string = '';
  @Param showKeyDock: boolean = true;
  @Param hiddenKeys: string[] = [];
  @Param wideDockExpanded: boolean = true;
  @Param wideDockKeys: string[] = [];
  @Param customKeys: TerminalCustomKey[] = [];
  @Param sending: boolean = false;
  @Param attaching: boolean = false;
  @Param composerId: string = 'orca-terminal-live-input';
  @Param immersive: boolean = false;
  @Param isDictating: boolean = false;
  @Param isDictationTranscribing: boolean = false;
  @Param supportsDictation: boolean = false;
  @Param dictationEngine: 'local' | 'desktop' = 'local';
  @Param externalPanelOpen: boolean = false;
  @Param liveState: AppLiveState = 'idle';
  @Param branchName: string = '';
  @Param activePath: string = '';
  @Param rttMs: number | null = null;
  @Param canOpenSourceControl: boolean = false;
  @Param canSwitchToChat: boolean = false;
  @Param toolbarConfig: ComposerToolbarConfig = DEFAULT_COMPOSER_TOOLBAR_CONFIG;
  @Param composerCapabilities: ComposerActionCapabilities = {
    canAdd: true,
    canTerminalLink: false,
    canModel: false,
    canEffort: false,
    canVoice: false
  };
  @Param linkedTerminalCount: number = 0;
  @Param modelLabel: string = '';
  @Param effortLabel: string = '';
  @Param showOverviewHandle: boolean = false;
  @Param surfaceSnapshotId: string = '';
  @Param overviewSnapshotKey: string = '';
  @Param topSafeInsetVp: number = 0;
  @Param headerTitle: string = '';
  @Param headerSubtitle: string = '';
  @Param headerHostName: string = '';
  @Param headerPath: string = '';
  @Param showHeaderBack: boolean = false;
  @Param canHeaderInterrupt: boolean = false;
  @Param canHeaderKill: boolean = false;

  @Event onMode: (mode: string) => void = () => {};
  @Event onFontSizeChange: (fontSize: number) => void = () => {};
  @Event onFontFamilyChange: (fontFamily: string) => void = () => {};
  @Event onToggleImmersive: () => void = () => {};
  @Event onOpenHub: () => void = () => {};
  @Event onOpenOverview: () => void = () => {};
  @Event onOpenFiles: () => void = () => {};
  @Event onOpenSourceControl: () => void = () => {};
  @Event onSwitchToChat: () => void = () => {};
  @Event onSubscriber: (id: string, cols: number, rows: number) => void = () => {};
  @Event onSendText: (text: string, enter: boolean) => void = () => {};
  @Event onSendSequence: (bytes: string) => void = () => {};
  @Event onDraftChange: (text: string) => void = () => {};
  @Event onDraftSelectionChange: (start: number, end: number) => void = () => {};
  @Param sendMarkdownDraft: (rawDraft: string, payload: string, enter: boolean) => Promise<boolean> = async () => false;
  @Event onToggleMarkdownComposer: (enabled: boolean) => void = () => {};
  @Event onToggleDictation: () => void = () => {};
  @Event onToggleDictationEngine: () => void = () => {};
  @Event onPressSmartKey: (key: SmartKey) => void = () => {};
  @Event onAddCustomKey: (label: string, sequence: string, enter: boolean) => void = () => {};
  @Event onRemoveCustomKey: (id: string) => void = () => {};
  @Event onSwapSplitSession: (tab: TerminalSplitTab) => void = () => {};
  @Event onCloseSplit: () => void = () => {};
  @Event onCopyText: (text: string) => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};
  @Event onMoreKeysToggle: (open: boolean) => void = () => {};
  @Event onAttachImage: () => void = () => {};
  @Event onCapturePhoto: () => void = () => {};
  @Event onAttachFile: () => void = () => {};
  @Event onOpenTerminalLink: () => void = () => {};
  @Event onOpenModelPicker: () => void = () => {};
  @Event onOpenEffortPicker: () => void = () => {};
  @Event onHapticTap: () => void = () => {};
  @Event onError: (message: string) => void = () => {};
  @Event onHeaderBack: () => void = () => {};
  @Event onHeaderInterrupt: () => void = () => {};
  @Event onHeaderKill: () => void = () => {};

  private primaryController: TerminalSurfaceController = new TerminalSurfaceController();
  private splitController: TerminalSurfaceController = new TerminalSurfaceController();

  @Local private paneWidth: number = 360;
  @Local private availableHeight: number = 480;
  @Local private paneHeight: number = 480;
  @Local private paneTopGlobalYVp: number = 0;
  @Local private selecting: boolean = false;
  @Local private streamState: TerminalStreamState = 'idle';
  @Local private recoverBanner: string = '';
  @Local private keyboardTrigger: number = 0;
  @Local private keyboardVisible: boolean = false;
  @Local private widthMode: TerminalWidthMode = 'original';
  @Local private fontHudText: string = '';
  @Local private terminalAtBottom: boolean = true;
  @Local private terminalHasUnread: boolean = false;
  @Local private scrollbarState: TerminalScrollbarState = {
    total: 0,
    offset: 0,
    len: 0,
    atBottom: true,
    promptRows: []
  };
  @Local private findOpen: boolean = false;
  @Local private findQuery: string = '';
  @Local private searchStatus: TerminalSearchStatus = {
    active: false,
    total: 0,
    selected: -1,
    query: ''
  };
  @Local private snapshotOpen: boolean = false;
  @Local private snapshotRawText: string = '';
  @Local private liveTailPinned: boolean = false;
  @Local private liveTailLines: string[] = [];
  @Local private bracketedPasteMode: boolean = false;
  @Local private rendererEngine: TerminalRendererEngine = 'arkweb';
  @Local private ghosttyFallbackToArkWeb: boolean = false;
  @Local private colorThemeId: TerminalColorThemeId = DEFAULT_TERMINAL_COLOR_THEME_ID;
  private terminalModes: TerminalModesState | undefined = undefined;
  private unsubRendererEngine: (() => void) | null = null;
  private unsubColorTheme: (() => void) | null = null;
  private lastCols: number = 80;
  private pinchBaseFontPx: number = 13;
  private pinchLastEmittedPx: number = 13;
  private fontHudTimer: number = -1;
  private liveTailLastUpdatedMs: number = 0;
  private surfaceFocusTimer: number = -1;
  private readonly interceptedSurfaceKeys: Set<number> = new Set<number>();

  aboutToAppear(): void {
    let ctx: common.Context | undefined = undefined;
    try {
      ctx = this.getUIContext().getHostContext();
      this.rendererEngine = terminalRendererEngineStore.ensureLoaded(ctx);
    } catch {
      this.rendererEngine = terminalRendererEngineStore.getEngine();
    }
    this.unsubRendererEngine = terminalRendererEngineStore.subscribe((next: TerminalRendererEngine) => {
      this.rendererEngine = next;
      if (next === 'ghostty') {
        this.ghosttyFallbackToArkWeb = false;
      }
    });
    this.colorThemeId = terminalColorThemeStore.ensureLoaded(ctx);
    this.unsubColorTheme = terminalColorThemeStore.subscribe((next: TerminalColorThemeId) => {
      this.colorThemeId = next;
    });
    if (!this.markdownComposerEnabled) {
      this.requestPrimarySurfaceFocus(180);
    }
  }

  aboutToDisappear(): void {
    if (this.unsubRendererEngine) {
      this.unsubRendererEngine();
      this.unsubRendererEngine = null;
    }
    if (this.unsubColorTheme) {
      this.unsubColorTheme();
      this.unsubColorTheme = null;
    }
    clearTimeout(this.fontHudTimer);
    clearTimeout(this.surfaceFocusTimer);
    this.interceptedSurfaceKeys.clear();
  }

  private terminalBackdropHex(): string {
    return resolveTerminalBackdropHex(this.colorThemeId, this.isDark);
  }

  private effectiveTopInsetVp(): number {
    if (this.topSafeInsetVp > 0) {
      return this.topSafeInsetVp;
    }
    return this.immersive ? getWindowMetrics().statusBarHeightVp : 0;
  }

  private useGhosttyEngine(): boolean {
    return resolveTerminalSurfaceAdapterKind(this.rendererEngine, this.ghosttyFallbackToArkWeb) === 'ghostty';
  }

  private handleGhosttyFallback(reason: string): void {
    if (this.ghosttyFallbackToArkWeb) {
      return;
    }
    this.ghosttyFallbackToArkWeb = true;
    const params: I18nParams = {};
    params['reason'] = reason;
    this.recoverBanner = t('settings.harmony.terminal.ghosttyFallbackBanner', params);
  }

  private showFontHud(text: string): void {
    this.fontHudText = text;
    clearTimeout(this.fontHudTimer);
    this.fontHudTimer = setTimeout(() => {
      this.fontHudText = '';
    }, 1400);
  }

  private applyFitWidthFont(announce: boolean): void {
    const fitted = computeFitFontSize(this.lastCols, this.paneWidth);
    if (fitted.sizePx !== this.fontSize) {
      this.onFontSizeChange(fitted.sizePx);
    }
    if (announce) {
      this.showFontHud(fitted.clampedToFloor ? `Fit · ${fitted.sizePx}px (min)` : `Fit · ${fitted.sizePx}px`);
    }
  }

  private toggleWidthMode(): void {
    systemKits.haptics.impact('selection');
    if (this.widthMode === 'fit') {
      this.widthMode = 'original';
      this.showFontHud(`Original · ${this.fontSize}px`);
    } else {
      this.widthMode = 'fit';
      this.applyFitWidthFont(true);
    }
  }


  private surfaceKey(): string {
    return this.hostId + '|' + this.handle + '|' + String(this.epoch);
  }

  private splitSurfaceKey(): string {
    return this.hostId + '|' + (this.splitSession?.terminal ?? '') + '|' + String(this.epoch);
  }

  private drawerMaxHeight(): number {
    return Math.min(280, Math.max(180, Math.round(this.availableHeight * 0.46)));
  }

  private currentBreakpoint(): BreakpointType {
    return getWindowMetrics().windowBreakpoint;
  }

  private overlayInsets(): TerminalImmersiveOverlayInsets {
    const metrics = getWindowMetrics();
    return computeTerminalOverlayInsets(
      this.immersive,
      metrics.statusBarHeightVp,
      this.paneTopGlobalYVp,
      metrics.cutoutRightVp,
      AppSpacing.SM
    );
  }

  private readKeyModifier(event: KeyEvent, name: string): boolean {
    try {
      if (event.getModifierKeyState) {
        return event.getModifierKeyState([name]);
      }
    } catch {
      // Ignore if modifier query is unavailable
    }
    return false;
  }

  @Monitor('markdownComposerEnabled')
  private onMarkdownModeChanged(): void {
    this.interceptedSurfaceKeys.clear();
    if (!this.markdownComposerEnabled) {
      this.requestPrimarySurfaceFocus(60);
    }
  }

  private requestPrimarySurfaceFocus(delayMs: number = 40): void {
    clearTimeout(this.surfaceFocusTimer);
    this.surfaceFocusTimer = setTimeout(() => {
      this.surfaceFocusTimer = -1;
      if (
        !this.markdownComposerEnabled &&
        !this.selecting &&
        !this.keyboardVisible &&
        !this.externalPanelOpen
      ) {
        this.primaryController.requestFocus();
      }
    }, delayMs);
  }

  private handleGhosttyHardwareKey(event: KeyEvent): boolean {
    if (this.handleTerminalShortcutKey(event)) {
      event.stopPropagation();
      return true;
    }
    // Keep non-shortcut focused keys on Route C native encodeKeyEvent (Kitty/modifyOtherKeys).
    return false;
  }

  private handleSurfaceHardwareKey(event: KeyEvent): boolean {
    if (this.handleTerminalShortcutKey(event)) {
      event.stopPropagation();
      return true;
    }
    if (this.markdownComposerEnabled || this.selecting) {
      return false;
    }
    if (event.type === KeyType.Up) {
      if (this.interceptedSurfaceKeys.delete(event.keyCode)) {
        event.stopPropagation();
        return true;
      }
      return false;
    }
    if (event.type !== KeyType.Down) {
      return false;
    }
    const encoded = encodeHarmonyHardwareKey({
      keyCode: event.keyCode,
      unicode: event.unicode,
      ctrl: this.readKeyModifier(event, 'Ctrl'),
      alt: this.readKeyModifier(event, 'Alt'),
      shift: this.readKeyModifier(event, 'Shift')
    });
    if (encoded.bytes.length === 0) {
      return false;
    }
    this.interceptedSurfaceKeys.add(event.keyCode);
    const seq = encodeTerminalKeyForModes(
      encoded.bytes,
      this.terminalModes,
      this.hostPlatform || undefined
    );
    this.onSendSequence(seq);
    event.stopPropagation();
    return true;
  }

  private requestKeyboard(): void {
    this.keyboardTrigger++;
  }

  private openFindBar(preserveQuery: boolean = true): void {
    this.findOpen = true;
    const nextQuery = preserveQuery ? this.findQuery : '';
    if (!preserveQuery) {
      this.findQuery = '';
    }
    this.primaryController.startSearch(nextQuery);
    this.searchStatus = this.primaryController.getSearchStatus();
  }

  private closeFindBar(): void {
    this.findOpen = false;
    this.primaryController.endSearch();
    this.searchStatus = {
      active: false,
      total: 0,
      selected: -1,
      query: ''
    };
  }

  private openSnapshotReader(): void {
    const formatted = this.primaryController.exportFormattedText('plain', 'screen', true, true);
    this.snapshotRawText = formatted || this.primaryController.getScreenContent();
    this.snapshotOpen = true;
  }

  private quoteToComposer(formattedQuote: string): void {
    if (!formattedQuote) {
      return;
    }
    const nextDraft = this.draftText.length > 0 && !this.draftText.endsWith('\n')
      ? `${this.draftText}\n${formattedQuote}`
      : `${this.draftText}${formattedQuote}`;
    this.onDraftChange(nextDraft);
    if (!this.markdownComposerEnabled) {
      this.onToggleMarkdownComposer(true);
    }
    this.requestKeyboard();
  }

  private refreshLiveTailPreview(force: boolean): void {
    if (!this.liveTailPinned || this.terminalAtBottom) {
      return;
    }
    const now = Date.now();
    if (!force && now - this.liveTailLastUpdatedMs < 250) {
      return;
    }
    this.liveTailLastUpdatedMs = now;
    const raw = this.primaryController.exportFormattedText('plain', 'screen', true, true)
      || this.primaryController.getScreenContent();
    if (!raw) {
      this.liveTailLines = [];
      return;
    }
    const nonEmpty: string[] = [];
    const lines = raw.split(/\r?\n/);
    for (let i = lines.length - 1; i >= 0 && nonEmpty.length < 4; i--) {
      const trimmed = lines[i].trimEnd();
      if (trimmed.trim().length > 0) {
        nonEmpty.unshift(trimmed);
      }
    }
    this.liveTailLines = nonEmpty;
  }

  private effectiveScrollbarState(): TerminalScrollbarState {
    if (this.useGhosttyEngine() && this.scrollbarState.total > 0) {
      return this.scrollbarState;
    }
    return {
      total: this.terminalAtBottom ? 1 : 2,
      offset: 0,
      len: 1,
      atBottom: this.terminalAtBottom,
      promptRows: []
    };
  }

  private resolveShortcutKeyName(event: KeyEvent): string {
    switch (event.keyCode) {
      case KeyCode.KEYCODE_F:
        return 'f';
      case KeyCode.KEYCODE_C:
        return 'c';
      case KeyCode.KEYCODE_V:
        return 'v';
      case KeyCode.KEYCODE_A:
        return 'a';
      case KeyCode.KEYCODE_S:
        return 's';
      case KeyCode.KEYCODE_EQUALS:
        return '=';
      case KeyCode.KEYCODE_PLUS:
        return '+';
      case KeyCode.KEYCODE_MINUS:
        return '-';
      case KeyCode.KEYCODE_0:
        return '0';
      case KeyCode.KEYCODE_MOVE_HOME:
        return 'home';
      case KeyCode.KEYCODE_MOVE_END:
        return 'end';
      case KeyCode.KEYCODE_DPAD_UP:
        return 'arrowup';
      case KeyCode.KEYCODE_DPAD_DOWN:
        return 'arrowdown';
      default:
        return event.keyText ? event.keyText : '';
    }
  }

  private handleTerminalShortcutKey(event: KeyEvent): boolean {
    if (event.type !== KeyType.Down || !event.getModifierKeyState) {
      return false;
    }
    let ctrl = false;
    let shift = false;
    try {
      ctrl = event.getModifierKeyState(['Ctrl']);
      shift = event.getModifierKeyState(['Shift']);
    } catch {
      return false;
    }
    const meta = event.metaKey !== 0;
    const action = resolveTerminalShortcut(this.resolveShortcutKeyName(event), ctrl, shift, meta);
    if (!action) {
      return false;
    }
    if (action === 'find') {
      this.openFindBar(true);
      return true;
    }
    if (action === 'copy') {
      const selected = this.primaryController.getSelectedText();
      if (selected.length > 0) {
        pasteboard.getSystemPasteboard()
          .setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, selected))
          .then(() => {
            showToastMessage(t('terminal.clipboard.copiedFromTerminal'), 1800, this.getUIContext());
            this.onCopyText(selected);
          })
          .catch(() => {});
      }
      return true;
    }
    if (action === 'paste') {
      showToastMessage(t('terminal.keyDock.clipboardDeniedManual'), 2000, this.getUIContext());
      return true;
    }
    if (action === 'scroll_top') {
      this.primaryController.scrollToTop();
      return true;
    }
    if (action === 'scroll_bottom') {
      this.primaryController.scrollToBottom();
      return true;
    }
    if (action === 'prev_prompt') {
      this.primaryController.scrollByPrompt(-1);
      return true;
    }
    if (action === 'next_prompt') {
      this.primaryController.scrollByPrompt(1);
      return true;
    }
    if (action === 'select_all') {
      this.primaryController.selectAll();
      return true;
    }
    if (action === 'snapshot_reader') {
      this.openSnapshotReader();
      return true;
    }
    if (action === 'zoom_in') {
      const next = Math.min(28, this.fontSize + 1);
      this.widthMode = 'original';
      this.onFontSizeChange(next);
      this.showFontHud(`${next}px`);
      return true;
    }
    if (action === 'zoom_out') {
      const next = Math.max(9, this.fontSize - 1);
      this.widthMode = 'original';
      this.onFontSizeChange(next);
      this.showFontHud(`${next}px`);
      return true;
    }
    if (action === 'zoom_reset') {
      this.widthMode = 'original';
      this.onFontSizeChange(13);
      this.showFontHud('13px');
      return true;
    }
    return false;
  }

  @Builder
  private snapshotSheetBuilder() {
    TerminalSnapshotSheet({
      rawText: this.snapshotRawText,
      isDark: this.isDark,
      onClose: () => {
        this.snapshotOpen = false;
      },
      onOpenLink: (url: string) => {
        this.onOpenLink(url);
      },
      onQuoteToComposer: (formattedQuote: string) => {
        this.quoteToComposer(formattedQuote);
      }
    })
  }

  private captureOverviewSnapshotAndOpen(): void {
    systemKits.haptics.impact('selection');
    const snapId = this.surfaceSnapshotId;
    const snapKey = this.overviewSnapshotKey || this.surfaceKey();
    if (snapId.length > 0 && snapKey.length > 0) {
      try {
        this.getUIContext()
          .getComponentSnapshot()
          .get(snapId, { scale: 0.4 })
          .then((pm: image.PixelMap) => {
            terminalOverviewCache.putSnapshot(snapKey, pm);
          })
          .catch(() => {});
      } catch {
        // Snapshot capture is best-effort; overview falls back to themed preview lines
      }
    }
    this.onOpenOverview();
  }

  private statusLabel(): string {
    if (this.liveState === 'needs_you') {
      return t('terminal.pane.statusNeedsYou');
    }
    if (this.liveState === 'working') {
      return t('terminal.pane.statusWorking');
    }
    if (this.liveState === 'monitoring') {
      return t('terminal.pane.statusMonitoring');
    }
    if (this.liveState === 'offline') {
      return t('terminal.pane.statusDisconnected');
    }
    if (this.liveState === 'completed') {
      return t('terminal.pane.statusDone');
    }
    if (this.liveState === 'error') {
      return t('terminal.pane.statusError');
    }
    return t('terminal.pane.statusIdle');
  }

  private pathBadgeLabel(): string {
    if (this.activePath === 'lan') {
      return 'LAN';
    }
    if (this.activePath === 'tailscale') {
      return 'TS';
    }
    if (this.activePath === 'relay') {
      return 'Relay';
    }
    return '';
  }

  private rttColor(): Resource {
    const ms = this.rttMs;
    if (ms === null) {
      return $r('app.color.orca_muted');
    }
    if (ms < 80) {
      return $r('app.color.orca_done');
    }
    if (ms <= 200) {
      return $r('app.color.orca_question');
    }
    return $r('app.color.orca_destructive');
  }

  @Builder
  private immersiveActionsMenu() {
    Menu() {
      if (this.useGhosttyEngine()) {
        MenuItem({ content: t('terminal.selection.search') })
          .onClick(() => this.openFindBar(true))
      }
      MenuItem({ content: t('terminal.snapshot.title') })
        .onClick(() => this.openSnapshotReader())
      if (this.showOverviewHandle) {
        MenuItem({ content: t('terminal.keyDock.overviewHandleA11y') })
          .onClick(() => this.captureOverviewSnapshotAndOpen())
      }
      MenuItem({ content: t('session.screen.tabsAndWorkspaces') })
        .onClick(() => this.onOpenHub())
      MenuItem({ content: t('session.screen.files') })
        .onClick(() => this.onOpenFiles())
      if (this.canOpenSourceControl) {
        MenuItem({ content: t('sourceControl.harmony.title') })
          .onClick(() => this.onOpenSourceControl())
      }
      if (this.canSwitchToChat) {
        MenuItem({ content: t('session.screen.switchToChat') })
          .onClick(() => this.onSwitchToChat())
      }
      MenuItem({ content: t('terminal.pane.exitImmersive') })
        .onClick(() => this.onToggleImmersive())
    }
  }

  build() {
    Column() {
      if (this.recoverBanner) {
        Row({ space: AppSpacing.SM }) {
          SymbolGlyph($r('sys.symbol.exclamationmark_triangle_fill'))
            .fontSize(AppIconSize.MD)
            .fontColor([$r('app.color.orca_question')])
            .accessibilityLevel('no')
          Text(this.recoverBanner)
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .layoutWeight(1)
            .maxLines(2)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Button({ type: ButtonType.Capsule }) {
            Row({ space: AppSpacing.XS }) {
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(AppIconSize.XS)
                .fontColor([$r('app.color.orca_foreground')])
                .accessibilityLevel('no')
              Text(t('terminal.pane.reload'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_foreground'))
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            }
            .alignItems(VerticalAlign.Center)
          }
          .height(34)
          .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
          .backgroundColor($r('app.color.orca_composer_control'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })
          .responseRegion({ x: 0, y: -7, width: '100%', height: AppTouch.MIN_TARGET })
          .stateEffect(false)
          .stateStyles({
            normal: { .backgroundColor($r('app.color.orca_composer_control')) },
            pressed: { .backgroundColor($r('app.color.orca_pressed')) }
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .hoverEffect(HoverEffect.Highlight)
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(t('terminal.pane.reload'))
          .onClick(() => {
            systemKits.haptics.impact('light');
            this.onHapticTap();
            this.recoverBanner = '';
            this.primaryController.reloadSurface();
          })
        }
        .width('100%')
        .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
        .margin({ left: 10, right: 10, top: AppSpacing.XSM, bottom: AppSpacing.XS })
        .borderRadius(AppRadius.SURFACE)
        .backgroundColor($r('app.color.orca_card'))
        .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
        .shadow(AppShadow.HAIRLINE)
        .alignItems(VerticalAlign.Center)
        .transition(TOP_BANNER_TRANSITION)
      }

      Flex({
        direction: terminalPaneDirection(
          { width: this.paneWidth, height: this.paneHeight },
          this.splitLayout
        ) === 'row'
          ? FlexDirection.Row
          : FlexDirection.Column
      }) {
        Stack({ alignContent: Alignment.BottomEnd }) {
          if (this.stream) {
            ForEach([this.surfaceKey() + '|' + (this.useGhosttyEngine() ? 'ghostty' : 'arkweb')], (_key: string) => {
              if (this.useGhosttyEngine()) {
                GhosttyTerminalSurfaceView({
                  stream: this.stream,
                  hostId: this.hostId,
                  handle: this.handle,
                  fontSize: this.fontSize,
                  isDark: this.isDark,
                  terminalTheme: this.terminalTheme,
                  markdownComposerEnabled: this.markdownComposerEnabled,
                  overlayTopInsetVp: this.overlayInsets().topVp + (this.findOpen ? 46 : 0),
                  surfaceController: this.primaryController,
                  onModesChange: (modes: TerminalModesState) => {
                    this.terminalModes = modes;
                    this.bracketedPasteMode = modes.bracketedPasteMode;
                  },
                  onSubscriber: (id: string, cols: number, rows: number) => {
                    if (cols > 0) {
                      this.lastCols = cols;
                      if (this.widthMode === 'fit') {
                        this.applyFitWidthFont(false);
                      }
                    }
                    this.onSubscriber(id, cols, rows);
                  },
                  onError: this.onError,
                  onKeyboard: () => this.requestKeyboard(),
                  onSelectionModeChange: (active: boolean) => {
                    this.selecting = active;
                  },
                  onCopyText: this.onCopyText,
                  onQuoteText: (formattedQuote: string) => {
                    this.quoteToComposer(formattedQuote);
                  },
                  onOpenLink: this.onOpenLink,
                  onStreamStateChange: (state: TerminalStreamState) => {
                    this.streamState = state;
                    if (state === 'live') {
                      this.recoverBanner = '';
                    }
                  },
                  onScrollStateChange: (atBottom: boolean, hasUnread: boolean) => {
                    this.terminalAtBottom = atBottom;
                    this.terminalHasUnread = hasUnread;
                    if (atBottom) {
                      this.liveTailPinned = false;
                      this.liveTailLines = [];
                    } else if (this.liveTailPinned) {
                      this.refreshLiveTailPreview(true);
                    }
                  },
                  onScrollbarStateChange: (state: TerminalScrollbarState) => {
                    this.scrollbarState = state;
                    this.terminalAtBottom = state.atBottom;
                    if (state.atBottom) {
                      this.terminalHasUnread = false;
                      this.liveTailPinned = false;
                      this.liveTailLines = [];
                    }
                  },
                  onSearchStatusChange: (status: TerminalSearchStatus) => {
                    this.searchStatus = status;
                    if (status.query.length > 0 && status.query !== this.findQuery) {
                      this.findQuery = status.query;
                    }
                  },
                  onOpenFind: () => {
                    this.openFindBar(true);
                  },
                  onOpenSnapshot: () => {
                    this.openSnapshotReader();
                  },
                  onLiveOutputTick: () => {
                    this.refreshLiveTailPreview(false);
                  },
                  onFallbackToArkWeb: (reason: string) => {
                    this.handleGhosttyFallback(reason);
                  },
                  onHardwareKey: (event: KeyEvent): boolean => this.handleGhosttyHardwareKey(event)
                })
                  .width('100%')
                  .height('100%')
              } else {
                TerminalSurfaceView({
                  stream: this.stream,
                  hostId: this.hostId,
                  handle: this.handle,
                  fontSize: this.fontSize,
                  fontFamily: this.fontFamily,
                  lineHeight: this.lineHeight,
                  fontWeight: this.fontWeight,
                  isDark: this.isDark,
                  terminalTheme: this.terminalTheme,
                  keyboardVisible: this.keyboardVisible,
                  surfaceController: this.primaryController,
                  onMode: this.onMode,
                  onModesChange: (modes: TerminalModesState) => {
                    this.terminalModes = modes;
                    this.bracketedPasteMode = modes.bracketedPasteMode;
                  },
                  onFontSizeChange: this.onFontSizeChange,
                  onSubscriber: (id: string, cols: number, rows: number) => {
                    if (cols > 0) {
                      this.lastCols = cols;
                      if (this.widthMode === 'fit') {
                        this.applyFitWidthFont(false);
                      }
                    }
                    this.onSubscriber(id, cols, rows);
                  },
                  onError: this.onError,
                  onKeyboard: () => this.requestKeyboard(),
                  onSelectionModeChange: (active: boolean) => {
                    this.selecting = active;
                  },
                  onCopyText: this.onCopyText,
                  onOpenLink: this.onOpenLink,
                  onStreamStateChange: (state: TerminalStreamState) => {
                    this.streamState = state;
                    if (state === 'live') {
                      this.recoverBanner = '';
                    }
                  },
                  onRenderRecover: (attempt: number) => {
                    const params: I18nParams = {};
                    params['attempt'] = attempt;
                    this.recoverBanner = t('terminal.pane.recoveringRenderer', params);
                  },
                  onScrollStateChange: (atBottom: boolean, hasUnread: boolean) => {
                    this.terminalAtBottom = atBottom;
                    this.terminalHasUnread = hasUnread;
                  },
                  onHardwareKey: (event: KeyEvent): boolean => this.handleSurfaceHardwareKey(event)
                })
                  .width('100%')
                  .height('100%')
              }
            }, (key: string) => key)
          }

          // Top compact native Find bar (leaves right clearance for Fit/Immersive on wide panes).
          if (this.findOpen) {
            Row() {
              TerminalFindBar({
                query: this.findQuery,
                status: this.searchStatus,
                topInsetVp: this.overlayInsets().topVp,
                onQueryChange: (q: string) => {
                  this.findQuery = q;
                  this.primaryController.updateSearch(q);
                  this.searchStatus = this.primaryController.getSearchStatus();
                },
                onNavigate: (next: boolean) => {
                  this.primaryController.navigateSearch(next);
                  this.searchStatus = this.primaryController.getSearchStatus();
                },
                onClose: () => {
                  this.closeFindBar();
                }
              })
            }
            .width('100%')
            .padding({
              left: AppSpacing.SM,
              right: this.paneWidth >= 460
                ? this.overlayInsets().rightVp + (this.immersive ? 132 : 102)
                : AppSpacing.SM
            })
            .justifyContent(this.paneWidth >= 460 ? FlexAlign.Start : FlexAlign.Center)
            .position({ top: 0, left: 0, right: 0 })
            .zIndex(18)
          }

          // Top-right compact viewport controls (<= 4 pills):
          // Normal: Find + Snapshot + Fit/Npx + Immersive; Immersive: Fit/Npx + More + Immersive.
          if (!this.findOpen || this.paneWidth >= 460) {
            Row({ space: 8 }) {
              if (this.fontHudText.length > 0) {
                Text(this.fontHudText)
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_foreground'))
                  .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(999)
                  .backgroundColor($r('app.color.orca_composer_surface'))
                  .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
                  .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
                  .transition(CONTROL_SWAP_TRANSITION)
              }

              if (this.useGhosttyEngine() && !this.immersive && !this.findOpen && !this.selecting) {
                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph($r('sys.symbol.magnifyingglass'))
                    .fontSize(12)
                    .fontColor([$r('app.color.orca_muted')])
                    .accessibilityLevel('no')
                }
                .width(26)
                .height(26)
                .padding(0)
                .backgroundColor($r('app.color.orca_composer_surface'))
                .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
                .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
                .responseRegion({ x: -11, y: -11, width: AppTouch.MIN_TARGET, height: AppTouch.MIN_TARGET })
                .stateEffect(false)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .accessibilityRole(AccessibilityRoleType.BUTTON)
                .accessibilityText(t('terminal.selection.search'))
                .onClick(() => {
                  systemKits.haptics.impact('light');
                  this.openFindBar(true);
                })
              }

              if (!this.immersive && !this.findOpen && !this.selecting) {
                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph($r('sys.symbol.doc_text'))
                    .fontSize(12)
                    .fontColor([$r('app.color.orca_muted')])
                    .accessibilityLevel('no')
                }
                .width(26)
                .height(26)
                .padding(0)
                .backgroundColor($r('app.color.orca_composer_surface'))
                .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
                .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
                .responseRegion({ x: -11, y: -11, width: AppTouch.MIN_TARGET, height: AppTouch.MIN_TARGET })
                .stateEffect(false)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .accessibilityRole(AccessibilityRoleType.BUTTON)
                .accessibilityText(t('terminal.snapshot.title'))
                .onClick(() => {
                  systemKits.haptics.impact('light');
                  this.openSnapshotReader();
                })
              }

              Button(this.widthMode === 'fit' ? 'Fit' : `${this.fontSize}px`, { type: ButtonType.Capsule })
                .height(26)
                .padding({ left: 9, right: 9 })
                .fontSize($r('app.float.orca_badge_size'))
                .fontWeight(FontWeight.Medium)
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                .fontColor(this.widthMode === 'fit' ? appAccent.accent : $r('app.color.orca_muted'))
                .backgroundColor($r('app.color.orca_composer_surface'))
                .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
                .border({
                  width: 0.5,
                  color: this.widthMode === 'fit' ? appAccent.accent : $r('app.color.orca_floating_border')
                })
                .responseRegion({ x: -4, y: -11, width: '116%', height: AppTouch.MIN_TARGET })
                .stateEffect(false)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .accessibilityRole(AccessibilityRoleType.BUTTON)
                .accessibilityText(this.widthMode === 'fit' ? `Fit, ${this.fontSize}px` : `${this.fontSize}px`)
                .onClick(() => {
                  this.toggleWidthMode();
                })

              if (this.immersive) {
                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph($r('sys.symbol.ellipsis_circle'))
                    .fontSize(13)
                    .fontColor([$r('app.color.orca_foreground')])
                    .accessibilityLevel('no')
                }
                .width(26)
                .height(26)
                .padding(0)
                .backgroundColor($r('app.color.orca_composer_surface'))
                .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
                .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
                .responseRegion({ x: -11, y: -11, width: AppTouch.MIN_TARGET, height: AppTouch.MIN_TARGET })
                .stateEffect(false)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .accessibilityRole(AccessibilityRoleType.BUTTON)
                .accessibilityText(t('common.more'))
                .bindMenu(this.immersiveActionsMenu())
              }

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph(
                  this.immersive
                    ? $r('sys.symbol.arrow_down_right_and_arrow_up_left')
                    : $r('sys.symbol.arrow_up_left_and_arrow_down_right')
                )
                  .fontSize(this.immersive ? 13 : 12)
                  .fontColor([this.immersive ? appAccent.accent : $r('app.color.orca_muted')])
                  .accessibilityLevel('no')
              }
              .width(this.immersive ? 30 : 26)
              .height(this.immersive ? 30 : 26)
              .padding(0)
              .backgroundColor($r('app.color.orca_composer_surface'))
              .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
              .border({
                width: 0.5,
                color: this.immersive ? appAccent.accent : $r('app.color.orca_floating_border')
              })
              .responseRegion(
                this.immersive
                  ? { x: -9, y: -9, width: AppTouch.MIN_TARGET, height: AppTouch.MIN_TARGET }
                  : { x: -11, y: -11, width: AppTouch.MIN_TARGET, height: AppTouch.MIN_TARGET }
              )
              .stateEffect(false)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText(
                this.immersive
                  ? t('terminal.pane.exitImmersive')
                  : tDynamic('terminal.pane.enterImmersive', undefined, 'Full screen')
              )
              .onClick(() => {
                systemKits.haptics.impact('light');
                this.onToggleImmersive();
              })
            }
            .position({
              right: this.overlayInsets().rightVp,
              top: this.overlayInsets().topVp
            })
            .zIndex(10)
            .alignItems(VerticalAlign.Center)
          }

          // Right-edge scroll rail + OSC 133 ticks + floating jump cluster
          TerminalScrollRail({
            scrollbar: this.effectiveScrollbarState(),
            hasUnread: this.terminalHasUnread,
            isWide: this.paneWidth >= 600,
            topInsetVp: this.overlayInsets().topVp + 36,
            bottomInsetVp: this.liveTailPinned && !this.terminalAtBottom ? 104 : AppSpacing.MD,
            liveTailPinned: this.liveTailPinned,
            canPinLiveTail: this.useGhosttyEngine(),
            onScrollToRow: (row: number) => {
              this.primaryController.scrollToRow(row);
            },
            onScrollToTop: () => {
              this.primaryController.scrollToTop();
            },
            onScrollToBottom: () => {
              this.primaryController.scrollToBottom();
            },
            onScrollByPrompt: (delta: number) => {
              this.primaryController.scrollByPrompt(delta);
            },
            onToggleLiveTailPin: () => {
              this.liveTailPinned = !this.liveTailPinned;
              if (this.liveTailPinned) {
                this.refreshLiveTailPreview(true);
              } else {
                this.liveTailLines = [];
              }
            }
          })

          // Pinned Live Tail Peek strip while scrolled up
          if (this.liveTailPinned && !this.terminalAtBottom) {
            Column({ space: 3 }) {
              Row({ space: AppSpacing.XS }) {
                StatusDot({
                  state: this.liveState === 'working' ? 'working' : (this.liveState === 'needs_you' ? 'waiting' : 'ready'),
                  dotSize: 6
                })
                Text(t('terminal.liveTail.label'))
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(appAccent.accent)
                Blank()
                Button(t('terminal.liveTail.unpin'), { type: ButtonType.Capsule })
                  .height(22)
                  .padding({ left: 8, right: 8 })
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_muted'))
                  .backgroundColor(Color.Transparent)
                  .stateEffect(false)
                  .onClick(() => {
                    this.liveTailPinned = false;
                    this.liveTailLines = [];
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              if (this.liveTailLines.length > 0) {
                Text(this.liveTailLines.join('\n'))
                  .width('100%')
                  .fontFamily(AppTypography.MONO_FAMILY)
                  .fontSize(11)
                  .lineHeight(15)
                  .fontColor($r('app.color.orca_foreground'))
                  .maxLines(4)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }
            .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: 6, bottom: 6 })
            .borderRadius(AppRadius.SURFACE)
            .backgroundColor($r('app.color.orca_composer_surface'))
            .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
            .border({ width: 0.5, color: appAccent.accent })
            .shadow(AppShadow.FLOATING)
            .position({
              left: AppSpacing.SM,
              right: AppSpacing.SM,
              bottom: AppSpacing.SM
            })
            .zIndex(10)
            .transition(BANNER_TRANSITION)
          }

          if (this.streamState === 'opening') {
            Column() {
              AppLoadingBanner({
                message: t('terminal.pane.connecting'),
                compact: true,
                inline: true
              })
            }
            .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.XS, bottom: AppSpacing.XS })
            .margin({ right: AppSpacing.MD, bottom: AppSpacing.MD })
            .borderRadius(AppRadius.SURFACE)
            .backgroundColor($r('app.color.orca_card'))
            .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
            .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
            .shadow(AppShadow.HAIRLINE)
            .transition(CONTROL_SWAP_TRANSITION)
          }
        }
        .id(this.surfaceSnapshotId.length > 0 ? this.surfaceSnapshotId : undefined)
        .layoutWeight(1)
        .width('100%')
        .height('100%')
        .focusable(!this.markdownComposerEnabled)
        .onKeyPreIme((event: KeyEvent): boolean => this.handleSurfaceHardwareKey(event))
        .parallelGesture(
          PinchGesture({ fingers: 2 })
            .onActionStart(() => {
              const fitted = computeFitFontSize(this.lastCols, this.paneWidth).sizePx;
              const start = beginTerminalPinch(this.widthMode, this.fontSize, fitted);
              this.widthMode = start.nextMode;
              this.pinchBaseFontPx = start.startFontPx;
              this.pinchLastEmittedPx = start.startFontPx;
            })
            .onActionUpdate((event: GestureEvent) => {
              const nextPx = computePinchedFontPx(this.pinchBaseFontPx, event.scale);
              if (nextPx !== this.pinchLastEmittedPx) {
                this.pinchLastEmittedPx = nextPx;
                this.onFontSizeChange(nextPx);
                this.showFontHud(`${nextPx}px`);
              }
            })
        )

        if (this.splitSession && this.splitSession.terminal) {
          Column() {
            Row({ space: AppSpacing.SM }) {
              Button({ type: ButtonType.Capsule }) {
                Row({ space: AppSpacing.XSM }) {
                  SymbolGlyph($r('sys.symbol.arrow_up_right'))
                    .fontSize(AppIconSize.XS)
                    .fontColor([$r('app.color.orca_muted')])
                    .accessibilityLevel('no')
                  Text(this.splitSession.title)
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .maxLines(1)
                    .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(VerticalAlign.Center)
              }
              .height(34)
              .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
              .backgroundColor($r('app.color.orca_composer_control'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .responseRegion({ x: 0, y: -7, width: '100%', height: AppTouch.MIN_TARGET })
              .stateEffect(false)
              .stateStyles({
                normal: { .backgroundColor($r('app.color.orca_composer_control')) },
                pressed: { .backgroundColor($r('app.color.orca_pressed')) }
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .hoverEffect(HoverEffect.Highlight)
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText(this.splitSession.title)
              .onClick(() => {
                systemKits.haptics.impact('light');
                if (this.splitSession) {
                  this.onSwapSplitSession(this.splitSession);
                }
              })
              Blank()
              AppIconButton({
                symbol: $r('sys.symbol.xmark'),
                iconSize: AppIconSize.MD,
                buttonSize: 36,
                a11yLabel: t('terminal.pane.closeSplit'),
                onTap: () => {
                  this.onCloseSplit();
                }
              })
            }
            .width('100%')
            .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: AppSpacing.XS, bottom: AppSpacing.XS })
            .backgroundColor($r('app.color.orca_surface_raised'))
            .border({ width: { top: 0.5, bottom: 0.5 }, color: $r('app.color.orca_separator') })
            .alignItems(VerticalAlign.Center)

            if (this.splitStream || this.stream) {
              ForEach([this.splitSurfaceKey() + '|' + (this.useGhosttyEngine() ? 'ghostty' : 'arkweb')], (_key: string) => {
                if (this.useGhosttyEngine()) {
                  GhosttyTerminalSurfaceView({
                    stream: this.splitStream ?? this.stream,
                    hostId: this.hostId,
                    handle: this.splitSession?.terminal ?? '',
                    fontSize: this.fontSize,
                    isDark: this.isDark,
                    terminalTheme: this.splitSession?.terminalTheme,
                    markdownComposerEnabled: this.markdownComposerEnabled,
                    surfaceController: this.splitController,
                    onCopyText: this.onCopyText,
                    onOpenLink: this.onOpenLink,
                    onError: this.onError,
                    onFallbackToArkWeb: (reason: string) => {
                      this.handleGhosttyFallback(reason);
                    },
                    onHardwareKey: (event: KeyEvent): boolean => this.handleSurfaceHardwareKey(event)
                  })
                    .layoutWeight(1)
                    .width('100%')
                } else {
                  TerminalSurfaceView({
                    stream: this.splitStream ?? this.stream,
                    hostId: this.hostId,
                    handle: this.splitSession?.terminal ?? '',
                    fontSize: this.fontSize,
                    fontFamily: this.fontFamily,
                    lineHeight: this.lineHeight,
                    fontWeight: this.fontWeight,
                    isDark: this.isDark,
                    terminalTheme: this.splitSession?.terminalTheme,
                    keyboardVisible: this.keyboardVisible,
                    surfaceController: this.splitController,
                    onFontSizeChange: this.onFontSizeChange,
                    onCopyText: this.onCopyText,
                    onOpenLink: this.onOpenLink,
                    onError: this.onError,
                    onHardwareKey: (event: KeyEvent): boolean => this.handleSurfaceHardwareKey(event)
                  })
                    .layoutWeight(1)
                    .width('100%')
                }
              }, (key: string) => key)
            }
          }
          .layoutWeight(1)
          .width('100%')
          .height('100%')
        }
      }
      .layoutWeight(1)
      .width('100%')
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w = Number(newArea.width);
        const h = Number(newArea.height);
        if (w > 0) {
          const widthChanged = Math.abs(this.paneWidth - w) >= 2;
          this.paneWidth = w;
          if (widthChanged && this.widthMode === 'fit') {
            this.applyFitWidthFont(false);
          }
        }
        if (h > 0) {
          this.paneHeight = h;
        }
      })

      if (this.showKeyDock) {
        if (!this.selecting) {
          AgentTuiActionBar({
            agentType: this.agentType || this.agentId,
            liveState: this.liveState,
            needYouKind: this.needYouKind,
            isZh: getHarmonyLocale().toLowerCase().startsWith('zh'),
            onSendSequence: (bytes: string) => {
              const encoded = encodeTerminalKeyForModes(bytes, this.terminalModes, this.hostPlatform || undefined);
              this.onSendSequence(encoded);
            }
          })
        }

        TerminalKeyDock({
          hostId: this.hostId,
          terminalHandle: this.handle,
          agentId: this.agentId,
          smartKeys: this.smartKeys,
          showSmartRail: this.showSmartRail,
          markdownComposerEnabled: this.markdownComposerEnabled,
          bracketedPasteMode: this.bracketedPasteMode,
          draftText: this.draftText,
          hiddenKeys: this.hiddenKeys,
          wideDockExpanded: this.wideDockExpanded,
          wideDockKeys: this.wideDockKeys,
          customKeys: this.customKeys,
          breakpoint: this.currentBreakpoint(),
          sending: this.sending,
          attaching: this.attaching,
          selecting: this.selecting,
          isDark: this.isDark,
          maxDrawerHeight: this.drawerMaxHeight(),
          availableHeightVp: this.availableHeight,
          liveState: this.liveState,
          statusLabel: this.statusLabel(),
          branchName: this.branchName,
          pathBadgeLabel: this.pathBadgeLabel(),
          rttMs: this.rttMs,
          rttColor: this.rttColor(),
          composerId: this.composerId,
          keyboardTrigger: this.keyboardTrigger,
          isDictating: this.isDictating,
          isDictationTranscribing: this.isDictationTranscribing,
          supportsDictation: this.supportsDictation,
          dictationEngine: this.dictationEngine,
          externalPanelOpen: this.externalPanelOpen,
          toolbarConfig: this.toolbarConfig,
          composerCapabilities: this.composerCapabilities,
          linkedTerminalCount: this.linkedTerminalCount,
          modelLabel: this.modelLabel,
          effortLabel: this.effortLabel,
          fontSize: this.fontSize,
          fontFamily: this.fontFamily,
          headerTitle: this.headerTitle,
          headerSubtitle: this.headerSubtitle,
          headerHostName: this.headerHostName,
          headerPath: this.headerPath,
          showHeaderBack: this.showHeaderBack,
          canHeaderInterrupt: this.canHeaderInterrupt,
          canHeaderKill: this.canHeaderKill,
          showOverviewHandle: this.showOverviewHandle,
          agentActionBarVisible: !this.selecting && (this.agentType.length > 0 || this.agentId.length > 0),
          onHeaderBack: this.onHeaderBack,
          onHeaderInterrupt: this.onHeaderInterrupt,
          onHeaderKill: this.onHeaderKill,
          onSendText: this.onSendText,
          onSendSequence: (bytes: string) => {
            const encoded = encodeTerminalKeyForModes(bytes, this.terminalModes, this.hostPlatform || undefined);
            this.onSendSequence(encoded);
          },
          onDraftChange: this.onDraftChange,
          onDraftSelectionChange: this.onDraftSelectionChange,
          sendMarkdownDraft: this.sendMarkdownDraft,
          onToggleMarkdownComposer: this.onToggleMarkdownComposer,
          onToggleDictation: this.onToggleDictation,
          onToggleDictationEngine: this.onToggleDictationEngine,
          onOpenLink: this.onOpenLink,
          onPressSmartKey: this.onPressSmartKey,
          onAddCustomKey: this.onAddCustomKey,
          onRemoveCustomKey: this.onRemoveCustomKey,
          onSelectAll: () => this.primaryController.selectAll(),
          onCancelSelect: () => {
            this.selecting = false;
            this.primaryController.cancelSelect();
          },
          onScrollToBottom: () => this.primaryController.scrollToBottom(),
          onOpenSnapshot: () => this.openSnapshotReader(),
          onOpenOverview: () => this.captureOverviewSnapshotAndOpen(),
          onShortcutKey: (event: KeyEvent): boolean => this.handleTerminalShortcutKey(event),
          onMoreToggle: this.onMoreKeysToggle,
          onKeyboardVisibleChange: (visible: boolean) => {
            this.keyboardVisible = visible;
          },
          onAttachImage: this.onAttachImage,
          onCapturePhoto: this.onCapturePhoto,
          onAttachFile: this.onAttachFile,
          onOpenTerminalLink: this.onOpenTerminalLink,
          onOpenModelPicker: this.onOpenModelPicker,
          onOpenEffortPicker: this.onOpenEffortPicker,
          onFontSizeChange: this.onFontSizeChange,
          onFontFamilyChange: this.onFontFamilyChange,
          canAcceptText: () => {
            if (!this.stream) {
              return true;
            }
            if (this.stream.canAcceptText) {
              return this.stream.canAcceptText();
            }
            return this.stream.isConnected();
          },
          onHapticTap: this.onHapticTap,
          onError: this.onError,
          onReturnFocusToTerminal: () => this.requestPrimarySurfaceFocus(40)
        })
      }
    }
    .width('100%')
    .padding({ top: this.effectiveTopInsetVp() })
    .onAreaChange((_oldArea: Area, area: Area) => {
      const h = Number(area.height);
      if (h > 0) {
        this.availableHeight = h;
      }
      const gy = Number(area.globalPosition?.y ?? 0);
      if (Number.isFinite(gy) && Math.abs(this.paneTopGlobalYVp - gy) >= 1) {
        this.paneTopGlobalYVp = gy;
      }
    })
    .height('100%')
    .backgroundColor(this.terminalBackdropHex())
    .onKeyEvent((event: KeyEvent) => {
      return this.handleTerminalShortcutKey(event);
    })
    .bindSheet(
      this.snapshotOpen!!,
      this.snapshotSheetBuilder(),
      appSheetOptions(this.currentBreakpoint(), SheetSize.LARGE, () => {
        this.snapshotOpen = false;
      })
    )
  }
}
