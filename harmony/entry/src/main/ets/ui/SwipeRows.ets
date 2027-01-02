import { systemKits } from '../platform/system-kits-facade';
import { appAccent } from './AppAccentTheme';
import { AppIconSize, AppRadius, AppSpacing, AppTouch, AppTypography } from './AppTheme';
import { GlassIconVariant, PodPilotGlassIcon } from './PodPilotGlassIcon';
import { PodPilotIconId } from './icons/AppIconRegistry';

@ComponentV2
export struct SettingsRowItem {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param trailingValue: string = '';
  @Param trailingDotColor: Resource | null = null;
  @Param showChevron: boolean = true;
  @Param externalLink: boolean = false;
  @Param destructive: boolean = false;
  @Param grouped: boolean = false;
  @Param cornerRadius: number = 16;
  @Param leadingSymbol: Resource | null = null;
  @Param leadingImage: Resource | null = null;
  @Param leadingIconId: PodPilotIconId | null = null;
  @Param leadingSymbolColor: ResourceColor | null = null;
  @Param leadingVariant: GlassIconVariant | null = null;
  @Param selected: boolean = false;
  @Param a11yLabel: string = '';
  @Event onTap: () => void = () => {};

  private normalBgColor(): ResourceColor {
    if (this.selected) {
      return appAccent.selectedBg;
    }
    return this.grouped ? Color.Transparent : appAccent.cardBg;
  }

  build() {
    Row({ space: 12 }) {
      if (this.leadingIconId !== null || this.leadingSymbol !== null || this.leadingImage !== null) {
        PodPilotGlassIcon({
          symbol: (this.leadingIconId !== null || this.leadingImage !== null) ? null : this.leadingSymbol,
          image: this.leadingIconId !== null ? null : this.leadingImage,
          iconId: this.leadingIconId,
          badgeSize: 30,
          glyphSize: AppIconSize.MD,
          variant: this.destructive ? 'destructive' : (this.leadingVariant ?? 'tinted'),
          iconColor: this.leadingSymbolColor,
          preferGlassArt: false,
          effect: 'none',
        })
          .accessibilityLevel('no')
      }
      Column({ space: 2 }) {
        Text(this.title)
          .fontSize($r('app.float.orca_rowtitle_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.destructive ? $r('app.color.orca_destructive') : $r('app.color.orca_foreground'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.subtitle) {
          Text(this.subtitle)
            .fontSize($r('app.float.orca_rowsubtitle_size'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.trailingValue) {
        if (this.trailingDotColor !== null) {
          Row({ space: AppSpacing.XSM }) {
            Row()
              .width(7)
              .height(7)
              .borderRadius(99)
              .backgroundColor(this.trailingDotColor)
              .accessibilityLevel('no')
            Text(this.trailingValue)
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .textAlign(TextAlign.End)
              .flexShrink(1)
              .constraintSize({ minWidth: 0 })
          }
          .alignItems(VerticalAlign.Center)
          .constraintSize({ maxWidth: '42%' })
        } else {
          Text(this.trailingValue)
            .fontSize($r('app.float.orca_rowsubtitle_size'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .textAlign(TextAlign.End)
            .constraintSize({ maxWidth: '40%' })
        }
      }
      if (this.showChevron) {
        SymbolGlyph(this.externalLink ? $r('sys.symbol.arrow_up_right') : $r('sys.symbol.chevron_right'))
          .fontSize(this.externalLink ? AppIconSize.SM : AppIconSize.MD)
          .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
          .fontColor([$r('app.color.orca_muted')])
          .accessibilityLevel('no')
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .constraintSize({ minHeight: 52 })
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .backgroundColor(this.normalBgColor())
    .borderRadius(this.grouped ? 0 : this.cornerRadius)
    .clip(!this.grouped)
    .stateStyles({
      normal: {
        .backgroundColor(this.normalBgColor())
      },
      pressed: {
        .backgroundColor($r('app.color.orca_pressed'))
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
    .hoverEffect(this.selected ? HoverEffect.None : HoverEffect.Highlight)
    .accessibilityGroup(true)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.a11yLabel || this.title)
    .accessibilityDescription(this.trailingValue || this.subtitle)
    .onClick(() => {
      systemKits.haptics.impact('selection');
      this.onTap();
    })
  }
}

@ComponentV2
export struct SwipeActionPill {
  @Param label: string = '';
  @Param destructive: boolean = false;
  @Event onTap: () => void = () => {};

  build() {
    Button(this.label, { type: ButtonType.Capsule })
      .height(40)
      .padding({ left: 16, right: 16 })
      .margin({ left: 4, right: 4 })
      .fontSize(AppTypography.BUTTON_COMPACT)
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.orca_button_primary_fg'))
      .backgroundColor(this.destructive ? $r('app.color.orca_destructive') : appAccent.primaryBg)
      .stateEffect(false)
      .stateStyles({
        normal: {
          .opacity(1)
        },
        pressed: {
          .opacity(0.88)
        }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .hoverEffect(HoverEffect.Scale)
      .maxFontScale(AppTypography.MAX_CHROME_SCALE)
      .responseRegion({ x: 0, y: -4, width: '100%', height: AppTouch.MIN_TARGET })
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(this.label)
      .onClick(() => {
        systemKits.haptics.impact('light');
        this.onTap();
      })
  }
}

@ComponentV2
export struct AppSwipeActionButton {
  @Param symbol: Resource = $r('sys.symbol.trash');
  @Param label: string = '';
  @Param destructive: boolean = false;
  @Param bgColor: ResourceColor | null = null;
  @Param fgColor: ResourceColor | null = null;
  @Param a11yLabel: string = '';
  @Event onTap: () => void = () => {};

  private resolveBg(): ResourceColor {
    if (this.bgColor !== null) {
      return this.bgColor;
    }
    return this.destructive ? $r('app.color.orca_destructive') : appAccent.primaryBg;
  }

  private resolveFg(): ResourceColor {
    if (this.fgColor !== null) {
      return this.fgColor;
    }
    return this.destructive ? $r('app.color.orca_on_destructive') : $r('app.color.orca_button_primary_fg');
  }

  build() {
    Button({ type: ButtonType.Normal }) {
      Column({ space: AppSpacing.XXS }) {
        SymbolGlyph(this.symbol)
          .fontSize(AppIconSize.LG)
          .fontWeight(FontWeight.Medium)
          .fontColor([this.resolveFg()])
          .accessibilityLevel('no')
        if (this.label) {
          Text(this.label)
            .fontSize($r('app.float.orca_badge_size'))
            .lineHeight($r('app.float.orca_badge_line'))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.resolveFg())
            .maxLines(1)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    }
    .constraintSize({ minWidth: 64, minHeight: 48 })
    .height('100%')
    .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
    .margin({ left: AppSpacing.XS, right: AppSpacing.XS })
    .borderRadius(AppRadius.SURFACE)
    .backgroundColor(this.resolveBg())
    .stateEffect(false)
    .stateStyles({
      normal: { .opacity(1) },
      pressed: { .opacity(0.86) }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .hoverEffect(HoverEffect.Scale)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.a11yLabel || this.label)
    .onClick(() => {
      systemKits.haptics.impact('light');
      this.onTap();
    })
  }
}
