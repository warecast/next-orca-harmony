import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import {
  HARMONY_SUPPORTED_LOCALES,
  getHarmonyLocaleNativeName,
  resolveHarmonySystemLocale,
  t
} from '../../i18n/harmony-i18n';
import {
  BreakpointType,
  ROUTE_SETTINGS_APPEARANCE_CARD_META,
  ROUTE_SETTINGS_APPEARANCE_LANGUAGE,
  ROUTE_SETTINGS_APPEARANCE_TEXT,
  ROUTE_SETTINGS_APPEARANCE_THEME
} from '../../navigation/Routes';
import {
  FONT_SCALE_OPTIONS,
  FontScalePreference,
  resolveFontSizeScaleValue
} from '../../persistence/settings-store';
import { ShellStore } from '../../state/ShellStore';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import {
  getWindowStorageNumber,
  setWindowStorageBoolean,
  WINDOW_STORAGE_KEYS
} from '../../state/WindowStorageKeys';
import {
  APP_ICON_CATALOG,
  APP_ICON_DEFAULT_ID,
  AppIconOption
} from '../../platform/app-icon-catalog';
import {
  appIconPreviewResource,
  applyAppIcon,
  getActiveAppIconId,
  isAlternateIconSupported
} from '../../platform/app-icon-service';
import {
  ALL_CARD_META_FIELDS,
  CardMetaField,
  CardMetaSlotTarget,
  CardMetaValues,
  DEFAULT_CARD_META_SLOTS,
  cardMetaSlotsKey,
  getCardMetaFieldSlot
} from '../../application/card-meta-slots';
import { showToastMessage } from '../../ui/Feedback';
import { AgentStatusAvatar } from '../../ui/AgentStatusAvatar';
import { AppSelectRow, AppToggleRow } from '../../ui/AppFormRows';
import {
  AppSettingsDivider,
  AppSettingsPage,
  AppSettingsSection,
  SETTINGS_DIVIDER_INSET_ICON
} from '../../ui/AppSettingsShell';
import { appSheetOptions } from '../../ui/AppSheet';
import { CardMetaSlotRow } from '../../ui/CardMetaSlotRow';
import { SettingsRowItem } from '../../ui/SwipeRows';
import { TabOrderSheet } from '../home/TabOrderSheet';
import { AppIconSize, AppRadius, AppSpacing, AppTypography } from '../../ui/AppTheme';
import { appAccent } from '../../ui/AppAccentTheme';
import {
  APP_ACCENT_THEMES,
  AppAccentThemeSpec,
  AppAccentTokens,
  findAppAccentTheme,
  resolveAppAccentTokens
} from '../../ui/app-accent-themes';

function buildLocaleOptions(): string[] {
  const options: string[] = ['system'];
  for (let i = 0; i < HARMONY_SUPPORTED_LOCALES.length; i++) {
    options.push(HARMONY_SUPPORTED_LOCALES[i]);
  }
  return options;
}

function buildFontScaleOptions(): FontScalePreference[] {
  const options: FontScalePreference[] = [];
  for (let i = 0; i < FONT_SCALE_OPTIONS.length; i++) {
    options.push(FONT_SCALE_OPTIONS[i]);
  }
  return options;
}

const LANGUAGE_PICKER_OPTIONS: string[] = buildLocaleOptions();
const FONT_SCALE_PICKER_OPTIONS: FontScalePreference[] = buildFontScaleOptions();
const THEME_INDICES: number[] = [0, 1, 2];
const APP_ICON_ROWS: AppIconOption[][] = [
  APP_ICON_CATALOG.slice(0, 3),
  APP_ICON_CATALOG.slice(3, 6)
];
const FOLLOW_ICON_THEME_SPEC: AppAccentThemeSpec = APP_ACCENT_THEMES[0];
const COLOR_ACCENT_THEME_ROWS: AppAccentThemeSpec[][] = buildAccentRows(APP_ACCENT_THEMES.slice(1), 2);
const CARD_META_SLOT_TARGETS: ReadonlyArray<CardMetaSlotTarget> = ['left', 'right', 'hidden'];

function buildAccentRows(
  items: ReadonlyArray<AppAccentThemeSpec>,
  size: number
): AppAccentThemeSpec[][] {
  const rows: AppAccentThemeSpec[][] = [];
  for (let i = 0; i < items.length; i += size) {
    rows.push(items.slice(i, i + size));
  }
  return rows;
}

