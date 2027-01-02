import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import {
  CellMetrics,
  cloneTerminalConfig,
  CursorPosition,
  DEFAULT_TERMINAL_CONFIG,
  DEFAULT_THEME_NAME,
  GhosttyNativeModesSnapshot,
  TerminalAttachmentListener,
  TerminalClipboardWriteListener,
  TerminalConfig,
  TerminalConfigPatch,
  TerminalContextMenuListener,
  TerminalExportFormat,
  TerminalExportScope,
  TerminalInputListener,
  TerminalLinkListener,
  TerminalScrollbarState,
  TerminalScrollStateListener,
  TerminalSearchStatus,
  TerminalSelectionHandle,
  TerminalSelectionListener,
  TerminalSelectionState,
  TerminalSize,
  TerminalTitleListener,
  TerminalTouchMode
} from './TerminalTypes';

interface PodPilotGhosttyNativeBridge {
  writeInput: (data: string) => void;
  feedOutput: (data: string) => void;
  setInputCallback: (callback: ((data: string) => void) | null) => void;
  setLinkCallback: (callback: ((url: string) => void) | null) => void;
  setTitleCallback: (callback: ((title: string) => void) | null) => void;
  setClipboardWriteCallback: (callback: ((text: string) => void) | null) => void;
  setScrollStateCallback: (callback: ((state: TerminalScrollbarState) => void) | null) => void;
  setSelectionCallback: (callback: ((state: TerminalSelectionState) => void) | null) => void;
  setReplayActive: (active: boolean) => void;
  setTouchMode: (mode: TerminalTouchMode) => void;
  setImeEnabled: (enabled: boolean) => void;
  resizeTerminal: (cols: number, rows: number) => void;
  getScreenContent: () => string;
  exportFormattedText: (
    format: TerminalExportFormat,
    scope: TerminalExportScope,
    unwrap: boolean,
    trim: boolean
  ) => string;
  copyLastOutput: () => string;
  getTitle: () => string;
  getHyperlinkAt: (row: number, col: number) => string;
  getCursorPosition: () => CursorPosition;
  getTerminalSize: () => TerminalSize;
  getCellMetrics: () => CellMetrics;
  getNativeModes: () => GhosttyNativeModesSnapshot;
  setFilesDir: (filesDir: string) => void;
  setResourceManager: (resourceManager: Object) => void;
  setWindowInfo: (windowId: number, left: number, top: number) => void;
  setSurfaceOrigin: (left: number, top: number) => void;
  setSurfaceFrame: (left: number, top: number, width: number, height: number) => void;
  scrollView: (delta: number) => void;
  scrollToTop: () => void;
  scrollToBottom: () => void;
  resetScroll: () => void;
  scrollToRow: (row: number) => void;
  scrollByPrompt: (delta: number) => void;
  getScrollbarState: () => TerminalScrollbarState;
  getPromptOffsets: () => number[];
  getScrollbackSize: () => number;
  isViewportAtBottom: () => boolean;
  startSelection: (row: number, col: number) => void;
  updateSelection: (row: number, col: number) => void;
  selectAll: () => void;
  selectWordAt: (col: number, row: number) => boolean;
  selectLineAt: (col: number, row: number) => boolean;
  selectOutputAt: (col: number, row: number) => boolean;
  adjustSelectionHandle: (handle: TerminalSelectionHandle, col: number, row: number) => void;
  clearSelection: () => void;
  getSelectedText: () => string;
  getSelectionState: () => TerminalSelectionState;
  startSearch: (query: string) => void;
  searchSelection: () => void;
  updateSearch: (query: string) => void;
  navigateSearch: (next: boolean) => void;
  endSearch: () => void;
  getSearchStatus: () => TerminalSearchStatus;
  compress: (full: boolean) => number;
  setConfig: (config: TerminalConfig) => void;
  setDensity: (density: number) => void;
  loadTheme: (themeName: string) => boolean;
  getThemeList: () => string[];
  isRendererReady: () => boolean;
  getRendererError: () => string;
}

