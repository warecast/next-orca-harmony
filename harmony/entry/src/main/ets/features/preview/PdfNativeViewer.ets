import { pdfService, PdfView, pdfViewManager } from '@kit.PDFKit';
import { t } from '../../i18n/harmony-i18n';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { OrcaPrimaryButton, OrcaSecondaryButton } from '../../ui/OrcaPrimitives';
import {
  OrcaRadius,
  OrcaSpacing,
  safeBottomInset
} from '../../ui/OrcaTheme';

@ComponentV2
export struct PdfNativeViewer {
  @Param localPath: string = '';
  @Param fileName: string = '';
  @Event onOpenSystemPreview: () => void = () => {};
  @Event onSaveFile: () => void = () => {};
  @Event onShareFile: () => void = () => {};

  private readonly controller: pdfViewManager.PdfController = new pdfViewManager.PdfController();
  private loadSeq: number = 0;
  private hasLoadedDocument: boolean = false;
  private listenersRegistered: boolean = false;

  @Local private loading: boolean = false;
  @Local private loadError: string = '';
  @Local private passwordProtected: boolean = false;
  @Local private currentPage: number = 1;
  @Local private pageCount: number = 0;
  @Local private doublePageMode: boolean = false;
  @Local private horizontalTurn: boolean = false;

  aboutToAppear(): void {
    this.registerListenersOnce();
    if (this.localPath) {
      void this.loadPdf(this.localPath);
    }
  }

  aboutToDisappear(): void {
    this.loadSeq += 1;
    this.releaseCurrentDocument();
  }

  @Monitor('localPath')
  private onLocalPathChanged(): void {
    if (this.localPath) {
      void this.loadPdf(this.localPath);
    } else {
      this.releaseCurrentDocument();
    }
  }

  private registerListenersOnce(): void {
    if (this.listenersRegistered) {
      return;
    }
    this.listenersRegistered = true;
    try {
      this.controller.registerPageCountChangedListener((count: number) => {
        if (count > 0) {
          this.pageCount = count;
        }
      });
      this.controller.registerPageChangedListener((pageIndex: number) => {
        if (pageIndex >= 0) {
          this.currentPage = pageIndex + 1;
        }
      });
    } catch {
      // Best-effort listener registration
    }
  }

  private releaseCurrentDocument(): void {
    if (!this.hasLoadedDocument) {
      return;
    }
    this.hasLoadedDocument = false;
    try {
      this.controller.releaseDocument();
    } catch {
      // Ignore release failure during teardown
    }
  }

  private async loadPdf(path: string): Promise<void> {
    const seq = ++this.loadSeq;
    this.releaseCurrentDocument();
    this.loading = true;
    this.loadError = '';
    this.passwordProtected = false;
    this.currentPage = 1;
    this.pageCount = 0;

    try {
      const result: pdfService.ParseResult = await this.controller.loadDocument(path, '', 0);
      if (seq !== this.loadSeq) {
        try {
          this.controller.releaseDocument();
        } catch {
          // Ignore stale load cleanup
        }
        return;
      }
      if (result === pdfService.ParseResult.PARSE_SUCCESS) {
        this.hasLoadedDocument = true;
        try {
          this.controller.setPageFit(pdfService.PageFit.FIT_WIDTH);
        } catch {
          // Default pageFit already FIT_WIDTH
        }
        return;
      }
      if (result === pdfService.ParseResult.PARSE_ERROR_PASSWORD) {
        this.passwordProtected = true;
        this.loadError = t('files.harmony.pdfPasswordProtected');
        return;
      }
      this.loadError = t('files.harmony.pdfFallbackHint');
    } catch {
      if (seq !== this.loadSeq) {
        return;
      }
      this.loadError = t('files.harmony.pdfFallbackHint');
    } finally {
      if (seq === this.loadSeq) {
        this.loading = false;
      }
    }
  }

  private togglePageLayout(): void {
    this.doublePageMode = !this.doublePageMode;
    try {
      this.controller.setPageLayout(
        this.doublePageMode ? pdfService.PageLayout.LAYOUT_DOUBLE : pdfService.PageLayout.LAYOUT_SINGLE
      );
      this.controller.setPageFit(
        this.doublePageMode ? pdfService.PageFit.FIT_PAGE : pdfService.PageFit.FIT_WIDTH
      );
    } catch {
      // Ignore unsupported layout switch
    }
  }

