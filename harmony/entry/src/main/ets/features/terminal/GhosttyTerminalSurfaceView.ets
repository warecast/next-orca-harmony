import { common } from '@kit.AbilityKit';
import { display } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { TerminalController, TerminalSize } from 'libghostty-ohos';
import { terminalColorThemeStore } from '../../application/terminal-color-theme-store';
import { TerminalOutputModeTracker } from '../../application/terminal-output-mode-tracker';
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
import { AppRadius, AppShadow, AppSpacing, AppTypography } from '../../ui/AppTheme';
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

/**
 * Privacy-compliant XComponent wrapper driving libghostty-ohos TerminalController directly.
 * Deliberately bypasses upstream TerminalSurface.ets, which calls pasteboard.getDataSync()
 * without PasteButton authorization. Clipboard pastes go through TerminalKeyDock PasteButton.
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
  @Param surfaceController: TerminalSurfaceController | undefined = undefined;
  @Event onModesChange: (modes: TerminalModesState) => void = () => {};
  @Event onSubscriber: (id: string, cols: number, rows: number) => void = () => {};
  @Event onError: (message: string) => void = () => {};
  @Event onKeyboard: () => void = () => {};
  @Event onSelectionModeChange: (selecting: boolean) => void = () => {};
  @Event onCopyText: (text: string) => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};
  @Event onStreamStateChange: (state: TerminalStreamState) => void = () => {};
  @Event onScrollStateChange: (atBottom: boolean, hasUnread: boolean) => void = () => {};
  @Event onFallbackToArkWeb: (reason: string) => void = () => {};
  @Event onHardwareKey: (event: KeyEvent) => boolean = () => false;

  @Local private selectionActive: boolean = false;

  private readonly controller: TerminalController = new TerminalController();
  private readonly openGuard: SingleFlightGenerationGuard = new SingleFlightGenerationGuard();
  private readonly modeTracker: TerminalOutputModeTracker = new TerminalOutputModeTracker();
  private writeCoalescer: TerminalWriteCoalescer | null = null;
  private surfaceId: string = '';
  private hostContext: common.UIAbilityContext | undefined = undefined;
  private unsubColorTheme: (() => void) | null = null;
  private alive: boolean = false;
  private attached: boolean = false;
  private fallbackEmitted: boolean = false;
  private colorThemeId: TerminalColorThemeId = DEFAULT_TERMINAL_COLOR_THEME_ID;
  private appliedThemeName: string = '';
  private lastCols: number = 80;
  private lastRows: number = 24;
  private lastSurfaceFrameW: number = 0;
  private lastSurfaceFrameH: number = 0;
  private lastSurfaceFrameX: number = -1;
  private lastSurfaceFrameY: number = -1;
  private openStreamTimer: number = -1;
  private selectionCheckTimer: number = -1;
  private postFlingScrollTimer: number = -1;
  private selectedTextCache: string = '';
  private scrolledUp: boolean = false;
  private hasUnreadWhileScrolled: boolean = false;
  private touchDownX: number = 0;
  private touchDownY: number = 0;
  private touchDownAtMs: number = 0;
  private touchMoved: boolean = false;

  aboutToAppear(): void {
    this.alive = true;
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
        if (this.modeTracker.feed(data)) {
          this.onModesChange(this.modeTracker.getSnapshot());
        }
        this.controller.feed(data);
        const atBottom = this.controller.isViewportAtBottom();
        if (!atBottom && !this.modeTracker.getSnapshot().altScreen) {
          this.scrolledUp = true;
          if (!this.hasUnreadWhileScrolled) {
            this.hasUnreadWhileScrolled = true;
            this.onScrollStateChange(false, true);
          }
        } else if (atBottom && this.scrolledUp) {
          this.scrolledUp = false;
          this.hasUnreadWhileScrolled = false;
          this.onScrollStateChange(true, false);
        }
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

    this.controller.setInputListener((data: string) => {
      if (!this.alive || !this.stream || !this.handle || data.length === 0) {
        return;
      }
      this.writeCoalescer?.markInteractive();
      void this.stream.sendInput(this.handle, data, false);
    });

    // Route B provides event-driven native setLinkCallback (zero 16ms polling).
    this.controller.setLinkListener((url: string) => {
      if (this.alive && url.length > 0) {
        this.onOpenLink(url);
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
        const errMsg = this.controller.getRendererError() || 'libghostty-ohos renderer unavailable';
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
        this.controller.resetScroll();
        this.scrolledUp = false;
        this.hasUnreadWhileScrolled = false;
        this.onScrollStateChange(true, false);
      },
      selectAll: () => {
        if (!this.attached) {
          return;
        }
        this.controller.startSelection(0, 0);
        this.controller.updateSelection(Math.max(0, this.lastRows - 1), Math.max(0, this.lastCols - 1));
        const text = this.controller.getSelectedText() || this.controller.getScreenContent().trimEnd();
        this.setSelectionState(text);
      },
      cancelSelect: () => {
        this.controller.clearSelection();
        this.setSelectionState('');
      },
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
    if (this.selectionCheckTimer >= 0) {
      clearTimeout(this.selectionCheckTimer);
      this.selectionCheckTimer = -1;
    }
    if (this.postFlingScrollTimer >= 0) {
      clearTimeout(this.postFlingScrollTimer);
      this.postFlingScrollTimer = -1;
    }
    this.writeCoalescer?.clear();
    this.writeCoalescer = null;
    this.openGuard.invalidate();
    if (this.unsubColorTheme) {
      this.unsubColorTheme();
      this.unsubColorTheme = null;
    }
    this.controller.setInputListener(null);
    this.controller.setLinkListener(null);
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

  private getDisplayDensity(): number {
    try {
      return display.getDefaultDisplaySync().densityPixels;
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

  private setSelectionState(text: string): void {
    this.selectedTextCache = text;
    const nextActive = text.length > 0;
    if (nextActive !== this.selectionActive) {
      this.selectionActive = nextActive;
      this.onSelectionModeChange(nextActive);
    }
  }

  private scheduleSelectionCheck(): void {
    if (this.selectionCheckTimer >= 0) {
      clearTimeout(this.selectionCheckTimer);
    }
    this.selectionCheckTimer = setTimeout(() => {
      this.selectionCheckTimer = -1;
      if (!this.alive || !this.attached) {
        return;
      }
      this.setSelectionState(this.controller.getSelectedText());
    }, 60) as number;
  }

  private copySelection(): void {
    const text = this.selectedTextCache || this.controller.getSelectedText();
    if (!text) {
      this.setSelectionState('');
      return;
    }
    pasteboard.getSystemPasteboard()
      .setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text))
      .then(() => {
        if (!this.alive) {
          return;
        }
        this.onCopyText(text);
        this.controller.clearSelection();
        this.setSelectionState('');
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
      cursorBlink: false,
      nativeImeEnabled: false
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
    if (!preserveScroll) {
      this.writeCoalescer?.clear();
      this.scrolledUp = false;
      this.hasUnreadWhileScrolled = false;
      this.onModesChange(this.modeTracker.reset());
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
            if (this.modeTracker.feed(initialData)) {
              this.onModesChange(this.modeTracker.getSnapshot());
            }
            this.controller.feed(initialData);
            this.controller.resetScroll();
          }
        } else if (cmdType === 'clear') {
          this.writeCoalescer?.flushNow();
          this.controller.feed('\x1b[2J\x1b[3J\x1b[H');
        } else if (cmdType === 'reset') {
          this.writeCoalescer?.clear();
          this.onModesChange(this.modeTracker.reset());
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
      if (this.postFlingScrollTimer >= 0) {
        clearTimeout(this.postFlingScrollTimer);
        this.postFlingScrollTimer = -1;
      }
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
      const atBottom = this.controller.isViewportAtBottom();
      if (!atBottom && !this.modeTracker.getSnapshot().altScreen) {
        if (!this.scrolledUp) {
          this.scrolledUp = true;
          this.onScrollStateChange(false, this.hasUnreadWhileScrolled);
        }
      } else if (atBottom && this.scrolledUp) {
        this.scrolledUp = false;
        this.hasUnreadWhileScrolled = false;
        this.onScrollStateChange(true, false);
      }
      return;
    }
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      const elapsed = Date.now() - this.touchDownAtMs;
      if (event.type === TouchType.Up && !this.touchMoved && elapsed < 320 && !this.selectionActive) {
        this.onKeyboard();
      }
      const atBottom = this.controller.isViewportAtBottom();
      if (atBottom !== !this.scrolledUp) {
        this.scrolledUp = !atBottom;
        if (atBottom) {
          this.hasUnreadWhileScrolled = false;
        }
        this.onScrollStateChange(atBottom, this.hasUnreadWhileScrolled);
      }
      this.scheduleSelectionCheck();
      if (this.touchMoved) {
        if (this.postFlingScrollTimer >= 0) {
          clearTimeout(this.postFlingScrollTimer);
        }
        this.postFlingScrollTimer = setTimeout(() => {
          this.postFlingScrollTimer = -1;
          if (!this.alive || !this.attached) {
            return;
          }
          const finalAtBottom = this.controller.isViewportAtBottom();
          if (finalAtBottom !== !this.scrolledUp) {
            this.scrolledUp = !finalAtBottom;
            if (finalAtBottom) {
              this.hasUnreadWhileScrolled = false;
            }
            this.onScrollStateChange(finalAtBottom, this.hasUnreadWhileScrolled);
          }
        }, 450) as number;
      }
    }
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      XComponent({
        id: this.surfaceId,
        type: XComponentType.SURFACE,
        libraryname: 'libghostty_ohos'
      })
        .onLoad((nativeContext?: Object) => {
          if (!nativeContext || !this.hostContext) {
            this.emitFallback('Native context unavailable');
            return;
          }
          this.controller.bindNative(nativeContext, this.hostContext, this.getDisplayDensity());
        })
        .onDestroy(() => {
          this.controller.unbindNative();
        })
        .onAreaChange((_oldValue: Area, newValue: Area) => {
          const density = this.getDisplayDensity();
          const gx = Number(newValue.globalPosition?.x ?? 0);
          const gy = Number(newValue.globalPosition?.y ?? 0);
          const w = Number(newValue.width ?? 0);
          const h = Number(newValue.height ?? 0);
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
        .focusOnTouch(true)
        .width('100%')
        .height('100%')
        .backgroundColor(this.resolveBackdropHex())

      if (this.selectionActive) {
        Row({ space: AppSpacing.XS }) {
          Button(t('common.copy'), { type: ButtonType.Capsule })
            .height(30)
            .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .fontColor($r('app.color.orca_foreground'))
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_border') })
            .stateEffect(false)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              this.copySelection();
            })

          Button(t('common.cancel'), { type: ButtonType.Capsule })
            .height(30)
            .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .fontColor($r('app.color.orca_muted'))
            .backgroundColor(Color.Transparent)
            .stateEffect(false)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              this.controller.clearSelection();
              this.setSelectionState('');
            })
        }
        .padding({ left: AppSpacing.XS, right: AppSpacing.XS, top: AppSpacing.XS, bottom: AppSpacing.XS })
        .margin({ top: AppSpacing.SM })
        .borderRadius(AppRadius.PILL)
        .backgroundColor($r('app.color.orca_composer_surface'))
        .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
        .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
        .shadow(AppShadow.FLOATING)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.resolveBackdropHex())
  }
}