type TerminalConfigListener = (config: TerminalConfig, themeName: string) => void;
type TerminalSizeListener = (size: TerminalSize) => void;

const DEFAULT_MODES: GhosttyNativeModesSnapshot = {
  bracketedPasteMode: false,
  altScreen: false,
  mouseTrackingMode: 'none',
  kittyKeyboardFlags: 0,
  applicationCursorKeysMode: false,
  modifyOtherKeys: 0,
  focusEvents: false
};

/**
 * First-party Route C TerminalController targeting official libghostty-vt (vt-1.1.0).
 * Drop-in API parity with Route B TerminalController; zero setInterval polling and zero
 * silent pasteboard reads.
 */
export class TerminalController {
  private native: PodPilotGhosttyNativeBridge | null = null;
  private config: TerminalConfig = cloneTerminalConfig(DEFAULT_TERMINAL_CONFIG);
  private themeName: string = DEFAULT_THEME_NAME;
  private configListener: TerminalConfigListener | null = null;
  private inputListener: TerminalInputListener | null = null;
  private linkListener: TerminalLinkListener | null = null;
  private titleListener: TerminalTitleListener | null = null;
  private clipboardWriteListener: TerminalClipboardWriteListener | null = null;
  private scrollStateListener: TerminalScrollStateListener | null = null;
  private selectionListener: TerminalSelectionListener | null = null;
  private replayActive: boolean = false;
  private touchMode: TerminalTouchMode = 'auto';
  private imeEnabled: boolean = false;
  private contextMenuListener: TerminalContextMenuListener | null = null;
  private attachmentListener: TerminalAttachmentListener | null = null;
  private sizeListener: TerminalSizeListener | null = null;
  private trackedWindow: window.Window | null = null;
  private windowRectListener: ((options: window.RectChangeOptions) => void) | null = null;
  private lastReportedSize: TerminalSize = { cols: 0, rows: 0 };

  bindNative(native: Object, context: common.UIAbilityContext, density: number): void {
    this.native = native as PodPilotGhosttyNativeBridge;
    this.native.setDensity(density);
    this.native.setFilesDir(context.filesDir);
    this.native.setResourceManager(context.resourceManager);
    this.native.setInputCallback(this.inputListener);
    this.native.setLinkCallback(this.linkListener);
    this.native.setTitleCallback(this.titleListener);
    this.native.setClipboardWriteCallback(this.clipboardWriteListener);
    this.native.setScrollStateCallback(this.scrollStateListener);
    this.native.setSelectionCallback(this.selectionListener);
    this.native.setReplayActive(this.replayActive);
    this.native.setTouchMode(this.touchMode);
    this.native.setImeEnabled(this.imeEnabled);
    this.applyTheme();
    this.applyConfig();
    this.bindWindowMetadata(context);
    this.notifyAttachmentChanged(true);
  }

  unbindNative(): void {
    if (this.native) {
      this.native.setImeEnabled(false);
      this.native.setInputCallback(null);
      this.native.setLinkCallback(null);
      this.native.setTitleCallback(null);
      this.native.setClipboardWriteCallback(null);
      this.native.setScrollStateCallback(null);
      this.native.setSelectionCallback(null);
    }
    this.unbindWindowMetadata();
    this.native = null;
    this.notifyAttachmentChanged(false);
  }

  isAttached(): boolean {
    return this.native !== null;
  }

  setConfig(config: TerminalConfig): void {
    this.config = cloneTerminalConfig(config);
    this.applyConfig();
    this.notifyConfigChanged();
  }

  updateConfig(patch: TerminalConfigPatch): void {
    const nextConfig = cloneTerminalConfig(this.config);
    if (patch.fontSize !== undefined) {
      nextConfig.fontSize = patch.fontSize;
    }
    if (patch.scrollbackLines !== undefined) {
      nextConfig.scrollbackLines = patch.scrollbackLines;
    }
    if (patch.bgColor !== undefined) {
      nextConfig.bgColor = patch.bgColor;
    }
    if (patch.fgColor !== undefined) {
      nextConfig.fgColor = patch.fgColor;
    }
    if (patch.cursorStyle !== undefined) {
      nextConfig.cursorStyle = patch.cursorStyle;
    }
    if (patch.cursorBlink !== undefined) {
      nextConfig.cursorBlink = patch.cursorBlink;
    }
    this.setConfig(nextConfig);
  }

