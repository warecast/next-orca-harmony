import { common } from '@kit.AbilityKit';
import { display } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import {
  GhosttyNativeModesSnapshot,
  TerminalController,
  TerminalExportFormat,
  TerminalExportScope,
  TerminalScrollbarState,
  TerminalSearchStatus,
  TerminalSelectionHandle,
  TerminalSelectionState,
  TerminalSize,
  TerminalTouchMode
} from 'podpilot-ghostty-vt';
import { terminalColorThemeStore } from '../../application/terminal-color-theme-store';
import { formatQuoteForComposer } from '../../application/terminal-entity-extractor';
import {
  parseHexColorToArgb,
  resolveGhosttyThemeName,
  sanitizeGhosttySurfaceId
} from '../../application/terminal-renderer-engine';
import {
  TerminalStreamDriver,
  TerminalStreamDriverCallbacks,
  TerminalStreamState
} from '../../application/terminal-stream-driver';
import { TerminalModesState } from '../../application/terminal-surface-controller';
import { TerminalWriteCoalescer } from '../../application/terminal-write-coalescer';
import { SingleFlightGenerationGuard } from '../../backends/core/single-flight-guard';
import { t } from '../../i18n/harmony-i18n';
import { systemKits } from '../../platform/system-kits-facade';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { showToastMessage } from '../../ui/Feedback';
import { AppRadius, AppShadow, AppSpacing, AppTypography } from '../../ui/AppTheme';
import { appAccent } from '../../ui/AppAccentTheme';
import { TerminalSurfaceController } from './terminal-bridge';
import {
  DEFAULT_TERMINAL_COLOR_THEME_ID,
  resolveTerminalColorPalette,
  TerminalColorThemeId
} from './terminal-color-themes';

let ghosttySurfaceSeq = 0;

const EMPTY_SCROLLBAR_STATE: TerminalScrollbarState = {
  total: 0,
  offset: 0,
  len: 0,
  atBottom: true,
  promptRows: []
};

const EMPTY_SELECTION_STATE: TerminalSelectionState = {
  active: false,
  textLength: 0,
  startX: 0,
  startY: 0,
  endX: 0,
  endY: 0,
  rowHeight: 0
};

function readThemeHex(record: Record<string, Object> | undefined, field: string): string | undefined {
  if (!record) {
    return undefined;
  }
  const nested = record['theme'];
  if (nested && typeof nested === 'object') {
    const nestedMap = nested as Record<string, Object>;
    const val = nestedMap[field];
    if (typeof val === 'string' && val.trim().length > 0) {
      return val.trim();
    }
  }
  const direct = record[field];
  if (typeof direct === 'string' && direct.trim().length > 0) {
    return direct.trim();
  }
  return undefined;
}

function clampVp(val: number, min: number, max: number): number {
  if (val < min) {
    return min;
  }
  if (val > max) {
    return max;
  }
  return val;
}

function buildLoupePreview(text: string, handle: string): string {
  const flat = text.replace(/\s+/g, ' ').trim();
  if (flat.length === 0) {
    return '';
  }
  if (flat.length <= 24) {
    return flat;
  }
  if (handle === 'start') {
    return `${flat.slice(0, 23)}…`;
  }
  return `…${flat.slice(flat.length - 23)}`;
}

/**
 * Privacy-compliant XComponent wrapper driving Route C podpilot-ghostty-vt TerminalController directly.
 * Uses native libghostty-vt modes, TSFN scroll/selection/OSC-52 push callbacks (zero polling),
 * and zero silent pasteboard reads. Clipboard pastes stay behind TerminalKeyDock PasteButton.
 */