  private toggleTurnDirection(): void {
    this.horizontalTurn = !this.horizontalTurn;
    try {
      this.controller.setPageContinuous(!this.horizontalTurn);
      this.controller.setDisplayDirection(
        this.horizontalTurn ? pdfViewManager.DisplayDirection.HORIZONTAL : pdfViewManager.DisplayDirection.VERTICAL
      );
    } catch {
      // Ignore unsupported direction switch
    }
  }

  private isWideViewport(): boolean {
    const m = getWindowMetrics();
    return m.windowWidthVp >= 520 || m.windowBreakpoint !== 'sm';
  }

  build() {
    Column({ space: OrcaSpacing.XS }) {
      if (this.loadError.length > 0) {
        Column({ space: OrcaSpacing.MD }) {
          SymbolGlyph($r('sys.symbol.doc_text'))
            .fontSize(42)
            .fontColor([$r('app.color.orca_blue')])
          Text(this.fileName)
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(2)
            .textAlign(TextAlign.Center)
          Text(this.loadError)
            .fontSize($r('app.float.orca_footnote_size'))
            .fontColor($r('app.color.orca_muted'))
            .textAlign(TextAlign.Center)
          Row({ space: OrcaSpacing.SM }) {
            Column() {
              OrcaPrimaryButton({
                label: t('files.harmony.openSystemPreview'),
                leadingSymbol: $r('sys.symbol.arrow_up_right'),
                onTap: () => {
                  this.onOpenSystemPreview();
                }
              })
            }
            .layoutWeight(1)
            Column() {
              OrcaSecondaryButton({
                label: this.passwordProtected ? t('files.harmony.shareFile') : t('files.harmony.saveFile'),
                onTap: () => {
                  if (this.passwordProtected) {
                    this.onShareFile();
                  } else {
                    this.onSaveFile();
                  }
                }
              })
            }
            .layoutWeight(1)
          }
          .width('100%')
        }
        .width('100%')
        .padding(OrcaSpacing.LGX)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .layoutWeight(1)
      } else {
        Stack({ alignContent: Alignment.BottomEnd }) {
          PdfView({
            controller: this.controller,
            pageLayout: pdfService.PageLayout.LAYOUT_SINGLE,
            isContinuous: true,
            showScroll: true,
            pageFit: pdfService.PageFit.FIT_WIDTH
          })
            .width('100%')
            .height('100%')

          if (this.loading) {
            Stack({ alignContent: Alignment.Center }) {
              LoadingProgress()
                .width(32)
                .height(32)
                .color($r('app.color.orca_blue'))
            }
            .width('100%')
            .height('100%')
            .backgroundColor($r('app.color.orca_chat_panel'))
          }

          if (!this.loading && this.pageCount > 0) {
            Row({ space: OrcaSpacing.XS }) {
              if (this.isWideViewport()) {
                Button(
                  this.doublePageMode ? t('files.harmony.pdfSinglePage') : t('files.harmony.pdfDoublePage'),
                  { type: ButtonType.Capsule }
                )
                  .height(26)
                  .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM })
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor($r('app.color.orca_foreground'))
                  .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
                  .border({ width: 0.5, color: $r('app.color.orca_border') })
                  .onClick(() => this.togglePageLayout())
              }
              Button(
                this.horizontalTurn ? t('files.harmony.pdfVerticalScroll') : t('files.harmony.pdfHorizontalFlip'),
                { type: ButtonType.Capsule }
              )
                .height(26)
                .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM })
                .fontSize($r('app.float.orca_badge_size'))
                .fontColor($r('app.color.orca_foreground'))
                .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
                .border({ width: 0.5, color: $r('app.color.orca_border') })
                .onClick(() => this.toggleTurnDirection())
              Text(
                t(
                  'files.harmony.pdfPageIndicator',
                  buildI18nParams('current', this.currentPage, 'total', this.pageCount)
                )
              )
                .fontSize($r('app.float.orca_badge_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_foreground'))
                .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM, top: 4, bottom: 4 })
                .borderRadius(OrcaRadius.PILL)
                .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
                .border({ width: 0.5, color: $r('app.color.orca_border') })
            }
            .margin({ right: OrcaSpacing.MD, bottom: OrcaSpacing.MD })
            .alignItems(VerticalAlign.Center)
          }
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
      }
    }
    .width('100%')
    .layoutWeight(1)
  }
}
