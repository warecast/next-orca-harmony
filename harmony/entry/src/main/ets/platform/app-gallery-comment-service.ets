import { common } from '@kit.AbilityKit';
import { commentManager } from '@kit.AppGalleryKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { mapAppGalleryCommentErrorCode } from './app-gallery-comment-policy';
import { AppGalleryCommentService, AppGalleryCommentStatus } from './contracts';

function isCommentDialogSupported(): boolean {
  try {
    return canIUse('SystemCapability.AppGalleryService.Distribution.Comment');
  } catch {
    return false;
  }
}

export class HarmonyAppGalleryCommentService implements AppGalleryCommentService {
  async showCommentDialog(context: common.UIAbilityContext | null): Promise<AppGalleryCommentStatus> {
    if (!context || !isCommentDialogSupported()) {
      return 'unavailable';
    }
    try {
      await commentManager.showCommentDialog(context);
      return 'shown';
    } catch (err) {
      const bErr = err as BusinessError;
      return mapAppGalleryCommentErrorCode(bErr?.code);
    }
  }
}
