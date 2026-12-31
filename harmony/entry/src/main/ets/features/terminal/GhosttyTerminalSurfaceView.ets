import { common } from '@kit.AbilityKit';
import {
  TerminalController,
  TerminalSize,
  TerminalSurface
} from 'libghostty-ohos';
import { terminalColorThemeStore } from '../../application/terminal-color-theme-store';
import {
  parseHexColorToArgb,
  sanitizeGhosttySurfaceId
} from '../../application/terminal-renderer-engine';
import {
  TerminalStreamDriver,
  TerminalStreamDriverCallbacks,
  TerminalStreamState
} from '../../application/terminal-stream-driver';
import { SingleFlightGenerationGuard } from '../../backends/core/single-flight-guard';
import { TerminalSurfaceController } from './terminal-bridge';
import {
  DEFAULT_TERMINAL_COLOR_THEME_ID,
  resolveTerminalColorPalette,
  TerminalColorThemeId
} from './terminal-color-themes';

let ghosttySurfaceSeq = 0;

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

@ComponentV2
export struct GhosttyTerminalSurfaceView {
  @Param stream: TerminalStreamDriver | undefined = undefined;
  @Param hostId: string = '';
  @Param handle: string = '';
  @Param fontSize: number = 13;
  @Param isDark: boolean = true;
  @Param terminalTheme: Record<string, Object> | undefined = undefined;
  @Param surfaceController: TerminalSurfaceController | undefined = undefined;
  @Event onSubscriber: (id: string, cols: number, rows: number) => void = () => {};
  @Event onError: (message: string) => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};
  @Event onStreamStateChange: (state: TerminalStreamState) => void = () => {};
  @Event onFallbackToArkWeb: (reason: string) => void = () => {};

  private readonly controller: TerminalController = new TerminalController();
  private readonly openGuard: SingleFlightGenerationGuard = new SingleFlightGenerationGuard();
  private surfaceId: string = '';
  private hostContext: common.UIAbilityContext | undefined = undefined;
  private unsubColorTheme: (() => void) | null = null;
  private alive: boolean = false;
  private attached: boolean = false;
  private fallbackEmitted: boolean = false;
  private colorThemeId: TerminalColorThemeId = DEFAULT_TERMINAL_COLOR_THEME_ID;
  private lastCols: number = 80;
  private lastRows: number = 24;

  aboutToAppear(): void {
    this.alive = true;
    ghosttySurfaceSeq += 1;
    this.surfaceId = sanitizeGhosttySurfaceId('ghostty', this.hostId, this.handle, ghosttySurfaceSeq);
    try {
      this.hostContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    } catch {
      this.hostContext = undefined;
    }
    this.colorThemeId = terminalColorThemeStore.ensureLoaded(this.hostContext);
    this.unsubColorTheme = terminalColorThemeStore.subscribe((next: TerminalColorThemeId) => {
      this.colorThemeId = next;
      this.applyVisualConfig();
    });

    this.applyVisualConfig();

    this.controller.setInputListener((data: string) => {
      if (!this.alive || !this.stream || !this.handle || data.length === 0) {
        return;
      }
      void this.stream.sendInput(this.handle, data, false);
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
        this.openGuard.invalidate();
        return;
      }
      if (!this.controller.isRendererReady()) {
        const errMsg = this.controller.getRendererError() || 'libghostty-ohos renderer unavailable';
        this.emitFallback(errMsg);
        return;
      }
      this.applyVisualConfig();
      const size = this.controller.getTerminalSize();
      if (size.cols > 0 && size.rows > 0) {
        this.lastCols = size.cols;
        this.lastRows = size.rows;
        this.onSubscriber(this.surfaceId, size.cols, size.rows);
      }
      void this.openStream(false);
    });

    this.surfaceController?.attach({
      scrollToBottom: () => this.controller.resetScroll(),
      selectAll: () => {},
      cancelSelect: () => this.controller.clearSelection(),
      clearBuffer: () => this.controller.feed('\x1b[2J\x1b[3J\x1b[H'),
      resetZoom: () => this.applyVisualConfig(),
      reloadSurface: () => {
        if (this.attached) {
          void this.openStream(false);
        }
      },
      setInteractionActive: (_active: boolean) => {}
    });
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.openGuard.invalidate();
    if (this.unsubColorTheme) {
      this.unsubColorTheme();
      this.unsubColorTheme = null;
    }
    this.controller.setInputListener(null);
    this.controller.setSizeListener(null);
    this.controller.setAttachmentListener(null);
    this.surfaceController?.detach();
    if (this.stream) {
      void this.stream.close().catch(() => {});
    }
  }

  @Monitor('fontSize')
  onFontSizePropChanged(): void {
    this.applyVisualConfig();
  }

  @Monitor('isDark', 'terminalTheme')
  onThemePropsChanged(): void {
    this.applyVisualConfig();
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

  private applyVisualConfig(): void {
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
      cursorBlink: true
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
        if (cmdType === 'clear') {
          this.controller.feed('\x1b[2J\x1b[3J\x1b[H');
        } else if (cmdType === 'reset') {
          this.controller.feed('\x1bc');
        }
      },
      onOutput: (chunk: string, onParsed?: () => void) => {
        if (!this.openGuard.isCurrent(gen) || !this.alive) {
          onParsed?.();
          return;
        }
        if (chunk.length > 0) {
          this.controller.feed(chunk);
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

  build() {
    Stack() {
      TerminalSurface({
        controller: this.controller,
        surfaceId: this.surfaceId,
        surfaceColor: this.resolveBackdropHex(),
        onLinkActivated: (url: string) => {
          this.onOpenLink(url);
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.resolveBackdropHex())
  }
}