function appIconLabel(iconId: string): string {
  switch (iconId) {
    case 'daylight':
      return t('settings.harmony.appearance.appIcon.names.daylight');
    case 'lagoon':
      return t('settings.harmony.appearance.appIcon.names.lagoon');
    case 'aurora':
      return t('settings.harmony.appearance.appIcon.names.aurora');
    case 'sunrise':
      return t('settings.harmony.appearance.appIcon.names.sunrise');
    case 'graphite':
      return t('settings.harmony.appearance.appIcon.names.graphite');
    default:
      return t('settings.harmony.appearance.appIcon.names.midnight');
  }
}

function fontScaleShortTitle(shell: ShellStore, option: FontScalePreference): string {
  const zh = shell.language.toLowerCase().startsWith('zh');
  if (option === 'system') {
    const stored = getWindowStorageNumber(WINDOW_STORAGE_KEYS.SYSTEM_FONT_SCALE);
    const scale = stored !== undefined ? stored : shell.settingsState.systemFontScale;
    const pct = Math.round(resolveFontSizeScaleValue('system', scale) * 100);
    return zh ? `跟随系统（${pct}%）` : `Follow System (${pct}%)`;
  }
  if (option === 'small') {
    return zh ? '紧凑（90%）' : 'Compact (90%)';
  }
  if (option === 'standard') {
    return zh ? '标准（100%）' : 'Standard (100%)';
  }
  if (option === 'large') {
    return zh ? '大（115%）' : 'Large (115%)';
  }
  return zh ? '特大（130%）' : 'Extra Large (130%)';
}

function languageOptionDisplayTitle(option: string): string {
  if (option === 'system') {
    const currentSystem = getHarmonyLocaleNativeName(resolveHarmonySystemLocale());
    return t('settings.appearance.language.systemWithCurrent', buildI18nParams('language', currentSystem));
  }
  return getHarmonyLocaleNativeName(option);
}

@ComponentV2
struct CardMetaFieldControlRow {
  @Param fieldLabel: string = '';
  @Param activeTarget: CardMetaSlotTarget = 'hidden';
  @Param leftLabel: string = '';
  @Param rightLabel: string = '';
  @Param hiddenLabel: string = '';
  @Event onSelect: (target: CardMetaSlotTarget) => void = () => {};

  private labelFor(target: CardMetaSlotTarget): string {
    if (target === 'left') {
      return this.leftLabel;
    }
    if (target === 'right') {
      return this.rightLabel;
    }
    return this.hiddenLabel;
  }

