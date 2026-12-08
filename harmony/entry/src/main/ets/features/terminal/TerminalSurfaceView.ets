import { webview } from '@kit.ArkWeb';
import { pasteboard } from '@kit.BasicServicesKit';
import { SessionCommandService } from '../../application/session-command-service';
import { TerminalStreamState } from '../../application/terminal-session-service';
import {
  TerminalModesState,
  TerminalSurfaceOrchestrator,
  TerminalSurfacePropsSnapshot
} from '../../application/terminal-surface-controller';
import { DirectTransport } from '../../transport/direct-transport';
import {
  TerminalDocumentBridge,
  TerminalSurfaceController
} from './terminal-bridge';

export { TerminalModesState };

@Component
export struct TerminalSurfaceView {
  client?: DirectTransport = undefined;
  hostId: string = '';
  handle: string = '';
  @Prop @Watch('onFontPropsChanged') fontSize: number = 13;
  @Prop @Watch('onFontPropsChanged') fontFamily: string = 'system';
  @Prop @Watch('onFontPropsChanged') lineHeight: number = 1.0;
  @Prop @Watch('onFontPropsChanged') fontWeight: number = 400;
  @Prop @Watch('onThemePropsChanged') isDark: boolean = true;
  @Prop @Watch('onThemePropsChanged') terminalTheme: Record<string, Object> | undefined = undefined;
  @Prop @Watch('onKeyboardVisibleChanged') keyboardVisible: boolean = false;
  @StorageProp('appForeground') @Watch('onForegroundChanged') appForeground: boolean = true;
  commands?: SessionCommandService = undefined;
  surfaceController?: TerminalSurfaceController;
  onMode: (mode: string) => void = () => {};
  onModesChange: (modes: TerminalModesState) => void = () => {};
  onFontSizeChange: (fontSize: number) => void = () => {};
  onSubscriber: (id: string, cols: number, rows: number) => void = () => {};
  onError: (message: string) => void = () => {};
  onKeyboard: () => void = () => {};
  onSelectionModeChange: (selecting: boolean) => void = () => {};
  onCopyText: (text: string) => void = () => {};
  onOpenLink: (url: string) => void = () => {};
  onStreamStateChange: (state: TerminalStreamState) => void = () => {};
  onRenderRecover: (attempt: number) => void = () => {};

  private controller: webview.WebviewController = new webview.WebviewController();
  private bridge: TerminalDocumentBridge = new TerminalDocumentBridge();
  private alive: boolean = false;
  private orchestrator: TerminalSurfaceOrchestrator = new TerminalSurfaceOrchestrator(
    (): TerminalSurfacePropsSnapshot => ({
      client: this.client,
      commands: this.commands,
      hostId: this.hostId,
      handle: this.handle,
      fontSize: this.fontSize,
      fontFamily: this.fontFamily,
      lineHeight: this.lineHeight,
      fontWeight: this.fontWeight,
      isDark: this.isDark,
      terminalTheme: this.terminalTheme,
      keyboardVisible: this.keyboardVisible,
      appForeground: this.appForeground
    }),
    {
      runJavaScript: async (script: string): Promise<void> => {
        await this.controller.runJavaScript(script);
      },
      reloadUrl: (): void => {
        this.controller.loadUrl($rawfile('terminal.html'));
      },
      copyToClipboard: (text: string, cancelSelection: boolean, onCopied: () => void): void => {
        this.copyToClipboard(text, cancelSelection, onCopied);
      },
      onMode: (mode: string): void => this.onMode(mode),
      onModesChange: (modes: TerminalModesState): void => this.onModesChange(modes),
      onFontSizeChange: (fontSize: number): void => this.onFontSizeChange(fontSize),
      onSubscriber: (id: string, cols: number, rows: number): void => this.onSubscriber(id, cols, rows),
      onError: (message: string): void => this.onError(message),
      onKeyboard: (): void => this.onKeyboard(),
      onSelectionModeChange: (selecting: boolean): void => this.onSelectionModeChange(selecting),
      onOpenLink: (url: string): void => this.onOpenLink(url),
      onStreamStateChange: (state: TerminalStreamState): void => this.onStreamStateChange(state),
      onRenderRecover: (attempt: number): void => this.onRenderRecover(attempt)
    }
  );

  aboutToAppear(): void {
    this.alive = true;
    this.bridge.receive = (message: string) => this.orchestrator.receive(message);
    this.orchestrator.mount();
    this.surfaceController?.attach({
      scrollToBottom: () => this.orchestrator.scrollToBottom(),
      selectAll: () => this.orchestrator.selectAll(),
      cancelSelect: () => this.orchestrator.cancelSelect(),
      clearBuffer: () => this.orchestrator.clearBuffer(),
      resetZoom: () => this.orchestrator.resetZoom(),
      reloadSurface: () => this.orchestrator.reloadSurface(),
      setInteractionActive: (active: boolean) => this.orchestrator.setInteractionActive(active)
    });
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.bridge.receive = () => {};
    this.surfaceController?.detach();
    this.orchestrator.unmount();
  }

  onFontPropsChanged(): void {
    this.orchestrator.onFontPropsChanged();
  }

  onThemePropsChanged(): void {
    this.orchestrator.onThemePropsChanged();
  }

  onKeyboardVisibleChanged(): void {
    this.orchestrator.onKeyboardVisibleChanged();
  }

  onForegroundChanged(): void {
    this.orchestrator.onForegroundChanged();
  }

  private copyToClipboard(text: string, cancelSelection: boolean, onCopied: () => void): void {
    pasteboard.getSystemPasteboard()
      .setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text))
      .then(() => {
        if (!this.alive) {
          return;
        }
        this.onCopyText(text);
        if (cancelSelection) {
          onCopied();
        }
      })
      .catch((error: Error) => {
        if (this.alive) {
          this.onError(error.message);
        }
      });
  }

  build() {
    Web({ src: $rawfile('terminal.html'), controller: this.controller })
      .metaViewport(true)
      .javaScriptAccess(true)
      .blockNetwork(true)
      .domStorageAccess(false)
      .backgroundColor(this.isDark ? $r('app.color.orca_terminal') : $r('app.color.orca_panel'))
      .javaScriptProxy({
        object: this.bridge,
        name: 'ReactNativeWebView',
        methodList: ['postMessage'],
        controller: this.controller
      })
      .onLoadIntercept((event) => {
        const address = event?.data.getRequestUrl() ?? '';
        return !address.startsWith('resource://rawfile/terminal.html');
      })
      .onRenderExited(() => {
        this.orchestrator.recoverWebView(true);
      })
      .onErrorReceive(() => {
        this.orchestrator.recoverWebView(true);
      })
      .onRenderProcessNotResponding(() => {
        this.orchestrator.recoverWebView(true);
      })
      .width('100%')
      .height('100%')
  }
}
