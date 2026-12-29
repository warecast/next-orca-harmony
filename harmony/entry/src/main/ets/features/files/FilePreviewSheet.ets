import { AppStore } from '../../state/AppStore';
import { ResolvedTerminalPreviewTarget } from '../preview/preview-cache-service';
import { PreviewSourceKind } from '../preview/preview-types';
import { UniversalFilePreviewSheet } from '../preview/UniversalFilePreviewSheet';

@ComponentV2
export struct FilePreviewSheet {
  @Param store: AppStore = new AppStore();
  @Param hostId: string = '';
  @Param worktreeSelector: string = '';
  @Param filePath: string = '';
  @Param fileName: string = '';
  @Param sourceKind: PreviewSourceKind = 'worktree';
  @Param grantId: string = '';
  @Param isDark: boolean = false;
  @Param fromChatAttachment: boolean = false;
  @Event onClose: () => void = () => {};
  @Event onNavigateFile: (relativePath: string, displayName: string) => void = () => {};
  @Event onNavigateTarget: (target: ResolvedTerminalPreviewTarget) => void = () => {};

  build() {
    UniversalFilePreviewSheet({
      store: this.store,
      hostId: this.hostId,
      worktreeSelector: this.worktreeSelector,
      filePath: this.filePath,
      fileName: this.fileName,
      sourceKind: this.sourceKind,
      grantId: this.grantId,
      isDark: this.isDark,
      fromChatAttachment: this.fromChatAttachment,
      onClose: () => {
        this.onClose();
      },
      onNavigateFile: (relativePath: string, displayName: string) => {
        this.onNavigateFile(relativePath, displayName);
      },
      onNavigateTarget: (target: ResolvedTerminalPreviewTarget) => {
        this.onNavigateTarget(target);
      }
    })
  }
}
