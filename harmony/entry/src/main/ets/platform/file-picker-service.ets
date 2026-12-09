import { common } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { t } from '../i18n/harmony-i18n';
import {
  MOBILE_PICKED_FILE_MAX_BYTES,
  mobilePickedFileFallbackName
} from '../mobile/orca-mobile';
import { fromUtf8, toBase64, utf8 } from '../security/byte-codec';
import { buildI18nParams } from '../state/SettingsState';
import {
  DocumentPickOptions,
  DocumentSaveOptions,
  FilePickerService,
  PickedAttachment,
  SaveDocumentResult
} from './contracts';

const DEFAULT_MAX_READ_BYTES = MOBILE_PICKED_FILE_MAX_BYTES;

export class HarmonyFilePickerService implements FilePickerService {
  private context: common.UIAbilityContext | null = null;

  setContext(context: common.UIAbilityContext): void {
    this.context = context;
  }

  async pickDocuments(options?: DocumentPickOptions): Promise<PickedAttachment[]> {
    if (!this.context) {
      return [];
    }
    try {
      const documentPicker = new picker.DocumentViewPicker(this.context);
      const selectOptions = new picker.DocumentSelectOptions();
      selectOptions.maxSelectNumber = options?.maxSelectNumber ?? 5;
      if (options?.fileSuffixFilters && options.fileSuffixFilters.length > 0) {
        selectOptions.fileSuffixFilters = options.fileSuffixFilters;
      }
      const uris = await documentPicker.select(selectOptions);
      const items: PickedAttachment[] = [];
      for (let i = 0; i < uris.length; i++) {
        const uri = uris[i];
        const name = extractFileName(uri);
        const sizeBytes = this.measureSize(uri);
        items.push({
          uri,
          name,
          mimeType: inferMimeType(name),
          sizeBytes,
          kind: 'file'
        });
      }
      return items;
    } catch {
      return [];
    }
  }

  async saveDocument(options: DocumentSaveOptions): Promise<SaveDocumentResult> {
    if (!this.context) {
      return { ok: false, uri: '', message: t('platform.filePicker.notInitialized') };
    }
    try {
      const documentPicker = new picker.DocumentViewPicker(this.context);
      const saveOptions = new picker.DocumentSaveOptions();
      saveOptions.newFileNames = [options.suggestedFileName || 'orca-export.txt'];
      const uris = await documentPicker.save(saveOptions);
      if (!uris || uris.length === 0) {
        return { ok: false, uri: '', message: t('platform.filePicker.saveCancelled') };
      }
      const targetUri = uris[0];
      const file = fileIo.openSync(targetUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      try {
        const bytes = utf8(options.content);
        let written = 0;
        while (written < bytes.byteLength) {
          const chunkWritten = fileIo.writeSync(file.fd, bytes.buffer, {
            offset: bytes.byteOffset + written,
            length: bytes.byteLength - written
          });
          if (chunkWritten <= 0) {
            throw new Error(t('platform.filePicker.saveFailed'));
          }
          written += chunkWritten;
        }
      } finally {
        try {
          fileIo.closeSync(file);
        } catch {
          // Ignore file close cleanup failure
        }
      }
      return { ok: true, uri: targetUri, message: t('platform.filePicker.saved') };
    } catch (err) {
      const error = err as BusinessError;
      return { ok: false, uri: '', message: error.message || t('platform.filePicker.saveFailed') };
    }
  }

  async readFileAsText(uri: string, maxBytes: number = DEFAULT_MAX_READ_BYTES): Promise<string> {
    const bytes = this.readBytes(uri, maxBytes);
    return fromUtf8(bytes);
  }

  async readFileAsBase64(uri: string, maxBytes: number = DEFAULT_MAX_READ_BYTES): Promise<string> {
    const bytes = this.readBytes(uri, maxBytes);
    return toBase64(bytes);
  }

  private readBytes(uri: string, maxBytes: number): Uint8Array {
    let file: fileIo.File | null = null;
    try {
      file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      const stat = fileIo.statSync(file.fd);
      if (stat.size > maxBytes) {
        const limitMb = Math.max(1, Math.floor(maxBytes / (1024 * 1024)));
        throw new Error(t('platform.filePicker.sizeExceeded', buildI18nParams('limitMb', limitMb)));
      }
      const length = stat.size;
      if (length <= 0) {
        return new Uint8Array(0);
      }
      const buffer = new ArrayBuffer(length);
      const readLen = fileIo.readSync(file.fd, buffer);
      return new Uint8Array(buffer, 0, Math.max(0, readLen));
    } catch (err) {
      if (err instanceof Error) {
        throw err;
      }
      const bizErr = err as BusinessError;
      throw new Error(bizErr.message || t('platform.filePicker.saveFailed'));
    } finally {
      if (file) {
        try {
          fileIo.closeSync(file);
        } catch {
          // Ignore file close cleanup failure
        }
      }
    }
  }

  private measureSize(uri: string): number {
    try {
      const file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      try {
        return fileIo.statSync(file.fd).size;
      } finally {
        fileIo.closeSync(file);
      }
    } catch {
      return 0;
    }
  }
}

export function extractFileName(uri: string, mimeType: string = ''): string {
  const decoded = safeDecode(uri);
  const slashIndex = decoded.lastIndexOf('/');
  const raw = slashIndex >= 0 ? decoded.slice(slashIndex + 1) : decoded;
  if (raw) {
    return raw;
  }
  return mimeType ? mobilePickedFileFallbackName(mimeType, 1) : 'attachment';
}

function safeDecode(input: string): string {
  try {
    return decodeURIComponent(input);
  } catch {
    return input;
  }
}

export function inferMimeType(fileName: string): string {
  const lower = fileName.toLowerCase();
  if (lower.endsWith('.png')) { return 'image/png'; }
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) { return 'image/jpeg'; }
  if (lower.endsWith('.webp')) { return 'image/webp'; }
  if (lower.endsWith('.gif')) { return 'image/gif'; }
  if (lower.endsWith('.pdf')) { return 'application/pdf'; }
  if (lower.endsWith('.json')) { return 'application/json'; }
  if (lower.endsWith('.md')) { return 'text/markdown'; }
  if (lower.endsWith('.txt') || lower.endsWith('.log')) { return 'text/plain'; }
  if (lower.endsWith('.ts') || lower.endsWith('.ets') || lower.endsWith('.js')) { return 'text/plain'; }
  if (lower.endsWith('.mp4')) { return 'video/mp4'; }
  return 'application/octet-stream';
}
