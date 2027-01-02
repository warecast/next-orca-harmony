import { t } from '../i18n/harmony-i18n';
import { systemKits } from '../platform/system-kits-facade';
import { appAccent } from './AppAccentTheme';
import { AppFeedback, AppIconSize, AppRadius, AppSpacing, AppTouch, AppTypography, minTouchResponseInset } from './AppTheme';
import { PodPilotIconId } from './icons/AppIconRegistry';
import { PodPilotIcon } from './icons/PodPilotIcon';

export type AppPillTone = 'question' | 'working' | 'done' | 'destructive' | 'muted' | 'accent' | 'purple';

export interface AppToneColors {
  fg: ResourceColor;
  bg: ResourceColor;
}

export function resolveAppPillColors(tone: AppPillTone, solid: boolean = false): AppToneColors {
  if (tone === 'question') {
    return {
      fg: solid ? $r('app.color.orca_on_question') : $r('app.color.orca_question_text'),
      bg: solid ? $r('app.color.orca_question') : $r('app.color.orca_question_tint')
    };
  }
  if (tone === 'working') {
    return {
      fg: $r('app.color.orca_working'),
      bg: $r('app.color.orca_accent')
    };
  }
  if (tone === 'done') {
    return {
      fg: solid ? $r('app.color.orca_button_primary_fg') : $r('app.color.orca_done'),
      bg: solid ? $r('app.color.orca_merge_green') : $r('app.color.orca_diff_added_bg')
    };
  }
  if (tone === 'destructive') {
    return {
      fg: solid ? $r('app.color.orca_on_destructive') : $r('app.color.orca_destructive'),
      bg: solid ? $r('app.color.orca_destructive') : $r('app.color.orca_diff_deleted_bg')
    };
  }
  if (tone === 'accent') {
    return {
      fg: solid ? $r('app.color.orca_button_primary_fg') : appAccent.token,
      bg: solid ? appAccent.accent : appAccent.tokenBg
    };
  }
  if (tone === 'purple') {
    return {
      fg: $r('app.color.orca_status_purple'),
      bg: $r('app.color.orca_accent')
    };
  }
  return {
    fg: $r('app.color.orca_muted'),
    bg: $r('app.color.orca_accent')
  };
}

@ComponentV2
export struct AppGroupedCard {
  @Param cardRadius: number = AppRadius.CARD;
  @Param cardColor: ResourceColor | null = null;
  @Param showBorder: boolean = true;
  @Param cardPadding: number = 0;
  @BuilderParam content: () => void = this.defaultContent;

  @Builder
  private defaultContent() {
  }

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .padding(this.cardPadding)
    .backgroundColor(this.cardColor ?? appAccent.cardBg)
    .borderRadius(this.cardRadius)
    .border(this.showBorder ? { width: 0.5, color: appAccent.cardBorder } : { width: 0 })
    .clip(true)
  }
}

@ComponentV2
export struct AppPrimaryButton {
  @Param label: string = '';
  @Param leadingSymbol: Resource | null = null;
  @Param fullWidth: boolean = true;
  @Param isEnabled: boolean = true;
  @Param loading: boolean = false;
  @Param destructive: boolean = false;
  @Param buttonHeight: number = AppTouch.MIN_TARGET;
  @Param horizontalPadding: number = AppSpacing.LGX;
  @Param a11yLabel: string = '';
  @Event onTap: () => void = () => {};

  private isDisabledLook(): boolean {
    return !this.isEnabled;
  }

  private resolvedFgColor(): Resource {
    if (this.isDisabledLook()) {
      return $r('app.color.orca_button_disabled_fg');
    }
    return this.destructive ? $r('app.color.orca_on_destructive') : $r('app.color.orca_button_primary_fg');
  }

  private resolvedBgColor(): ResourceColor {
    if (this.isDisabledLook()) {
      return $r('app.color.orca_button_disabled_bg');
    }
    return this.destructive ? $r('app.color.orca_destructive') : Color.Transparent;
  }