  getConfig(): TerminalConfig {
    return cloneTerminalConfig(this.config);
  }

  setTheme(themeName: string): boolean {
    this.themeName = themeName;
    const loaded = this.applyTheme();
    this.notifyConfigChanged();
    return loaded;
  }

  getThemeName(): string {
    return this.themeName;
  }

  getThemeList(): string[] {
    return this.native ? this.native.getThemeList() : [];
  }

  setConfigListener(listener: TerminalConfigListener | null): void {
    this.configListener = listener;
    this.notifyConfigChanged();
  }

  setInputListener(listener: TerminalInputListener | null): void {
    this.inputListener = listener;
    if (this.native) {
      this.native.setInputCallback(this.inputListener);
    }
  }

  setLinkListener(listener: TerminalLinkListener | null): void {
    this.linkListener = listener;
    if (this.native) {
      this.native.setLinkCallback(this.linkListener);
    }
  }

  setTitleListener(listener: TerminalTitleListener | null): void {
    this.titleListener = listener;
    if (this.native) {
      this.native.setTitleCallback(this.titleListener);
    }
  }

  setClipboardWriteCallback(listener: TerminalClipboardWriteListener | null): void {
    this.clipboardWriteListener = listener;
    if (this.native) {
      this.native.setClipboardWriteCallback(this.clipboardWriteListener);
    }
  }

  setScrollStateCallback(listener: TerminalScrollStateListener | null): void {
    this.scrollStateListener = listener;
    if (this.native) {
      this.native.setScrollStateCallback(this.scrollStateListener);
    }
  }

  setSelectionCallback(listener: TerminalSelectionListener | null): void {
    this.selectionListener = listener;
    if (this.native) {
      this.native.setSelectionCallback(this.selectionListener);
    }
  }

  setReplayActive(active: boolean): void {
    this.replayActive = active;
    if (this.native) {
      this.native.setReplayActive(active);
    }
  }

  setTouchMode(mode: TerminalTouchMode): void {
    this.touchMode = mode;
    if (this.native) {
      this.native.setTouchMode(mode);
    }
  }

  setImeEnabled(enabled: boolean): void {
    this.imeEnabled = enabled;
    if (this.native) {
      this.native.setImeEnabled(enabled);
    }
  }

  getTitle(): string {
    return this.native ? this.native.getTitle() : '';
  }

  getHyperlinkAt(row: number, col: number): string {
    return this.native ? this.native.getHyperlinkAt(row, col) : '';
  }

  setContextMenuListener(listener: TerminalContextMenuListener | null): void {
    this.contextMenuListener = listener;
  }

  setAttachmentListener(listener: TerminalAttachmentListener | null): void {
    this.attachmentListener = listener;
    this.notifyAttachmentChanged(this.isAttached());
  }

  setSizeListener(listener: TerminalSizeListener | null): void {
    this.sizeListener = listener;
    if (listener) {
      this.notifySizeChanged();
    }
  }

  write(data: string): void {
    if (!this.native || data.length === 0) {
      return;
    }
    this.native.writeInput(data);
  }

  feed(data: string): void {
    if (!this.native || data.length === 0) {
      return;
    }
    this.native.feedOutput(data);
  }

  resize(cols: number, rows: number): void {
    if (!this.native) {
      return;
    }
    this.native.resizeTerminal(cols, rows);
  }

  setSurfaceOrigin(left: number, top: number): void {
    if (!this.native) {
      return;
    }
    this.native.setSurfaceOrigin(left, top);
  }

  setSurfaceFrame(left: number, top: number, width: number, height: number): void {
    if (!this.native) {
      return;
    }
    this.native.setSurfaceFrame(left, top, width, height);
    this.notifySizeChanged();
  }

