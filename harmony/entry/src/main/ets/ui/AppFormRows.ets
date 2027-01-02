import { t } from '../i18n/harmony-i18n';
import { getWindowMetrics, WindowMetricsState } from '../state/WindowMetricsState';
import { systemKits } from '../platform/system-kits-facade';
import { appAccent } from './AppAccentTheme';
import { AppPillTone, AppToneColors, resolveAppPillColors } from './AppPrimitives';
import { AppFeedback, AppIconSize, AppRadius, AppSpacing, AppTouch, AppTypography } from './AppTheme';
import { PodPilotIconId } from './icons/AppIconRegistry';
import { PodPilotGlassIcon } from './PodPilotGlassIcon';

export type AppBannerTone = 'info' | 'warning' | 'error' | 'success';

@ComponentV2
struct FormRowLeadingBadge {
  @Param symbol: Resource | null = null;
  @Param iconId: PodPilotIconId | null = null;
  @Param iconColor: ResourceColor | null = null;

  build() {
    PodPilotGlassIcon({
      iconId: this.iconId,
      symbol: this.iconId !== null ? null : this.symbol,
      badgeSize: 32,
      glyphSize: AppIconSize.LG,
      variant: 'tinted',
      iconColor: this.iconColor,
      preferGlassArt: false
    })
      .accessibilityLevel('no')
  }
}

@ComponentV2
struct FormRowTextColumn {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param titleBold: boolean = false;
  @Param monospaceTitle: boolean = false;
  @Param subtitleMaxLines: number = 4;