  build() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: AppSpacing.SM }) {
        if (this.loading) {
          LoadingProgress()
            .width(18)
            .height(18)
            .color(this.resolvedFgColor())
            .accessibilityLevel('no')
        } else if (this.leadingSymbol !== null) {
          SymbolGlyph(this.leadingSymbol)
            .fontSize(AppIconSize.LG)
            .fontColor([this.resolvedFgColor()])
            .accessibilityLevel('no')
        }
        Text(this.label)
          .fontSize($r('app.float.orca_button_size'))
          .lineHeight($r('app.float.orca_button_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.resolvedFgColor())
          .flexShrink(1)
          .constraintSize({ minWidth: 0 })
          .maxLines(1)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    }
    .width(this.fullWidth ? '100%' : undefined)
    .height(this.buttonHeight)
    .padding({ left: this.horizontalPadding, right: this.horizontalPadding })
    .backgroundColor(this.resolvedBgColor())
    .linearGradient((this.destructive || this.isDisabledLook()) ? undefined : {
      angle: 150,
      colors: [[appAccent.gradientStart, 0.0], [appAccent.gradientEnd, 1.0]]
    })
    .border(this.isDisabledLook()
      ? { width: 0.5, color: $r('app.color.orca_border') }
      : (this.destructive ? { width: 0 } : { width: 0.5, color: '#26FFFFFF' }))
    .shadow((this.destructive || this.isDisabledLook()) ? { radius: 0, color: Color.Transparent } : {
      radius: 10,
      color: appAccent.glowColor,
      offsetX: 0,
      offsetY: 3
    })
    .clip(true)
    .enabled(this.isEnabled && !this.loading)
    .opacity(1)
    .stateEffect(false)
    .stateStyles({
      normal: {
        .opacity(1)
      },
      pressed: {
        .opacity(this.isEnabled && !this.loading ? 0.86 : 1)
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .hoverEffect(this.isDisabledLook() ? HoverEffect.None : HoverEffect.Highlight)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.a11yLabel || this.label)
    .onClick(() => {
      if (!this.isEnabled || this.loading) {
        return;
      }
      systemKits.haptics.impact('light');
      this.onTap();
    })
  }
}

@ComponentV2
export struct AppSecondaryButton {
  @Param label: string = '';
  @Param leadingSymbol: Resource | null = null;
  @Param fullWidth: boolean = true;
  @Param isEnabled: boolean = true;
  @Param destructive: boolean = false;
  @Param buttonHeight: number = AppTouch.MIN_TARGET;
  @Param horizontalPadding: number = AppSpacing.LGX;
  @Param a11yLabel: string = '';
  @Event onTap: () => void = () => {};

  private resolvedFgColor(): Resource {
    if (!this.isEnabled) {
      return $r('app.color.orca_button_disabled_fg');
    }
    return this.destructive ? $r('app.color.orca_destructive') : $r('app.color.orca_button_secondary_fg');
  }

  private resolvedBgColor(): Resource {
    return this.isEnabled ? $r('app.color.orca_button_secondary_bg') : $r('app.color.orca_button_disabled_bg');
  }

  build() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: AppSpacing.SM }) {
        if (this.leadingSymbol !== null) {
          SymbolGlyph(this.leadingSymbol)
            .fontSize(AppIconSize.LG)
            .fontColor([this.resolvedFgColor()])
            .accessibilityLevel('no')
        }
        Text(this.label)
          .fontSize($r('app.float.orca_button_size'))
          .lineHeight($r('app.float.orca_button_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.resolvedFgColor())
          .flexShrink(1)
          .constraintSize({ minWidth: 0 })
          .maxLines(1)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    }
    .width(this.fullWidth ? '100%' : undefined)
    .height(this.buttonHeight)
    .padding({ left: this.horizontalPadding, right: this.horizontalPadding })
    .backgroundColor(this.resolvedBgColor())
    .border({ width: 0.5, color: appAccent.cardBorder })
    .enabled(this.isEnabled)
    .opacity(1)
    .stateEffect(false)
    .stateStyles({
      normal: {
        .backgroundColor(this.resolvedBgColor())
      },
      pressed: {
        .backgroundColor(this.isEnabled ? $r('app.color.orca_pressed') : $r('app.color.orca_button_disabled_bg'))
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .hoverEffect(this.isEnabled ? HoverEffect.Highlight : HoverEffect.None)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.a11yLabel || this.label)
    .onClick(() => {
      if (!this.isEnabled) {
        return;
      }
      systemKits.haptics.impact('light');
      this.onTap();
    })
  }
}

@ComponentV2
export struct AppIconButton {
  @Param symbol: Resource = $r('sys.symbol.chevron_backward');
  @Param iconSize: number = 20;
  @Param buttonSize: number = AppTouch.ICON_BUTTON;
  @Param active: boolean = false;
  @Param glass: boolean = false;
  @Param iconColor: ResourceColor | null = null;
  @Param isEnabled: boolean = true;
  @Param a11yLabel: string = '';
  @Param bounceTrigger: number = 0;
  @Event onTap: () => void = () => {};

  private resolvedIconColor(): ResourceColor {
    if (this.iconColor !== null) {
      return this.iconColor;
    }
    return this.active ? appAccent.accent : $r('app.color.orca_foreground');
  }

  private resolvedBackground(): ResourceColor {
    if (this.active) {
      return appAccent.selectedBg;
    }
    return this.glass ? $r('app.color.orca_button_secondary_bg') : Color.Transparent;
  }

  build() {
    Button({ type: ButtonType.Circle }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.symbol)
          .fontSize(this.iconSize)
          .fontWeight(FontWeight.Medium)
          .fontColor([this.resolvedIconColor()])
          .symbolEffect(new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP), this.bounceTrigger)
          .accessibilityLevel('no')
      }
      .width(this.buttonSize)
      .height(this.buttonSize)
    }
    .width(this.buttonSize)
    .height(this.buttonSize)
    .padding(0)
    .backgroundColor(this.resolvedBackground())
    .backgroundBlurStyle(this.glass ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE)
    .border(this.glass ? { width: 0.5, color: appAccent.cardBorder } : { width: 0 })
    .enabled(this.isEnabled)
    .opacity(this.isEnabled ? 1 : AppFeedback.DISABLED_OPACITY)
    .responseRegion({
      x: -minTouchResponseInset(this.buttonSize),
      y: -minTouchResponseInset(this.buttonSize),
      width: Math.max(this.buttonSize, AppTouch.MIN_TARGET),
      height: Math.max(this.buttonSize, AppTouch.MIN_TARGET)
    })
    .stateEffect(false)
    .stateStyles({
      normal: {
        .backgroundColor(this.resolvedBackground())
      },
      pressed: {
        .backgroundColor($r('app.color.orca_pressed'))
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .hoverEffect(HoverEffect.Scale)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityText(this.a11yLabel)
    .onClick(() => {
      if (!this.isEnabled) {
        return;
      }
      systemKits.haptics.impact('light');
      this.onTap();
    })
  }
}

@ComponentV2
export struct AppStatusPill {
  @Param label: string = '';
  @Param tone: AppPillTone = 'muted';
  @Param solid: boolean = false;
  @Param leadingSymbol: Resource | null = null;
  @Param leadingIconId: PodPilotIconId | null = null;

  private toneColors(): AppToneColors {
    return resolveAppPillColors(this.tone, this.solid);
  }

  build() {
    Row({ space: AppSpacing.XS }) {
      if (this.leadingIconId !== null) {
        PodPilotIcon({
          iconId: this.leadingIconId,
          iconSize: AppIconSize.XS,
          iconColor: this.toneColors().fg
        })
      } else if (this.leadingSymbol !== null) {
        SymbolGlyph(this.leadingSymbol)
          .fontSize(AppIconSize.XS)
          .fontColor([this.toneColors().fg])
          .accessibilityLevel('no')
      }
      Text(this.label)
        .fontSize($r('app.float.orca_badge_size'))
        .lineHeight($r('app.float.orca_badge_line'))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.toneColors().fg)
        .flexShrink(1)
        .constraintSize({ minWidth: 0 })
        .maxLines(1)
        .maxFontScale(AppTypography.MAX_CHROME_SCALE)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: 3, bottom: 3 })
    .backgroundColor(this.toneColors().bg)
    .borderRadius(AppRadius.PILL)
    .alignItems(VerticalAlign.Center)
    .accessibilityGroup(true)
    .accessibilityText(this.label)
  }
}

@ComponentV2
export struct AppTextField {
  @Param value: string = '';
  @Param placeholder: string = '';
  @Param label: string = '';
  @Param errorText: string = '';
  @Param inputType: InputType = InputType.Normal;
  @Param enterKeyType: EnterKeyType = EnterKeyType.Done;
  @Param maxLength: number = 0;
  @Param fieldHeight: number = 46;
  @Param fieldRadius: number = AppRadius.CONTROL;
  @Param fieldBg: ResourceColor = $r('app.color.orca_composer_control');
  @Param showClearButton: boolean = false;
  @Param isEnabled: boolean = true;
  @Param monospace: boolean = false;
  @Event onChange: (value: string) => void = () => {};
  @Event onSubmit: (enterKey: EnterKeyType) => void = () => {};

  build() {
    Column({ space: AppSpacing.XSM }) {
      if (this.label) {
        Text(this.label)
          .fontSize($r('app.float.orca_sectionheader_size'))
          .lineHeight($r('app.float.orca_sectionheader_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_muted'))
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          .width('100%')
      }

      Row({ space: AppSpacing.XS }) {
        TextInput({ text: this.value, placeholder: this.placeholder })
          .layoutWeight(1)
          .height('100%')
          .type(this.inputType)
          .enterKeyType(this.enterKeyType)
          .maxLength(this.maxLength > 0 ? this.maxLength : 32768)
          .fontSize($r('app.float.orca_field_size'))
          .fontFamily(this.monospace ? AppTypography.MONO_FAMILY : undefined)
          .fontColor($r('app.color.orca_foreground'))
          .placeholderColor($r('app.color.orca_muted'))
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 0 })
          .enabled(this.isEnabled)
          .accessibilityText(this.label || this.placeholder)
          .accessibilityDescription(this.errorText)
          .onChange((next: string) => {
            this.onChange(next);
          })
          .onSubmit((enterKey: EnterKeyType) => {
            this.onSubmit(enterKey);
          })

        if (this.showClearButton && this.value.length > 0 && this.isEnabled) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
              .fontSize(AppIconSize.MD)
              .fontColor([$r('app.color.orca_muted')])
              .accessibilityLevel('no')
          }
          .width(24)
          .height(24)
          .padding(0)
          .backgroundColor(Color.Transparent)
          .responseRegion({
            x: -minTouchResponseInset(24),
            y: -minTouchResponseInset(24),
            width: AppTouch.MIN_TARGET,
            height: AppTouch.MIN_TARGET
          })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(t('home.harmony.clear'))
          .onClick(() => {
            systemKits.haptics.impact('light');
            this.onChange('');
          })
        }
      }
      .width('100%')
      .height(this.fieldHeight)
      .constraintSize({ minHeight: AppTouch.ICON_BUTTON })
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
      .backgroundColor(this.fieldBg)
      .borderRadius(this.fieldRadius)
      .border({
        width: this.errorText ? 1 : 0.75,
        color: this.errorText ? $r('app.color.orca_destructive') : $r('app.color.orca_input_border')
      })
      .opacity(this.isEnabled ? 1 : AppFeedback.DISABLED_OPACITY)
      .alignItems(VerticalAlign.Center)

      if (this.errorText) {
        Text(this.errorText)
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontColor($r('app.color.orca_destructive'))
          .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct AppTextArea {
  @Param value: string = '';
  @Param placeholder: string = '';
  @Param label: string = '';
  @Param errorText: string = '';
  @Param enterKeyType: EnterKeyType = EnterKeyType.NEW_LINE;
  @Param maxLength: number = 0;
  @Param areaHeight: number = 104;
  @Param fieldRadius: number = AppRadius.CONTROL;
  @Param fieldBg: ResourceColor = $r('app.color.orca_composer_control');
  @Param isEnabled: boolean = true;
  @Param monospace: boolean = false;
  @Event onChange: (value: string) => void = () => {};
  @Event onSubmit: (enterKey: EnterKeyType) => void = () => {};

  build() {
    Column({ space: AppSpacing.XSM }) {
      if (this.label) {
        Text(this.label)
          .fontSize($r('app.float.orca_sectionheader_size'))
          .lineHeight($r('app.float.orca_sectionheader_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_muted'))
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          .width('100%')
      }

      TextArea({ text: this.value, placeholder: this.placeholder })
        .width('100%')
        .height(this.areaHeight)
        .enterKeyType(this.enterKeyType)
        .maxLength(this.maxLength > 0 ? this.maxLength : 32768)
        .fontSize($r('app.float.orca_field_size'))
        .fontFamily(this.monospace ? AppTypography.MONO_FAMILY : undefined)
        .fontColor($r('app.color.orca_foreground'))
        .placeholderColor($r('app.color.orca_muted'))
        .backgroundColor(this.fieldBg)
        .borderRadius(this.fieldRadius)
        .border({
          width: this.errorText ? 1 : 0.75,
          color: this.errorText ? $r('app.color.orca_destructive') : $r('app.color.orca_input_border')
        })
        .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
        .enabled(this.isEnabled)
        .opacity(this.isEnabled ? 1 : AppFeedback.DISABLED_OPACITY)
        .accessibilityText(this.label || this.placeholder)
        .accessibilityDescription(this.errorText)
        .onChange((next: string) => {
          this.onChange(next);
        })
        .onSubmit((enterKey: EnterKeyType) => {
          this.onSubmit(enterKey);
        })

      if (this.errorText) {
        Text(this.errorText)
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontColor($r('app.color.orca_destructive'))
          .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct AppFilterChip {
  @Param label: string = '';
  @Param selected: boolean = false;
  @Param leadingSymbol: Resource | null = null;
  @Param leadingIconId: PodPilotIconId | null = null;
  @Param badgeText: string = '';
  @Param fullWidth: boolean = false;
  @Param chipHeight: number = AppTouch.COMPACT_CHIP;
  @Param a11yLabel: string = '';
  @Event onTap: () => void = () => {};

  private fgColor(): Resource {
    return this.selected ? $r('app.color.orca_button_primary_fg') : $r('app.color.orca_button_secondary_fg');
  }

  private bgColor(): ResourceColor {
    return this.selected ? appAccent.primaryBg : $r('app.color.orca_button_secondary_bg');
  }

  build() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: AppSpacing.XSM }) {
        if (this.leadingIconId !== null) {
          PodPilotIcon({
            iconId: this.leadingIconId,
            iconSize: 15,
            iconColor: this.fgColor()
          })
            .flexShrink(0)
            .accessibilityLevel('no')
        } else if (this.leadingSymbol !== null) {
          SymbolGlyph(this.leadingSymbol)
            .fontSize(AppIconSize.SM)
            .fontColor([this.fgColor()])
            .flexShrink(0)
            .accessibilityLevel('no')
        }
        Text(this.label)
          .fontSize($r('app.float.orca_buttoncompact_size'))
          .lineHeight($r('app.float.orca_buttoncompact_line'))
          .halfLeading(true)
          .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.fgColor())
          .flexShrink(1)
          .constraintSize({ minWidth: 0 })
          .maxLines(1)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.badgeText) {
          Text(this.badgeText)
            .fontSize($r('app.float.orca_badge_size'))
            .lineHeight($r('app.float.orca_badge_line'))
            .halfLeading(true)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.fgColor())
            .opacity(0.85)
            .maxLines(1)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
        }
      }
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    }
    .width(this.fullWidth ? '100%' : undefined)
    .height(this.chipHeight)
    .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
    .backgroundColor(this.bgColor())
    .clip(true)
    .border(this.selected ? { width: 0 } : { width: 0.5, color: appAccent.cardBorder })
    .responseRegion({
      x: 0,
      y: -minTouchResponseInset(this.chipHeight),
      width: '100%',
      height: Math.max(this.chipHeight, AppTouch.MIN_TARGET)
    })
    .stateEffect(false)
    .stateStyles({
      normal: {
        .opacity(1)
      },
      pressed: {
        .opacity(0.85)
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilitySelected(this.selected)
    .accessibilityText(this.a11yLabel || this.label)
    .onClick(() => {
      systemKits.haptics.impact('selection');
      this.onTap();
    })
  }
}

@ComponentV2
export struct AppBadgeIconButton {
  @Param symbol: Resource = $r('sys.symbol.slider_horizontal_2');
  @Param badgeCount: number = 0;
  @Param badgeText: string = '';
  @Param badgeTone: AppPillTone = 'accent';
  @Param iconSize: number = AppIconSize.LG;
  @Param buttonSize: number = AppTouch.ICON_BUTTON;
  @Param active: boolean = false;
  @Param glass: boolean = false;
  @Param iconColor: Resource | null = null;
  @Param isEnabled: boolean = true;
  @Param a11yLabel: string = '';
  @Param bounceTrigger: number = 0;
  @Event onTap: () => void = () => {};

  private resolvedBadgeText(): string {
    if (this.badgeText) {
      return this.badgeText;
    }
    if (this.badgeCount > 0) {
      return this.badgeCount > 99 ? '99+' : String(this.badgeCount);
    }
    return '';
  }

  private badgeColors(): AppToneColors {
    return resolveAppPillColors(this.badgeTone, true);
  }

  private resolvedA11yLabel(): string {
    const badge = this.resolvedBadgeText();
    if (badge.length === 0) {
      return this.a11yLabel;
    }
    return this.a11yLabel ? `${this.a11yLabel}, ${badge}` : badge;
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      AppIconButton({
        symbol: this.symbol,
        iconSize: this.iconSize,
        buttonSize: this.buttonSize,
        active: this.active,
        glass: this.glass,
        iconColor: this.iconColor,
        isEnabled: this.isEnabled,
        a11yLabel: this.resolvedA11yLabel(),
        bounceTrigger: this.bounceTrigger,
        onTap: () => {
          this.onTap();
        }
      })

      if (this.resolvedBadgeText().length > 0) {
        Text(this.resolvedBadgeText())
          .fontSize(AppTypography.BADGE)
          .lineHeight(AppTypography.BADGE_LINE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.badgeColors().fg)
          .backgroundColor(this.badgeColors().bg)
          .borderRadius(AppRadius.PILL)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
          .margin({ top: 2, right: 2 })
          .hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no')
      }
    }
    .width(this.buttonSize)
    .height(this.buttonSize)
  }
}

