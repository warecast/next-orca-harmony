import { pasteboard } from '@kit.BasicServicesKit';
import { PasteboardService } from './contracts';

export class HarmonyPasteboardService implements PasteboardService {
  async copyText(text: string): Promise<boolean> {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await pasteboard.getSystemPasteboard().setData(data);
      return true;
    } catch {
      return false;
    }
  }

  async readText(): Promise<string> {
    try {
      const board = pasteboard.getSystemPasteboard();
      const hasData = await board.hasData();
      if (!hasData) {
        return '';
      }
      const data = await board.getData();
      return data.getPrimaryText() ?? '';
    } catch {
      return '';
    }
  }

  async copyUri(uri: string, mimeType: string = pasteboard.MIMETYPE_TEXT_URI): Promise<boolean> {
    try {
      const data = pasteboard.createData(mimeType, uri);
      await pasteboard.getSystemPasteboard().setData(data);
      return true;
    } catch {
      return false;
    }
  }

  async hasText(): Promise<boolean> {
    try {
      const board = pasteboard.getSystemPasteboard();
      return await board.hasDataType(pasteboard.MIMETYPE_TEXT_PLAIN);
    } catch {
      return false;
    }
  }
}