  build() {
    Row({ space: AppSpacing.SM }) {
      Text(this.fieldLabel)
        .layoutWeight(1)
        .fontSize($r('app.float.orca_rowtitle_size'))
        .fontColor($r('app.color.orca_foreground'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      Row({ space: 4 }) {
        ForEach(
          CARD_META_SLOT_TARGETS.slice(),
          (target: CardMetaSlotTarget) => {
            Text(this.labelFor(target))
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(this.activeTarget === target ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.activeTarget === target ? appAccent.accent : $r('app.color.orca_muted'))
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(AppRadius.PILL)
              .backgroundColor(this.activeTarget === target ? appAccent.selectedBg : appAccent.panelBg)
              .border({
                width: 0.5,
                color: this.activeTarget === target ? appAccent.accent : appAccent.cardBorder
              })
              .animation({ duration: 150, curve: Curve.EaseOut })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => this.onSelect(target))
          },
          (target: CardMetaSlotTarget) => target
        )
      }
      .flexShrink(0)
    }
    .width('100%')
    .constraintSize({ minHeight: 46 })
    .padding({
      left: AppSpacing.LG,
      right: AppSpacing.LG,
      top: AppSpacing.XS,
      bottom: AppSpacing.XS
    })
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
export struct AppearanceSettings {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};
  @Event onNavigate: (route: string) => void = () => {};

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  @Local private tabOrderSheetOpen: boolean = false;

  private isZh(): boolean {
    return this.shell.language.toLowerCase().startsWith('zh');
  }

  private selectedThemeIndex(): number {
    return Math.max(0, Math.min(2, this.shell.themeIndex));
  }

  private syncSystemBarContrast(themeIndex: number): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const isDark = themeIndex === 2
        ? true
        : themeIndex === 1
          ? false
          : (ctx.config?.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      setWindowStorageBoolean(WINDOW_STORAGE_KEYS.IS_DARK_MODE, isDark);
      if (this.windowMetrics.is2in1) {
        return;
      }
      const contentColor = isDark ? '#E5FFFFFF' : '#E5000000';
      void window.getLastWindow(ctx).then((win: window.Window) => {
        void win.setWindowSystemBarProperties({
          statusBarColor: '#00000000',
          navigationBarColor: '#00000000',
          statusBarContentColor: contentColor,
          navigationBarContentColor: contentColor
        });
      }).catch(() => {});
    } catch {
      // EntryAbility.onConfigurationUpdate also syncs system bar contrast
    }
  }

  private accentSummary(): string {
    const spec = findAppAccentTheme(appAccent.themeId);
    return this.isZh() ? spec.nameZh : spec.nameEn;
  }

  private textSizeSummary(): string {
    const pref = this.shell.settingsState.fontScalePreference;
    if (pref === 'system') {
      return this.isZh() ? '跟随系统' : 'System';
    }
    const pct = Math.round(this.shell.settingsState.effectiveFontScale() * 100);
    return `${pct}%`;
  }

  private cardMetaSummary(): string {
    const slots = this.shell.settingsState.cardMetaSlots;
    const leftCount = slots.left.length;
    const rightCount = slots.right.length;
    if (leftCount === 0 && rightCount === 0) {
      return this.isZh() ? '全部隐藏' : 'Hidden';
    }
    return this.isZh() ? `左 ${leftCount} · 右 ${rightCount}` : `L${leftCount} · R${rightCount}`;
  }

  private languageSummary(): string {
    const pref = this.shell.languagePreference || 'system';
    if (pref === 'system') {
      return this.isZh() ? '跟随系统' : 'System';
    }
    return getHarmonyLocaleNativeName(pref);
  }

  build() {
    Column() {
      AppSettingsPage({
        title: t('settings.menuItems.appearance'),
        breakpoint: this.breakpoint,
        onBack: () => this.onBack()
      }) {
        AppSettingsSection({
          title: t('settings.appearance.theme.heading')
        }) {
          Column({ space: 10 }) {
            Row({ space: 2 }) {
              Repeat(THEME_INDICES)
                .each((itemWrap: RepeatItem<number>) => {
                  Text(this.shell.themeName(itemWrap.item))
                    .layoutWeight(1)
                    .height(34)
                    .textAlign(TextAlign.Center)
                    .fontSize($r('app.float.orca_buttoncompact_size'))
                    .fontWeight(FontWeight.Medium)
                    .maxLines(1)
                    .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .fontColor(
                      this.selectedThemeIndex() === itemWrap.item
                        ? $r('app.color.orca_button_primary_fg')
                        : $r('app.color.orca_muted')
                    )
                    .backgroundColor(
                      this.selectedThemeIndex() === itemWrap.item
                        ? appAccent.primaryBg
                        : Color.Transparent
                    )
                    .borderRadius(AppRadius.PILL)
                    .hoverEffect(HoverEffect.Highlight)
                    .onClick(() => {
                      this.shell.kits?.haptics.impact('selection');
                      this.shell.setThemeIndex(itemWrap.item);
                      this.syncSystemBarContrast(itemWrap.item);
                    })
                })
                .key((idx: number) => `theme-seg:${idx}`)
            }
            .width('100%')
            .padding(3)
            .borderRadius(AppRadius.PILL)
            .backgroundColor(appAccent.panelBg)
            .border({ width: 0.5, color: appAccent.cardBorder })
          }
          .width('100%')
          .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })

          AppSettingsDivider()

          SettingsRowItem({
            title: this.isZh() ? '应用图标与主题配色' : 'App Icon & Accent Theme',
            trailingValue: this.accentSummary(),
            leadingSymbol: $r('sys.symbol.paintpalette_fill'),
            leadingSymbolColor: appAccent.accent,
            leadingVariant: 'tinted',
            grouped: true,
            onTap: () => this.onNavigate(ROUTE_SETTINGS_APPEARANCE_THEME)
          })
        }

        AppSettingsSection({
          title: this.isZh() ? '排版与信息展示' : 'Typography & Layout'
        }) {
          SettingsRowItem({
            title: this.isZh() ? '字号与缩放' : 'Text Size',
            trailingValue: this.textSizeSummary(),
            leadingSymbol: $r('sys.symbol.textformat_size_square'),
            leadingSymbolColor: appAccent.accent,
            leadingVariant: 'tinted',
            grouped: true,
            onTap: () => this.onNavigate(ROUTE_SETTINGS_APPEARANCE_TEXT)
          })
          AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
          SettingsRowItem({
            title: t('settings.harmony.appearance.cardMeta.sectionTitle'),
            trailingValue: this.cardMetaSummary(),
            leadingSymbol: $r('sys.symbol.list_bullet_square'),
            leadingSymbolColor: appAccent.accent,
            leadingVariant: 'tinted',
            grouped: true,
            onTap: () => this.onNavigate(ROUTE_SETTINGS_APPEARANCE_CARD_META)
          })
        }

        AppSettingsSection({
          title: this.isZh() ? '导航与语言' : 'Navigation & Language'
        }) {
          SettingsRowItem({
            title: t('settings.harmony.appearance.bottomTabOrder'),
            subtitle: t('settings.harmony.appearance.bottomTabOrderDesc'),
            leadingSymbol: $r('sys.symbol.line_3_horizontal'),
            leadingSymbolColor: appAccent.accent,
            leadingVariant: 'tinted',
            grouped: true,
            onTap: () => {
              this.tabOrderSheetOpen = true;
            }
          })
          AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
          AppToggleRow({
            title: t('settings.harmony.appearance.compactFolders'),
            subtitle: t('settings.harmony.appearance.compactFoldersDesc'),
            isOn: this.shell.settingsState.compactFolders,
            grouped: true,
            showDivider: false,
            onChange: (enabled: boolean) => {
              this.shell.settingsState.setCompactFolders(enabled);
            }
          })
          AppSettingsDivider()
          SettingsRowItem({
            title: t('settings.appearance.language.heading'),
            trailingValue: this.languageSummary(),
            leadingSymbol: $r('sys.symbol.translate'),
            leadingSymbolColor: appAccent.accent,
            leadingVariant: 'tinted',
            grouped: true,
            onTap: () => this.onNavigate(ROUTE_SETTINGS_APPEARANCE_LANGUAGE)
          })
        }
      }
    }
    .width('100%')
    .height('100%')
    .bindSheet(
      this.tabOrderSheetOpen!!,
      this.tabOrderSheetBuilder(),
      appSheetOptions(this.breakpoint, SheetSize.MEDIUM, () => {
        this.tabOrderSheetOpen = false;
      })
    )
  }

  @Builder
  private tabOrderSheetBuilder() {
    TabOrderSheet({
      shell: this.shell,
      onClose: () => {
        this.tabOrderSheetOpen = false;
      }
    })
  }
}

