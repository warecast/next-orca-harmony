import { webview } from '@kit.ArkWeb';
import { I18nParams, t } from '../../i18n/harmony-i18n';
import { systemKits } from '../../platform/system-kits-facade';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { OrcaIconButton, OrcaStatusPill } from '../../ui/OrcaPrimitives';
import {
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTypography,
  safeBottomInset
} from '../../ui/OrcaTheme';
import {
  CODE_HIGHLIGHT_MAX_BYTES,
  formatByteSize,
  inferCodeLanguage
} from './preview-types';

class CodeViewerBridge {
  receive: (message: string) => void = () => {};

  postMessage(message: string): void {
    this.receive(message);
  }
}

@ComponentV2
export struct CodeTextViewer {
  @Param content: string = '';
  @Param filePath: string = '';
  @Param isDark: boolean = false;
  @Param isLargePaged: boolean = false;
  @Param pageOffset: number = 0;
  @Param pageBytesRead: number = 0;
  @Param totalBytes: number = 0;
  @Param hasPrevPage: boolean = false;
  @Param hasNextPage: boolean = false;
  @Param pagingLoading: boolean = false;
  @Event onLoadPrevPage: () => void = () => {};
  @Event onLoadNextPage: () => void = () => {};
  @Event onJumpToStart: () => void = () => {};
  @Event onJumpToTail: () => void = () => {};

  private readonly webController: webview.WebviewController = new webview.WebviewController();
  private readonly bridge: CodeViewerBridge = new CodeViewerBridge();
  private webReady: boolean = false;
  private live: boolean = false;

  @Local private useFallbackNative: boolean = false;
  @Local private searchOpen: boolean = false;
  @Local private searchQuery: string = '';
  @Local private searchTotal: number = 0;
  @Local private searchActiveIndex: number = -1;

  aboutToAppear(): void {
    this.live = true;
    this.bridge.receive = (raw: string) => this.handleBridgeMessage(raw);
  }

  aboutToDisappear(): void {
    this.live = false;
    this.webReady = false;
    this.bridge.receive = () => {};
  }

  @Monitor('content', 'filePath', 'isDark')
  private onContentChanged(): void {
    if (this.webReady && this.shouldUseHighlightedWeb()) {
      this.pushCodePayload();
    }
  }

  private shouldUseHighlightedWeb(): boolean {
    if (this.useFallbackNative || this.isLargePaged) {
      return false;
    }
    return this.content.length > 0 && this.content.length <= CODE_HIGHLIGHT_MAX_BYTES;
  }

  private handleBridgeMessage(raw: string): void {
    if (!this.live) {
      return;
    }
    try {
      const parsed = JSON.parse(raw) as Record<string, Object>;
      const evType = parsed['type'];
      if (evType === 'ready') {
        this.webReady = true;
        this.pushCodePayload();
      } else if (evType === 'search') {
        this.searchTotal = typeof parsed['total'] === 'number' ? (parsed['total'] as number) : 0;
        this.searchActiveIndex = typeof parsed['activeIndex'] === 'number' ? (parsed['activeIndex'] as number) : -1;
      }
    } catch {
      // Ignore malformed bridge messages
    }
  }

  private pushCodePayload(): void {
    if (!this.webReady) {
      return;
    }
    const payload: Record<string, Object> = {
      'content': this.content,
      'language': inferCodeLanguage(this.filePath),
      'theme': this.isDark ? 'dark' : 'light'
    };
    this.webController
      .runJavaScript(`window.__orcaRenderCode && window.__orcaRenderCode(${JSON.stringify(payload)});void 0`)
      .catch(() => {});
  }

  private runSearch(query: string): void {
    this.searchQuery = query;
    if (!this.webReady) {
      return;
    }
    this.webController
      .runJavaScript(`window.__orcaSearchCode && window.__orcaSearchCode(${JSON.stringify(query)});void 0`)
      .catch(() => {});
  }

