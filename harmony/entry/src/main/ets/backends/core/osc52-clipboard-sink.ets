import { pasteboard } from '@kit.BasicServicesKit';
import { Osc52ClipboardEvent } from './terminal-osc-observer';
import { decodeOsc52ClipboardText } from './osc52-clipboard';

/** Applies a validated OSC 52 write event to the HarmonyOS system pasteboard. */
export function applyOsc52ClipboardEvent(ev: Osc52ClipboardEvent): string {
  const decoded = decodeOsc52ClipboardText(ev.base64);
  if (decoded === null || decoded.length === 0) {
    return '';
  }
  try {
    const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, decoded);
    pasteboard.getSystemPasteboard().setDataSync(data);
    return decoded;
  } catch {
    return '';
  }
}
