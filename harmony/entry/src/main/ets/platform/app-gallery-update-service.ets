import { common } from '@kit.AbilityKit';
import { updateManager } from '@kit.AppGalleryKit';
import { AppGalleryUpdateService, AppGalleryUpdateStatus } from './contracts';

export class HarmonyAppGalleryUpdateService implements AppGalleryUpdateService {
  async checkForUpdate(context: common.UIAbilityContext | null): Promise<AppGalleryUpdateStatus> {
    if (!context) {
      return 'unavailable';
    }
    try {
      const result = await updateManager.checkAppUpdate(context);
      if (result.updateAvailable === updateManager.UpdateAvailableCode.LATER_VERSION_EXIST) {
        try {
          await updateManager.showUpdateDialog(context);
        } catch {
          // Still report available update even if the store dialog fails to present.
        }
        return 'update_available';
      }
      return 'up_to_date';
    } catch {
      // Sideloaded, unsigned, emulator, or missing AppGallery environments degrade cleanly.
      return 'unavailable';
    }
  }

  async checkSilently(context: common.UIAbilityContext | null): Promise<AppGalleryUpdateStatus> {
    if (!context) {
      return 'unavailable';
    }
    try {
      // Passive check only queries store status without presenting a prompt.
      const result = await updateManager.checkAppUpdate(context);
      return result.updateAvailable === updateManager.UpdateAvailableCode.LATER_VERSION_EXIST
        ? 'update_available'
        : 'up_to_date';
    } catch {
      return 'unavailable';
    }
  }
}
