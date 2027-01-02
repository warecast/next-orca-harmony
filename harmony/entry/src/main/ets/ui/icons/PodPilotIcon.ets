import { appAccent } from '../AppAccentTheme';
import { AppIconSize } from '../AppTheme';
import { PodPilotIconId, resolvePodPilotIcon } from './AppIconRegistry';

export type PodPilotIconMode = 'vector' | 'symbol';

/**
 * Unified icon renderer for PodPilot's clean-room vector icon set (`ic_pp_*.svg`),
 * with automatic HarmonyOS SymbolGlyph fallback when `mode === 'symbol'`.
 */
@ComponentV2
export struct PodPilotIcon {
  @Param iconId: PodPilotIconId = 'pulse';
  @Param iconSize: number = AppIconSize.LG;
  @Param iconColor: ResourceColor | null = null;
  @Param selected: boolean = false;
  @Param mode: PodPilotIconMode = 'vector';

  private effectiveSize(): number {
    return Math.max(AppIconSize.MIN_FRAME, this.iconSize);
  }

  private effectiveColor(): ResourceColor {
    if (this.iconColor !== null) {
      return this.iconColor;
    }
    return this.selected ? appAccent.accent : $r('app.color.orca_foreground');
  }

  build() {
    if (this.mode === 'symbol') {
      SymbolGlyph(this.selected
        ? resolvePodPilotIcon(this.iconId).selectedSymbol
        : resolvePodPilotIcon(this.iconId).symbol)
        .fontSize(this.effectiveSize())
        .fontColor([this.effectiveColor()])
        .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
    } else {
      Image(resolvePodPilotIcon(this.iconId).media)
        .width(this.effectiveSize())
        .height(this.effectiveSize())
        .objectFit(ImageFit.Contain)
        .renderMode(ImageRenderMode.Template)
        .fillColor(this.effectiveColor())
        .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
    }
  }
}
