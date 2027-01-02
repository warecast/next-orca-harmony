import { appIconPreviewResource } from '../platform/app-icon-service';
import { appAccent } from './AppAccentTheme';
import { PodPilotIconId, resolvePodPilotGlassMedia } from './icons/AppIconRegistry';
import { PodPilotIcon } from './icons/PodPilotIcon';

export type GlassIconVariant = 'hero' | 'vivid' | 'tinted' | 'muted' | 'destructive';
export type GlassArtBackdrop = 'none' | 'subtle';
export type GlassIconRenderMode = 'auto' | 'single' | 'hierarchical' | 'multicolor';
export type GlassIconEffect = 'none' | 'appear' | 'bounce' | 'pulse' | 'hierarchical';

@ComponentV2
export struct PodPilotGlassIcon {
  @Param symbol: Resource | null = null;
  @Param image: Resource | null = null;
  @Param iconId: PodPilotIconId | null = null;
  @Param badgeSize: number = 32;
  @Param glyphSize: number = 0;
  @Param variant: GlassIconVariant = 'tinted';
  @Param iconColor: ResourceColor | null = null;
  @Param showGlow: boolean = false;
  @Param renderMode: GlassIconRenderMode = 'auto';
  @Param effect: GlassIconEffect = 'none';
  @Param effectTrigger: number = -1;
  @Param effectActive: boolean = false;
  @Param preferGlassArt: boolean = true;
  @Param glassBackdrop: GlassArtBackdrop = 'none';

  @Local private appearTrigger: number = -1;

  private cornerRadius(): number {
    return Math.max(8, Math.round(this.badgeSize * 0.28));
  }

  private effectiveGlyphSize(): number {
    return this.glyphSize > 0 ? this.glyphSize : Math.round(this.badgeSize * 0.52);
  }

  private resolvedGlassMedia(): Resource | null {
    if (
      this.iconId !== null &&
      this.preferGlassArt &&
      this.badgeSize >= 28 &&
      this.variant !== 'destructive'
    ) {
      return resolvePodPilotGlassMedia(this.iconId);
    }
    return null;
  }

  private effectiveGlassArtSize(): number {
    if (this.glassBackdrop === 'none') {
      return this.badgeSize;
    }
    return Math.max(22, Math.round(this.badgeSize * 0.9));
  }

  @Builder
  private glassArtContent() {
    if (this.resolvedGlassMedia() !== null) {
      Image(this.resolvedGlassMedia()!)
        .width(this.effectiveGlassArtSize())
        .height(this.effectiveGlassArtSize())
        .objectFit(ImageFit.Contain)
        .renderMode(ImageRenderMode.Original)
    }
  }

  private coreSize(): number {
    return Math.round(this.badgeSize * 0.56);
  }

  private coreRadius(): number {
    return Math.round(this.coreSize() * 0.28);
  }

  private resolvedRenderingStrategy(): SymbolRenderingStrategy {
    if (this.renderMode === 'single') {
      return SymbolRenderingStrategy.SINGLE;
    }
    if (this.renderMode === 'multicolor') {
      return SymbolRenderingStrategy.MULTIPLE_COLOR;
    }
    return SymbolRenderingStrategy.MULTIPLE_OPACITY;
  }

  private resolvedFontColors(primary: ResourceColor): ResourceColor[] {
    if (this.renderMode === 'multicolor') {
      return [primary, appAccent.accentSecondary];
    }
    return [primary];
  }

  private resolvedGlyphWeight(): FontWeight {
    return (this.variant === 'vivid' || this.variant === 'hero') ? FontWeight.Medium : FontWeight.Regular;
  }