@ComponentV2
export struct GhosttyTerminalSurfaceView {
  @Param stream: TerminalStreamDriver | undefined = undefined;
  @Param hostId: string = '';
  @Param handle: string = '';
  @Param fontSize: number = 13;
  @Param isDark: boolean = true;
  @Param terminalTheme: Record<string, Object> | undefined = undefined;
  @Param markdownComposerEnabled: boolean = false;
  @Param overlayTopInsetVp: number = AppSpacing.SM;
  @Param surfaceController: TerminalSurfaceController | undefined = undefined;
  @Event onModesChange: (modes: TerminalModesState) => void = () => {};
  @Event onSubscriber: (id: string, cols: number, rows: number) => void = () => {};
  @Event onError: (message: string) => void = () => {};
  @Event onKeyboard: () => void = () => {};
  @Event onSelectionModeChange: (selecting: boolean) => void = () => {};
  @Event onCopyText: (text: string) => void = () => {};
  @Event onQuoteText: (formattedQuote: string) => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};
  @Event onStreamStateChange: (state: TerminalStreamState) => void = () => {};
  @Event onScrollStateChange: (atBottom: boolean, hasUnread: boolean) => void = () => {};
  @Event onScrollbarStateChange: (state: TerminalScrollbarState) => void = () => {};
  @Event onSearchStatusChange: (status: TerminalSearchStatus) => void = () => {};
  @Event onOpenFind: () => void = () => {};
  @Event onOpenSnapshot: () => void = () => {};
  @Event onLiveOutputTick: () => void = () => {};
  @Event onFallbackToArkWeb: (reason: string) => void = () => {};
  @Event onHardwareKey: (event: KeyEvent) => boolean = () => false;

  @Local private selectionActive: boolean = false;
  @Local private selState: TerminalSelectionState = EMPTY_SELECTION_STATE;
  @Local private touchMode: TerminalTouchMode = 'auto';
  @Local private showTouchModeChip: boolean = false;
  @Local private draggingHandle: string = '';
  @Local private loupeXvp: number = 0;
  @Local private loupeYvp: number = 0;
  @Local private loupeText: string = '';

  @Computed
  private get appForeground(): boolean {
    return getWindowMetrics().appForeground;
  }

  private readonly controller: TerminalController = new TerminalController();
  private readonly openGuard: SingleFlightGenerationGuard = new SingleFlightGenerationGuard();
  private lastModes: TerminalModesState = {
    bracketedPasteMode: false,
    altScreen: false,
    mouseTrackingMode: 'none',
    kittyKeyboardFlags: 0,
    applicationCursorKeysMode: false,
    modifyOtherKeys: 0
  };
  private lastScrollbarState: TerminalScrollbarState = EMPTY_SCROLLBAR_STATE;
  private writeCoalescer: TerminalWriteCoalescer | null = null;
  private surfaceId: string = '';
  private hostContext: common.UIAbilityContext | undefined = undefined;
  private unsubColorTheme: (() => void) | null = null;
  private alive: boolean = false;
  private attached: boolean = false;
  private streamLive: boolean = false;
  private fallbackEmitted: boolean = false;
  private colorThemeId: TerminalColorThemeId = DEFAULT_TERMINAL_COLOR_THEME_ID;
  private appliedThemeName: string = '';
  private lastCols: number = 80;
  private lastRows: number = 24;
  private surfaceWidthVp: number = 360;
  private surfaceHeightVp: number = 480;
  private lastSurfaceFrameW: number = 0;
  private lastSurfaceFrameH: number = 0;
  private lastSurfaceFrameX: number = -1;
  private lastSurfaceFrameY: number = -1;
  private openStreamTimer: number = -1;
  private selectedTextCache: string = '';
  private scrolledUp: boolean = false;
  private hasUnreadWhileScrolled: boolean = false;
  private touchDownX: number = 0;
  private touchDownY: number = 0;
  private touchDownAtMs: number = 0;
  private touchMoved: boolean = false;
  private dragStartHandleXvp: number = 0;
  private dragStartHandleYvp: number = 0;
  private densityCache: number = 1;

  aboutToAppear(): void {
    this.alive = true;
    this.densityCache = this.getDisplayDensity();
    ghosttySurfaceSeq += 1;
    this.surfaceId = sanitizeGhosttySurfaceId('ghostty', this.hostId, this.handle, ghosttySurfaceSeq);
    try {
      this.hostContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    } catch {
      this.hostContext = undefined;
    }
    this.writeCoalescer = new TerminalWriteCoalescer((data: string, ackId: number) => {
      if (!this.alive || !this.attached) {
        this.writeCoalescer?.ackParsed(ackId);
        return;
      }
      if (data.length > 0) {
        this.controller.feed(data);
        const modes = this.syncNativeModes();
        if (this.scrolledUp && !modes.altScreen) {
          if (!this.hasUnreadWhileScrolled) {
            this.hasUnreadWhileScrolled = true;
            this.onScrollStateChange(false, true);
          }
        }
        this.onLiveOutputTick();
      }
      if (ackId > 0) {
        this.writeCoalescer?.ackParsed(ackId);
      }
    });
    this.colorThemeId = terminalColorThemeStore.ensureLoaded(this.hostContext);
    this.unsubColorTheme = terminalColorThemeStore.subscribe((next: TerminalColorThemeId) => {
      this.colorThemeId = next;
      this.applyVisualConfig(false);
    });

    this.applyVisualConfig(false);
    // Keep native XComponent IME disabled; TerminalKeyDock's hidden TextArea is the single Live IME owner.
    this.controller.setImeEnabled(false);
    this.controller.setTouchMode(this.touchMode);
    this.controller.setReplayActive(true);

    this.controller.setInputListener((data: string) => {
      if (!this.alive || !this.stream || !this.handle || data.length === 0) {
        return;
      }
      this.writeCoalescer?.markInteractive();
      void this.stream.sendInput(this.handle, data, false);
    });

    // Event-driven native callbacks via TSFN (zero polling).
    this.controller.setLinkListener((url: string) => {
      if (this.alive && url.length > 0) {
        this.onOpenLink(url);
      }
    });

    this.controller.setClipboardWriteCallback((text: string) => {
      if (!this.alive || !text) {
        return;
      }
      pasteboard.getSystemPasteboard()
        .setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text))
        .then(() => {
          if (!this.alive) {
            return;
          }
          showToastMessage(t('terminal.clipboard.copiedFromTerminal'), 1800, this.getUIContext());
        })
        .catch(() => {});
    });

    this.controller.setScrollStateCallback((state: TerminalScrollbarState) => {
      if (!this.alive) {
        return;
      }
      const prevAtBottom = this.lastScrollbarState.atBottom;
      this.lastScrollbarState = state;
      this.onScrollbarStateChange(state);
      if (!state.atBottom && !this.lastModes.altScreen) {
        if (!this.scrolledUp || prevAtBottom) {
          this.scrolledUp = true;
          this.onScrollStateChange(false, this.hasUnreadWhileScrolled);
        }
      } else if (state.atBottom && (this.scrolledUp || !prevAtBottom || this.hasUnreadWhileScrolled)) {
        this.scrolledUp = false;
        this.hasUnreadWhileScrolled = false;
        this.onScrollStateChange(true, false);
      }
    });

    this.controller.setSelectionCallback((state: TerminalSelectionState) => {
      if (!this.alive) {
        return;
      }
      this.selState = state;
      if (state.active) {
        const text = this.controller.getSelectedText();
        this.selectedTextCache = text;
        if (this.draggingHandle.length > 0) {
          this.loupeText = buildLoupePreview(text, this.draggingHandle);
        }
        if (!this.selectionActive) {
          this.selectionActive = true;
          this.onSelectionModeChange(true);
        }
      } else {
        this.selectedTextCache = '';
        this.draggingHandle = '';
        this.loupeText = '';
        if (this.selectionActive) {
          this.selectionActive = false;
          this.onSelectionModeChange(false);
        }
      }
    });

    this.controller.setSizeListener((size: TerminalSize) => {
      if (!this.alive || size.cols <= 0 || size.rows <= 0) {
        return;
      }
      this.lastCols = size.cols;
      this.lastRows = size.rows;
      this.onSubscriber(this.surfaceId, size.cols, size.rows);
      if (this.stream && this.handle) {
        void this.stream.fit(this.handle, size.cols, size.rows);
      }
    });

    this.controller.setAttachmentListener((isAttached: boolean) => {
      this.attached = isAttached;
      if (!this.alive) {
        return;
      }
      if (!isAttached) {
        if (this.openStreamTimer >= 0) {
          clearTimeout(this.openStreamTimer);
          this.openStreamTimer = -1;
        }
        this.appliedThemeName = '';
        this.writeCoalescer?.clear();
        this.openGuard.invalidate();
        return;
      }
      const ready = this.controller.isRendererReady();
      const size = this.controller.getTerminalSize();
      if (!ready) {
        const errMsg = this.controller.getRendererError() || 'podpilot-ghostty-vt renderer unavailable';
        this.emitFallback(errMsg);
        return;
      }
      if (size.cols > 0 && size.rows > 0) {
        this.lastCols = size.cols;
        this.lastRows = size.rows;
        this.onSubscriber(this.surfaceId, size.cols, size.rows);
      }
      if (this.openStreamTimer >= 0) {
        clearTimeout(this.openStreamTimer);
      }
      // Yield back from XComponent.onLoad() before applying theme and opening stream.
      this.openStreamTimer = setTimeout(() => {
        this.openStreamTimer = -1;
        if (this.alive && this.attached) {
          this.applyVisualConfig(true);
          void this.openStream(false);
        }
      }, 0) as number;
    });

    this.surfaceController?.attach({
      scrollToBottom: () => {
        this.controller.scrollToBottom();
        this.scrolledUp = false;
        this.hasUnreadWhileScrolled = false;
        this.onScrollStateChange(true, false);
        this.syncScrollbarSnapshot();
      },
      scrollToTop: () => {
        this.controller.scrollToTop();
        this.syncScrollbarSnapshot();
      },
      scrollToRow: (row: number) => {
        this.controller.scrollToRow(row);
        this.syncScrollbarSnapshot();
      },
      scrollByPrompt: (delta: number) => {
        this.controller.scrollByPrompt(delta);
        this.syncScrollbarSnapshot();
      },
      getScrollbarState: () => this.controller.getScrollbarState(),
      selectAll: () => {
        if (!this.attached) {
          return;
        }
        this.controller.selectAll();
        this.refreshSelectionFromController();
      },
      selectLineAt: (col: number, row: number) => {
        const ok = this.controller.selectLineAt(col, row);
        this.refreshSelectionFromController();
        return ok;
      },
      selectOutputAt: (col: number, row: number) => {
        const ok = this.controller.selectOutputAt(col, row);
        this.refreshSelectionFromController();
        return ok;
      },
      cancelSelect: () => {
        this.clearSelectionUi();
      },
      getSelectedText: () => this.selectedTextCache || this.controller.getSelectedText(),
      getScreenContent: () => this.controller.getScreenContent(),
      copyLastOutput: () => this.controller.copyLastOutput(),
      exportFormattedText: (
        format: TerminalExportFormat,
        scope: TerminalExportScope,
        unwrap: boolean = true,
        trim: boolean = true
      ) => this.controller.exportFormattedText(format, scope, unwrap, trim),
      startSearch: (query: string = '') => {
        this.controller.startSearch(query);
        this.onSearchStatusChange(this.controller.getSearchStatus());
      },
      searchSelection: () => {
        this.controller.searchSelection();
        this.onSearchStatusChange(this.controller.getSearchStatus());
      },
      updateSearch: (query: string) => {
        this.controller.updateSearch(query);
        this.onSearchStatusChange(this.controller.getSearchStatus());
      },
      navigateSearch: (next: boolean) => {
        this.controller.navigateSearch(next);
        this.onSearchStatusChange(this.controller.getSearchStatus());
      },
      endSearch: () => {
        this.controller.endSearch();
        this.onSearchStatusChange(this.controller.getSearchStatus());
      },
      getSearchStatus: () => this.controller.getSearchStatus(),
      setTouchMode: (mode: TerminalTouchMode) => {
        this.touchMode = mode;
        this.controller.setTouchMode(mode);
      },
      compress: (full: boolean = false) => this.controller.compress(full),
      clearBuffer: () => this.controller.feed('\x1b[2J\x1b[3J\x1b[H'),
      resetZoom: () => this.applyVisualConfig(false),
      reloadSurface: () => {
        if (this.attached) {
          void this.openStream(false);
        }
      },
      setInteractionActive: (_active: boolean) => {},
      requestFocus: () => {
        try {
          this.getUIContext().getFocusController().requestFocus(this.surfaceId);
        } catch {
          // Ignore if focus controller is unavailable during teardown
        }
      }
    });
  }

  aboutToDisappear(): void {
    this.alive = false;
    if (this.openStreamTimer >= 0) {
      clearTimeout(this.openStreamTimer);
      this.openStreamTimer = -1;
    }
    this.writeCoalescer?.clear();
    this.writeCoalescer = null;
    this.openGuard.invalidate();
    if (this.unsubColorTheme) {
      this.unsubColorTheme();
      this.unsubColorTheme = null;
    }
    if (this.attached) {
      this.controller.compress(false);
    }
    this.controller.setInputListener(null);
    this.controller.setLinkListener(null);
    this.controller.setClipboardWriteCallback(null);
    this.controller.setScrollStateCallback(null);
    this.controller.setSelectionCallback(null);
    this.controller.setSizeListener(null);
    this.controller.setAttachmentListener(null);
    this.surfaceController?.detach();
    if (this.stream) {
      void this.stream.close().catch(() => {});
    }
  }

  @Monitor('fontSize')
  onFontSizePropChanged(): void {
    this.applyVisualConfig(false);
  }

  @Monitor('isDark', 'terminalTheme')
  onThemePropsChanged(): void {
    this.applyVisualConfig(false);
  }

  @Monitor('markdownComposerEnabled')
  onComposerModeChanged(): void {
    this.controller.setImeEnabled(false);
  }

  @Monitor('appForeground')
  onForegroundChanged(): void {
    if (!this.appForeground && this.attached) {
      this.controller.compress(false);
    }
  }

  private resetNativeModes(): TerminalModesState {
    const empty: TerminalModesState = {
      bracketedPasteMode: false,
      altScreen: false,
      mouseTrackingMode: 'none',
      kittyKeyboardFlags: 0,
      applicationCursorKeysMode: false,
      modifyOtherKeys: 0
    };
    this.lastModes = empty;
    this.showTouchModeChip = false;
    return empty;
  }

  private syncNativeModes(): TerminalModesState {
    const native: GhosttyNativeModesSnapshot = this.controller.getNativeModes();
    const prev = this.lastModes;
    if (
      native.bracketedPasteMode !== prev.bracketedPasteMode ||
      native.altScreen !== prev.altScreen ||
      native.mouseTrackingMode !== prev.mouseTrackingMode ||
      native.kittyKeyboardFlags !== prev.kittyKeyboardFlags ||
      native.applicationCursorKeysMode !== prev.applicationCursorKeysMode ||
      native.modifyOtherKeys !== prev.modifyOtherKeys
    ) {
      const next: TerminalModesState = {
        bracketedPasteMode: native.bracketedPasteMode,
        altScreen: native.altScreen,
        mouseTrackingMode: native.mouseTrackingMode,
        kittyKeyboardFlags: native.kittyKeyboardFlags,
        applicationCursorKeysMode: native.applicationCursorKeysMode,
        modifyOtherKeys: native.modifyOtherKeys
      };
      this.lastModes = next;
      this.showTouchModeChip = next.mouseTrackingMode !== 'none' || next.altScreen;
      this.onModesChange(next);
    }
    return this.lastModes;
  }

  private syncScrollbarSnapshot(): void {
    if (!this.attached) {
      return;
    }
    const st = this.controller.getScrollbarState();
    this.lastScrollbarState = st;
    this.onScrollbarStateChange(st);
  }

  private refreshSelectionFromController(): void {
    const st = this.controller.getSelectionState();
    this.selState = st;
    const text = st.active ? this.controller.getSelectedText() : '';
    this.selectedTextCache = text;
    if (st.active !== this.selectionActive) {
      this.selectionActive = st.active;
      this.onSelectionModeChange(st.active);
    }
  }

  private clearSelectionUi(): void {
    this.controller.clearSelection();
    this.selState = EMPTY_SELECTION_STATE;
    this.selectedTextCache = '';
    this.draggingHandle = '';
    this.loupeText = '';
    if (this.selectionActive) {
      this.selectionActive = false;
      this.onSelectionModeChange(false);
    }
  }

  private selectionAnchorCell(): number[] {
    const metrics = this.controller.getCellMetrics();
    const cw = Math.max(1, metrics.width);
    const ch = Math.max(1, metrics.height);
    const col = Math.max(0, Math.min(Math.max(0, this.lastCols - 1), Math.floor(this.selState.startX / cw)));
    const row = Math.max(0, Math.min(Math.max(0, this.lastRows - 1), Math.floor(this.selState.startY / ch)));
    return [col, row];
  }

  private getDisplayDensity(): number {
    try {
      const d = display.getDefaultDisplaySync().densityPixels;
      return d > 0 ? d : 1;
    } catch {
      return 1;
    }
  }

  private resolveBackdropHex(): string {
    if (this.colorThemeId === 'auto') {
      const hostBg = readThemeHex(this.terminalTheme, 'background');
      if (hostBg) {
        return hostBg;
      }
    }
    return resolveTerminalColorPalette(this.colorThemeId, this.isDark).palette.background;
  }

  private resolveForegroundHex(): string {
    if (this.colorThemeId === 'auto') {
      const hostFg = readThemeHex(this.terminalTheme, 'foreground');
      if (hostFg) {
        return hostFg;
      }
    }
    return resolveTerminalColorPalette(this.colorThemeId, this.isDark).palette.foreground;
  }

  private copySelectionPlain(): void {
    const text = this.selectedTextCache || this.controller.getSelectedText();
    if (!text) {
      this.clearSelectionUi();
      return;
    }
    pasteboard.getSystemPasteboard()
      .setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text))
      .then(() => {
        if (!this.alive) {
          return;
        }
        this.onCopyText(text);
        this.clearSelectionUi();
      })
      .catch((error: Error) => {
        if (this.alive) {
          this.onError(error.message);
        }
      });
  }

  private copySelectionHtml(): void {
    const plain = this.selectedTextCache || this.controller.getSelectedText();
    const html = this.controller.exportFormattedText('html', 'selection', true, true);
    if (!plain && !html) {
      this.clearSelectionUi();
      return;
    }
    const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, plain || html);
    if (html.length > 0) {
      try {
        data.addRecord(pasteboard.MIMETYPE_TEXT_HTML, html);
      } catch {
        // Fallback to plain record if HTML MIME rejected.
      }
    }
    pasteboard.getSystemPasteboard()
      .setData(data)
      .then(() => {
        if (!this.alive) {
          return;
        }
        showToastMessage(t('terminal.clipboard.copiedFromTerminal'), 1800, this.getUIContext());
        this.onCopyText(plain || html);
        this.clearSelectionUi();
      })
      .catch((error: Error) => {
        if (this.alive) {
          this.onError(error.message);
        }
      });
  }

  private applyVisualConfig(forceTheme: boolean): void {
    if (this.attached) {
      const themeName = resolveGhosttyThemeName(this.colorThemeId, this.isDark);
      if (forceTheme || themeName !== this.appliedThemeName) {
        this.controller.setTheme(themeName);
        this.appliedThemeName = themeName;
      }
    }
    const defaultBg = this.isDark ? 0xff1a1b26 : 0xfffafafa;
    const defaultFg = this.isDark ? 0xfff0f0f0 : 0xff171717;
    const bgArgb = parseHexColorToArgb(this.resolveBackdropHex(), defaultBg);
    const fgArgb = parseHexColorToArgb(this.resolveForegroundHex(), defaultFg);
    const safeFontSize = Math.max(8, Math.min(32, Math.round(this.fontSize)));
    this.controller.updateConfig({
      fontSize: safeFontSize,
      scrollbackLines: 10000,
      bgColor: bgArgb,
      fgColor: fgArgb,
      cursorBlink: false
    });
  }

  private emitFallback(reason: string): void {
    if (this.fallbackEmitted) {
      return;
    }
    this.fallbackEmitted = true;
    this.onFallbackToArkWeb(reason);
  }

  private async openStream(preserveScroll: boolean): Promise<void> {
    const driver = this.stream;
    if (!driver || !this.handle || !this.attached || !this.alive) {
      return;
    }
    this.streamLive = false;
    this.controller.setReplayActive(true);
    if (!preserveScroll) {
      this.writeCoalescer?.clear();
      this.scrolledUp = false;
      this.hasUnreadWhileScrolled = false;
      this.onModesChange(this.resetNativeModes());
      this.onScrollStateChange(true, false);
    }
    const gen = this.openGuard.next();
    const callbacks: TerminalStreamDriverCallbacks = {
      onSubscriber: (id: string, cols: number, rows: number) => {
        if (!this.openGuard.isCurrent(gen) || !this.alive) {
          return;
        }
        this.onSubscriber(id, cols, rows);
      },
      onFrame: (command: Record<string, Object>) => {
        if (!this.openGuard.isCurrent(gen) || !this.alive) {
          return;
        }
        const cmdType = command['type'];
        if (cmdType === 'init') {
          const initialData = typeof command['initialData'] === 'string' ? (command['initialData'] as string) : '';
          if (initialData.length > 0) {
            this.controller.setReplayActive(true);
            try {
              this.controller.feed(initialData);
              this.syncNativeModes();
              this.controller.resetScroll();
            } finally {
              this.controller.setReplayActive(!this.streamLive);
            }
          }
          this.syncScrollbarSnapshot();
          this.onLiveOutputTick();
        } else if (cmdType === 'clear') {
          this.writeCoalescer?.flushNow();
          this.controller.feed('\x1b[2J\x1b[3J\x1b[H');
        } else if (cmdType === 'reset') {
          this.writeCoalescer?.clear();
          this.onModesChange(this.resetNativeModes());
          this.scrolledUp = false;
          this.hasUnreadWhileScrolled = false;
          this.onScrollStateChange(true, false);
          this.controller.feed('\x1bc');
        }
      },
      onOutput: (chunk: string, onParsed?: () => void) => {
        if (!this.openGuard.isCurrent(gen) || !this.alive) {
          onParsed?.();
          return;
        }
        if (chunk.length > 0 && this.writeCoalescer) {
          this.writeCoalescer.write(chunk, onParsed);
          return;
        }
        onParsed?.();
      },
      onError: (message: string) => {
        if (!this.openGuard.isCurrent(gen) || !this.alive) {
          return;
        }
        this.onError(message);
      },
      onStateChange: (state: TerminalStreamState) => {
        if (!this.openGuard.isCurrent(gen) || !this.alive) {
          return;
        }
        if (state === 'live') {
          this.streamLive = true;
          this.controller.setReplayActive(false);
        } else {
          this.streamLive = false;
          this.controller.setReplayActive(true);
        }
        this.onStreamStateChange(state);
      },
      onRecoverRequested: (_reason: string) => {
        if (!this.openGuard.isCurrent(gen) || !this.alive) {
          return;
        }
        void this.openStream(true);
      }
    };

    try {
      await driver.open(
        this.handle,
        this.lastCols,
        this.lastRows,
        1,
        this.terminalTheme,
        undefined,
        preserveScroll,
        callbacks
      );
    } catch (err) {
      if (this.openGuard.isCurrent(gen) && this.alive) {
        const message = err instanceof Error ? err.message : String(err);
        this.onError(message);
      }
    }
  }

  private handleSurfaceTouch(event?: TouchEvent): void {
    if (!event || !event.touches || event.touches.length === 0) {
      return;
    }
    const touch = event.touches[0];
    if (event.type === TouchType.Down) {
      this.touchDownX = touch.x;
      this.touchDownY = touch.y;
      this.touchDownAtMs = Date.now();
      this.touchMoved = false;
      return;
    }
    if (event.type === TouchType.Move) {
      const dx = touch.x - this.touchDownX;
      const dy = touch.y - this.touchDownY;
      if (Math.abs(dx) > 10 || Math.abs(dy) > 10) {
        this.touchMoved = true;
      }
      // Scroll state updates arrive via TSFN setScrollStateCallback (zero per-move polling).
      return;
    }
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      const elapsed = Date.now() - this.touchDownAtMs;
      if (event.type === TouchType.Up && !this.touchMoved && elapsed < 320 && !this.selectionActive) {
        this.onKeyboard();
      }
    }
  }

  private updateDraggedHandle(handle: TerminalSelectionHandle, event: GestureEvent): void {
    const density = this.densityCache > 0 ? this.densityCache : 1;
    const metrics = this.controller.getCellMetrics();
    const cw = Math.max(1, metrics.width);
    const ch = Math.max(1, metrics.height);
    const nextXvp = clampVp(this.dragStartHandleXvp + event.offsetX, 0, Math.max(1, this.surfaceWidthVp));
    const nextYvp = clampVp(this.dragStartHandleYvp + event.offsetY, 0, Math.max(1, this.surfaceHeightVp));
    const col = Math.max(0, Math.min(Math.max(0, this.lastCols - 1), Math.floor((nextXvp * density) / cw)));
    const row = Math.max(0, Math.min(Math.max(0, this.lastRows - 1), Math.floor((nextYvp * density) / ch)));
    this.controller.adjustSelectionHandle(handle, col, row);
    this.loupeXvp = nextXvp;
    this.loupeYvp = Math.max(8, nextYvp - 56);
    this.loupeText = buildLoupePreview(this.selectedTextCache, handle);
  }

  private shouldRenderHandles(): boolean {
    if (!this.selectionActive || !this.selState.active || this.selState.rowHeight <= 0) {
      return false;
    }
    const maxYpx = this.surfaceHeightVp * Math.max(1, this.densityCache) + this.selState.rowHeight;
    return this.selState.startY >= -this.selState.rowHeight &&
      this.selState.endY >= -this.selState.rowHeight &&
      this.selState.startY <= maxYpx &&
      this.selState.endY <= maxYpx;
  }

  @Builder
  private selectionActionChip(label: string, accent: boolean, action: () => void) {
    Button(label, { type: ButtonType.Capsule })
      .height(28)
      .padding({ left: 10, right: 10 })
      .fontSize($r('app.float.orca_badge_size'))
      .fontWeight(FontWeight.Medium)
      .maxFontScale(AppTypography.MAX_CHROME_SCALE)
      .fontColor(accent ? appAccent.accent : $r('app.color.orca_foreground'))
      .backgroundColor(accent ? appAccent.tokenBg : $r('app.color.orca_composer_control'))
      .border({ width: 0.5, color: accent ? appAccent.accent : $r('app.color.orca_border') })
      .focusable(false)
      .stateEffect(false)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
      .flexShrink(0)
      .onClick(action)
  }

  @Builder
  private selectionHandle(handle: TerminalSelectionHandle) {
    Column() {
      if (handle === 'start') {
        Row()
          .width(12)
          .height(12)
          .borderRadius(6)
          .backgroundColor(appAccent.accent)
        Row()
          .width(2)
          .height(Math.max(10, Math.min(28, this.selState.rowHeight / Math.max(1, this.densityCache))))
          .backgroundColor(appAccent.accent)
      } else {
        Row()
          .width(2)
          .height(Math.max(10, Math.min(28, this.selState.rowHeight / Math.max(1, this.densityCache))))
          .backgroundColor(appAccent.accent)
        Row()
          .width(12)
          .height(12)
          .borderRadius(6)
          .backgroundColor(appAccent.accent)
      }
    }
    .width(28)
    .height(Math.max(24, Math.min(44, this.selState.rowHeight / Math.max(1, this.densityCache) + 14)))
    .alignItems(HorizontalAlign.Center)
    .justifyContent(handle === 'start' ? FlexAlign.End : FlexAlign.Start)
    .position({
      x: clampVp(
        (handle === 'start' ? this.selState.startX : this.selState.endX) / Math.max(1, this.densityCache) - 14,
        -6,
        Math.max(0, this.surfaceWidthVp - 22)
      ),
      y: clampVp(
        handle === 'start'
          ? (this.selState.startY / Math.max(1, this.densityCache) - 12)
          : (this.selState.endY / Math.max(1, this.densityCache) - Math.max(10, Math.min(28, this.selState.rowHeight / Math.max(1, this.densityCache)))),
        0,
        Math.max(0, this.surfaceHeightVp - 28)
      )
    })
    .zIndex(14)
    .gesture(
      PanGesture({ fingers: 1, distance: 1 })
        .onActionStart(() => {
          const density = Math.max(1, this.densityCache);
          this.draggingHandle = handle;
          this.dragStartHandleXvp = (handle === 'start' ? this.selState.startX : this.selState.endX) / density;
          this.dragStartHandleYvp = (handle === 'start' ? this.selState.startY : this.selState.endY) / density;
          this.loupeXvp = this.dragStartHandleXvp;
          this.loupeYvp = Math.max(8, this.dragStartHandleYvp - 56);
          this.loupeText = buildLoupePreview(this.selectedTextCache, handle);
          systemKits.haptics.impact('selection');
        })
        .onActionUpdate((event: GestureEvent) => {
          this.updateDraggedHandle(handle, event);
        })
        .onActionEnd(() => {
          this.draggingHandle = '';
          this.loupeText = '';
          this.refreshSelectionFromController();
        })
        .onActionCancel(() => {
          this.draggingHandle = '';
          this.loupeText = '';
        })
    )
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      XComponent({
        id: this.surfaceId,
        type: XComponentType.SURFACE,
        libraryname: 'podpilot_ghostty_vt'
      })
        .onLoad((nativeContext?: Object) => {
          if (!nativeContext || !this.hostContext) {
            this.emitFallback('Native context unavailable');
            return;
          }
          try {
            this.densityCache = this.getDisplayDensity();
            this.controller.bindNative(nativeContext, this.hostContext, this.densityCache);
          } catch (err) {
            const msg = err instanceof Error ? err.message : String(err);
            this.emitFallback(msg || 'podpilot-ghostty-vt bindNative failed');
          }
        })
        .onDestroy(() => {
          this.controller.unbindNative();
        })
        .onAreaChange((_oldValue: Area, newValue: Area) => {
          const density = this.getDisplayDensity();
          this.densityCache = density;
          const gx = Number(newValue.globalPosition?.x ?? 0);
          const gy = Number(newValue.globalPosition?.y ?? 0);
          const w = Number(newValue.width ?? 0);
          const h = Number(newValue.height ?? 0);
          if (w > 0) {
            this.surfaceWidthVp = w;
          }
          if (h > 0) {
            this.surfaceHeightVp = h;
          }
          if (Number.isFinite(gx) && Number.isFinite(gy) && Number.isFinite(w) && Number.isFinite(h)) {
            const px = Math.round(gx * density);
            const py = Math.round(gy * density);
            const pw = Math.round(w * density);
            const ph = Math.round(h * density);
            if (
              pw > 0 &&
              ph > 0 &&
              (Math.abs(pw - this.lastSurfaceFrameW) >= 2 ||
                Math.abs(ph - this.lastSurfaceFrameH) >= 2 ||
                Math.abs(px - this.lastSurfaceFrameX) >= 2 ||
                Math.abs(py - this.lastSurfaceFrameY) >= 2)
            ) {
              this.lastSurfaceFrameX = px;
              this.lastSurfaceFrameY = py;
              this.lastSurfaceFrameW = pw;
              this.lastSurfaceFrameH = ph;
              this.controller.setSurfaceFrame(px, py, pw, ph);
            }
          }
        })
        .onTouch((event?: TouchEvent) => {
          this.handleSurfaceTouch(event);
        })
        .onKeyPreIme((event: KeyEvent): boolean => this.onHardwareKey(event))
        .focusable(true)
        .focusOnTouch(!this.markdownComposerEnabled)
        .width('100%')
        .height('100%')
        .backgroundColor(this.resolveBackdropHex())

      // Draggable selection teardrop handles + floating magnifying loupe
      if (this.shouldRenderHandles()) {
        this.selectionHandle('start')
        this.selectionHandle('end')
      }

      if (this.draggingHandle.length > 0 && this.loupeText.length > 0) {
        Text(this.loupeText)
          .fontFamily(AppTypography.MONO_FAMILY)
          .fontSize(12)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: Math.min(220, Math.max(120, this.surfaceWidthVp - 32)) })
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(AppRadius.PILL)
          .backgroundColor($r('app.color.orca_composer_surface'))
          .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
          .border({ width: 1, color: appAccent.accent })
          .shadow(AppShadow.FLOATING)
          .position({
            x: clampVp(this.loupeXvp - 72, 8, Math.max(8, this.surfaceWidthVp - 160)),
            y: clampVp(this.loupeYvp, 8, Math.max(8, this.surfaceHeightVp - 40))
          })
          .zIndex(16)
      }

      // Mouse-tracking / alt-screen touch mode toggle chip: [Scroll / Select]
      if (this.showTouchModeChip) {
        Row({ space: 2 }) {
          Button(t('terminal.touchMode.scroll'), { type: ButtonType.Capsule })
            .height(24)
            .padding({ left: 8, right: 8 })
            .fontSize($r('app.float.orca_badge_size'))
            .fontWeight(FontWeight.Medium)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .backgroundColor(this.touchMode === 'auto' ? appAccent.primaryBg : Color.Transparent)
            .fontColor(this.touchMode === 'auto' ? $r('app.color.orca_button_primary_fg') : $r('app.color.orca_muted'))
            .focusable(false)
            .stateEffect(false)
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.touchMode = 'auto';
              this.controller.setTouchMode('auto');
            })
          Button(t('terminal.touchMode.select'), { type: ButtonType.Capsule })
            .height(24)
            .padding({ left: 8, right: 8 })
            .fontSize($r('app.float.orca_badge_size'))
            .fontWeight(FontWeight.Medium)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .backgroundColor(this.touchMode === 'select' ? appAccent.primaryBg : Color.Transparent)
            .fontColor(this.touchMode === 'select' ? $r('app.color.orca_button_primary_fg') : $r('app.color.orca_muted'))
            .focusable(false)
            .stateEffect(false)
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.touchMode = 'select';
              this.controller.setTouchMode('select');
            })
        }
        .padding(2)
        .borderRadius(AppRadius.PILL)
        .backgroundColor($r('app.color.orca_composer_surface'))
        .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
        .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
        .shadow(AppShadow.FLOATING)
        .position({
          left: AppSpacing.SM,
          top: this.overlayTopInsetVp + (this.selectionActive ? 46 : 0)
        })
        .zIndex(12)
      }

      // Expanded horizontal scrollable glass selection action capsule
      if (this.selectionActive) {
        Scroll() {
          Row({ space: AppSpacing.XS }) {
            this.selectionActionChip(t('terminal.selection.copy'), true, () => {
              this.copySelectionPlain();
            })
            this.selectionActionChip(t('terminal.selection.copyHtml'), false, () => {
              this.copySelectionHtml();
            })
            this.selectionActionChip(t('terminal.selection.line'), false, () => {
              const cell = this.selectionAnchorCell();
              this.controller.selectLineAt(cell[0], cell[1]);
              this.refreshSelectionFromController();
            })
            this.selectionActionChip(t('terminal.selection.output'), false, () => {
              const cell = this.selectionAnchorCell();
              const ok = this.controller.selectOutputAt(cell[0], cell[1]);
              if (ok) {
                this.refreshSelectionFromController();
              } else {
                const lastOut = this.controller.copyLastOutput();
                if (lastOut.length > 0) {
                  this.onQuoteText(formatQuoteForComposer(lastOut, 'code'));
                }
              }
            })
            this.selectionActionChip(t('terminal.selection.selectAll'), false, () => {
              this.controller.selectAll();
              this.refreshSelectionFromController();
            })
            this.selectionActionChip(t('terminal.selection.search'), false, () => {
              this.controller.searchSelection();
              this.onSearchStatusChange(this.controller.getSearchStatus());
              this.onOpenFind();
            })
            this.selectionActionChip(t('terminal.selection.quote'), false, () => {
              const text = this.selectedTextCache || this.controller.getSelectedText();
              if (text.length > 0) {
                this.onQuoteText(formatQuoteForComposer(text));
              }
              this.clearSelectionUi();
            })
            this.selectionActionChip(t('terminal.snapshot.title'), false, () => {
              this.onOpenSnapshot();
            })
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor([$r('app.color.orca_muted')])
            }
            .width(28)
            .height(28)
            .padding(0)
            .backgroundColor(Color.Transparent)
            .focusable(false)
            .stateEffect(false)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .flexShrink(0)
            .onClick(() => {
              this.clearSelectionUi();
            })
          }
          .padding({ left: AppSpacing.XS, right: AppSpacing.XS })
          .alignItems(VerticalAlign.Center)
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .fadingEdge(true)
        .edgeEffect(EdgeEffect.Spring)
        .constraintSize({ maxWidth: Math.max(200, this.surfaceWidthVp - AppSpacing.MD * 2) })
        .height(38)
        .margin({ top: this.overlayTopInsetVp })
        .borderRadius(AppRadius.PILL)
        .backgroundColor($r('app.color.orca_composer_surface'))
        .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
        .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
        .shadow(AppShadow.FLOATING)
        .zIndex(15)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.resolveBackdropHex())
  }
}
