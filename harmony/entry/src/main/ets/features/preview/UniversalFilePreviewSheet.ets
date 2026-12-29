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
  safeBottomInset
} from '../../ui/OrcaTheme';
import { CodeTextViewer } from './CodeTextViewer';
import { MediaPlayerView } from './MediaPlayerView';
import { OfficePreviewCard } from './OfficePreviewCard';
import { PdfNativeViewer } from './PdfNativeViewer';
import {
  CachedPreviewFile,
  downloadChatAttachmentBinary,
  downloadTerminalArtifactBinary,
  downloadWorkspaceBinaryFile,
  HtmlRelativeAsset,
  PagedTextChunk,
  prefetchHtmlRelativeAssets,
  preflightTerminalArtifactBinary,
  preflightWorkspaceBinaryFile,
  readChatAttachmentText,
  readLocalUriText,
  readTerminalArtifactText,
  readWorkspaceImagePreview,
  readWorkspaceTextWithPaging,
  RemoteBinaryFileStat,
  ResolvedTerminalPreviewTarget,
  resolveTerminalLinkDetailed,
  saveCachedFileWithPicker,
  stageLocalUriForPreview,
  writeTextPreviewToCache
} from './preview-cache-service';
import {
  InAppLinkNavigationOptions,
  linkFileNameFromPath,
  NonFileLinkResult,
  openBotChatLinkAsync,
  openBotItemLinkAsync,
  openConversationLinkAsync,
  openOrcaDeepLinkAsync,
  openResolvedDirectoryRoute,
  tryOpenBotProtocolLink,
  tryOpenWorktreeLink
} from './preview-link-router';
import {
  classifyFilePreviewKind,
  classifyOpenLinkUrl,
  computeLargeTextTailOffset,
  FilePreviewKind,
  formatByteSize,
  HTML_PREVIEW_VIRTUAL_ORIGIN,
  inferPreviewMimeType,
  isAllowedInteractiveHtmlRequestUrl,
  isBinaryPreviewKind,
  LARGE_TEXT_PAGE_BYTES,
  maxPreviewBytesForKind,
  officeFormatLabel,
  PreviewSourceKind,
  resolveSafeWorkspaceRelativeAssetPath,
  stripFileSchemeAndLocation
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
  @Param sourceKind: PreviewSourceKind = 'worktree';
  @Param grantId: string = '';
  @Param attachmentPath: string = '';
  @Param localFileUri: string = '';
  @Param isDark: boolean = false;
  @Param fromChatAttachment: boolean = false;
  @Param isFullscreen: boolean = false;
  @Event onClose: () => void = () => {};
  @Event onNavigateFile: (relativePath: string, displayName: string) => void = () => {};
  @Event onNavigateTarget: (target: ResolvedTerminalPreviewTarget) => void = () => {};

  private readonly htmlWebController: webview.WebviewController = new webview.WebviewController();
  private loadSeq: number = 0;
  private htmlControllerAttached: boolean = false;
  private pendingStat: RemoteBinaryFileStat | null = null;
  private htmlAssets: Map<string, HtmlRelativeAsset> = new Map<string, HtmlRelativeAsset>();

  @Local private previewKind: FilePreviewKind = 'text';
  @Local private loading: boolean = false;
  @Local private pagingLoading: boolean = false;
  @Local private errorText: string = '';
  @Local private textContent: string = '';
  @Local private isLargeTextPaged: boolean = false;
  @Local private textPageOffset: number = 0;
  @Local private textPageBytesRead: number = 0;
  @Local private textTotalBytes: number = 0;
  @Local private textHasPrevPage: boolean = false;
  @Local private textHasNextPage: boolean = false;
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
    this.htmlAssets.clear();
  }

  @Monitor('worktreeSelector', 'filePath', 'sourceKind', 'attachmentPath', 'localFileUri', 'grantId')
  private onTargetChanged(): void {
    if (this.effectiveTargetPath()) {
      void this.loadFile(false);
    }
  }

  private effectiveTargetPath(): string {
    if (this.sourceKind === 'attachment') {
      return this.attachmentPath || this.filePath || this.fileName;
    }
    if (this.sourceKind === 'local-uri') {
      return this.fileName || this.localFileUri || this.filePath;
    }
    return this.filePath || this.fileName;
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

  private resolveScopedClient() {
    if (!this.hostId || !this.store.service) {
      return null;
    }
    const rawWorkspaceId = this.worktreeSelector.startsWith('id:')
      ? this.worktreeSelector.slice(3)
      : this.worktreeSelector;
    const execHost = rawWorkspaceId
      ? this.store.catalogStore.effectiveExecutionHostForWorkspace(this.hostId, rawWorkspaceId)
      : '';
    return this.store.service.scopedClient(this.hostId, execHost);
  }

  private applyTextPage(chunk: PagedTextChunk): void {
    this.textContent = chunk.content;
    this.isLargeTextPaged = chunk.isLargePaged;
    this.textPageOffset = chunk.offset;
    this.textPageBytesRead = chunk.bytesRead;
    this.textTotalBytes = chunk.totalBytes;
    this.textHasPrevPage = chunk.hasPrev;
    this.textHasNextPage = chunk.hasNext;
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

  private async loadTextPageAt(targetOffset: number): Promise<void> {
    if (this.pagingLoading) {
      return;
    }
    const client = this.resolveScopedClient();
    if (!client) {
      return;
    }
    const seq = this.loadSeq;
    this.pagingLoading = true;
    try {
      let chunk: PagedTextChunk;
      if (this.sourceKind === 'terminal-artifact') {
        chunk = await readTerminalArtifactText(
          client,
          this.worktreeSelector,
          this.filePath,
          this.grantId,
          targetOffset,
          LARGE_TEXT_PAGE_BYTES
        );
      } else if (this.sourceKind === 'attachment') {
        chunk = await readChatAttachmentText(
          client,
          this.attachmentPath,
          targetOffset,
          LARGE_TEXT_PAGE_BYTES
        );
      } else {
        chunk = await readWorkspaceTextWithPaging(
          client,
          this.worktreeSelector,
          this.filePath,
          targetOffset,
          LARGE_TEXT_PAGE_BYTES
        );
      }
      if (seq !== this.loadSeq) {
        return;
      }
      this.applyTextPage(chunk);
    } catch (err) {
      if (seq === this.loadSeq) {
        showHarmonySnackBar(this.getUIContext(), (err as Error).message || t('files.harmony.readFailed'), true);
      }
    } finally {
      if (seq === this.loadSeq) {
        this.pagingLoading = false;
      }
    }
  }

  private async loadFile(confirmedLargeDownload: boolean): Promise<void> {
    const seq = ++this.loadSeq;
    const isCancelled = (): boolean => seq !== this.loadSeq;

    const targetPath = this.effectiveTargetPath();
    this.previewKind = classifyFilePreviewKind(this.fileName || targetPath);
    this.loading = true;
    this.pagingLoading = false;
    this.errorText = '';
    this.textContent = '';
    this.isLargeTextPaged = false;
    this.textPageOffset = 0;
    this.textPageBytesRead = 0;
    this.textTotalBytes = 0;
    this.textHasPrevPage = false;
    this.textHasNextPage = false;
    this.cachedFile = null;
    this.previewAsSource = false;
    this.htmlInteractiveMode = false;
    this.htmlAssets.clear();
    this.downloadLoadedBytes = 0;
    this.downloadTotalBytes = 0;
    this.awaitingDownloadConfirm = false;
    if (!confirmedLargeDownload) {
      this.pendingStat = null;
      this.confirmSizeBytes = 0;
    }
    this.resetImageTransform(false);

    const cacheDir = this.resolveCacheDir();

    try {
      // 1. Local picked attachment URI
      if (this.sourceKind === 'local-uri') {
        if (!this.localFileUri) {
          throw new Error(t('files.harmony.unableToOpenFile'));
        }
        if (isBinaryPreviewKind(this.previewKind)) {
          if (!cacheDir) {
            throw new Error(t('files.harmony.unableToOpenFile'));
          }
          this.cachedFile = stageLocalUriForPreview(this.localFileUri, this.fileName || targetPath, cacheDir);
        } else {
          const chunk = readLocalUriText(this.localFileUri);
          this.applyTextPage(chunk);
          if (this.htmlControllerAttached && (this.previewKind === 'html' || this.previewKind === 'svg')) {
            this.loadSandboxedWebContent();
          }
        }
        return;
      }

      const client = this.resolveScopedClient();
      if (!client) {
        throw new Error(t('files.harmony.unableToOpenFile'));
      }

      // 2. Host chat/bot attachment (agentSessionAttachment.read / readTextChunk)
      if (this.sourceKind === 'attachment') {
        if (!this.attachmentPath) {
          throw new Error(t('files.harmony.unableToOpenFile'));
        }
        if (isBinaryPreviewKind(this.previewKind)) {
          if (!cacheDir) {
            throw new Error(t('files.harmony.unableToOpenFile'));
          }
          const cached = await downloadChatAttachmentBinary(
            client,
            this.worktreeSelector,
            this.attachmentPath,
            this.fileName || this.attachmentPath,
            cacheDir
          );
          if (isCancelled()) {
            return;
          }
          this.cachedFile = cached;
        } else {
          const chunk = await readChatAttachmentText(client, this.attachmentPath, 0, LARGE_TEXT_PAGE_BYTES);
          if (isCancelled()) {
            return;
          }
          this.applyTextPage(chunk);
          if (this.htmlControllerAttached && (this.previewKind === 'html' || this.previewKind === 'svg')) {
            this.loadSandboxedWebContent();
          }
        }
        return;
      }

      if (!this.worktreeSelector || !this.filePath) {
        throw new Error(t('files.harmony.unableToOpenFile'));
      }

      // 3. Terminal artifact (out-of-workspace granted absolute path)
      if (this.sourceKind === 'terminal-artifact') {
        if (!this.grantId) {
          throw new Error(t('files.harmony.unableToOpenFile'));
        }
        if (isBinaryPreviewKind(this.previewKind)) {
          if (!cacheDir) {
            throw new Error(t('files.harmony.unableToOpenFile'));
          }
          const maxBytes = maxPreviewBytesForKind(this.previewKind);
          let verifiedStat = confirmedLargeDownload ? this.pendingStat : null;
          if (verifiedStat === null) {
            const preflight = await preflightTerminalArtifactBinary(
              client,
              this.worktreeSelector,
              this.filePath,
              this.grantId,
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
          const cached = await downloadTerminalArtifactBinary(
            client,
            this.worktreeSelector,
            this.filePath,
            this.grantId,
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
          const chunk = await readTerminalArtifactText(
            client,
            this.worktreeSelector,
            this.filePath,
            this.grantId,
            0,
            LARGE_TEXT_PAGE_BYTES
          );
          if (isCancelled()) {
            return;
          }
          this.applyTextPage(chunk);
          if (this.htmlControllerAttached && (this.previewKind === 'html' || this.previewKind === 'svg')) {
            this.loadSandboxedWebContent();
          }
        }
        return;
      }

      // 4. Worktree relative file (default)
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
        const chunk = await readWorkspaceTextWithPaging(
          client,
          this.worktreeSelector,
          this.filePath,
          0,
          LARGE_TEXT_PAGE_BYTES
        );
        if (isCancelled()) {
          return;
        }
        this.applyTextPage(chunk);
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

  private virtualHtmlBaseUrl(): string {
    if (this.previewKind === 'html' && this.htmlInteractiveMode && this.sourceKind === 'worktree') {
      const clean = this.filePath.replace(/\\/g, '/').replace(/^\/+/, '');
      const lastSlash = clean.lastIndexOf('/');
      const dirPrefix = lastSlash >= 0 ? `${clean.slice(0, lastSlash + 1)}` : '';
      return `${HTML_PREVIEW_VIRTUAL_ORIGIN}/${dirPrefix}`;
    }
    return 'about:blank';
  }

  private loadSandboxedWebContent(): void {
    if (!this.htmlControllerAttached || !this.textContent) {
      return;
    }
    try {
      const base = this.virtualHtmlBaseUrl();
      this.htmlWebController.loadData(
        this.buildSandboxedWebDocument(),
        'text/html',
        'UTF-8',
        base,
        'about:blank'
      );
    } catch {
      // Best-effort ArkWeb data load
    }
  }

  private toggleHtmlInteractiveMode(): void {
    systemKits.haptics.impact('selection');
    const next = !this.htmlInteractiveMode;
    this.htmlInteractiveMode = next;
    const seq = this.loadSeq;
    if (next && this.sourceKind === 'worktree' && this.textContent) {
      const client = this.resolveScopedClient();
      if (client) {
        void prefetchHtmlRelativeAssets(
          client,
          this.worktreeSelector,
          this.filePath,
          this.textContent,
          () => seq !== this.loadSeq
        ).then((assets: Map<string, HtmlRelativeAsset>) => {
          if (seq === this.loadSeq && this.htmlInteractiveMode) {
            this.htmlAssets = assets;
            if (this.htmlControllerAttached && !this.previewAsSource) {
              this.loadSandboxedWebContent();
            }
          }
        });
        return;
      }
    }
    setTimeout(() => {
      if (seq === this.loadSeq && this.htmlControllerAttached && !this.previewAsSource) {
        this.loadSandboxedWebContent();
      }
    }, 40);
  }

  private interceptVirtualHtmlAsset(reqUrl: string): WebResourceResponse | null {
    if (!this.htmlInteractiveMode || !reqUrl.startsWith(`${HTML_PREVIEW_VIRTUAL_ORIGIN}/`)) {
      return null;
    }
    const rawRel = reqUrl.slice(HTML_PREVIEW_VIRTUAL_ORIGIN.length + 1);
    const safeRel = resolveSafeWorkspaceRelativeAssetPath('', rawRel);
    const response = new WebResourceResponse();
    if (!safeRel) {
      response.setResponseCode(403);
      response.setReasonMessage('Forbidden');
      response.setResponseData('');
      response.setResponseMimeType('text/plain');
      response.setResponseEncoding('utf-8');
      response.setResponseIsReady(true);
      return response;
    }
    const asset = this.htmlAssets.get(safeRel);
    if (!asset) {
      response.setResponseCode(404);
      response.setReasonMessage('Not Found');
      response.setResponseData('');
      response.setResponseMimeType('text/plain');
      response.setResponseEncoding('utf-8');
      response.setResponseIsReady(true);
      return response;
    }
    const copy = new Uint8Array(asset.bytes.byteLength);
    copy.set(asset.bytes);
    response.setResponseCode(200);
    response.setReasonMessage('OK');
    response.setResponseData(copy.buffer);
    response.setResponseMimeType(asset.mimeType);
    response.setResponseEncoding('utf-8');
    response.setResponseIsReady(true);
    return response;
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

  private handleExpandFullscreen(): void {
    systemKits.haptics.impact('selection');
    this.onClose();
    this.store.openRoute({
      kind: 'file-preview',
      hostId: this.hostId,
      worktreeSelector: this.worktreeSelector,
      filePath: this.filePath,
      fileName: this.fileName,
      sourceKind: this.sourceKind,
      grantId: this.grantId,
      attachmentPath: this.attachmentPath,
      localFileUri: this.localFileUri,
      fromChatAttachment: this.fromChatAttachment
    });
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
          mimeType: inferPreviewMimeType(this.fileName || this.filePath)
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
          inferPreviewMimeType(this.fileName || this.filePath)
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

  private previewLinkNavOptions(): InAppLinkNavigationOptions {
    return {
      activeBotId: this.store.activeBotId,
      openSessionRouteOnSwitch: true
    };
  }

  private applyPreviewNonFileLinkResult(res: NonFileLinkResult): void {
    if (res.shouldClosePreview) {
      this.onClose();
    } else if (res.bannerMessage) {
      showHarmonySnackBar(this.getUIContext(), res.bannerMessage, res.isError);
    }
  }

  private handleMarkdownLink(url: string): void {
    const classified = classifyOpenLinkUrl(url);
    if (classified.kind === 'anchor') {
      return;
    }
    if (classified.kind === 'orca') {
      void openOrcaDeepLinkAsync(this.store, this.hostId, classified.normalizedUrl, this.previewLinkNavOptions())
        .then((res: NonFileLinkResult) => this.applyPreviewNonFileLinkResult(res));
      return;
    }
    if (classified.kind === 'bot-item') {
      void openBotItemLinkAsync(this.store, this.hostId, classified.targetId, this.previewLinkNavOptions())
        .then((res: NonFileLinkResult) => this.applyPreviewNonFileLinkResult(res));
      return;
    }
    if (classified.kind === 'bot-chat') {
      void openBotChatLinkAsync(
        this.store,
        this.hostId,
        classified.targetId,
        classified.secondaryId,
        this.previewLinkNavOptions()
      ).then((res: NonFileLinkResult) => this.applyPreviewNonFileLinkResult(res));
      return;
    }
    if (classified.kind === 'conversation') {
      void openConversationLinkAsync(
        this.store,
        this.hostId,
        classified.targetId,
        classified.secondaryId,
        this.previewLinkNavOptions()
      ).then((res: NonFileLinkResult) => this.applyPreviewNonFileLinkResult(res));
      return;
    }
    if (classified.kind === 'bot') {
      this.applyPreviewNonFileLinkResult(tryOpenBotProtocolLink(this.store, this.hostId, classified.targetId));
      return;
    }
    if (classified.kind === 'worktree') {
      this.applyPreviewNonFileLinkResult(tryOpenWorktreeLink(this.store, this.hostId, classified.targetId));
      return;
    }
    if (classified.kind === 'http' || classified.kind === 'external-scheme') {
      if (this.store.context) {
        void this.store.context.openLink(classified.normalizedUrl, { appLinkingOnly: false }).catch(() => {
          showHarmonySnackBar(this.getUIContext(), t('files.harmony.unsupportedLinkScheme'), true);
        });
      }
      return;
    }

    const target = this.sourceKind !== 'terminal-artifact'
      ? resolveMarkdownFileLinkTarget(url, this.filePath, this.fromChatAttachment)
      : null;
    if (target) {
      const parts = target.relativePath.split('/');
      const name = parts[parts.length - 1] || target.relativePath;
      this.onNavigateFile(target.relativePath, name);
      return;
    }
    if (classified.kind === 'local-file') {
      const client = this.resolveScopedClient();
      const cleaned = stripFileSchemeAndLocation(url);
      if (client && this.worktreeSelector && cleaned) {
        let resolveCwd = '';
        if (this.sourceKind === 'terminal-artifact' && this.filePath) {
          const normPath = this.filePath.replace(/\\/g, '/');
          const lastSlash = normPath.lastIndexOf('/');
          if (lastSlash > 0) {
            resolveCwd = normPath.slice(0, lastSlash);
          }
        }
        void resolveTerminalLinkDetailed(
          client,
          this.worktreeSelector,
          cleaned,
          resolveCwd ? { cwd: resolveCwd } : undefined
        ).then((outcome) => {
          if (outcome.status === 'file' && outcome.target) {
            this.onNavigateTarget(outcome.target);
            return;
          }
          if (outcome.status === 'directory') {
            if (openResolvedDirectoryRoute(this.store, this.hostId, outcome)) {
              this.onClose();
              return;
            }
          }
          if (outcome.status === 'not_found') {
            showHarmonySnackBar(
              this.getUIContext(),
              t('files.harmony.fileNotFound', buildI18nParams('name', linkFileNameFromPath(cleaned))),
              true
            );
            return;
          }
          showHarmonySnackBar(
            this.getUIContext(),
            outcome.errorMessage || t('files.harmony.unableToOpenFile'),
            true
          );
        });
        return;
      }
    }
    showHarmonySnackBar(this.getUIContext(), t('files.harmony.unsupportedLinkScheme'), true);
  }

  private confirmKindBadge(): string {
    if (this.previewKind === 'office') {
      return officeFormatLabel(this.fileName || this.filePath);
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

      if (!this.isFullscreen) {
        OrcaIconButton({
          symbol: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
          iconSize: OrcaIconSize.LG,
          buttonSize: 36,
          glass: true,
          a11yLabel: t('files.harmony.expandFullscreen'),
          onTap: () => {
            this.handleExpandFullscreen();
          }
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
          .onInterceptRequest((event) => {
            const reqUrl = event?.request?.getRequestUrl() ?? '';
            return this.interceptVirtualHtmlAsset(reqUrl);
          })
          .onLoadIntercept((event) => {
            const reqUrl = event?.data?.getRequestUrl() ?? '';
            if (isAllowedInteractiveHtmlRequestUrl(reqUrl)) {
              return false;
            }
            if (this.htmlInteractiveMode && reqUrl.startsWith(`${HTML_PREVIEW_VIRTUAL_ORIGIN}/`)) {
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
    if (this.previewKind === 'markdown' && !this.previewAsSource && !this.isLargeTextPaged) {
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
      CodeTextViewer({
        content: this.textContent,
        filePath: this.fileName || this.filePath,
        isDark: this.isDark,
        isLargePaged: this.isLargeTextPaged,
        pageOffset: this.textPageOffset,
        pageBytesRead: this.textPageBytesRead,
        totalBytes: this.textTotalBytes,
        hasPrevPage: this.textHasPrevPage,
        hasNextPage: this.textHasNextPage,
        pagingLoading: this.pagingLoading,
        onLoadPrevPage: () => {
          const prevOffset = Math.max(0, this.textPageOffset - LARGE_TEXT_PAGE_BYTES);
          void this.loadTextPageAt(prevOffset);
        },
        onLoadNextPage: () => {
          const nextOffset = this.textPageOffset + Math.max(1, this.textPageBytesRead);
          void this.loadTextPageAt(nextOffset);
        },
        onJumpToStart: () => {
          void this.loadTextPageAt(0);
        },
        onJumpToTail: () => {
          const tailOffset = computeLargeTextTailOffset(this.textTotalBytes, LARGE_TEXT_PAGE_BYTES);
          void this.loadTextPageAt(tailOffset);
        }
      })
    }
  }

  build() {
    Column({ space: getWindowMetrics().windowHeightCompact ? OrcaSpacing.XS : OrcaSpacing.SM }) {
      OrcaSheetHeader({
        title: this.fileName,
        cancelLabel: this.isFullscreen ? t('common.back') : t('common.close'),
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
          filePath: this.fileName || this.filePath,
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
    .padding({ top: this.isFullscreen ? getWindowMetrics().statusBarHeightVp : 0 })
  }
}