  @Builder
  private glyphContent(color: ResourceColor) {
    if (this.iconId !== null) {
      PodPilotIcon({
        iconId: this.iconId,
        iconSize: this.effectiveGlyphSize(),
        iconColor: color
      })
    } else if (this.symbol !== null) {
      if (this.effect === 'bounce') {
        SymbolGlyph(this.symbol)
          .fontSize(this.effectiveGlyphSize())
          .fontWeight(this.resolvedGlyphWeight())
          .renderingStrategy(this.resolvedRenderingStrategy())
          .fontColor(this.resolvedFontColors(color))
          .symbolEffect(new BounceSymbolEffect(EffectScope.LAYER, EffectDirection.UP), this.effectTrigger)
      } else if (this.effect === 'appear') {
        SymbolGlyph(this.symbol)
          .fontSize(this.effectiveGlyphSize())
          .fontWeight(this.resolvedGlyphWeight())
          .renderingStrategy(this.resolvedRenderingStrategy())
          .fontColor(this.resolvedFontColors(color))
          .symbolEffect(new BounceSymbolEffect(EffectScope.LAYER, EffectDirection.UP), this.appearTrigger)
          .onAppear(() => {
            if (this.appearTrigger < 0) {
              this.appearTrigger = 1;
            }
          })
      } else if (this.effect === 'hierarchical') {
        SymbolGlyph(this.symbol)
          .fontSize(this.effectiveGlyphSize())
          .fontWeight(this.resolvedGlyphWeight())
          .renderingStrategy(this.resolvedRenderingStrategy())
          .fontColor(this.resolvedFontColors(color))
          .symbolEffect(new HierarchicalSymbolEffect(EffectFillStyle.CUMULATIVE), this.effectActive)
      } else if (this.effect === 'pulse') {
        SymbolGlyph(this.symbol)
          .fontSize(this.effectiveGlyphSize())
          .fontWeight(this.resolvedGlyphWeight())
          .renderingStrategy(this.resolvedRenderingStrategy())
          .fontColor(this.resolvedFontColors(color))
          .symbolEffect(new PulseSymbolEffect(), this.effectActive)
      } else {
        SymbolGlyph(this.symbol)
          .fontSize(this.effectiveGlyphSize())
          .fontWeight(this.resolvedGlyphWeight())
          .renderingStrategy(this.resolvedRenderingStrategy())
          .fontColor(this.resolvedFontColors(color))
      }
    } else if (this.image !== null) {
      Image(this.image)
        .width(this.effectiveGlyphSize())
        .height(this.effectiveGlyphSize())
        .objectFit(ImageFit.Contain)
        .renderMode(ImageRenderMode.Template)
        .fillColor(color)
    }
  }

