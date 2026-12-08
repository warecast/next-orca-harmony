import { window } from '@kit.ArkUI';
import { KeepAwakeService } from './contracts';

export class HarmonyKeepAwakeService implements KeepAwakeService {
  private mainWindow: window.Window | null = null;
  private enabled: boolean = false;

  attachWindow(win: window.Window): void {
    this.mainWindow = win;
    if (this.enabled) {
      this.mainWindow.setWindowKeepScreenOn(true).catch(() => {});
    }
  }

  isKeepScreenOn(): boolean {
    return this.enabled;
  }

  async setKeepScreenOn(enabled: boolean): Promise<boolean> {
    this.enabled = enabled;
    if (!this.mainWindow) {
      return false;
    }
    try {
      await this.mainWindow.setWindowKeepScreenOn(enabled);
      return true;
    } catch {
      return false;
    }
  }
}