  build() {
    Column({ space: AppSpacing.XXS }) {
      Text(this.title)
        .fontSize($r('app.float.orca_rowtitle_size'))
        .lineHeight($r('app.float.orca_rowtitle_line'))
        .halfLeading(true)
        .fontWeight(this.titleBold ? FontWeight.Medium : FontWeight.Normal)
        .fontFamily(this.monospaceTitle ? AppTypography.MONO_FAMILY : undefined)
        .fontColor($r('app.color.orca_foreground'))
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.subtitle) {
        Text(this.subtitle)
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontColor($r('app.color.orca_muted'))
          .maxLines(this.subtitleMaxLines > 0 ? this.subtitleMaxLines : undefined)
          .textOverflow(this.subtitleMaxLines > 0 ? { overflow: TextOverflow.Ellipsis } : undefined)
      }
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct AppToggleRow {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param isOn: boolean = false;
  @Param grouped: boolean = true;
  @Param showDivider: boolean = false;
  @Param leadingSymbol: Resource | null = null;
  @Param leadingSymbolColor: ResourceColor | null = null;
  @Param monospaceTitle: boolean = false;
  @Param subtitleMaxLines: number = 4;
  @Param isEnabled: boolean = true;
  @Param a11yLabel: string = '';
  @Event onChange: (value: boolean) => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();

  @Computed
  private get compact(): boolean {
    return this.grouped && this.metrics.windowBreakpoint === 'sm';
  }

  build() {
    Column() {
      Row({ space: AppSpacing.MD }) {
        if (this.leadingSymbol !== null) {
          FormRowLeadingBadge({
            symbol: this.leadingSymbol,
            iconColor: this.leadingSymbolColor
          })
        }

        FormRowTextColumn({
          title: this.title,
          subtitle: this.subtitle,
          titleBold: true,
          monospaceTitle: this.monospaceTitle,
          subtitleMaxLines: this.subtitleMaxLines
        })

        Toggle({ type: ToggleType.Switch, isOn: this.isOn })
          .selectedColor(appAccent.accent)
          .enabled(this.isEnabled)
          .onChange((value: boolean) => {
            if (!this.isEnabled || value === this.isOn) {
              return;
            }
            systemKits.haptics.impact('selection');
            this.onChange(value);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .constraintSize({ minHeight: this.compact ? AppTouch.MIN_TARGET : 56 })
      .padding({
        left: AppSpacing.LG, right: AppSpacing.LG,
        top: this.compact ? AppSpacing.XSM : 10, bottom: this.compact ? AppSpacing.XSM : 10
      })
      .backgroundColor(this.grouped ? Color.Transparent : appAccent.cardBg)
      .borderRadius(this.grouped ? 0 : AppRadius.SURFACE)
      .opacity(this.isEnabled ? 1 : AppFeedback.DISABLED_OPACITY)
      .hoverEffect(HoverEffect.Highlight)
      .accessibilityGroup(true)
      .accessibilityRole(AccessibilityRoleType.SWITCH)
      .accessibilityChecked(this.isOn)
      .accessibilityText(this.a11yLabel || this.title)

      if (this.showDivider) {
        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)
          .margin({ left: this.leadingSymbol !== null ? 60 : AppSpacing.LG, right: AppSpacing.LG })
      }
    }
    .width('100%')
  }
}

@ComponentV2
export struct AppSelectRow {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param selected: boolean = false;
  @Param grouped: boolean = true;
  @Param showDivider: boolean = false;
  @Param leadingSymbol: Resource | null = null;
  @Param leadingIconId: PodPilotIconId | null = null;
  @Param leadingSymbolColor: ResourceColor | null = null;
  @Param isEnabled: boolean = true;
  @Param a11yLabel: string = '';
  @Event onTap: () => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();

  @Computed
  private get compact(): boolean {
    return this.grouped && this.metrics.windowBreakpoint === 'sm';
  }

  build() {
    Column() {
      Row({ space: AppSpacing.MD }) {
        if (this.leadingIconId !== null || this.leadingSymbol !== null) {
          FormRowLeadingBadge({
            iconId: this.leadingIconId,
            symbol: this.leadingSymbol,
            iconColor: this.leadingSymbolColor
          })
        }

        FormRowTextColumn({
          title: this.title,
          subtitle: this.subtitle,
          titleBold: this.selected,
          monospaceTitle: false
        })

        if (this.selected) {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(AppIconSize.LG)
            .fontColor([appAccent.accent])
            .accessibilityLevel('no')
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .constraintSize({ minHeight: this.compact ? AppTouch.MIN_TARGET : 52 })
      .padding({
        left: AppSpacing.LG, right: AppSpacing.LG,
        top: this.compact ? AppSpacing.XSM : 10, bottom: this.compact ? AppSpacing.XSM : 10
      })
      .backgroundColor(this.grouped ? Color.Transparent : $r('app.color.orca_card'))
      .borderRadius(this.grouped ? 0 : AppRadius.SURFACE)
      .opacity(this.isEnabled ? 1 : AppFeedback.DISABLED_OPACITY)
      .enabled(this.isEnabled)
      .stateStyles({
        normal: {
          .backgroundColor(this.grouped ? Color.Transparent : $r('app.color.orca_card'))
        },
        pressed: {
          .backgroundColor($r('app.color.orca_pressed'))
        }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
      .hoverEffect(HoverEffect.Highlight)
      .accessibilityGroup(true)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilitySelected(this.selected)
      .accessibilityText(this.a11yLabel || this.title)
      .onClick(() => {
        if (!this.isEnabled) {
          return;
        }
        systemKits.haptics.impact('selection');
        this.onTap();
      })

      if (this.showDivider) {
        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)
          .margin({ left: (this.leadingIconId !== null || this.leadingSymbol !== null) ? 60 : AppSpacing.LG, right: AppSpacing.LG })
      }
    }
    .width('100%')
  }
}

@ComponentV2
export struct AppInlineBanner {
  @Param message: string = '';
  @Param title: string = '';
  @Param tone: AppBannerTone = 'info';
  @Param actionLabel: string = '';
  @Param symbol: Resource | null = null;
  @Param cardRadius: number = AppRadius.SURFACE;
  @Param dismissible: boolean = false;
  @Event onAction: () => void = () => {};
  @Event onDismiss: () => void = () => {};

  private mappedPillTone(): AppPillTone {
    if (this.tone === 'error') {
      return 'destructive';
    }
    if (this.tone === 'warning') {
      return 'question';
    }
    if (this.tone === 'success') {
      return 'done';
    }
    return 'accent';
  }

  private toneColors(): AppToneColors {
    return resolveAppPillColors(this.mappedPillTone(), false);
  }

  private resolvedSymbol(): Resource {
    if (this.symbol !== null) {
      return this.symbol;
    }
    if (this.tone === 'error' || this.tone === 'warning') {
      return $r('sys.symbol.exclamationmark_triangle_fill');
    }
    if (this.tone === 'success') {
      return $r('sys.symbol.checkmark_circle_fill');
    }
    return $r('sys.symbol.info_circle_fill');
  }

  private resolvedIconColor(): ResourceColor {
    if (this.tone === 'warning') {
      return $r('app.color.orca_question');
    }
    return this.toneColors().fg;
  }

  private resolvedBorderColor(): Resource {
    if (this.tone === 'error') {
      return $r('app.color.orca_destructive');
    }
    if (this.tone === 'warning') {
      return $r('app.color.orca_question');
    }
    return $r('app.color.orca_border');
  }

  private resolvedTextColor(): Resource {
    return this.tone === 'error' ? $r('app.color.orca_destructive') : $r('app.color.orca_foreground');
  }

  build() {
    if (this.message || this.title) {
      Row({ space: AppSpacing.SM }) {
        SymbolGlyph(this.resolvedSymbol())
          .fontSize(AppIconSize.LG)
          .fontColor([this.resolvedIconColor()])
          .accessibilityLevel('no')

        Column({ space: AppSpacing.XXS }) {
          if (this.title) {
            Text(this.title)
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .lineHeight($r('app.float.orca_rowsubtitle_line'))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.resolvedTextColor())
          }
          if (this.message) {
            Text(this.message)
              .fontSize($r('app.float.orca_footnote_size'))
              .lineHeight($r('app.float.orca_footnote_line'))
              .fontColor(this.resolvedTextColor())
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.actionLabel) {
          Button({ type: ButtonType.Capsule, buttonStyle: ButtonStyleMode.NORMAL }) {
            Text(this.actionLabel)
              .fontSize($r('app.float.orca_badge_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_button_secondary_fg'))
              .maxLines(1)
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          }
            .height(32)
            .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
            .flexShrink(0)
            .backgroundColor($r('app.color.orca_button_secondary_bg'))
            .responseRegion({ x: -4, y: -8, width: '100%', height: AppTouch.MIN_TARGET })
            .stateEffect(false)
            .stateStyles({
              normal: { .backgroundColor($r('app.color.orca_button_secondary_bg')) },
              pressed: { .backgroundColor($r('app.color.orca_pressed')) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .hoverEffect(HoverEffect.Highlight)
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityText(this.actionLabel)
            .onClick(() => {
              systemKits.haptics.impact('light');
              this.onAction();
            })
        }

        if (this.dismissible) {
          Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.NORMAL }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(AppIconSize.SM)
              .fontColor([$r('app.color.orca_muted')])
              .accessibilityLevel('no')
          }
            .width(28)
            .height(28)
            .flexShrink(0)
            .backgroundColor(Color.Transparent)
            .responseRegion({ x: -10, y: -10, width: AppTouch.MIN_TARGET, height: AppTouch.MIN_TARGET })
            .stateEffect(false)
            .stateStyles({
              normal: { .backgroundColor(Color.Transparent) },
              pressed: { .backgroundColor($r('app.color.orca_pressed')) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .hoverEffect(HoverEffect.Highlight)
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityText(t('common.close'))
            .onClick(() => {
              systemKits.haptics.impact('light');
              this.onDismiss();
            })
        }
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: AppSpacing.MD, bottom: AppSpacing.MD })
      .backgroundColor($r('app.color.orca_card'))
      .borderRadius(this.cardRadius)
      .border({ width: 0.5, color: this.resolvedBorderColor() })
      .alignItems(this.title && this.message ? VerticalAlign.Top : VerticalAlign.Center)
    }
  }
}

@ComponentV2
export struct AppLoadingBanner {
  @Param message: string = '';
  @Param compact: boolean = false;
  @Param inline: boolean = false;
  @Param cardRadius: number = AppRadius.SURFACE;

  build() {
    Row({ space: AppSpacing.SM }) {
      LoadingProgress()
        .width(this.compact ? AppIconSize.MD : AppIconSize.LG)
        .height(this.compact ? AppIconSize.MD : AppIconSize.LG)
        .color(appAccent.accent)
        .accessibilityLevel('no')

      if (this.message) {
        if (this.inline) {
          Text(this.message)
            .fontSize(this.compact ? $r('app.float.orca_meta_size') : $r('app.float.orca_footnote_size'))
            .lineHeight(this.compact ? $r('app.float.orca_meta_line') : $r('app.float.orca_footnote_line'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        } else {
          Text(this.message)
            .fontSize(this.compact ? $r('app.float.orca_meta_size') : $r('app.float.orca_footnote_size'))
            .lineHeight(this.compact ? $r('app.float.orca_meta_line') : $r('app.float.orca_footnote_line'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
      }
    }
    .width(this.inline ? undefined : '100%')
    .padding(this.inline
      ? { top: AppSpacing.XS, bottom: AppSpacing.XS }
      : {
          left: AppSpacing.MD,
          right: AppSpacing.MD,
          top: this.compact ? AppSpacing.SM : AppSpacing.MD,
          bottom: this.compact ? AppSpacing.SM : AppSpacing.MD
        })
    .backgroundColor(this.inline ? Color.Transparent : $r('app.color.orca_card'))
    .borderRadius(this.inline ? 0 : this.cardRadius)
    .border(this.inline ? { width: 0 } : { width: 0.5, color: $r('app.color.orca_border') })
    .alignItems(VerticalAlign.Center)
    .accessibilityGroup(true)
    .accessibilityRole(AccessibilityRoleType.LOADING_PROGRESS)
    .accessibilityText(this.message)
  }
}