  scrollView(delta: number): void {
    if (!this.native) {
      return;
    }
    this.native.scrollView(delta);
  }

  scrollToTop(): void {
    if (!this.native) {
      return;
    }
    this.native.scrollToTop();
  }

  scrollToBottom(): void {
    if (!this.native) {
      return;
    }
    this.native.scrollToBottom();
  }

  resetScroll(): void {
    if (!this.native) {
      return;
    }
    this.native.resetScroll();
  }

  scrollToRow(row: number): void {
    if (!this.native) {
      return;
    }
    this.native.scrollToRow(row);
  }

  scrollByPrompt(delta: number): void {
    if (!this.native) {
      return;
    }
    this.native.scrollByPrompt(delta);
  }

  getScrollbarState(): TerminalScrollbarState {
    if (!this.native) {
      return {
        total: 0,
        offset: 0,
        len: 0,
        atBottom: true,
        promptRows: []
      };
    }
    return this.native.getScrollbarState();
  }

  getPromptOffsets(): number[] {
    return this.native ? this.native.getPromptOffsets() : [];
  }

  getScrollbackSize(): number {
    return this.native ? this.native.getScrollbackSize() : 0;
  }

  isViewportAtBottom(): boolean {
    return this.native ? this.native.isViewportAtBottom() : true;
  }

  getNativeModes(): GhosttyNativeModesSnapshot {
    if (!this.native) {
      return {
        bracketedPasteMode: DEFAULT_MODES.bracketedPasteMode,
        altScreen: DEFAULT_MODES.altScreen,
        mouseTrackingMode: DEFAULT_MODES.mouseTrackingMode,
        kittyKeyboardFlags: DEFAULT_MODES.kittyKeyboardFlags,
        applicationCursorKeysMode: DEFAULT_MODES.applicationCursorKeysMode,
        modifyOtherKeys: DEFAULT_MODES.modifyOtherKeys,
        focusEvents: DEFAULT_MODES.focusEvents
      };
    }
    return this.native.getNativeModes();
  }

  getScreenContent(): string {
    return this.native ? this.native.getScreenContent() : '';
  }

  exportFormattedText(
    format: TerminalExportFormat,
    scope: TerminalExportScope,
    unwrap: boolean = true,
    trim: boolean = true
  ): string {
    return this.native ? this.native.exportFormattedText(format, scope, unwrap, trim) : '';
  }

  copyLastOutput(): string {
    return this.native ? this.native.copyLastOutput() : '';
  }

  getCursorPosition(): CursorPosition {
    return this.native ? this.native.getCursorPosition() : { row: 0, col: 0 };
  }

  getTerminalSize(): TerminalSize {
    return this.native ? this.native.getTerminalSize() : { cols: 0, rows: 0 };
  }

  getCellMetrics(): CellMetrics {
    if (!this.native) {
      return {
        width: Math.max(1, this.config.fontSize * 0.6),
        height: Math.max(1, this.config.fontSize * 1.2)
      };
    }
    return this.native.getCellMetrics();
  }

  startSelection(row: number, col: number): void {
    if (this.native) {
      this.native.startSelection(row, col);
    }
  }

  updateSelection(row: number, col: number): void {
    if (this.native) {
      this.native.updateSelection(row, col);
    }
  }

  selectAll(): void {
    if (this.native) {
      this.native.selectAll();
    }
  }

  selectWordAt(col: number, row: number): boolean {
    return this.native ? this.native.selectWordAt(col, row) : false;
  }

  selectLineAt(col: number, row: number): boolean {
    return this.native ? this.native.selectLineAt(col, row) : false;
  }

  selectOutputAt(col: number, row: number): boolean {
    return this.native ? this.native.selectOutputAt(col, row) : false;
  }

  adjustSelectionHandle(handle: TerminalSelectionHandle, col: number, row: number): void {
    if (this.native) {
      this.native.adjustSelectionHandle(handle, col, row);
    }
  }

  clearSelection(): void {
    if (this.native) {
      this.native.clearSelection();
    }
  }

