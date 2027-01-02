import { common } from '@kit.AbilityKit';
import { common2D, drawing } from '@kit.ArkGraphics2D';
import { image } from '@kit.ImageKit';
import { resourceManager } from '@kit.LocalizationKit';
import { resolveAgentNotificationIcon } from '../mobile/agent-icons';
import {
  buildNotificationAvatarCacheKey,
  normalizeNotificationMascotKey,
  resolveNotificationAgentSurface
} from '../mobile/agent-icon-surface';
import { BOT_MASCOTS } from '../mobile/bot-mascots';

export { buildNotificationAvatarCacheKey, normalizeNotificationMascotKey };

export interface NotificationSubjectMeta {
  kind: 'bot' | 'agent';
  name: string;
  botId?: string;
  mascot?: string;
  avatarColor?: string;
  avatarUri?: string;
  agentType?: string;
}

const AVATAR_SIZE = 128;
const SQUIRCLE_RADIUS = 32;
const MAX_CACHE_ENTRIES = 32;

const DEFAULT_BOT_BG: common2D.Color = { alpha: 255, red: 37, green: 99, blue: 235 };

const RECT_FULL: common2D.Rect = { left: 0, top: 0, right: AVATAR_SIZE, bottom: AVATAR_SIZE };
const RECT_MASCOT: common2D.Rect = { left: 14, top: 14, right: 114, bottom: 114 };
const RECT_AGENT: common2D.Rect = { left: 24, top: 24, right: 104, bottom: 104 };

interface DecodedSourceAvatar {
  pixelMap: image.PixelMap;
  dstRect: common2D.Rect;
  usedFallback: boolean;
}

interface DecodedMediaRect {
  pixelMap: image.PixelMap;
  dstRect: common2D.Rect;
}

function detectResourceManagerDarkMode(context: common.Context): boolean {
  try {
    return context.resourceManager.getConfigurationSync().colorMode === resourceManager.ColorMode.DARK;
  } catch {
    return false;
  }
}

export function resolveAgentIconResource(rawAgent: string): Resource | null {
  return resolveAgentNotificationIcon(rawAgent) ?? null;
}

function fitRectInsideBox(srcWidth: number, srcHeight: number, box: common2D.Rect): common2D.Rect {
  if (srcWidth <= 0 || srcHeight <= 0) {
    return box;
  }
  const boxWidth = box.right - box.left;
  const boxHeight = box.bottom - box.top;
  const scale = Math.min(boxWidth / srcWidth, boxHeight / srcHeight);
  const drawWidth = Math.max(1, srcWidth * scale);
  const drawHeight = Math.max(1, srcHeight * scale);
  const left = box.left + (boxWidth - drawWidth) / 2;
  const top = box.top + (boxHeight - drawHeight) / 2;
  return {
    left: left,
    top: top,
    right: left + drawWidth,
    bottom: top + drawHeight
  };
}

