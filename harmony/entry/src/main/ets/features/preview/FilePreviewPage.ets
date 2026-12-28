import { ConfigurationConstant } from '@kit.AbilityKit';
import { AppStore } from '../../state/AppStore';
import { PreviewSourceKind } from './preview-types';
import { UniversalFilePreviewSheet } from './UniversalFilePreviewSheet';

@ComponentV2
export struct FilePreviewPage {
  @Param store: AppStore = new AppStore();
  @Param hostId: string = '';
  @Param worktreeSelector: string = '';
  @Param filePath: string = '';
  @Param fileName: string = '';
  @Param sourceKind: PreviewSourceKind = 'worktree';
  @Param grantId: string = '';
  @Param attachmentPath: string = '';
  @Param localFileUri: string = '';
  @Param fromChatAttachment: boolean = false;
  @Event onBack: () => void = () => {};

  @Local private activePath: string = '';
  @Local private activeName: string = '';
  @Local private activeSourceKind: PreviewSourceKind = 'worktree';
  @Local private activeGrantId: string = '';
  @Local private activeAttachmentPath: string = '';
  @Local private activeLocalFileUri: string = '';

  aboutToAppear(): void {
    this.activePath = this.filePath;
    this.activeName = this.fileName;
    this.activeSourceKind = this.sourceKind;
    this.activeGrantId = this.grantId;
    this.activeAttachmentPath = this.attachmentPath;
    this.activeLocalFileUri = this.localFileUri;
  }

  private isDarkTheme(): boolean {
    if (this.store.themeIndex === 2) {
      return true;
    }
    if (this.store.themeIndex === 1) {
      return false;
    }
    return this.store.context?.config?.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }

  build() {
    Column() {
      UniversalFilePreviewSheet({
        store: this.store,
        hostId: this.hostId,
        worktreeSelector: this.worktreeSelector,
        filePath: this.activePath,
        fileName: this.activeName,
        sourceKind: this.activeSourceKind,
        grantId: this.activeGrantId,
        attachmentPath: this.activeAttachmentPath,
        localFileUri: this.activeLocalFileUri,
        isDark: this.isDarkTheme(),
        fromChatAttachment: this.fromChatAttachment,
        isFullscreen: true,
        onClose: () => {
          this.onBack();
        },
        onNavigateFile: (relativePath: string, displayName: string) => {
          this.activeSourceKind = 'worktree';
          this.activePath = relativePath;
          this.activeName = displayName;
          this.activeGrantId = '';
          this.activeAttachmentPath = '';
          this.activeLocalFileUri = '';
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_background'))
  }
}