  getSelectedText(): string {
    return this.native ? this.native.getSelectedText() : '';
  }

  getSelectionState(): TerminalSelectionState {
    if (!this.native) {
      return {
        active: false,
        textLength: 0,
        startX: 0,
        startY: 0,
        endX: 0,
        endY: 0,
        rowHeight: Math.max(1, this.config.fontSize * 1.2)
      };
    }
    return this.native.getSelectionState();
  }

  startSearch(query: string = ''): void {
    if (this.native) {
      this.native.startSearch(query);
    }
  }

  searchSelection(): void {
    if (this.native) {
      this.native.searchSelection();
    }
  }

  updateSearch(query: string): void {
    if (this.native) {
      this.native.updateSearch(query);
    }
  }

  navigateSearch(next: boolean): void {
    if (this.native) {
      this.native.navigateSearch(next);
    }
  }

  endSearch(): void {
    if (this.native) {
      this.native.endSearch();
    }
  }

  getSearchStatus(): TerminalSearchStatus {
    if (!this.native) {
      return { active: false, total: 0, selected: -1, query: '' };
    }
    return this.native.getSearchStatus();
  }

  compress(full: boolean = false): number {
    return this.native ? this.native.compress(full) : 0;
  }

  isRendererReady(): boolean {
    return this.native ? this.native.isRendererReady() : false;
  }

  getRendererError(): string {
    return this.native ? this.native.getRendererError() : '';
  }

  private applyConfig(): void {
    if (this.native) {
      this.native.setConfig(this.config);
    }
  }

  private applyTheme(): boolean {
    return this.native ? this.native.loadTheme(this.themeName) : false;
  }

  private notifyConfigChanged(): void {
    if (this.configListener) {
      this.configListener(this.getConfig(), this.themeName);
    }
  }

  private notifyAttachmentChanged(attached: boolean): void {
    if (this.attachmentListener) {
      this.attachmentListener(attached);
    }
  }

  private notifySizeChanged(): void {
    if (!this.native || !this.sizeListener) {
      return;
    }
    const size = this.native.getTerminalSize();
    if (size.cols <= 0 || size.rows <= 0) {
      return;
    }
    if (size.cols === this.lastReportedSize.cols && size.rows === this.lastReportedSize.rows) {
      return;
    }
    this.lastReportedSize = { cols: size.cols, rows: size.rows };
    this.sizeListener(this.lastReportedSize);
  }

  private bindWindowMetadata(context: common.UIAbilityContext): void {
    this.unbindWindowMetadata();
    const boundNative = this.native;
    if (!boundNative) {
      return;
    }
    void window.getLastWindow(context).then((appWindow: window.Window) => {
      if (this.native !== boundNative) {
        return;
      }
      this.trackedWindow = appWindow;
      this.syncWindowMetadata(appWindow);
      this.windowRectListener = (_options: window.RectChangeOptions) => {
        this.syncWindowMetadata(appWindow);
      };
      try {
        appWindow.on('windowRectChange', this.windowRectListener);
      } catch {
        // Ignore windowRectChange registration failure on unsupported window types.
      }
    }).catch(() => {});
  }

  private unbindWindowMetadata(): void {
    if (!this.trackedWindow) {
      this.windowRectListener = null;
      return;
    }
    if (this.windowRectListener) {
      try {
        this.trackedWindow.off('windowRectChange', this.windowRectListener);
      } catch {
        // Ignore unsubscribe error on teardown.
      }
    }
    this.trackedWindow = null;
    this.windowRectListener = null;
  }

  private syncWindowMetadata(appWindow: window.Window): void {
    if (!this.native) {
      return;
    }
    try {
      const props = appWindow.getWindowProperties();
      try {
        const globalRect = appWindow.getGlobalRect();
        this.native.setWindowInfo(props.id, globalRect.left, globalRect.top);
      } catch {
        this.native.setWindowInfo(props.id, props.windowRect.left, props.windowRect.top);
      }
    } catch {
      // Ignore transient window geometry errors.
    }
  }
}
