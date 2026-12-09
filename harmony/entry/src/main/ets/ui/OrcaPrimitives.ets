import { systemKits } from '../platform/system-kits-facade';
import { OrcaFeedback, OrcaIconSize, OrcaRadius, OrcaSpacing, OrcaTouch, OrcaTypography } from './OrcaTheme';

export type OrcaPillTone = 'question' | 'working' | 'done' | 'destructive' | 'muted' | 'accent' | 'purple';

export interface OrcaToneColors {
  fg: Resource;
  bg: Resource;
}

export function resolveOrcaPillColors(tone: OrcaPillTone, solid: boolean = false): OrcaToneColors {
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
      fg: solid ? $r('app.color.orca_button_primary_fg') : $r('app.color.orca_skill_token'),
      bg: solid ? $r('app.color.orca_blue') : $r('app.color.orca_skill_token_bg')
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

@Component
export struct OrcaGroupedCard {
  @Prop cardRadius: number = OrcaRadius.CARD;
  @Prop cardColor: ResourceColor = $r('app.color.orca_card');
  @Prop showBorder: boolean = true;
  @Prop cardPadding: number = 0;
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
    .backgroundColor(this.cardColor)
    .borderRadius(this.cardRadius)
    .border(this.showBorder ? { width: 0.5, color: $r('app.color.orca_border') } : { width: 0 })
    .clip(true)
  }
}

@Component
export struct OrcaPrimaryButton {
  @Prop label: string = '';
  @Prop leadingSymbol: Resource | null = null;
  @Prop fullWidth: boolean = true;
  @Prop isEnabled: boolean = true;
  @Prop loading: boolean = false;
  @Prop destructive: boolean = false;
  @Prop buttonHeight: number = OrcaTouch.MIN_TARGET;
  @Prop a11yLabel: string = '';
  onTap: () => void = () => {};

