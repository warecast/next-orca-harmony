import { common, Want, wantConstant } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { filePreview } from '@kit.PreviewKit';
import { t } from '../i18n/harmony-i18n';
import {
  FilePreviewKitService,
  FilePreviewOpenPayload,
  FilePreviewOpenResult
} from './contracts';

export class HarmonyFilePreviewKitService implements FilePreviewKitService {
  private context: common.UIAbilityContext | null = null;

  setContext(context: common.UIAbilityContext): void {
    this.context = context;
  }

  async canPreview(fileUri: string): Promise<boolean> {
    if (!this.context || !fileUri) {
      return false;
    }
    try {
      return await filePreview.canPreview(this.context, fileUri);
    } catch {
      return false;
    }
  }

  async openPreview(payload: FilePreviewOpenPayload): Promise<FilePreviewOpenResult> {
    if (!this.context) {
      return {
        ok: false,
        method: 'none',
        message: t('files.harmony.unableToOpenFile')
      };
    }
    if (!payload.fileUri) {
      return {
        ok: false,
        method: 'none',
        message: t('files.harmony.unableToOpenFile')
      };
    }
    try {
      const supported = await this.canPreview(payload.fileUri);
      if (!supported) {
        return {
          ok: false,
          method: 'none',
          message: t('files.harmony.systemPreviewUnsupported')
        };
      }
      const previewInfo: filePreview.PreviewInfo = {
        title: payload.title || undefined,
        uri: payload.fileUri,
        mimeType: payload.mimeType || ''
      };
      await filePreview.openPreview(this.context, previewInfo);
      return {
        ok: true,
        method: 'preview-kit',
        message: ''
      };
    } catch (err) {
      const error = err as BusinessError;
      return {
        ok: false,
        method: 'none',
        message: error.message || t('files.harmony.systemPreviewFailed'),
        code: error.code
      };
    }
  }

  async openWithExternalApp(payload: FilePreviewOpenPayload): Promise<FilePreviewOpenResult> {
    if (!this.context || !payload.fileUri) {
      return {
        ok: false,
        method: 'none',
        message: t('files.harmony.unableToOpenFile')
      };
    }
    try {
      const want: Want = {
        action: 'ohos.want.action.viewData',
        uri: payload.fileUri,
        type: payload.mimeType || '*/*',
        flags: wantConstant.Flags.FLAG_AUTH_READ_URI_PERMISSION
      };
      await this.context.startAbility(want);
      return {
        ok: true,
        method: 'external-want',
        message: ''
      };
    } catch (err) {
      const error = err as BusinessError;
      return {
        ok: false,
        method: 'none',
        message: error.message || t('files.harmony.externalOpenFailed'),
        code: error.code
      };
    }
  }

  async openPreviewOrExternal(payload: FilePreviewOpenPayload): Promise<FilePreviewOpenResult> {
    const previewRes = await this.openPreview(payload);
    if (previewRes.ok) {
      return previewRes;
    }
    const externalRes = await this.openWithExternalApp(payload);
    if (externalRes.ok) {
      return externalRes;
    }
    return {
      ok: false,
      method: 'none',
      message: previewRes.message || externalRes.message || t('files.harmony.unableToOpenFile'),
      code: externalRes.code ?? previewRes.code
    };
  }
}
