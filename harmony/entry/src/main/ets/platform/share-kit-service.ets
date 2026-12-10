import { common } from '@kit.AbilityKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { systemShare } from '@kit.ShareKit';
import { t } from '../i18n/harmony-i18n';
import {
  KitOperationResult,
  ShareFilePayload,
  ShareKitService,
  ShareTextPayload
} from './contracts';

const MAX_SHARE_TEXT_CHARS = 60000;

function clipShareDescription(content: string): string {
  const singleLine = content.replace(/\s+/g, ' ').trim();
  if (singleLine.length <= 120) {
    return singleLine;
  }
  return `${singleLine.slice(0, 119).trimEnd()}…`;
}

export class HarmonyShareKitService implements ShareKitService {
  private context: common.UIAbilityContext | null = null;

  setContext(context: common.UIAbilityContext): void {
    this.context = context;
  }

  async shareText(payload: ShareTextPayload): Promise<KitOperationResult> {
    if (!this.context) {
      return { ok: false, message: t('platform.share.notInitialized') };
    }
    try {
      const safeContent = payload.text.length > MAX_SHARE_TEXT_CHARS
        ? `${payload.text.slice(0, MAX_SHARE_TEXT_CHARS - 1).trimEnd()}…`
        : payload.text;
      const safeDescription = (payload.description || '').trim() || clipShareDescription(safeContent);
      const record: systemShare.SharedRecord = {
        utd: utd.UniformDataType.PLAIN_TEXT,
        content: safeContent,
        title: payload.title,
        label: 'TEXT',
        description: safeDescription
      };
      const sharedData = new systemShare.SharedData(record);
      const controller = new systemShare.ShareController(sharedData);
      await controller.show(this.context, {
        previewMode: systemShare.SharePreviewMode.DEFAULT,
        selectionMode: systemShare.SelectionMode.SINGLE
      });
      return { ok: true, message: t('platform.share.panelOpened') };
    } catch (err) {
      const error = err as BusinessError;
      return {
        ok: false,
        message: error.message || t('platform.share.openFailed'),
        code: error.code
      };
    }
  }

  async shareFile(payload: ShareFilePayload): Promise<KitOperationResult> {
    if (!this.context) {
      return { ok: false, message: t('platform.share.notInitialized') };
    }
    try {
      const utdType = resolveUtdFromMime(payload.mimeType);
      const record: systemShare.SharedRecord = {
        utd: utdType,
        uri: payload.fileUri,
        title: payload.title,
        label: 'FILE',
        description: payload.description || ''
      };
      const sharedData = new systemShare.SharedData(record);
      const controller = new systemShare.ShareController(sharedData);
      await controller.show(this.context, {
        previewMode: systemShare.SharePreviewMode.DETAIL,
        selectionMode: systemShare.SelectionMode.SINGLE
      });
      return { ok: true, message: t('platform.share.filePanelOpened') };
    } catch (err) {
      const error = err as BusinessError;
      return {
        ok: false,
        message: error.message || t('platform.share.fileOpenFailed'),
        code: error.code
      };
    }
  }
}

function resolveUtdFromMime(mimeType: string): string {
  try {
    const typeId = utd.getUniformDataTypeByMIMEType(mimeType);
    if (typeId) {
      return typeId;
    }
  } catch {
    // fallback below
  }
  if (mimeType === 'application/pdf') {
    return utd.UniformDataType.PDF;
  }
  if (mimeType.startsWith('image/')) {
    return utd.UniformDataType.IMAGE;
  }
  if (mimeType.startsWith('text/')) {
    return utd.UniformDataType.PLAIN_TEXT;
  }
  return utd.UniformDataType.FILE;
}