  build() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: OrcaSpacing.SM }) {
        if (this.loading) {
          LoadingProgress()
            .width(18)
            .height(18)
            .color(this.destructive ? $r('app.color.orca_on_destructive') : $r('app.color.orca_button_primary_fg'))
        } else if (this.leadingSymbol !== null) {
          SymbolGlyph(this.leadingSymbol)
            .fontSize(OrcaIconSize.LG)
            .fontColor([
              this.destructive ? $r('app.color.orca_on_destructive') : $r('app.color.orca_button_primary_fg')
            ])
        }
        Text(this.label)
          .fontSize($r('app.float.orca_button_size'))
          .lineHeight($r('app.float.orca_button_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.destructive ? $r('app.color.orca_on_destructive') : $r('app.color.orca_button_primary_fg'))
          .maxLines(1)
          .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    }
    .width(this.fullWidth ? '100%' : undefined)
    .height(this.buttonHeight)
    .padding({ left: OrcaSpacing.LGX, right: OrcaSpacing.LGX })
    .backgroundColor(this.destructive ? $r('app.color.orca_destructive') : $r('app.color.orca_button_primary_bg'))
    .enabled(this.isEnabled && !this.loading)
    .opacity(this.isEnabled && !this.loading ? 1 : OrcaFeedback.DISABLED_OPACITY)
    .stateEffect(false)
    .stateStyles({
      normal: {
        .opacity(this.isEnabled && !this.loading ? 1 : OrcaFeedback.DISABLED_OPACITY)
      },
      pressed: {
        .opacity(0.86)
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .hoverEffect(HoverEffect.Highlight)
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

@Component
export struct OrcaSecondaryButton {
  @Prop label: string = '';
  @Prop leadingSymbol: Resource | null = null;
  @Prop fullWidth: boolean = true;
  @Prop isEnabled: boolean = true;
  @Prop destructive: boolean = false;
  @Prop buttonHeight: number = OrcaTouch.MIN_TARGET;
  @Prop a11yLabel: string = '';
  onTap: () => void = () => {};

  build() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: OrcaSpacing.SM }) {
        if (this.leadingSymbol !== null) {
          SymbolGlyph(this.leadingSymbol)
            .fontSize(OrcaIconSize.LG)
            .fontColor([
              this.destructive ? $r('app.color.orca_destructive') : $r('app.color.orca_button_secondary_fg')
            ])
        }
        Text(this.label)
          .fontSize($r('app.float.orca_button_size'))
          .lineHeight($r('app.float.orca_button_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.destructive ? $r('app.color.orca_destructive') : $r('app.color.orca_button_secondary_fg'))
          .maxLines(1)
          .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    }
    .width(this.fullWidth ? '100%' : undefined)
    .height(this.buttonHeight)
    .padding({ left: OrcaSpacing.LGX, right: OrcaSpacing.LGX })
    .backgroundColor($r('app.color.orca_button_secondary_bg'))
    .border({ width: 0.5, color: $r('app.color.orca_border') })
    .enabled(this.isEnabled)
    .opacity(this.isEnabled ? 1 : OrcaFeedback.DISABLED_OPACITY)
    .stateEffect(false)
    .stateStyles({
      normal: {
        .backgroundColor($r('app.color.orca_button_secondary_bg'))
      },
      pressed: {
        .backgroundColor($r('app.color.orca_pressed'))
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .hoverEffect(HoverEffect.Highlight)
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

@Component
export struct OrcaIconButton {
  @Prop symbol: Resource = $r('sys.symbol.chevron_backward');
  @Prop iconSize: number = 20;
  @Prop buttonSize: number = OrcaTouch.ICON_BUTTON;
  @Prop active: boolean = false;
  @Prop glass: boolean = false;
  @Prop iconColor: Resource | null = null;
  @Prop isEnabled: boolean = true;
  @Prop a11yLabel: string = '';
  @Prop bounceTrigger: number = 0;
  onTap: () => void = () => {};

  private resolvedIconColor(): Resource {
    if (this.iconColor !== null) {
      return this.iconColor;
    }
    return this.active ? $r('app.color.orca_blue') : $r('app.color.orca_foreground');
  }

  private resolvedBackground(): ResourceColor {
    if (this.active) {
      return $r('app.color.orca_selected');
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
      }
      .width(this.buttonSize)
      .height(this.buttonSize)
    }
    .width(this.buttonSize)
    .height(this.buttonSize)
    .padding(0)
    .backgroundColor(this.resolvedBackground())
    .backgroundBlurStyle(this.glass ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE)
    .border(this.glass ? { width: 0.5, color: $r('app.color.orca_border') } : { width: 0 })
    .enabled(this.isEnabled)
    .opacity(this.isEnabled ? 1 : OrcaFeedback.DISABLED_OPACITY)
    .responseRegion({ x: -2, y: -2, width: OrcaTouch.MIN_TARGET, height: OrcaTouch.MIN_TARGET })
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

@Component
export struct OrcaStatusPill {
  @Prop label: string = '';
  @Prop tone: OrcaPillTone = 'muted';
  @Prop solid: boolean = false;
  @Prop leadingSymbol: Resource | null = null;

  private toneColors(): OrcaToneColors {
    return resolveOrcaPillColors(this.tone, this.solid);
  }

  build() {
    Row({ space: OrcaSpacing.XS }) {
      if (this.leadingSymbol !== null) {
        SymbolGlyph(this.leadingSymbol)
          .fontSize(OrcaIconSize.XS)
          .fontColor([this.toneColors().fg])
      }
      Text(this.label)
        .fontSize($r('app.float.orca_badge_size'))
        .lineHeight($r('app.float.orca_badge_line'))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.toneColors().fg)
        .maxLines(1)
        .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM, top: 3, bottom: 3 })
    .backgroundColor(this.toneColors().bg)
    .borderRadius(OrcaRadius.PILL)
    .alignItems(VerticalAlign.Center)
  }
}

@Component
export struct OrcaTextField {
  @Prop value: string = '';
  @Prop placeholder: string = '';
  @Prop label: string = '';
  @Prop errorText: string = '';
  @Prop inputType: InputType = InputType.Normal;
  @Prop enterKeyType: EnterKeyType = EnterKeyType.Done;
  @Prop maxLength: number = 0;
  @Prop fieldHeight: number = 46;
  @Prop fieldRadius: number = OrcaRadius.CONTROL;
  @Prop fieldBg: ResourceColor = $r('app.color.orca_composer_control');
  @Prop showClearButton: boolean = false;
  @Prop isEnabled: boolean = true;
  @Prop monospace: boolean = false;
  onChange: (value: string) => void = () => {};
  onSubmit: (enterKey: EnterKeyType) => void = () => {};

  build() {
    Column({ space: OrcaSpacing.XSM }) {
      if (this.label) {
        Text(this.label)
          .fontSize($r('app.float.orca_sectionheader_size'))
          .lineHeight($r('app.float.orca_sectionheader_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_muted'))
          .width('100%')
      }

      Row({ space: OrcaSpacing.XS }) {
        TextInput({ text: this.value, placeholder: this.placeholder })
          .layoutWeight(1)
          .height('100%')
          .type(this.inputType)
          .enterKeyType(this.enterKeyType)
          .maxLength(this.maxLength > 0 ? this.maxLength : 32768)
          .fontSize($r('app.float.orca_field_size'))
          .fontFamily(this.monospace ? OrcaTypography.MONO_FAMILY : undefined)
          .fontColor($r('app.color.orca_foreground'))
          .placeholderColor($r('app.color.orca_muted'))
          .backgroundColor(Color.Transparent)
          .padding({ left: 0, right: 0 })
          .enabled(this.isEnabled)
          .onChange((next: string) => {
            this.onChange(next);
          })
          .onSubmit((enterKey: EnterKeyType) => {
            this.onSubmit(enterKey);
          })

        if (this.showClearButton && this.value.length > 0 && this.isEnabled) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
              .fontSize(OrcaIconSize.MD)
              .fontColor([$r('app.color.orca_muted')])
          }
          .width(24)
          .height(24)
          .padding(0)
          .backgroundColor(Color.Transparent)
          .responseRegion({ x: -10, y: -10, width: OrcaTouch.ICON_BUTTON, height: OrcaTouch.ICON_BUTTON })
          .onClick(() => {
            systemKits.haptics.impact('light');
            this.onChange('');
          })
        }
      }
      .width('100%')
      .height(this.fieldHeight)
      .constraintSize({ minHeight: OrcaTouch.ICON_BUTTON })
      .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
      .backgroundColor(this.fieldBg)
      .borderRadius(this.fieldRadius)
      .border({
        width: this.errorText ? 1 : 0.75,
        color: this.errorText ? $r('app.color.orca_destructive') : $r('app.color.orca_input_border')
      })
      .opacity(this.isEnabled ? 1 : OrcaFeedback.DISABLED_OPACITY)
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

@Component
export struct OrcaTextArea {
  @Prop value: string = '';
  @Prop placeholder: string = '';
  @Prop label: string = '';
  @Prop errorText: string = '';
  @Prop enterKeyType: EnterKeyType = EnterKeyType.NEW_LINE;
  @Prop maxLength: number = 0;
  @Prop areaHeight: number = 104;
  @Prop fieldRadius: number = OrcaRadius.CONTROL;
  @Prop fieldBg: ResourceColor = $r('app.color.orca_composer_control');
  @Prop isEnabled: boolean = true;
  @Prop monospace: boolean = false;
  onChange: (value: string) => void = () => {};
  onSubmit: (enterKey: EnterKeyType) => void = () => {};

  build() {
    Column({ space: OrcaSpacing.XSM }) {
      if (this.label) {
        Text(this.label)
          .fontSize($r('app.float.orca_sectionheader_size'))
          .lineHeight($r('app.float.orca_sectionheader_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_muted'))
          .width('100%')
      }

      TextArea({ text: this.value, placeholder: this.placeholder })
        .width('100%')
        .height(this.areaHeight)
        .enterKeyType(this.enterKeyType)
        .maxLength(this.maxLength > 0 ? this.maxLength : 32768)
        .fontSize($r('app.float.orca_field_size'))
        .fontFamily(this.monospace ? OrcaTypography.MONO_FAMILY : undefined)
        .fontColor($r('app.color.orca_foreground'))
        .placeholderColor($r('app.color.orca_muted'))
        .backgroundColor(this.fieldBg)
        .borderRadius(this.fieldRadius)
        .border({
          width: this.errorText ? 1 : 0.75,
          color: this.errorText ? $r('app.color.orca_destructive') : $r('app.color.orca_input_border')
        })
        .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.SM, bottom: OrcaSpacing.SM })
        .enabled(this.isEnabled)
        .opacity(this.isEnabled ? 1 : OrcaFeedback.DISABLED_OPACITY)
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

@Component
export struct OrcaFilterChip {
  @Prop label: string = '';
  @Prop selected: boolean = false;
  @Prop leadingSymbol: Resource | null = null;
  @Prop badgeText: string = '';
  @Prop fullWidth: boolean = false;
  @Prop chipHeight: number = OrcaTouch.COMPACT_CHIP;
  @Prop a11yLabel: string = '';
  onTap: () => void = () => {};

  private fgColor(): Resource {
    return this.selected ? $r('app.color.orca_button_primary_fg') : $r('app.color.orca_button_secondary_fg');
  }

  private bgColor(): Resource {
    return this.selected ? $r('app.color.orca_button_primary_bg') : $r('app.color.orca_button_secondary_bg');
  }

  build() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: OrcaSpacing.XSM }) {
        if (this.leadingSymbol !== null) {
          SymbolGlyph(this.leadingSymbol)
            .fontSize(OrcaIconSize.SM)
            .fontColor([this.fgColor()])
        }
        Text(this.label)
          .fontSize($r('app.float.orca_buttoncompact_size'))
          .lineHeight($r('app.float.orca_buttoncompact_line'))
          .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.fgColor())
          .maxLines(1)
          .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.badgeText) {
          Text(this.badgeText)
            .fontSize($r('app.float.orca_badge_size'))
            .lineHeight($r('app.float.orca_badge_line'))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.fgColor())
            .opacity(0.85)
            .maxLines(1)
            .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
        }
      }
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    }
    .width(this.fullWidth ? '100%' : undefined)
    .height(this.chipHeight)
    .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
    .backgroundColor(this.bgColor())
    .border(this.selected ? { width: 0 } : { width: 0.5, color: $r('app.color.orca_border') })
    .responseRegion({ x: 0, y: -4, width: '100%', height: OrcaTouch.MIN_TARGET })
    .stateEffect(false)
    .stateStyles({
      normal: {
        .backgroundColor(this.bgColor())
        .opacity(1)
      },
      pressed: {
        .opacity(0.85)
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityText(this.a11yLabel || this.label)
    .onClick(() => {
      systemKits.haptics.impact('selection');
      this.onTap();
    })
  }
}

@Component
export struct OrcaBadgeIconButton {
  @Prop symbol: Resource = $r('sys.symbol.slider_horizontal_2');
  @Prop badgeCount: number = 0;
  @Prop badgeText: string = '';
  @Prop badgeTone: OrcaPillTone = 'accent';
  @Prop iconSize: number = OrcaIconSize.LG;
  @Prop buttonSize: number = OrcaTouch.ICON_BUTTON;
  @Prop active: boolean = false;
  @Prop glass: boolean = false;
  @Prop iconColor: Resource | null = null;
  @Prop isEnabled: boolean = true;
  @Prop a11yLabel: string = '';
  @Prop bounceTrigger: number = 0;
  onTap: () => void = () => {};

  private resolvedBadgeText(): string {
    if (this.badgeText) {
      return this.badgeText;
    }
    if (this.badgeCount > 0) {
      return this.badgeCount > 99 ? '99+' : String(this.badgeCount);
    }
    return '';
  }

  private badgeColors(): OrcaToneColors {
    return resolveOrcaPillColors(this.badgeTone, true);
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      OrcaIconButton({
        symbol: this.symbol,
        iconSize: this.iconSize,
        buttonSize: this.buttonSize,
        active: this.active,
        glass: this.glass,
        iconColor: this.iconColor,
        isEnabled: this.isEnabled,
        a11yLabel: this.a11yLabel,
        bounceTrigger: this.bounceTrigger,
        onTap: () => {
          this.onTap();
        }
      })

      if (this.resolvedBadgeText().length > 0) {
        Text(this.resolvedBadgeText())
          .fontSize(OrcaTypography.BADGE)
          .lineHeight(OrcaTypography.BADGE_LINE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.badgeColors().fg)
          .backgroundColor(this.badgeColors().bg)
          .borderRadius(OrcaRadius.PILL)
          .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
          .margin({ top: 2, right: 2 })
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width(this.buttonSize)
    .height(this.buttonSize)
  }
}

@Component
export struct OrcaSkeletonRow {
  @Prop showAvatar: boolean = true;
  @Prop compact: boolean = false;
  @State private pulseOpacity: number = 0.45;

  build() {
    Row({ space: OrcaSpacing.MD }) {
      if (this.showAvatar) {
        Column()
          .width(this.compact ? 28 : 36)
          .height(this.compact ? 28 : 36)
          .borderRadius(OrcaRadius.TILE)
          .backgroundColor($r('app.color.orca_translucent_fill'))
      }
      Column({ space: OrcaSpacing.SM }) {
        Column()
          .width('62%')
          .height(14)
          .borderRadius(OrcaRadius.MARK)
          .backgroundColor($r('app.color.orca_translucent_fill'))
        Column()
          .width('86%')
          .height(11)
          .borderRadius(OrcaRadius.MARK)
          .backgroundColor($r('app.color.orca_translucent_fill'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({
      left: OrcaSpacing.LG,
      right: OrcaSpacing.LG,
      top: this.compact ? OrcaSpacing.MD : 14,
      bottom: this.compact ? OrcaSpacing.MD : 14
    })
    .alignItems(VerticalAlign.Center)
    .opacity(this.pulseOpacity)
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

@Component
export struct OrcaSkeletonCard {
  @Prop rowCount: number = 3;
  @Prop showAvatar: boolean = true;

  private rowIndices(): number[] {
    const count = Math.max(1, Math.min(8, this.rowCount));
    const list: number[] = [];
    for (let i = 0; i < count; i++) {
      list.push(i);
    }
    return list;
  }

  build() {
    OrcaGroupedCard() {
      ForEach(this.rowIndices(), (idx: number) => {
        if (idx > 0) {
          Divider()
            .color($r('app.color.orca_separator'))
            .strokeWidth(0.5)
            .margin({ left: this.showAvatar ? 64 : OrcaSpacing.LG })
        }
        OrcaSkeletonRow({ showAvatar: this.showAvatar })
      }, (idx: number) => `orca-skeleton-row-${idx}`)
    }
  }
}