  build() {
    if (this.resolvedGlassMedia() !== null) {
      if (this.glassBackdrop === 'subtle') {
        Stack({ alignContent: Alignment.Center }) {
          this.glassArtContent()
        }
        .width(this.badgeSize)
        .height(this.badgeSize)
        .borderRadius(this.cornerRadius())
        .clip(true)
        .backgroundColor(appAccent.isDark ? '#12FFFFFF' : '#080F172A')
        .border({ width: 0.5, color: appAccent.cardBorder })
        .shadow(this.showGlow
          ? { radius: 10, color: appAccent.glowColor, offsetX: 0, offsetY: 2 }
          : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 })
      } else {
        Stack({ alignContent: Alignment.Center }) {
          this.glassArtContent()
        }
        .width(this.badgeSize)
        .height(this.badgeSize)
      }
    } else if (this.variant === 'hero') {
      Stack({ alignContent: Alignment.Center }) {
        // Subtle top-down architectural tint wash
        Row()
          .width('100%')
          .height('100%')
          .linearGradient({
            angle: 180,
            colors: [[appAccent.tokenBg, 0.0], ['#00000000', 0.72]]
          })

        if (this.resolvedGlassMedia() !== null) {
          this.glassArtContent()
        } else {
          Stack({ alignContent: Alignment.Center }) {
            Row()
              .width('100%')
              .height('100%')
              .linearGradient({
                angle: 180,
                colors: [['#24FFFFFF', 0.0], ['#00FFFFFF', 0.38]]
              })

            this.glyphContent('#FFFFFF')
          }
          .width(this.coreSize())
          .height(this.coreSize())
          .borderRadius(this.coreRadius())
          .clip(true)
          .linearGradient({
            angle: 150,
            colors: [[appAccent.gradientStart, 0.0], [appAccent.gradientEnd, 1.0]]
          })
          .border({ width: 0.75, color: '#45FFFFFF' })
        }
      }
      .width(this.badgeSize)
      .height(this.badgeSize)
      .borderRadius(Math.round(this.badgeSize * 0.27))
      .clip(true)
      .backgroundColor(appAccent.cardBg)
      .border({ width: 0.5, color: appAccent.cardBorder })
      .shadow({
        radius: 16,
        color: appAccent.isDark ? '#4D000000' : '#120F172A',
        offsetX: 0,
        offsetY: 6
      })
    } else if (this.variant === 'vivid') {
      if (this.resolvedGlassMedia() !== null) {
        // Frame full-color blue-purple Glass art on a neutral translucent tile so edge contrast stays crisp.
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width('100%')
            .height('100%')
            .linearGradient({
              angle: 180,
              colors: [[appAccent.isDark ? '#14FFFFFF' : appAccent.tokenBg, 0.0], ['#00000000', 0.65]]
            })

          this.glassArtContent()
        }
        .width(this.badgeSize)
        .height(this.badgeSize)
        .borderRadius(this.cornerRadius())
        .clip(true)
        .backgroundColor(appAccent.isDark ? appAccent.panelBg : appAccent.cardBg)
        .border({ width: 0.5, color: appAccent.cardBorder })
        .shadow(this.showGlow
          ? { radius: 10, color: appAccent.glowColor, offsetX: 0, offsetY: 2 }
          : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 })
      } else {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width('100%')
            .height('100%')
            .linearGradient({
              angle: 180,
              colors: [['#22FFFFFF', 0.0], ['#00FFFFFF', 0.36]]
            })

          this.glyphContent('#FFFFFF')
        }
        .width(this.badgeSize)
        .height(this.badgeSize)
        .borderRadius(this.cornerRadius())
        .clip(true)
        .linearGradient({
          angle: 150,
          colors: [[appAccent.gradientStart, 0.0], [appAccent.gradientEnd, 1.0]]
        })
        .border({ width: 0.75, color: '#40FFFFFF' })
        .shadow(this.showGlow
          ? { radius: 8, color: appAccent.glowColor, offsetX: 0, offsetY: 2 }
          : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 })
      }
    } else if (this.variant === 'muted') {
      Stack({ alignContent: Alignment.Center }) {
        if (this.resolvedGlassMedia() !== null) {
          this.glassArtContent()
        } else {
          this.glyphContent(this.iconColor ?? $r('app.color.orca_muted'))
        }
      }
      .width(this.badgeSize)
      .height(this.badgeSize)
      .borderRadius(this.cornerRadius())
      .clip(true)
      .backgroundColor(appAccent.panelBg)
      .border({ width: 0.5, color: appAccent.cardBorder })
    } else if (this.variant === 'destructive') {
      Stack({ alignContent: Alignment.Center }) {
        this.glyphContent($r('app.color.orca_destructive'))
      }
      .width(this.badgeSize)
      .height(this.badgeSize)
      .borderRadius(this.cornerRadius())
      .clip(true)
      .backgroundColor($r('app.color.orca_diff_deleted_bg'))
      .border({ width: 0.5, color: '#26EF4444' })
    } else {
      Stack({ alignContent: Alignment.Center }) {
        if (this.resolvedGlassMedia() !== null) {
          this.glassArtContent()
        } else {
          this.glyphContent(this.iconColor ?? appAccent.accent)
        }
      }
      .width(this.badgeSize)
      .height(this.badgeSize)
      .borderRadius(this.cornerRadius())
      .clip(true)
      .backgroundColor(appAccent.tokenBg)
      .border({ width: 0.5, color: appAccent.cardBorder })
    }
  }
}

@ComponentV2
export struct PodPilotBrandEmblem {
  @Param emblemSize: number = 76;

  build() {
    Image(appIconPreviewResource(appAccent.activeIconId))
      .width(this.emblemSize)
      .height(this.emblemSize)
      .objectFit(ImageFit.Cover)
      .borderRadius(Math.round(this.emblemSize * 0.26))
      .clip(true)
      .border({ width: 0.5, color: appAccent.isDark ? '#2EFFFFFF' : '#1A0F172A' })
      .shadow({
        radius: 18,
        color: appAccent.isDark ? '#59000000' : '#1A0F172A',
        offsetX: 0,
        offsetY: 6
      })
  }
}