  private stepSearch(delta: number): void {
    if (!this.webReady || this.searchTotal <= 0) {
      return;
    }
    systemKits.haptics.impact('selection');
    this.webController
      .runJavaScript(`window.__orcaStepSearch && window.__orcaStepSearch(${delta});void 0`)
      .catch(() => {});
  }

  private pageRangeText(): string {
    const endByte = Math.min(this.totalBytes, this.pageOffset + this.pageBytesRead);
    const params: I18nParams = {};
    params['start'] = formatByteSize(this.pageOffset);
    params['end'] = formatByteSize(endByte);
    params['total'] = formatByteSize(this.totalBytes);
    return t('files.harmony.largeTextRange', params);
  }

  @Builder
  private codeSearchBar() {
    Row({ space: OrcaSpacing.XS }) {
      TextInput({
        text: this.searchQuery,
        placeholder: t('files.harmony.searchInFilePlaceholder')
      })
        .layoutWeight(1)
        .height(34)
        .fontSize($r('app.float.orca_meta_size'))
        .backgroundColor($r('app.color.orca_composer_control'))
        .borderRadius(OrcaRadius.CONTROL)
        .onChange((val: string) => {
          this.runSearch(val);
        })

      if (this.searchQuery.trim().length > 0) {
        Text(this.searchTotal > 0 ? `${this.searchActiveIndex + 1}/${this.searchTotal}` : '0/0')
          .fontSize($r('app.float.orca_badge_size'))
          .fontFamily(OrcaTypography.MONO_FAMILY)
          .fontColor($r('app.color.orca_text_tertiary'))
      }

      OrcaIconButton({
        symbol: $r('sys.symbol.chevron_up'),
        iconSize: OrcaIconSize.SM,
        buttonSize: 32,
        isEnabled: this.searchTotal > 0,
        a11yLabel: t('files.harmony.searchPrevMatch'),
        onTap: () => this.stepSearch(-1)
      })

      OrcaIconButton({
        symbol: $r('sys.symbol.chevron_down'),
        iconSize: OrcaIconSize.SM,
        buttonSize: 32,
        isEnabled: this.searchTotal > 0,
        a11yLabel: t('files.harmony.searchNextMatch'),
        onTap: () => this.stepSearch(1)
      })
    }
    .width('100%')
    .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private largeTextPagerBar() {
    Column({ space: OrcaSpacing.XS }) {
      Row({ space: OrcaSpacing.SM }) {
        Text(this.pageRangeText())
          .fontSize($r('app.float.orca_badge_size'))
          .fontFamily(OrcaTypography.MONO_FAMILY)
          .fontColor($r('app.color.orca_text_tertiary'))
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.pagingLoading) {
          LoadingProgress()
            .width(16)
            .height(16)
            .color($r('app.color.orca_blue'))
        }
      }
      .width('100%')

      Scroll() {
        Row({ space: OrcaSpacing.XS }) {
          Button(t('files.harmony.jumpStart'), { type: ButtonType.Capsule })
            .height(28)
            .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
            .fontSize($r('app.float.orca_badge_size'))
            .fontColor($r('app.color.orca_foreground'))
            .backgroundColor($r('app.color.orca_composer_control'))
            .enabled(this.hasPrevPage && !this.pagingLoading)
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.onJumpToStart();
            })

          Button(t('files.harmony.prevChunk'), { type: ButtonType.Capsule })
            .height(28)
            .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
            .fontSize($r('app.float.orca_badge_size'))
            .fontColor($r('app.color.orca_foreground'))
            .backgroundColor($r('app.color.orca_composer_control'))
            .enabled(this.hasPrevPage && !this.pagingLoading)
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.onLoadPrevPage();
            })

