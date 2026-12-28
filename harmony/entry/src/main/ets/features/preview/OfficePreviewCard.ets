import { t } from '../../i18n/harmony-i18n';
import { systemKits } from '../../platform/system-kits-facade';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { showHarmonySnackBar } from '../../ui/Feedback';
import { OrcaInlineBanner } from '../../ui/OrcaFormRows';
import {
  OrcaPrimaryButton,
  OrcaSecondaryButton,
  OrcaStatusPill
} from '../../ui/OrcaPrimitives';
import {
  OrcaRadius,
  OrcaSpacing,
  safeBottomInset
} from '../../ui/OrcaTheme';
import {
  formatByteSize,
  officeFormatLabel
} from './preview-types';

@ComponentV2
export struct OfficePreviewCard {
  @Param fileName: string = '';
  @Param filePath: string = '';
  @Param fileUri: string = '';
  @Param mimeType: string = '';
  @Param byteLength: number = 0;
  @Event onSaveFile: () => void = () => {};
  @Event onShareFile: () => void = () => {};

  private autoOpenedUri: string = '';

  @Local private opening: boolean = false;
  @Local private statusError: string = '';
  @Local private previewKitSupported: boolean = true;

  aboutToAppear(): void {
    void this.probeAndAutoOpen();
  }

  @Monitor('fileUri')
  private onFileUriChanged(): void {
    if (this.fileUri && this.fileUri !== this.autoOpenedUri) {
      void this.probeAndAutoOpen();
    }
  }

  private async probeAndAutoOpen(): Promise<void> {
    if (!this.fileUri) {
      return;
    }
    this.statusError = '';
    const supported = await systemKits.preview.canPreview(this.fileUri);
    this.previewKitSupported = supported;
    if (supported && this.autoOpenedUri !== this.fileUri) {
      this.autoOpenedUri = this.fileUri;
      await this.openWithSystemPreview();
    }
  }

  private async openWithSystemPreview(): Promise<void> {
    if (this.opening || !this.fileUri) {
      return;
    }
    this.opening = true;
    this.statusError = '';
    systemKits.haptics.impact('selection');
    try {
      const res = await systemKits.preview.openPreviewOrExternal({
        title: this.fileName,
        fileUri: this.fileUri,
        mimeType: this.mimeType
      });
      if (!res.ok) {
        this.statusError = res.message || t('files.harmony.systemPreviewFailed');
        showHarmonySnackBar(this.getUIContext(), this.statusError, true);
      }
    } finally {
      this.opening = false;
    }
  }

  private async openWithExternalApp(): Promise<void> {
    if (this.opening || !this.fileUri) {
      return;
    }
    this.opening = true;
    this.statusError = '';
    systemKits.haptics.impact('selection');
    try {
      const res = await systemKits.preview.openWithExternalApp({
        title: this.fileName,
        fileUri: this.fileUri,
        mimeType: this.mimeType
      });
      if (!res.ok) {
        this.statusError = res.message || t('files.harmony.externalOpenFailed');
        showHarmonySnackBar(this.getUIContext(), this.statusError, true);
      }
    } finally {
      this.opening = false;
    }
  }

  build() {
    Scroll() {
      Column({ space: OrcaSpacing.LG }) {
        Column({ space: OrcaSpacing.MD }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.doc_plaintext'))
              .fontSize(36)
              .fontColor([$r('app.color.orca_blue')])
          }
          .width(72)
          .height(72)
          .borderRadius(OrcaRadius.CARD)
          .backgroundColor($r('app.color.orca_accent'))

          OrcaStatusPill({
            label: `${officeFormatLabel(this.filePath)} · ${formatByteSize(this.byteLength)}`,
            tone: 'accent'
          })

          Text(this.fileName)
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(3)
            .textAlign(TextAlign.Center)

          Text(
            this.previewKitSupported
              ? t('files.harmony.officePreviewHint')
              : t('files.harmony.officeExternalHint')
          )
            .fontSize($r('app.float.orca_footnote_size'))
            .fontColor($r('app.color.orca_muted'))
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)

        if (this.statusError.length > 0) {
          OrcaInlineBanner({
            message: this.statusError,
            tone: 'warning',
            cardRadius: OrcaRadius.SURFACE
          })
        }

        Column({ space: OrcaSpacing.SM }) {
          OrcaPrimaryButton({
            label: this.opening
              ? t('files.harmony.openingPreview')
              : (this.previewKitSupported
                ? t('files.harmony.openSystemPreview')
                : t('files.harmony.openExternalApp')),
            leadingSymbol: $r('sys.symbol.arrow_up_right'),
            isEnabled: !this.opening,
            onTap: () => {
              void this.openWithSystemPreview();
            }
          })

          Row({ space: OrcaSpacing.SM }) {
            Column() {
              OrcaSecondaryButton({
                label: t('files.harmony.openExternalApp'),
                isEnabled: !this.opening,
                onTap: () => {
                  void this.openWithExternalApp();
                }
              })
            }
            .layoutWeight(1)

            Column() {
              OrcaSecondaryButton({
                label: t('files.harmony.saveFile'),
                onTap: () => {
                  this.onSaveFile();
                }
              })
            }
            .layoutWeight(1)

            Column() {
              OrcaSecondaryButton({
                label: t('files.harmony.shareFile'),
                onTap: () => {
                  this.onShareFile();
                }
              })
            }
            .layoutWeight(1)
          }
          .width('100%')
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxWidth: 460 })
      .padding(OrcaSpacing.LGX)
      .backgroundColor($r('app.color.orca_chat_panel'))
      .borderRadius(OrcaRadius.CARD)
      .border({ width: 0.5, color: $r('app.color.orca_border') })
    }
    .align(Alignment.Center)
    .layoutWeight(1)
    .width('100%')
    .padding({
      left: OrcaSpacing.LG,
      right: OrcaSpacing.LG,
      bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, OrcaSpacing.LG)
    })
  }
}
