import { webview } from '@kit.ArkWeb';
import { t } from '../../i18n/harmony-i18n';
import { resolveMarkdownFileLinkTarget } from '../../mobile/orca-mobile';
import { systemKits } from '../../platform/system-kits-facade';
import { AppStore } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { withFrontMatterAsCode } from '../markdown/markdown-front-matter';
import { MarkdownMessageView } from '../markdown/MarkdownMessageView';
import { showHarmonySnackBar, showToastMessage } from '../../ui/Feedback';
import { OrcaInlineBanner } from '../../ui/OrcaFormRows';
import {
  OrcaIconButton,
  OrcaPrimaryButton,
  OrcaSecondaryButton,
  OrcaSkeletonCard,
  OrcaStatusPill
} from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader } from '../../ui/OrcaSheet';
import {
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTypography,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { MediaPlayerView } from './MediaPlayerView';
import { OfficePreviewCard } from './OfficePreviewCard';
import { PdfNativeViewer } from './PdfNativeViewer';
import {
  CachedPreviewFile,
  downloadWorkspaceBinaryFile,
  preflightWorkspaceBinaryFile,
  readWorkspaceFilePreview,
  readWorkspaceImagePreview,
  RemoteBinaryFileStat,
  saveCachedFileWithPicker,
  writeTextPreviewToCache
} from './preview-cache-service';
import {
  classifyFilePreviewKind,
  FilePreviewKind,
  formatByteSize,
  inferPreviewMimeType,
  isAllowedInteractiveHtmlRequestUrl,
  isBinaryPreviewKind,
  maxPreviewBytesForKind,
  officeFormatLabel
} from './preview-types';

const MIN_IMAGE_SCALE = 1.0;
const MAX_IMAGE_SCALE = 5.0;
const DOUBLE_TAP_IMAGE_SCALE = 2.5;

@ComponentV2
export struct UniversalFilePreviewSheet {
  @Param store: AppStore = new AppStore();
  @Param hostId: string = '';
  @Param worktreeSelector: string = '';
  @Param filePath: string = '';
  @Param fileName: string = '';
  @Param isDark: boolean = false;
  @Param fromChatAttachment: boolean = false;
  @Event onClose: () => void = () => {};
  @Event onNavigateFile: (relativePath: string, displayName: string) => void = () => {};

  private readonly htmlWebController: webview.WebviewController = new webview.WebviewController();
  private loadSeq: number = 0;
  private htmlControllerAttached: boolean = false;
  private pendingStat: RemoteBinaryFileStat | null = null;

  @Local private previewKind: FilePreviewKind = 'text';
  @Local private loading: boolean = false;
  @Local private errorText: string = '';
  @Local private textContent: string = '';
  @Local private cachedFile: CachedPreviewFile | null = null;
  @Local private previewAsSource: boolean = false;
  @Local private htmlInteractiveMode: boolean = false;
  @Local private downloadLoadedBytes: number = 0;
  @Local private downloadTotalBytes: number = 0;
  @Local private awaitingDownloadConfirm: boolean = false;
  @Local private confirmSizeBytes: number = 0;
  @Local private saving: boolean = false;

  // Image pinch/pan/double-tap zoom state
  @Local private imageScale: number = MIN_IMAGE_SCALE;
  @Local private pinchBaseScale: number = MIN_IMAGE_SCALE;
  @Local private imageOffsetX: number = 0;
  @Local private imageOffsetY: number = 0;
  @Local private panBaseOffsetX: number = 0;
  @Local private panBaseOffsetY: number = 0;

  aboutToAppear(): void {
    void this.loadFile(false);
  }

  aboutToDisappear(): void {
    this.loadSeq += 1;
    this.htmlControllerAttached = false;
    this.pendingStat = null;
  }

  @Monitor('filePath')
  private onFilePathChanged(): void {
    if (this.filePath) {
      void this.loadFile(false);
    }
  }

  private resetImageTransform(animated: boolean): void {
    if (animated) {
      this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseOut }, () => {
        this.imageScale = MIN_IMAGE_SCALE;
        this.pinchBaseScale = MIN_IMAGE_SCALE;
        this.imageOffsetX = 0;
        this.imageOffsetY = 0;
        this.panBaseOffsetX = 0;
        this.panBaseOffsetY = 0;
      });
    } else {
      this.imageScale = MIN_IMAGE_SCALE;
      this.pinchBaseScale = MIN_IMAGE_SCALE;
      this.imageOffsetX = 0;
      this.imageOffsetY = 0;
      this.panBaseOffsetX = 0;
      this.panBaseOffsetY = 0;
    }
  }

  private toggleDoubleTapZoom(): void {
    systemKits.haptics.impact('selection');
    const targetScale = this.imageScale > 1.2 ? MIN_IMAGE_SCALE : DOUBLE_TAP_IMAGE_SCALE;
    this.getUIContext().animateTo({ duration: 220, curve: Curve.EaseOut }, () => {
      this.imageScale = targetScale;
      this.pinchBaseScale = targetScale;
      if (targetScale <= MIN_IMAGE_SCALE) {
        this.imageOffsetX = 0;
        this.imageOffsetY = 0;
        this.panBaseOffsetX = 0;
        this.panBaseOffsetY = 0;
      }
    });
  }

  private resolveCacheDir(): string {
    return this.store.context?.cacheDir || '';
  }

  private cancelActiveDownload(): void {
    this.loadSeq += 1;
    this.loading = false;
    this.downloadLoadedBytes = 0;
    this.downloadTotalBytes = 0;
    if (this.pendingStat !== null) {
      this.awaitingDownloadConfirm = true;
      this.confirmSizeBytes = this.pendingStat.totalBytes;
    } else {
      this.onClose();
    }
  }

  private async loadFile(confirmedLargeDownload: boolean): Promise<void> {
    const seq = ++this.loadSeq;
    const isCancelled = (): boolean => seq !== this.loadSeq;

    this.previewKind = classifyFilePreviewKind(this.filePath);
    this.loading = true;
    this.errorText = '';
    this.textContent = '';
    this.cachedFile = null;
    this.previewAsSource = false;
    this.htmlInteractiveMode = false;
    this.downloadLoadedBytes = 0;
    this.downloadTotalBytes = 0;
    this.awaitingDownloadConfirm = false;
    if (!confirmedLargeDownload) {
      this.pendingStat = null;
      this.confirmSizeBytes = 0;
    }
    this.resetImageTransform(false);

    if (!this.hostId || !this.worktreeSelector || !this.filePath || !this.store.service) {
      this.errorText = t('files.harmony.unableToOpenFile');
      this.loading = false;
      return;
    }

    const rawWorkspaceId = this.worktreeSelector.startsWith('id:')
      ? this.worktreeSelector.slice(3)
      : this.worktreeSelector;
    const execHost = this.store.catalogStore.effectiveExecutionHostForWorkspace(this.hostId, rawWorkspaceId);
    const client = this.store.service.scopedClient(this.hostId, execHost);
    const cacheDir = this.resolveCacheDir();

    try {
      if (this.previewKind === 'image') {
        if (!cacheDir) {
          throw new Error(t('files.harmony.unableToOpenFile'));
        }
        const cached = await readWorkspaceImagePreview(
          client,
          this.worktreeSelector,
          this.filePath,
          cacheDir,
          (loaded: number, total: number) => {
            if (!isCancelled()) {
              this.downloadLoadedBytes = loaded;
              this.downloadTotalBytes = total;
            }
          },
          isCancelled
        );
        if (isCancelled()) {
          return;
        }
        this.cachedFile = cached;
      } else if (isBinaryPreviewKind(this.previewKind)) {
        if (!cacheDir) {
          throw new Error(t('files.harmony.unableToOpenFile'));
        }
        const maxBytes = maxPreviewBytesForKind(this.previewKind);
        let verifiedStat = confirmedLargeDownload ? this.pendingStat : null;
        if (verifiedStat === null) {
          const preflight = await preflightWorkspaceBinaryFile(
            client,
            this.worktreeSelector,
            this.filePath,
            cacheDir,
            this.previewKind,
            maxBytes,
            isCancelled
          );
          if (isCancelled()) {
            return;
          }
          if (preflight.cachedFile !== null) {
            this.cachedFile = preflight.cachedFile;
            return;
          }
          if (preflight.requiresConfirmation && !confirmedLargeDownload) {
            this.pendingStat = preflight.stat;
            this.confirmSizeBytes = preflight.stat.totalBytes;
            this.awaitingDownloadConfirm = true;
            return;
          }
          verifiedStat = preflight.stat;
        }
        this.downloadTotalBytes = verifiedStat.totalBytes;
        const cached = await downloadWorkspaceBinaryFile(
          client,
          this.worktreeSelector,
          this.filePath,
          cacheDir,
          maxBytes,
          (loaded: number, total: number) => {
            if (!isCancelled()) {
              this.downloadLoadedBytes = loaded;
              this.downloadTotalBytes = total;
            }
          },
          isCancelled,
          verifiedStat
        );
        if (isCancelled()) {
          return;
        }
        this.pendingStat = null;
        this.cachedFile = cached;
      } else {
        const text = await readWorkspaceFilePreview(client, this.worktreeSelector, this.filePath);
        if (isCancelled()) {
          return;
        }
        this.textContent = text;
        if (this.htmlControllerAttached && (this.previewKind === 'html' || this.previewKind === 'svg')) {
          this.loadSandboxedWebContent();
        }
      }
    } catch (err) {
      if (isCancelled()) {
        return;
      }
      const msg = (err as Error).message || t('files.harmony.unableToOpenFile');
      if (msg !== 'cancelled') {
        this.errorText = msg;
      }
    } finally {
      if (!isCancelled()) {
        this.loading = false;
      }
    }
  }

  private buildSandboxedWebDocument(): string {
    if (this.previewKind === 'svg') {
      const bg = this.isDark ? '#18181B' : '#F4F4F5';
      return `<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=4,user-scalable=yes"><style>html,body{margin:0;padding:16px;min-height:100%;box-sizing:border-box;display:flex;align-items:center;justify-content:center;background:${bg};}svg{max-width:100%;height:auto;}</style></head><body>${this.textContent}</body></html>`;
    }
    return this.textContent;
  }

  private loadSandboxedWebContent(): void {
    if (!this.htmlControllerAttached || !this.textContent) {
      return;
    }
    try {
      this.htmlWebController.loadData(
        this.buildSandboxedWebDocument(),
        'text/html',
        'UTF-8',
        'about:blank',
        'about:blank'
      );
    } catch {
      // Best-effort ArkWeb data load
    }
  }

  private toggleHtmlInteractiveMode(): void {
    systemKits.haptics.impact('selection');
    this.htmlInteractiveMode = !this.htmlInteractiveMode;
    const seq = this.loadSeq;
    setTimeout(() => {
      if (seq === this.loadSeq && this.htmlControllerAttached && !this.previewAsSource) {
        this.loadSandboxedWebContent();
      }
    }, 40);
  }

  private hasPreviewSourceToggle(): boolean {
    return this.previewKind === 'markdown' || this.previewKind === 'html' || this.previewKind === 'svg';
  }

  private canCopyContent(): boolean {
    return !this.loading && !this.errorText && !this.awaitingDownloadConfirm && this.textContent.length > 0;
  }

  private canSaveOrShare(): boolean {
    if (this.loading || this.errorText.length > 0 || this.awaitingDownloadConfirm) {
      return false;
    }
    if (isBinaryPreviewKind(this.previewKind)) {
      return this.cachedFile !== null;
    }
    return this.textContent.length > 0;
  }

  private canOpenSystemPreview(): boolean {
    if (this.loading || this.errorText.length > 0 || this.awaitingDownloadConfirm) {
      return false;
    }
    return this.cachedFile !== null;
  }

  private async handleOpenSystemPreview(): Promise<void> {
    if (!this.cachedFile) {
      return;
    }
    systemKits.haptics.impact('light');
    const res = await systemKits.preview.openPreviewOrExternal({
      title: this.fileName,
      fileUri: this.cachedFile.fileUri,
      mimeType: this.cachedFile.mimeType
    });
    if (!res.ok) {
      showHarmonySnackBar(this.getUIContext(), res.message || t('files.harmony.systemPreviewFailed'), true);
    }
  }

  private async handleSaveFile(): Promise<void> {
    if (this.saving || !this.canSaveOrShare()) {
      return;
    }
    this.saving = true;
    systemKits.haptics.impact('light');
    try {
      if (this.cachedFile) {
        const res = await saveCachedFileWithPicker(this.store.context, this.cachedFile.localPath, this.fileName);
        if (res.ok) {
          systemKits.haptics.notify('success');
          showToastMessage(res.message, 1800, this.getUIContext());
        } else if (!res.cancelled) {
          showHarmonySnackBar(this.getUIContext(), res.message, true);
        }
        return;
      }
      if (this.store.kits && this.textContent) {
        const res = await this.store.kits.files.saveDocument({
          suggestedFileName: this.fileName || 'orca-file.txt',
          content: this.textContent,
          mimeType: inferPreviewMimeType(this.filePath)
        });
        if (res.ok) {
          systemKits.haptics.notify('success');
          showToastMessage(t('files.harmony.savedFile'), 1800, this.getUIContext());
        } else if (res.message && res.message !== t('platform.filePicker.saveCancelled')) {
          showHarmonySnackBar(this.getUIContext(), res.message, true);
        }
      }
    } finally {
      this.saving = false;
    }
  }

  private async handleShareFile(): Promise<void> {
    if (!this.store.kits || !this.canSaveOrShare()) {
      return;
    }
    systemKits.haptics.impact('light');
    if (this.cachedFile) {
      const res = await this.store.kits.share.shareFile({
        title: this.fileName,
        fileUri: this.cachedFile.fileUri,
        mimeType: this.cachedFile.mimeType,
        description: this.filePath
      });
      if (!res.ok) {
        showHarmonySnackBar(this.getUIContext(), res.message, true);
      }
      return;
    }
    if ((this.previewKind === 'html' || this.previewKind === 'svg') && this.resolveCacheDir()) {
      try {
        const tempCached = writeTextPreviewToCache(
          this.resolveCacheDir(),
          this.fileName,
          this.textContent,
          inferPreviewMimeType(this.filePath)
        );
        const res = await this.store.kits.share.shareFile({
          title: this.fileName,
          fileUri: tempCached.fileUri,
          mimeType: tempCached.mimeType,
          description: this.filePath
        });
        if (!res.ok) {
          showHarmonySnackBar(this.getUIContext(), res.message, true);
        }
        return;
      } catch {
        // Fallback to plain text share below
      }
    }
    const res = await this.store.kits.share.shareText({
      title: this.fileName,
      text: this.textContent
    });
    if (!res.ok) {
      showHarmonySnackBar(this.getUIContext(), res.message, true);
    }
  }

  private handleMarkdownLink(url: string): void {
    const target = resolveMarkdownFileLinkTarget(url, this.filePath, this.fromChatAttachment);
    if (target) {
      const parts = target.relativePath.split('/');
      const name = parts[parts.length - 1] || target.relativePath;
      this.onNavigateFile(target.relativePath, name);
      return;
    }
    if (url.startsWith('http://') || url.startsWith('https://')) {
      if (this.store.context) {
        void this.store.context.openLink(url, { appLinkingOnly: false }).catch(() => {
          showHarmonySnackBar(this.getUIContext(), t('files.harmony.unableToOpenFile'), true);
        });
      }
      return;
    }
    showHarmonySnackBar(this.getUIContext(), t('files.harmony.unableToOpenFile'), true);
  }

  private confirmKindBadge(): string {
    if (this.previewKind === 'office') {
      return officeFormatLabel(this.filePath);
    }
    if (this.previewKind === 'pdf') {
      return 'PDF';
    }
    if (this.previewKind === 'video') {
      return t('files.harmony.videoBadge');
    }
    if (this.previewKind === 'audio') {
      return t('files.harmony.audioBadge');
    }
    return t('files.harmony.fileBadge');
  }

  @Builder
  private previewToolbar() {
    Row({ space: OrcaSpacing.SM }) {
      if (this.hasPreviewSourceToggle()) {
        Row({ space: OrcaSpacing.XXS }) {
          Button(t('files.harmony.previewMode'), { type: ButtonType.Capsule })
            .height(30)
            .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(!this.previewAsSource ? FontWeight.Medium : FontWeight.Normal)
            .backgroundColor(!this.previewAsSource ? $r('app.color.orca_button_primary_bg') : Color.Transparent)
            .fontColor(!this.previewAsSource ? $r('app.color.orca_button_primary_fg') : $r('app.color.orca_muted'))
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.previewAsSource = false;
            })
          Button(t('files.harmony.sourceMode'), { type: ButtonType.Capsule })
            .height(30)
            .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(this.previewAsSource ? FontWeight.Medium : FontWeight.Normal)
            .backgroundColor(this.previewAsSource ? $r('app.color.orca_button_primary_bg') : Color.Transparent)
            .fontColor(this.previewAsSource ? $r('app.color.orca_button_primary_fg') : $r('app.color.orca_muted'))
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.htmlControllerAttached = false;
              this.previewAsSource = true;
            })
        }
        .padding(2)
        .borderRadius(OrcaRadius.PILL)
        .backgroundColor($r('app.color.orca_composer_control'))

        if (this.previewKind === 'html' && !this.previewAsSource) {
          Button(
            this.htmlInteractiveMode
              ? t('files.harmony.htmlInteractiveOn')
              : t('files.harmony.htmlInteractiveOff'),
            { type: ButtonType.Capsule }
          )
            .height(30)
            .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .backgroundColor(
              this.htmlInteractiveMode
                ? $r('app.color.orca_accent')
                : $r('app.color.orca_composer_control')
            )
            .fontColor(
              this.htmlInteractiveMode
                ? $r('app.color.orca_blue')
                : $r('app.color.orca_muted')
            )
            .onClick(() => {
              this.toggleHtmlInteractiveMode();
            })
        }
      } else if (this.cachedFile !== null) {
        Text(`${formatByteSize(this.cachedFile.byteLength)} · ${this.cachedFile.mimeType}`)
          .fontSize($r('app.float.orca_meta_size'))
          .fontColor($r('app.color.orca_text_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }

      if (this.hasPreviewSourceToggle() || this.cachedFile === null) {
        Blank()
      }

      if (this.previewKind === 'image' && this.imageScale > 1.05) {
        Button(`${this.imageScale.toFixed(1)}×`, { type: ButtonType.Capsule })
          .height(32)
          .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
          .fontSize($r('app.float.orca_meta_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_blue'))
          .backgroundColor($r('app.color.orca_accent'))
          .accessibilityText(t('files.harmony.resetZoom'))
          .onClick(() => {
            systemKits.haptics.impact('light');
            this.resetImageTransform(true);
          })
      }

      if (this.canOpenSystemPreview() && this.previewKind !== 'office') {
        OrcaIconButton({
          symbol: $r('sys.symbol.arrow_up_right'),
          iconSize: OrcaIconSize.LG,
          buttonSize: 36,
          glass: true,
          a11yLabel: t('files.harmony.openSystemPreview'),
          onTap: () => {
            void this.handleOpenSystemPreview();
          }
        })
      }

      if (this.canSaveOrShare()) {
        OrcaIconButton({
          symbol: $r('sys.symbol.arrow_down'),
          iconSize: OrcaIconSize.LG,
          buttonSize: 36,
          glass: true,
          a11yLabel: t('files.harmony.saveFile'),
          onTap: () => {
            void this.handleSaveFile();
          }
        })
      }

      if (this.store.kits && this.canSaveOrShare()) {
        OrcaIconButton({
          symbol: $r('sys.symbol.share'),
          iconSize: OrcaIconSize.LG,
          buttonSize: 36,
          glass: true,
          a11yLabel: t('files.harmony.shareFile'),
          onTap: () => {
            void this.handleShareFile();
          }
        })
      }
    }
    .width('100%')
    .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private largeDownloadConfirmBody() {
    Scroll() {
      Column({ space: OrcaSpacing.LG }) {
        Column({ space: OrcaSpacing.MD }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r(
              this.previewKind === 'video'
                ? 'sys.symbol.play_circle'
                : (this.previewKind === 'audio' ? 'sys.symbol.waveform' : 'sys.symbol.doc_text')
            ))
              .fontSize(36)
              .fontColor([$r('app.color.orca_blue')])
          }
          .width(72)
          .height(72)
          .borderRadius(OrcaRadius.CARD)
          .backgroundColor($r('app.color.orca_accent'))

          OrcaStatusPill({
            label: `${this.confirmKindBadge()} · ${formatByteSize(this.confirmSizeBytes)}`,
            tone: 'accent'
          })

          Text(this.fileName)
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(3)
            .textAlign(TextAlign.Center)

          Text(
            t(
              'files.harmony.largeFileConfirmHint',
              buildI18nParams('size', formatByteSize(this.confirmSizeBytes))
            )
          )
            .fontSize($r('app.float.orca_footnote_size'))
            .fontColor($r('app.color.orca_muted'))
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)

        Row({ space: OrcaSpacing.SM }) {
          Column() {
            OrcaSecondaryButton({
              label: t('common.cancel'),
              onTap: () => {
                this.onClose();
              }
            })
          }
          .layoutWeight(1)

          Column() {
            OrcaPrimaryButton({
              label: t('files.harmony.downloadAndPreview'),
              leadingSymbol: $r('sys.symbol.arrow_down'),
              onTap: () => {
                systemKits.haptics.impact('selection');
                void this.loadFile(true);
              }
            })
          }
          .layoutWeight(1)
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

  @Builder
  private imagePreviewBody() {
    Stack({ alignContent: Alignment.Center }) {
      Image(this.cachedFile?.fileUri || '')
        .width('100%')
        .height('100%')
        .objectFit(ImageFit.Contain)
        .scale({ x: this.imageScale, y: this.imageScale })
        .translate({ x: this.imageOffsetX, y: this.imageOffsetY })
        .draggable(false)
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
    .gesture(
      GestureGroup(
        GestureMode.Parallel,
        TapGesture({ count: 2 })
          .onAction(() => {
            this.toggleDoubleTapZoom();
          }),
        PinchGesture({ fingers: 2 })
          .onActionStart(() => {
            this.pinchBaseScale = this.imageScale;
          })
          .onActionUpdate((event: GestureEvent) => {
            const next = Math.max(MIN_IMAGE_SCALE, Math.min(MAX_IMAGE_SCALE, this.pinchBaseScale * event.scale));
            this.imageScale = next;
            if (next <= MIN_IMAGE_SCALE + 0.02) {
              this.imageOffsetX = 0;
              this.imageOffsetY = 0;
            }
          })
          .onActionEnd(() => {
            if (this.imageScale < 1.05) {
              this.resetImageTransform(true);
            } else {
              this.pinchBaseScale = this.imageScale;
            }
          }),
        PanGesture()
          .onActionStart(() => {
            this.panBaseOffsetX = this.imageOffsetX;
            this.panBaseOffsetY = this.imageOffsetY;
          })
          .onActionUpdate((event: GestureEvent) => {
            if (this.imageScale <= 1.05) {
              return;
            }
            const limit = (this.imageScale - 1.0) * 180;
            this.imageOffsetX = Math.max(-limit, Math.min(limit, this.panBaseOffsetX + event.offsetX));
            this.imageOffsetY = Math.max(-limit, Math.min(limit, this.panBaseOffsetY + event.offsetY));
          })
          .onActionEnd(() => {
            this.panBaseOffsetX = this.imageOffsetX;
            this.panBaseOffsetY = this.imageOffsetY;
          })
      )
    )
  }

  @Builder
  private sandboxedWebPreviewBody() {
    Column({ space: OrcaSpacing.XS }) {
      if (this.previewKind === 'html') {
        Text(
          this.htmlInteractiveMode
            ? t('files.harmony.htmlInteractiveHint')
            : t('files.harmony.htmlSandboxedHint')
        )
          .fontSize($r('app.float.orca_badge_size'))
          .fontColor($r('app.color.orca_text_tertiary'))
          .width('100%')
          .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
      }

      Column() {
        Web({ src: 'about:blank', controller: this.htmlWebController })
          .javaScriptAccess(this.previewKind === 'html' && this.htmlInteractiveMode)
          .domStorageAccess(false)
          .fileAccess(false)
          .geolocationAccess(false)
          .blockNetwork(true)
          .zoomAccess(true)
          .allowWindowOpenMethod(false)
          .mixedMode(MixedMode.None)
          .width('100%')
          .height('100%')
          .onControllerAttached(() => {
            this.htmlControllerAttached = true;
            this.loadSandboxedWebContent();
          })
          .onLoadIntercept((event) => {
            const reqUrl = event?.data?.getRequestUrl() ?? '';
            if (isAllowedInteractiveHtmlRequestUrl(reqUrl)) {
              return false;
            }
            if (!this.htmlInteractiveMode && (reqUrl.startsWith('http://') || reqUrl.startsWith('https://')) && this.store.context) {
              void this.store.context.openLink(reqUrl, { appLinkingOnly: false }).catch(() => {});
            }
            return true;
          })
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
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private textOrMarkdownBody() {
    if (this.previewKind === 'markdown' && !this.previewAsSource) {
      Column() {
        MarkdownMessageView({
          content: this.textContent ? withFrontMatterAsCode(this.textContent) : t('files.harmony.emptyOrBinary'),
          isDark: this.isDark,
          fontSize: 15,
          role: 'assistant',
          showBubble: false,
          fillViewportForWeb: true,
          onCopyCode: (code: string) => {
            void this.store.kits?.pasteboard.copyText(code);
            this.store.setBanner(t('files.harmony.copiedContent'), false);
          },
          onOpenLink: (url: string) => this.handleMarkdownLink(url)
        })
      }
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
      .clip(true)
    } else {
      Scroll() {
        Text(this.textContent || t('files.harmony.emptyOrBinary'))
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

  build() {
    Column({ space: getWindowMetrics().windowHeightCompact ? OrcaSpacing.XS : OrcaSpacing.SM }) {
      OrcaSheetHeader({
        title: this.fileName,
        cancelLabel: t('common.close'),
        actionLabel: this.canCopyContent() && this.store.kits ? t('common.copy') : '',
        actionEnabled: this.canCopyContent(),
        onCancel: () => {
          this.onClose();
        },
        onAction: () => {
          void this.store.kits?.pasteboard.copyText(this.textContent);
          this.store.setBanner(t('files.harmony.copiedContent'), false);
        }
      })

      if (
        !this.loading &&
        !this.errorText &&
        !this.awaitingDownloadConfirm &&
        (this.hasPreviewSourceToggle() || this.canSaveOrShare())
      ) {
        this.previewToolbar()
      }

      if (this.loading) {
        Column({ space: OrcaSpacing.MD }) {
          if (this.downloadTotalBytes > 0) {
            Column({ space: OrcaSpacing.XS }) {
              Row() {
                Text(
                  t(
                    'files.harmony.downloadProgress',
                    buildI18nParams('loaded', formatByteSize(this.downloadLoadedBytes), 'total', formatByteSize(this.downloadTotalBytes))
                  )
                )
                  .fontSize($r('app.float.orca_footnote_size'))
                  .fontColor($r('app.color.orca_muted'))
                  .layoutWeight(1)
                Button(t('common.cancel'), { type: ButtonType.Capsule })
                  .height(28)
                  .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontColor($r('app.color.orca_muted'))
                  .backgroundColor($r('app.color.orca_composer_control'))
                  .onClick(() => {
                    systemKits.haptics.impact('light');
                    this.cancelActiveDownload();
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Progress({
                value: this.downloadLoadedBytes,
                total: Math.max(1, this.downloadTotalBytes),
                type: ProgressType.Linear
              })
                .width('100%')
                .height(4)
                .color($r('app.color.orca_blue'))
            }
            .width('100%')
          } else if (isBinaryPreviewKind(this.previewKind)) {
            Row() {
              Text(t('files.harmony.downloading'))
                .fontSize($r('app.float.orca_footnote_size'))
                .fontColor($r('app.color.orca_muted'))
                .layoutWeight(1)
              Button(t('common.cancel'), { type: ButtonType.Capsule })
                .height(28)
                .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
                .backgroundColor($r('app.color.orca_composer_control'))
                .onClick(() => {
                  systemKits.haptics.impact('light');
                  this.cancelActiveDownload();
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          OrcaSkeletonCard({ rowCount: 4, showAvatar: false })
        }
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
      } else if (this.awaitingDownloadConfirm) {
        this.largeDownloadConfirmBody()
      } else if (this.errorText.length > 0) {
        Column({ space: OrcaSpacing.MD }) {
          OrcaInlineBanner({
            message: this.errorText,
            tone: 'error',
            cardRadius: OrcaRadius.SURFACE
          })
          OrcaSecondaryButton({
            label: t('files.harmony.retryPreview'),
            leadingSymbol: $r('sys.symbol.arrow_clockwise'),
            onTap: () => {
              void this.loadFile(false);
            }
          })
        }
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
      } else if (this.previewKind === 'image' && this.cachedFile !== null) {
        this.imagePreviewBody()
      } else if (this.previewKind === 'pdf' && this.cachedFile !== null) {
        PdfNativeViewer({
          localPath: this.cachedFile.localPath,
          fileName: this.fileName,
          onOpenSystemPreview: () => {
            void this.handleOpenSystemPreview();
          },
          onSaveFile: () => {
            void this.handleSaveFile();
          },
          onShareFile: () => {
            void this.handleShareFile();
          }
        })
      } else if (this.previewKind === 'office' && this.cachedFile !== null) {
        OfficePreviewCard({
          fileName: this.fileName,
          filePath: this.filePath,
          fileUri: this.cachedFile.fileUri,
          mimeType: this.cachedFile.mimeType,
          byteLength: this.cachedFile.byteLength,
          onSaveFile: () => {
            void this.handleSaveFile();
          },
          onShareFile: () => {
            void this.handleShareFile();
          }
        })
      } else if ((this.previewKind === 'audio' || this.previewKind === 'video') && this.cachedFile !== null) {
        MediaPlayerView({
          mediaKind: this.previewKind,
          localPath: this.cachedFile.localPath,
          fileUri: this.cachedFile.fileUri,
          fileName: this.fileName,
          mimeType: this.cachedFile.mimeType,
          byteLength: this.cachedFile.byteLength,
          onOpenSystemPreview: () => {
            void this.handleOpenSystemPreview();
          },
          onSaveFile: () => {
            void this.handleSaveFile();
          },
          onShareFile: () => {
            void this.handleShareFile();
          }
        })
      } else if ((this.previewKind === 'html' || this.previewKind === 'svg') && !this.previewAsSource) {
        this.sandboxedWebPreviewBody()
      } else {
        this.textOrMarkdownBody()
      }
    }
    .width('100%')
    .height('100%')
  }
}