function parseHexColor(hex: string | undefined, fallback: common2D.Color): common2D.Color {
  if (!hex) {
    return fallback;
  }
  const cleaned = hex.trim().replace(/^#/, '');
  if (!/^[0-9a-fA-F]{6}$/.test(cleaned)) {
    return fallback;
  }
  const red = parseInt(cleaned.slice(0, 2), 16);
  const green = parseInt(cleaned.slice(2, 4), 16);
  const blue = parseInt(cleaned.slice(4, 6), 16);
  return { alpha: 255, red: red, green: green, blue: blue };
}

export class NotificationAvatarComposer {
  private readonly cache: Map<string, image.PixelMap> = new Map();

  clearCache(): void {
    this.cache.forEach((pixelMap: image.PixelMap) => {
      pixelMap.release().catch(() => {});
    });
    this.cache.clear();
  }

  async compose(
    context: common.Context,
    meta: NotificationSubjectMeta | null,
    isDarkOverride?: boolean
  ): Promise<image.PixelMap | null> {
    if (!meta) {
      return null;
    }
    const isDark = isDarkOverride !== undefined ? isDarkOverride : detectResourceManagerDarkMode(context);
    const cacheKey = buildNotificationAvatarCacheKey(meta, isDark);
    const cached = this.cache.get(cacheKey);
    if (cached) {
      return cached;
    }

    let source: DecodedSourceAvatar | null = null;
    try {
      source = await this.loadSourcePixelMap(context, meta);
      if (!source) {
        return null;
      }

      const agentSurface = meta.kind === 'agent'
        ? resolveNotificationAgentSurface(meta.agentType ?? '', !source.usedFallback, isDark)
        : null;
      const surfaceBg: common2D.Color = agentSurface !== null
        ? {
          alpha: agentSurface.bg.alpha,
          red: agentSurface.bg.red,
          green: agentSurface.bg.green,
          blue: agentSurface.bg.blue
        }
        : parseHexColor(meta.avatarColor, DEFAULT_BOT_BG);

      const outOptions: image.InitializationOptions = {
        size: { width: AVATAR_SIZE, height: AVATAR_SIZE },
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        srcPixelFormat: image.PixelMapFormat.RGBA_8888,
        editable: true
      };
      const outPixelMap = await image.createPixelMap(new ArrayBuffer(AVATAR_SIZE * AVATAR_SIZE * 4), outOptions);

      const canvas = new drawing.Canvas(outPixelMap);
      const roundRect = new drawing.RoundRect(RECT_FULL, SQUIRCLE_RADIUS, SQUIRCLE_RADIUS);
      canvas.clipRoundRect(roundRect, drawing.ClipOp.INTERSECT, true);

      const brush = new drawing.Brush();
      brush.setAntiAlias(true);
      brush.setColor(surfaceBg);
      canvas.attachBrush(brush);
      canvas.drawRoundRect(roundRect);
      canvas.detachBrush();

      const sampling = new drawing.SamplingOptions(drawing.FilterMode.FILTER_MODE_LINEAR);
      canvas.drawImageRect(source.pixelMap, source.dstRect, sampling);

      if (agentSurface !== null) {
        const borderColor: common2D.Color = {
          alpha: agentSurface.border.alpha,
          red: agentSurface.border.red,
          green: agentSurface.border.green,
          blue: agentSurface.border.blue
        };
        const pen = new drawing.Pen();
        pen.setAntiAlias(true);
        pen.setStrokeWidth(2);
        pen.setColor(borderColor);
        canvas.attachPen(pen);
        canvas.drawRoundRect(roundRect);
        canvas.detachPen();
      }

      if (this.cache.size >= MAX_CACHE_ENTRIES) {
        const oldestKey = this.cache.keys().next().value as string | undefined;
        if (oldestKey) {
          const oldest = this.cache.get(oldestKey);
          this.cache.delete(oldestKey);
          if (oldest) {
            oldest.release().catch(() => {});
          }
        }
      }
      this.cache.set(cacheKey, outPixelMap);
      return outPixelMap;
    } catch {
      return null;
    } finally {
      if (source) {
        source.pixelMap.release().catch(() => {});
      }
    }
  }

  private async loadSourcePixelMap(
    context: common.Context,
    meta: NotificationSubjectMeta
  ): Promise<DecodedSourceAvatar | null> {
    if (meta.kind === 'bot') {
      const rawUri = (meta.avatarUri ?? '').trim();
      if (rawUri.startsWith('file://') || rawUri.startsWith('/')) {
        const fileAvatar = await this.decodeLocalUriPixelMap(rawUri, AVATAR_SIZE);
        if (fileAvatar) {
          return { pixelMap: fileAvatar, dstRect: RECT_FULL, usedFallback: false };
        }
      }
      const mascot = normalizeNotificationMascotKey(meta.mascot);
      if (mascot && BOT_MASCOTS[mascot]) {
        const mascotPixelMap = await this.decodeMediaResource(context, BOT_MASCOTS[mascot], RECT_MASCOT);
        if (mascotPixelMap) {
          return { pixelMap: mascotPixelMap.pixelMap, dstRect: mascotPixelMap.dstRect, usedFallback: false };
        }
      }
      const botFallback = await this.decodeMediaResource(context, $r('app.media.ic_pp_bot_ext'), RECT_AGENT);
      return botFallback ? { pixelMap: botFallback.pixelMap, dstRect: botFallback.dstRect, usedFallback: true } : null;
    }

    const agentIcon = resolveAgentIconResource(meta.agentType ?? '');
    if (agentIcon) {
      const agentPixelMap = await this.decodeMediaResource(context, agentIcon, RECT_AGENT);
      if (agentPixelMap) {
        return { pixelMap: agentPixelMap.pixelMap, dstRect: agentPixelMap.dstRect, usedFallback: false };
      }
    }
    const agentFallback = await this.decodeMediaResource(context, $r('app.media.ic_pp_agent_working'), RECT_AGENT);
    return agentFallback ? { pixelMap: agentFallback.pixelMap, dstRect: agentFallback.dstRect, usedFallback: true } : null;
  }

  private async decodeLocalUriPixelMap(rawUri: string, targetSize: number): Promise<image.PixelMap | null> {
    const filePath = rawUri.startsWith('file://') ? rawUri.slice('file://'.length) : rawUri;
    if (!filePath) {
      return null;
    }
    let imageSource: image.ImageSource | null = null;
    try {
      imageSource = image.createImageSource(filePath);
      return await imageSource.createPixelMap({
        desiredSize: { width: targetSize, height: targetSize }
      });
    } catch {
      return null;
    } finally {
      if (imageSource) {
        imageSource.release().catch(() => {});
      }
    }
  }

  private async decodeMediaResource(
    context: common.Context,
    resource: Resource,
    box: common2D.Rect
  ): Promise<DecodedMediaRect | null> {
    let imageSource: image.ImageSource | null = null;
    try {
      const bytes = await context.resourceManager.getMediaContent(resource.id);
      imageSource = image.createImageSource(
        bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength)
      );
      const info = await imageSource.getImageInfo();
      const dstRect = fitRectInsideBox(info.size.width, info.size.height, box);
      const targetWidth = Math.max(1, Math.round(dstRect.right - dstRect.left));
      const targetHeight = Math.max(1, Math.round(dstRect.bottom - dstRect.top));
      const pixelMap = await imageSource.createPixelMap({
        desiredSize: { width: targetWidth, height: targetHeight }
      });
      return { pixelMap: pixelMap, dstRect: dstRect };
    } catch {
      return null;
    } finally {
      if (imageSource) {
        imageSource.release().catch(() => {});
      }
    }
  }
}