@ComponentV2
export struct AppearanceThemeSettings {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  @Local private alternateIconSupported: boolean = false;
  @Local private activeIconId: string = APP_ICON_DEFAULT_ID;
  @Local private iconBusy: boolean = false;
  @Local private themeSelectBounce: number = -1;

  aboutToAppear(): void {
    this.alternateIconSupported = isAlternateIconSupported();
    if (this.alternateIconSupported) {
      void getActiveAppIconId().then((id: string) => {
        this.activeIconId = id;
      });
    }
  }

  private isZh(): boolean {
    return this.shell.language.toLowerCase().startsWith('zh');
  }

  private async selectAppIcon(iconId: string): Promise<void> {
    if (this.iconBusy || iconId === this.activeIconId) {
      return;
    }
    this.iconBusy = true;
    try {
      const res = await applyAppIcon(iconId);
      if (res.ok) {
        this.activeIconId = res.activeId;
        appAccent.onAppIconChanged(res.activeId);
        showToastMessage(t('settings.harmony.appearance.appIcon.switched'), 1800, this.getUIContext());
      } else {
        showToastMessage(
          t('settings.harmony.appearance.appIcon.switchFailed'),
          2200,
          this.getUIContext()
        );
      }
    } finally {
      this.iconBusy = false;
    }
  }

  private accentLabel(spec: AppAccentThemeSpec): string {
    return this.isZh() ? spec.nameZh : spec.nameEn;
  }

  private previewTokens(spec: AppAccentThemeSpec): AppAccentTokens {
    return resolveAppAccentTokens(spec.id, appAccent.isDark, this.activeIconId);
  }

  private selectAccentTheme(spec: AppAccentThemeSpec): void {
    this.shell.kits?.haptics.impact('selection');
    let ctx: common.Context | undefined = undefined;
    try {
      ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    } catch {
      ctx = undefined;
    }
    appAccent.setThemeId(spec.id, ctx);
    this.themeSelectBounce = this.themeSelectBounce < 0 ? 1 : this.themeSelectBounce + 1;
    showToastMessage(
      t('settings.harmony.appearance.accent.switched', buildI18nParams('name', this.accentLabel(spec))),
      1600,
      this.getUIContext()
    );
  }

