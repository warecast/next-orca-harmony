import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { generateBarcode, scanBarcode, scanCore } from '@kit.ScanKit';
import { t } from '../i18n/harmony-i18n';
import { QrGenerateResult, ScanKitService, ScanQrResult } from './contracts';

export class HarmonyScanKitService implements ScanKitService {
  async scanQrCode(context: common.UIAbilityContext): Promise<ScanQrResult> {
    try {
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: true
      };
      const result = await scanBarcode.startScanForResult(context, options);
      const text = result.originalValue ?? '';
      if (!text) {
        return {
          ok: false,
          cancelled: true,
          text: '',
          message: t('platform.scan.noContent')
        };
      }
      return {
        ok: true,
        cancelled: false,
        text,
        message: t('platform.scan.success')
      };
    } catch (err) {
      const error = err as BusinessError;
      const cancelled = error.code === 1000500002;
      return {
        ok: false,
        cancelled,
        text: '',
        message: cancelled ? t('platform.scan.cancelled') : (error.message || t('platform.scan.failed'))
      };
    }
  }

  async generateQrPixelMap(content: string, sizePx: number = 480): Promise<QrGenerateResult> {
    if (!content.trim()) {
      return {
        ok: false,
        pixelMap: null,
        message: t('platform.scan.emptyContent')
      };
    }
    try {
      const side = Math.max(200, Math.min(1024, Math.round(sizePx)));
      const options: generateBarcode.CreateOptions = {
        scanType: scanCore.ScanType.QR_CODE,
        width: side,
        height: side
      };
      const pixelMap = await generateBarcode.createBarcode(content, options);
      return {
        ok: true,
        pixelMap,
        message: t('platform.scan.generated')
      };
    } catch (err) {
      const error = err as BusinessError;
      return {
        ok: false,
        pixelMap: null,
        message: error.message || t('platform.scan.generateFailed')
      };
    }
  }
}
