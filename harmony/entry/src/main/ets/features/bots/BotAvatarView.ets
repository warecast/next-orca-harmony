import { BOT_MASCOTS } from '../../mobile/bot-mascots';
import { appLog } from '../../platform/diagnostic-log-service';
import { avatarCacheKey, botAvatarRegistry } from '../../state/BotAvatarRegistry';
import { PodPilotIcon } from '../../ui/icons/PodPilotIcon';

@ComponentV2
export struct BotAvatarView {
  @Param avatarUri: string = '';
  @Param hostId: string = '';
  @Param executionHostId: string = '';
  @Param uploadBotId: string = '';
  @Param avatarVersion: string = '';
  @Param mascot: string = '';
  @Param avatarColor: string = '';
  @Param avatarText: string = '';
  @Param avatarSize: number = 32;

  @Local private uriFailed: boolean = false;

  @Computed
  get effectiveAvatarUri(): string {
    if (this.uploadBotId && this.avatarVersion) {
      const key = avatarCacheKey(this.uploadBotId, this.avatarVersion, this.hostId, this.executionHostId);
      const regUri = botAvatarRegistry.uriByKey.get(key) ??
        botAvatarRegistry.getCachedUri(this.uploadBotId, this.avatarVersion, this.hostId, this.executionHostId);
      if (regUri) {
        return regUri;
      }
    }
    return this.avatarUri;
  }

  @Monitor('effectiveAvatarUri')
  private onAvatarUriChanged(): void {
    this.uriFailed = false;
  }

  private avatarCornerRadius(): number {
    return Math.max(10, Math.round(this.avatarSize * 0.34));
  }

  private resolvedMascotResource(): Resource | null {
    const raw = (this.mascot || '').trim();
    if (!raw) {
      return null;
    }
    const key = raw.startsWith('mascot:') ? raw.slice('mascot:'.length).trim() : raw;
    if (!key) {
      return null;
    }
    return BOT_MASCOTS[key] ?? BOT_MASCOTS[key.toUpperCase()] ?? null;
  }

  build() {
    if (this.effectiveAvatarUri && !this.uriFailed) {
      Image(this.effectiveAvatarUri)
        .width(this.avatarSize)
        .height(this.avatarSize)
        .borderRadius(this.avatarCornerRadius())
        .clip(true)
        .objectFit(ImageFit.Cover)
        .backgroundColor(this.avatarColor || $r('app.color.orca_grouped'))
        .onError((err: ImageError) => {
          appLog.warn(
            'OrcaAvatar',
            `image decode failed bot=${this.uploadBotId} uriPrefix=${this.effectiveAvatarUri.slice(0, 24)} msg=${err?.message ?? ''}`
          );
          this.uriFailed = true;
        })
    } else if (this.resolvedMascotResource() !== null) {
      Image(this.resolvedMascotResource() as Resource)
        .width(this.avatarSize)
        .height(this.avatarSize)
        .borderRadius(this.avatarCornerRadius())
        .clip(true)
        .objectFit(ImageFit.Cover)
        .backgroundColor(this.avatarColor || $r('app.color.orca_accent'))
    } else if (this.avatarText.trim().length > 0) {
      Text(this.avatarText)
        .width(this.avatarSize)
        .height(this.avatarSize)
        .textAlign(TextAlign.Center)
        .fontSize(Math.round(this.avatarSize * 0.58))
        .borderRadius(this.avatarCornerRadius())
        .fontColor($r('app.color.orca_muted'))
        .backgroundColor($r('app.color.orca_grouped'))
    } else if (this.avatarSize >= 28) {
      Stack({ alignContent: Alignment.Center }) {
        Image($r('app.media.ic_glass_bot'))
          .width(Math.max(22, Math.round(this.avatarSize * 0.92)))
          .height(Math.max(22, Math.round(this.avatarSize * 0.92)))
          .objectFit(ImageFit.Contain)
          .renderMode(ImageRenderMode.Original)
      }
      .width(this.avatarSize)
      .height(this.avatarSize)
      .borderRadius(this.avatarCornerRadius())
      .clip(true)
      .backgroundColor(this.avatarColor || $r('app.color.orca_grouped'))
    } else {
      Stack({ alignContent: Alignment.Center }) {
        PodPilotIcon({
          iconId: 'bot_ext',
          iconSize: Math.round(this.avatarSize * 0.56),
          iconColor: $r('app.color.orca_muted')
        })
      }
      .width(this.avatarSize)
      .height(this.avatarSize)
      .borderRadius(this.avatarCornerRadius())
      .backgroundColor(this.avatarColor || $r('app.color.orca_grouped'))
    }
  }
}
