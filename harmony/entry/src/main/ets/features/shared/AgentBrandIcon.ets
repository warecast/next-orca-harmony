import { resolveAgentAvatarIcon, resolveAgentCompactIcon } from '../../mobile/agent-icons';
import {
  AgentIconPolicy,
  canTintAgentCompactOnPrimary,
  isOpenCodeAgent,
  resolveAgentCardPlateBg,
  resolveAgentIconPolicy,
  shouldHideAgentCompactMark
} from '../../mobile/agent-icon-surface';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct AgentBrandIcon {
  @Param agentId: string = '';
  @Param iconSize: number = 16;
  @Param iconRadius: number = 3;
  @Param onPrimary: boolean = false;
  @Param role: 'compact' | 'avatar' = 'compact';

  @Computed
  private get iconPolicy(): AgentIconPolicy {
    return resolveAgentIconPolicy(this.agentId);
  }

  @Computed
  private get resolvedIcon(): Resource | undefined {
    if (this.agentId.length === 0) {
      return undefined;
    }
    return this.role === 'avatar'
      ? resolveAgentAvatarIcon(this.agentId)
      : resolveAgentCompactIcon(this.agentId);
  }

  @Computed
  private get hideCompactMark(): boolean {
    return this.role === 'compact' &&
      shouldHideAgentCompactMark(this.agentId, this.iconSize, this.onPrimary);
  }

  @Computed
  private get tintOnPrimary(): boolean {
    return this.role === 'compact' &&
      this.onPrimary &&
      canTintAgentCompactOnPrimary(this.agentId);
  }

  @Computed
  private get plateBg(): string {
    return this.agentId.length > 0 ? resolveAgentCardPlateBg(this.agentId, appAccent.isDark) : '';
  }

  private renderWidth(): number {
    return isOpenCodeAgent(this.agentId)
      ? Math.max(1, Math.round(this.iconSize * 0.8))
      : this.iconSize;
  }

  build() {
    if (this.resolvedIcon !== undefined && !this.hideCompactMark) {
      if (this.tintOnPrimary) {
        Image(this.resolvedIcon as Resource)
          .width(this.renderWidth())
          .height(this.iconSize)
          .objectFit(ImageFit.Contain)
          .renderMode(ImageRenderMode.Template)
          .fillColor($r('app.color.orca_button_primary_fg'))
          .accessibilityText(this.agentId)
      } else if (this.iconPolicy === 'trial') {
        Image(this.resolvedIcon as Resource)
          .width(this.renderWidth())
          .height(this.iconSize)
          .objectFit(ImageFit.Contain)
          .renderMode(ImageRenderMode.Original)
          .borderRadius(0)
          .accessibilityText(this.agentId)
      } else if (this.plateBg.length > 0) {
        Stack({ alignContent: Alignment.Center }) {
          Image(this.resolvedIcon as Resource)
            .width(this.iconSize)
            .height(this.iconSize)
            .objectFit(ImageFit.Contain)
            .borderRadius(this.iconRadius)
        }
        .width(this.iconSize + 4)
        .height(this.iconSize + 4)
        .borderRadius(Math.max(4, this.iconRadius + 1))
        .backgroundColor(this.plateBg)
        .accessibilityText(this.agentId)
      } else {
        Image(this.resolvedIcon as Resource)
          .width(this.iconSize)
          .height(this.iconSize)
          .objectFit(ImageFit.Contain)
          .borderRadius(this.iconRadius)
          .accessibilityText(this.agentId)
      }
    }
  }
}