  @Builder
  private followIconSyncRow() {
    Row({ space: AppSpacing.MD }) {
      Image(appIconPreviewResource(this.activeIconId))
        .width(34)
        .height(34)
        .borderRadius(9)
        .objectFit(ImageFit.Cover)
        .clip(true)
        .border({ width: 0.5, color: appAccent.cardBorder })

      Column({ space: 2 }) {
        Text(this.accentLabel(FOLLOW_ICON_THEME_SPEC))
          .fontSize($r('app.float.orca_rowtitle_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
        Text(this.isZh() ? '自动匹配当前应用图标色调' : 'Matches active app icon automatically')
          .fontSize($r('app.float.orca_meta_size'))
          .fontColor($r('app.color.orca_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (appAccent.themeId === 'follow-icon') {
        SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
          .fontSize(AppIconSize.LG)
          .fontColor([appAccent.accent])
          .symbolEffect(
            new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP),
            this.themeSelectBounce
          )
      } else {
        SymbolGlyph($r('sys.symbol.circle'))
          .fontSize(AppIconSize.LG)
          .fontColor([appAccent.cardBorder])
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(14)
    .backgroundColor(appAccent.themeId === 'follow-icon' ? appAccent.selectedBg : appAccent.panelBg)
    .border({
      width: appAccent.themeId === 'follow-icon' ? 1.5 : 0.5,
      color: appAccent.themeId === 'follow-icon' ? appAccent.accent : appAccent.cardBorder
    })
    .animation({ duration: 180, curve: Curve.EaseOut })
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityGroup(true)
    .onClick(() => this.selectAccentTheme(FOLLOW_ICON_THEME_SPEC))
  }

  @Builder
  private accentThemeCard(spec: AppAccentThemeSpec) {
    Column({ space: 8 }) {
      Column({ space: 5 }) {
        Column({ space: 5 }) {
          Row({ space: 6 }) {
            Image(appIconPreviewResource(spec.iconId))
              .width(18)
              .height(18)
              .borderRadius(5)
              .objectFit(ImageFit.Cover)
              .clip(true)
              .border({ width: 0.5, color: this.previewTokens(spec).cardBorder })

            Column({ space: 3 }) {
              Row()
                .width('68%')
                .height(3.5)
                .borderRadius(2)
                .backgroundColor(appAccent.isDark ? '#45FFFFFF' : '#2E0F172A')
              Row()
                .width('44%')
                .height(2.5)
                .borderRadius(2)
                .backgroundColor(appAccent.isDark ? '#24FFFFFF' : '#1A0F172A')
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Row({ space: 4 }) {
            Row()
              .width(24)
              .height(6)
              .borderRadius(3)
              .linearGradient({
                angle: 150,
                colors: [
                  [this.previewTokens(spec).gradientStart, 0.0],
                  [this.previewTokens(spec).gradientEnd, 1.0]
                ]
              })
              .border({ width: 0.5, color: '#40FFFFFF' })
            Row()
              .width(16)
              .height(6)
              .borderRadius(3)
              .backgroundColor(this.previewTokens(spec).panelBg)
            Blank()
            Row()
              .width(5)
              .height(5)
              .borderRadius(3)
              .backgroundColor(this.previewTokens(spec).accent)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .layoutWeight(1)
        .padding(6)
        .borderRadius(7)
        .backgroundColor(this.previewTokens(spec).cardBg)
        .border({ width: 0.5, color: this.previewTokens(spec).cardBorder })
        .justifyContent(FlexAlign.SpaceBetween)
      }
      .width('100%')
      .height(64)
      .padding(7)
      .borderRadius(10)
      .backgroundColor(this.previewTokens(spec).pageBg)
      .border({ width: 0.5, color: this.previewTokens(spec).cardBorder })
      .justifyContent(FlexAlign.SpaceBetween)

      Row({ space: 6 }) {
        Text(this.accentLabel(spec))
          .fontSize($r('app.float.orca_buttoncompact_size'))
          .fontWeight(appAccent.themeId === spec.id ? FontWeight.Bold : FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (appAccent.themeId === spec.id) {
          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
            .fontSize(AppIconSize.MD)
            .fontColor([appAccent.accent])
            .symbolEffect(
              new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP),
              this.themeSelectBounce
            )
        } else {
          Row()
            .width(8)
            .height(8)
            .borderRadius(4)
            .backgroundColor(this.previewTokens(spec).accent)
        }
      }
      .width('100%')
      .padding({ left: 4, right: 2 })
      .alignItems(VerticalAlign.Center)
    }
    .layoutWeight(1)
    .padding(8)
    .borderRadius(14)
    .backgroundColor(appAccent.themeId === spec.id ? appAccent.selectedBg : appAccent.cardBg)
    .border({
      width: appAccent.themeId === spec.id ? 1.5 : 0.5,
      color: appAccent.themeId === spec.id ? appAccent.accent : appAccent.cardBorder
    })
    .animation({ duration: 180, curve: Curve.EaseOut })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityGroup(true)
    .onClick(() => this.selectAccentTheme(spec))
  }

  build() {
    AppSettingsPage({
      title: this.isZh() ? '应用图标与主题配色' : 'App Icon & Accent Theme',
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      if (this.alternateIconSupported) {
        AppSettingsSection({
          title: t('settings.harmony.appearance.appIcon.sectionTitle'),
          footer: t('settings.harmony.appearance.appIcon.footer')
        }) {
          Column({ space: AppSpacing.MD }) {
            ForEach(APP_ICON_ROWS, (row: AppIconOption[], rowIdx: number) => {
              Row({ space: AppSpacing.SM }) {
                ForEach(row, (opt: AppIconOption) => {
                  Column({ space: AppSpacing.XS }) {
                    Stack({ alignContent: Alignment.TopEnd }) {
                      Image(appIconPreviewResource(opt.id))
                        .width(56)
                        .height(56)
                        .borderRadius(14)
                        .objectFit(ImageFit.Cover)
                        .shadow({
                          radius: 10,
                          color: appAccent.isDark ? '#4D000000' : '#180F172A',
                          offsetX: 0,
                          offsetY: 3
                        })
                        .border({
                          width: this.activeIconId === opt.id ? 2 : 0.5,
                          color: this.activeIconId === opt.id
                            ? appAccent.accent
                            : appAccent.cardBorder
                        })
                      if (this.activeIconId === opt.id) {
                        Stack({ alignContent: Alignment.Center }) {
                          SymbolGlyph($r('sys.symbol.checkmark'))
                            .fontSize(AppIconSize.XS)
                            .fontColor([Color.White])
                        }
                        .width(18)
                        .height(18)
                        .borderRadius(9)
                        .backgroundColor(appAccent.accent)
                        .margin({ top: -4, right: -4 })
                      }
                    }
                    .width(56)
                    .height(56)

                    Text(appIconLabel(opt.id))
                      .fontSize(AppTypography.META)
                      .fontWeight(this.activeIconId === opt.id ? FontWeight.Medium : FontWeight.Regular)
                      .fontColor(
                        this.activeIconId === opt.id
                          ? appAccent.accent
                          : $r('app.color.orca_foreground')
                      )
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Center)
                  .padding({ top: 8, bottom: 8, left: 4, right: 4 })
                  .borderRadius(14)
                  .backgroundColor(this.activeIconId === opt.id ? appAccent.selectedBg : Color.Transparent)
                  .border({
                    width: this.activeIconId === opt.id ? 1 : 0.5,
                    color: this.activeIconId === opt.id ? appAccent.accent : Color.Transparent
                  })
                  .opacity(this.iconBusy ? 0.6 : 1)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    void this.selectAppIcon(opt.id);
                  })
                }, (opt: AppIconOption) => `appicon:${opt.id}:${this.activeIconId === opt.id ? 1 : 0}`)
              }
              .width('100%')
            }, (row: AppIconOption[], rowIdx: number) => `appicon-row:${rowIdx}:${this.activeIconId}`)
          }
          .width('100%')
          .padding({
            left: AppSpacing.MD,
            right: AppSpacing.MD,
            top: AppSpacing.MD,
            bottom: AppSpacing.MD
          })
        }
      }

      AppSettingsSection({
        title: t('settings.harmony.appearance.accent.sectionTitle'),
        footer: t('settings.harmony.appearance.accent.footer'),
        cardPadding: AppSpacing.MD
      }) {
        Column({ space: AppSpacing.SM }) {
          this.followIconSyncRow()
          ForEach(COLOR_ACCENT_THEME_ROWS, (row: AppAccentThemeSpec[], rowIdx: number) => {
            Row({ space: AppSpacing.SM }) {
              ForEach(row, (spec: AppAccentThemeSpec) => {
                this.accentThemeCard(spec)
              }, (spec: AppAccentThemeSpec) => `accent:${spec.id}:${appAccent.themeId === spec.id ? 1 : 0}:${appAccent.isDark ? 1 : 0}:${this.activeIconId}`)
              if (row.length < 2) {
                Column().layoutWeight(1)
              }
            }
            .width('100%')
          }, (_row: AppAccentThemeSpec[], rowIdx: number) => `accent-row:${rowIdx}:${appAccent.themeId}:${appAccent.isDark ? 1 : 0}:${this.activeIconId}`)
        }
        .width('100%')
      }
    }
  }
}

@ComponentV2
export struct AppearanceTextSettings {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  private isZh(): boolean {
    return this.shell.language.toLowerCase().startsWith('zh');
  }

  private selectedFontScale(): FontScalePreference {
    return this.shell.settingsState.fontScalePreference;
  }

  build() {
    AppSettingsPage({
      title: this.isZh() ? '字号与缩放' : 'Text Size',
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      AppSettingsSection({
        title: this.isZh() ? '效果预览' : 'Preview',
        cardPadding: AppSpacing.LG
      }) {
        Column({ space: AppSpacing.XS }) {
          Text(this.isZh() ? '已连接到工作区，正在运行测试。' : 'Connected to workspace. Running checks.')
            .fontSize(AppTypography.BODY)
            .lineHeight(AppTypography.BODY_LINE)
            .fontColor($r('app.color.orca_foreground'))
          Text(this.isZh() ? '聊天消息、列表标题与弹窗说明将按所选比例显示。' : 'Chat messages, list rows, and sheet copy scale together.')
            .fontSize(AppTypography.SECONDARY)
            .lineHeight(AppTypography.SECONDARY_LINE)
            .fontColor($r('app.color.orca_muted'))
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }

      AppSettingsSection({
        title: this.isZh() ? '文字比例' : 'Scale',
        footer: this.isZh()
          ? '调整聊天、列表、卡片与弹窗的全局文字比例。顶部标题与按钮会自动限制最大缩放以避免裁切，终端字号可在「终端」设置中单独调整。'
          : 'Scales text across chat, lists, cards, and sheets. Navigation chrome is capped to prevent clipping; terminal font size is configured separately in Terminal settings.'
      }) {
        Repeat(FONT_SCALE_PICKER_OPTIONS)
          .each((scaleWrap: RepeatItem<FontScalePreference>) => {
            Column() {
              AppSelectRow({
                title: fontScaleShortTitle(this.shell, scaleWrap.item),
                selected: this.selectedFontScale() === scaleWrap.item,
                grouped: true,
                showDivider: false,
                onTap: () => {
                  this.shell.settingsState.setFontScalePreference(scaleWrap.item);
                }
              })
              if (scaleWrap.index < FONT_SCALE_PICKER_OPTIONS.length - 1) {
                AppSettingsDivider()
              }
            }
            .width('100%')
          })
          .key((option: FontScalePreference) => `fontscale:${option}`)
      }
    }
  }
}

@ComponentV2
export struct AppearanceCardMetaSettings {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  private isZh(): boolean {
    return this.shell.language.toLowerCase().startsWith('zh');
  }

  private cardMetaFieldLabel(field: CardMetaField): string {
    return t(`settings.harmony.appearance.cardMeta.fields.${field}`);
  }

  private cardMetaTargetLabel(target: CardMetaSlotTarget): string {
    if (target === 'left') {
      return t('settings.harmony.appearance.cardMeta.slotLeft');
    }
    if (target === 'right') {
      return t('settings.harmony.appearance.cardMeta.slotRight');
    }
    return t('settings.harmony.appearance.cardMeta.slotHidden');
  }

  private previewCardMetaValues(): CardMetaValues {
    return {
      host: 'Demo Box',
      cwd: '…/podpilot-core',
      statusLabel: t('common.status.working'),
      statusState: 'working',
      statusSolid: false,
      worktree: 'feat/sync',
      diffCount: 3,
      pr: '#142'
    };
  }

  private isCardMetaDefault(): boolean {
    return cardMetaSlotsKey(this.shell.settingsState.cardMetaSlots) === cardMetaSlotsKey(DEFAULT_CARD_META_SLOTS);
  }

  private isAllCardMetaHidden(): boolean {
    const slots = this.shell.settingsState.cardMetaSlots;
    return slots.left.length === 0 && slots.right.length === 0;
  }

  @Builder
  private cardMetaPreviewCard() {
    Column({ space: AppSpacing.XS }) {
      Text(t('settings.harmony.appearance.cardMeta.previewTitle'))
        .fontSize(AppTypography.META)
        .fontColor($r('app.color.orca_muted'))
        .width('100%')

      Column({ space: AppSpacing.XS }) {
        Row({ space: AppSpacing.MD }) {
          AgentStatusAvatar({
            state: 'working',
            avatarSize: 32,
            cutoutColor: appAccent.panelBg
          })

          Column({ space: 3 }) {
            Row({ space: AppSpacing.SM }) {
              Text(this.isZh() ? '优化多协议状态同步' : 'Refine multi-protocol sync')
                .layoutWeight(1)
                .fontSize($r('app.float.orca_rowtitle_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_foreground'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('2m')
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_text_tertiary'))
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.isAllCardMetaHidden()) {
              Text(this.isZh() ? '已隐藏所有信息位' : 'All metadata slots hidden')
                .fontSize($r('app.float.orca_meta_size'))
                .lineHeight($r('app.float.orca_meta_line'))
                .fontColor($r('app.color.orca_text_tertiary'))
                .maxLines(1)
            } else {
              CardMetaSlotRow({
                config: this.shell.settingsState.cardMetaSlots,
                values: this.previewCardMetaValues(),
                compact: true
              })
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(this.isZh() ? '已完成 3 个文件校验，等待确认合并。' : 'Checked 3 files, ready to review.')
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontColor($r('app.color.orca_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .width('100%')
      .padding(AppSpacing.MD)
      .borderRadius(AppRadius.SURFACE)
      .backgroundColor(appAccent.panelBg)
      .border({ width: 0.5, color: appAccent.cardBorder })
    }
    .width('100%')
    .padding({
      left: AppSpacing.LG,
      right: AppSpacing.LG,
      top: AppSpacing.MD,
      bottom: AppSpacing.MD
    })
  }

  build() {
    AppSettingsPage({
      title: t('settings.harmony.appearance.cardMeta.sectionTitle'),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      AppSettingsSection({
        footer: t('settings.harmony.appearance.cardMeta.footer')
      }) {
        this.cardMetaPreviewCard()
        AppSettingsDivider()

        ForEach(
          ALL_CARD_META_FIELDS.slice(),
          (field: CardMetaField, idx: number) => {
            Column() {
              if (idx > 0) {
                AppSettingsDivider()
              }
              CardMetaFieldControlRow({
                fieldLabel: this.cardMetaFieldLabel(field),
                activeTarget: getCardMetaFieldSlot(this.shell.settingsState.cardMetaSlots, field),
                leftLabel: this.cardMetaTargetLabel('left'),
                rightLabel: this.cardMetaTargetLabel('right'),
                hiddenLabel: this.cardMetaTargetLabel('hidden'),
                onSelect: (target: CardMetaSlotTarget) => {
                  this.shell.kits?.haptics.impact('selection');
                  this.shell.settingsState.setCardMetaFieldSlot(field, target);
                }
              })
            }
            .width('100%')
          },
          (field: CardMetaField) => `card-meta-field:${field}`
        )

        AppSettingsDivider()

        Row() {
          Text(t('settings.harmony.appearance.cardMeta.reset'))
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.isCardMetaDefault() ? $r('app.color.orca_muted') : appAccent.accent)
        }
        .width('100%')
        .constraintSize({ minHeight: 46 })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .opacity(this.isCardMetaDefault() ? 0.45 : 1)
        .enabled(!this.isCardMetaDefault())
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => {
          if (this.isCardMetaDefault()) {
            return;
          }
          this.shell.kits?.haptics.impact('selection');
          this.shell.settingsState.resetCardMetaSlots();
        })
      }
    }
  }
}

@ComponentV2
export struct AppearanceLanguageSettings {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  private selectedLanguagePreference(): string {
    return this.shell.languagePreference || 'system';
  }

  build() {
    AppSettingsPage({
      title: t('settings.appearance.language.heading'),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      AppSettingsSection({
        footer: t('settings.appearance.language.footer')
      }) {
        Repeat(LANGUAGE_PICKER_OPTIONS)
          .each((optWrap: RepeatItem<string>) => {
            Column() {
              AppSelectRow({
                title: languageOptionDisplayTitle(optWrap.item),
                selected: this.selectedLanguagePreference() === optWrap.item,
                grouped: true,
                showDivider: false,
                onTap: () => {
                  void this.shell.changeLanguage(optWrap.item);
                }
              })
              if (optWrap.index < LANGUAGE_PICKER_OPTIONS.length - 1) {
                AppSettingsDivider()
              }
            }
            .width('100%')
          })
          .key((option: string) => `lang:${option}`)
      }
    }
  }
}