          Button(t('files.harmony.nextChunk'), { type: ButtonType.Capsule })
            .height(28)
            .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
            .fontSize($r('app.float.orca_badge_size'))
            .fontColor($r('app.color.orca_foreground'))
            .backgroundColor($r('app.color.orca_composer_control'))
            .enabled(this.hasNextPage && !this.pagingLoading)
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.onLoadNextPage();
            })

          Button(t('files.harmony.jumpTailLogs'), { type: ButtonType.Capsule })
            .height(28)
            .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
            .fontSize($r('app.float.orca_badge_size'))
            .fontColor($r('app.color.orca_blue'))
            .backgroundColor($r('app.color.orca_accent'))
            .enabled(this.hasNextPage && !this.pagingLoading)
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.onJumpToTail();
            })
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
    }
    .width('100%')
    .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
  }

  build() {
    Column({ space: OrcaSpacing.XS }) {
      if (this.shouldUseHighlightedWeb()) {
        Row({ space: OrcaSpacing.SM }) {
          OrcaStatusPill({
            label: inferCodeLanguage(this.filePath).toUpperCase(),
            tone: 'muted'
          })
          Blank()
          Button({ type: ButtonType.Capsule }) {
            Row({ space: OrcaSpacing.XS }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(OrcaIconSize.SM)
                .fontColor([this.searchOpen ? $r('app.color.orca_blue') : $r('app.color.orca_muted')])
              Text(t('files.harmony.searchInFile'))
                .fontSize($r('app.float.orca_badge_size'))
                .fontColor(this.searchOpen ? $r('app.color.orca_blue') : $r('app.color.orca_muted'))
            }
          }
          .height(28)
          .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
          .backgroundColor(this.searchOpen ? $r('app.color.orca_accent') : $r('app.color.orca_composer_control'))
          .onClick(() => {
            systemKits.haptics.impact('selection');
            this.searchOpen = !this.searchOpen;
            if (!this.searchOpen && this.searchQuery) {
              this.runSearch('');
            }
          })
        }
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

        if (this.searchOpen) {
          this.codeSearchBar()
        }

        Column() {
          Web({ src: $rawfile('code-viewer.html'), controller: this.webController })
            .javaScriptAccess(true)
            .domStorageAccess(false)
            .fileAccess(false)
            .geolocationAccess(false)
            .blockNetwork(true)
            .zoomAccess(true)
            .allowWindowOpenMethod(false)
            .javaScriptProxy({
              object: this.bridge,
              name: 'OrcaCodeBridge',
              methodList: ['postMessage'],
              controller: this.webController
            })
            .onLoadIntercept((event) => {
              const url = event?.data.getRequestUrl() ?? '';
              return !url.startsWith('resource://rawfile/code-viewer.html');
            })
            .onRenderExited(() => {
              this.useFallbackNative = true;
            })
            .width('100%')
            .height('100%')
        }
        .width('100%')
        .layoutWeight(1)
        .clip(true)
        .margin({
          left: OrcaSpacing.LG,
          right: OrcaSpacing.LG,
          bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, OrcaSpacing.LG)
        })
        .backgroundColor($r('app.color.orca_chat_panel'))
        .borderRadius(OrcaRadius.SURFACE)
        .border({ width: 0.5, color: $r('app.color.orca_border') })
      } else {
        if (this.isLargePaged) {
          this.largeTextPagerBar()
        }

        Scroll() {
          Text(this.content || t('files.harmony.emptyOrBinary'))
            .fontSize($r('app.float.orca_codedense_size'))
            .lineHeight($r('app.float.orca_codedense_line'))
            .fontFamily(OrcaTypography.MONO_FAMILY)
            .fontColor($r('app.color.orca_foreground'))
            .width('100%')
            .copyOption(CopyOptions.LocalDevice)
        }
        .align(Alignment.TopStart)
        .layoutWeight(1)
        .width('100%')
        .padding(OrcaSpacing.MD)
        .margin({
          left: OrcaSpacing.LG,
          right: OrcaSpacing.LG,
          bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, OrcaSpacing.LG)
        })
        .backgroundColor($r('app.color.orca_chat_panel'))
        .borderRadius(OrcaRadius.SURFACE)
        .border({ width: 0.5, color: $r('app.color.orca_border') })
      }
    }
    .width('100%')
    .layoutWeight(1)
  }
}