@ComponentV2
export struct AppSkeletonRow {
  @Param showAvatar: boolean = true;
  @Param compact: boolean = false;
  @Local private pulseOpacity: number = 0.45;

  build() {
    Row({ space: AppSpacing.MD }) {
      if (this.showAvatar) {
        Column()
          .width(this.compact ? 28 : 36)
          .height(this.compact ? 28 : 36)
          .borderRadius(AppRadius.TILE)
          .backgroundColor($r('app.color.orca_translucent_fill'))
      }
      Column({ space: AppSpacing.SM }) {
        Column()
          .width('62%')
          .height(14)
          .borderRadius(AppRadius.MARK)
          .backgroundColor($r('app.color.orca_translucent_fill'))
        Column()
          .width('86%')
          .height(11)
          .borderRadius(AppRadius.MARK)
          .backgroundColor($r('app.color.orca_translucent_fill'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({
      left: AppSpacing.LG,
      right: AppSpacing.LG,
      top: this.compact ? AppSpacing.MD : 14,
      bottom: this.compact ? AppSpacing.MD : 14
    })
    .alignItems(VerticalAlign.Center)
    .opacity(this.pulseOpacity)
    .accessibilityLevel('no-hide-descendants')
    .onAppear(() => {
      try {
        this.getUIContext().animateTo(
          {
            duration: 900,
            curve: Curve.EaseInOut,
            iterations: -1,
            playMode: PlayMode.Alternate
          },
          () => {
            this.pulseOpacity = 0.85;
          }
        );
      } catch {
        this.pulseOpacity = 0.7;
      }
    })
  }
}

@ComponentV2
export struct AppSkeletonCard {
  @Param rowCount: number = 3;
  @Param showAvatar: boolean = true;

  private rowIndices(): number[] {
    const count = Math.max(1, Math.min(8, this.rowCount));
    const list: number[] = [];
    for (let i = 0; i < count; i++) {
      list.push(i);
    }
    return list;
  }

  build() {
    Column() {
      AppGroupedCard() {
        ForEach(this.rowIndices(), (idx: number) => {
          if (idx > 0) {
            Divider()
              .color($r('app.color.orca_separator'))
              .strokeWidth(0.5)
              .margin({ left: this.showAvatar ? 64 : AppSpacing.LG })
          }
          AppSkeletonRow({ showAvatar: this.showAvatar })
        }, (idx: number) => `orca-skeleton-row-${idx}`)
      }
    }
    .width('100%')
    .accessibilityGroup(true)
    .accessibilityLevel('no-hide-descendants')
  }
}
