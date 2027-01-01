import { common } from '@kit.AbilityKit';
import { camera, cameraPicker } from '@kit.CameraKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileIo } from '@kit.CoreFileKit';
import { PhotoPickerService, PhotoPickOptions, PickedAttachment } from './contracts';
import { extractFileName, inferMimeType } from './file-picker-service';

export class HarmonyPhotoPickerService implements PhotoPickerService {
  async pickMedia(options?: PhotoPickOptions): Promise<PickedAttachment[]> {
    try {
      const picker = new photoAccessHelper.PhotoViewPicker();
      const selectOptions = new photoAccessHelper.PhotoSelectOptions();
      selectOptions.MIMEType = options?.allowVideo
        ? photoAccessHelper.PhotoViewMIMETypes.IMAGE_VIDEO_TYPE
        : photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      selectOptions.maxSelectNumber = options?.maxSelectNumber ?? 4;

      const result = await picker.select(selectOptions);
      const uris = result.photoUris ?? [];
      const items: PickedAttachment[] = [];
      for (let i = 0; i < uris.length; i++) {
        const uri = uris[i];
        const name = extractFileName(uri);
        const mimeType = inferMimeType(name);
        const isVideo = mimeType.startsWith('video/');
        items.push({
          uri,
          name,
          mimeType,
          sizeBytes: this.measureSize(uri),
          kind: isVideo ? 'video' : 'image'
        });
      }
      return items;
    } catch {
      return [];
    }
  }

  async capturePhoto(context?: common.Context): Promise<PickedAttachment | null> {
    if (!context) {
      return null;
    }
    try {
      const profile: cameraPicker.PickerProfile = {
        cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK
      };
      const result = await cameraPicker.pick(
        context,
        [cameraPicker.PickerMediaType.PHOTO],
        profile
      );
      if (result.resultCode !== 0 || !result.resultUri) {
        return null;
      }
      const uri = result.resultUri;
      const name = extractFileName(uri) || `photo_${Date.now()}.jpg`;
      return {
        uri,
        name,
        mimeType: inferMimeType(name),
        sizeBytes: this.measureSize(uri),
        kind: 'image'
      };
    } catch {
      return null;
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
