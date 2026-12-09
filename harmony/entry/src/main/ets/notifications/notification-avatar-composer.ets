import { common } from '@kit.AbilityKit';
import { common2D, drawing } from '@kit.ArkGraphics2D';
import { image } from '@kit.ImageKit';
import { AGENT_ICONS } from '../mobile/agent-icons';
import { BOT_MASCOTS } from '../mobile/bot-mascots';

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
const AGENT_SURFACE_BG: common2D.Color = { alpha: 255, red: 243, green: 244, blue: 246 };
const AGENT_BORDER_COLOR: common2D.Color = { alpha: 255, red: 229, green: 231, blue: 235 };

const RECT_FULL: common2D.Rect = { left: 0, top: 0, right: AVATAR_SIZE, bottom: AVATAR_SIZE };
const RECT_MASCOT: common2D.Rect = { left: 14, top: 14, right: 114, bottom: 114 };
const RECT_AGENT: common2D.Rect = { left: 24, top: 24, right: 104, bottom: 104 };

interface DecodedSourceAvatar {
  pixelMap: image.PixelMap;
  dstRect: common2D.Rect;
}

export function resolveAgentIconResource(rawAgent: string): Resource | null {
  const key = rawAgent.trim().toLowerCase();
  if (!key) {
    return null;
  }
  const direct = AGENT_ICONS[key];
  if (direct) {
    return direct;
  }
  const stripped = key.replace(/\d+$/, '');
  return AGENT_ICONS[stripped] ?? null;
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

function cacheKeyForSubject(meta: NotificationSubjectMeta): string {
  if (meta.kind === 'bot') {
    const uri = (meta.avatarUri ?? '').trim();
    if (uri.length > 0) {
      return `bot:uri:${uri}`;
    }
    const mascot = (meta.mascot ?? '').trim();
    const color = (meta.avatarColor ?? '').trim().toLowerCase();
    return `bot:mascot:${mascot || 'default'}:${color || 'default'}`;
  }
  const agent = (meta.agentType ?? '').trim().toLowerCase();
  return `agent:${agent || 'default'}`;
}

export class NotificationAvatarComposer {
  private readonly cache: Map<string, image.PixelMap> = new Map();

  async compose(context: common.Context, meta: NotificationSubjectMeta | null): Promise<image.PixelMap | null> {
    if (!meta) {
      return null;
    }
    const cacheKey = cacheKeyForSubject(meta);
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
      brush.setColor(
        meta.kind === 'bot'
          ? parseHexColor(meta.avatarColor, DEFAULT_BOT_BG)
          : AGENT_SURFACE_BG
      );
      canvas.attachBrush(brush);
      canvas.drawRoundRect(roundRect);
      canvas.detachBrush();

      const sampling = new drawing.SamplingOptions(drawing.FilterMode.FILTER_MODE_LINEAR);
      canvas.drawImageRect(source.pixelMap, source.dstRect, sampling);

      if (meta.kind === 'agent') {
        const pen = new drawing.Pen();
        pen.setAntiAlias(true);
        pen.setStrokeWidth(2);
        pen.setColor(AGENT_BORDER_COLOR);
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
          return { pixelMap: fileAvatar, dstRect: RECT_FULL };
        }
      }
      const mascot = (meta.mascot ?? '').trim();
      if (mascot && BOT_MASCOTS[mascot]) {
        const mascotPixelMap = await this.decodeMediaResource(context, BOT_MASCOTS[mascot], 100);
        if (mascotPixelMap) {
          return { pixelMap: mascotPixelMap, dstRect: RECT_MASCOT };
        }
      }
      const botFallback = await this.decodeMediaResource(context, $r('app.media.orca_bot'), 80);
      return botFallback ? { pixelMap: botFallback, dstRect: RECT_AGENT } : null;
    }

    const agentIcon = resolveAgentIconResource(meta.agentType ?? '');
    if (agentIcon) {
      const agentPixelMap = await this.decodeMediaResource(context, agentIcon, 80);
      if (agentPixelMap) {
        return { pixelMap: agentPixelMap, dstRect: RECT_AGENT };
      }
    }
    const agentFallback = await this.decodeMediaResource(context, $r('app.media.orca_chat'), 80);
    return agentFallback ? { pixelMap: agentFallback, dstRect: RECT_AGENT } : null;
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
    targetSize: number
  ): Promise<image.PixelMap | null> {
    let imageSource: image.ImageSource | null = null;
    try {
      const bytes = await context.resourceManager.getMediaContent(resource.id);
      imageSource = image.createImageSource(
        bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength)
      );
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
}
