import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import {
  HARMONY_SUPPORTED_LOCALES,
  getHarmonyLocaleNativeName,
  resolveHarmonySystemLocale,
  t
} from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import {
  FONT_SCALE_OPTIONS,
  FontScalePreference,
  resolveFontSizeScaleValue
} from '../../persistence/settings-store';
import { AppStore } from '../../state/AppStore';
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
import { showToastMessage } from '../../ui/Feedback';
import { OrcaSelectRow, OrcaToggleRow } from '../../ui/OrcaFormRows';
import { OrcaSettingsDivider, OrcaSettingsPage, OrcaSettingsSection } from '../../ui/OrcaSettingsShell';
import { orcaSheetOptions } from '../../ui/OrcaSheet';
import { SettingsRowItem } from '../../ui/SwipeRows';
import { TabOrderSheet } from '../home/TabOrderSheet';
import { OrcaRadius, OrcaSpacing, OrcaTypography } from '../../ui/OrcaTheme';
import { appAccent } from '../../ui/AppAccentTheme';
import {
  APP_ACCENT_THEMES,
  AppAccentThemeSpec,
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
const ACCENT_THEME_ROWS: AppAccentThemeSpec[][] = buildAccentRows(APP_ACCENT_THEMES, 2);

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

@ComponentV2
export struct AppearanceSettings {
  @Param store: AppStore = new AppStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  @Local private tabOrderSheetOpen: boolean = false;
  @Local private alternateIconSupported: boolean = false;
  @Local private activeIconId: string = APP_ICON_DEFAULT_ID;
  @Local private iconBusy: boolean = false;

  aboutToAppear(): void {
    this.alternateIconSupported = isAlternateIconSupported();
    if (this.alternateIconSupported) {
      void getActiveAppIconId().then((id: string) => {
        this.activeIconId = id;
      });
    }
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

  private selectedThemeIndex(): number {
    return Math.max(0, Math.min(2, this.store.themeIndex));
  }

  private isZh(): boolean {
    return this.store.language.toLowerCase().startsWith('zh');
  }

  private selectedFontScale(): FontScalePreference {
    return this.store.settingsState.fontScalePreference;
  }

  private systemScalePercent(): number {
    const stored = getWindowStorageNumber(WINDOW_STORAGE_KEYS.SYSTEM_FONT_SCALE);
    const scale = stored !== undefined ? stored : this.store.settingsState.systemFontScale;
    return Math.round(resolveFontSizeScaleValue('system', scale) * 100);
  }

  private fontScaleOptionTitle(option: FontScalePreference): string {
    const zh = this.isZh();
    if (option === 'system') {
      const pct = this.systemScalePercent();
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

  private selectedLanguagePreference(): string {
    return this.store.languagePreference || 'system';
  }

  private languageOptionTitle(option: string): string {
    if (option === 'system') {
      const currentSystem = getHarmonyLocaleNativeName(resolveHarmonySystemLocale());
      return t('settings.appearance.language.systemWithCurrent', buildI18nParams('language', currentSystem));
    }
    return getHarmonyLocaleNativeName(option);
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

  private accentLabel(spec: AppAccentThemeSpec): string {
    return this.isZh() ? spec.nameZh : spec.nameEn;
  }

  private accentSwatchColors(spec: AppAccentThemeSpec): AppAccentThemeSpec {
    if (spec.id === 'follow-icon') {
      const tokens = resolveAppAccentTokens('follow-icon', appAccent.isDark, this.activeIconId);
      return {
        id: spec.id,
        nameZh: spec.nameZh,
        nameEn: spec.nameEn,
        swatchLight: tokens.accent,
        swatchDark: tokens.accent,
        swatchStart: tokens.gradientStart,
        swatchEnd: tokens.gradientEnd,
        swatchBgLight: tokens.pageBg,
        swatchBgDark: tokens.pageBg,
        light: spec.light,
        dark: spec.dark
      };
    }
    return spec;
  }

  private selectAccentTheme(spec: AppAccentThemeSpec): void {
    this.store.kits?.haptics.impact('selection');
    let ctx: common.Context | undefined = undefined;
    try {
      ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    } catch {
      ctx = undefined;
    }
    appAccent.setThemeId(spec.id, ctx);
    showToastMessage(
      t('settings.harmony.appearance.accent.switched', buildI18nParams('name', this.accentLabel(spec))),
      1600,
      this.getUIContext()
    );
  }

  @Builder
  private accentHeroPreview() {
    Row({ space: OrcaSpacing.MD }) {
      Stack({ alignContent: Alignment.Center }) {
        Row()
          .width(28)
          .height(28)
          .borderRadius(14)
          .backgroundColor(appAccent.gradientStart)
          .opacity(0.92)
          .translate({ x: -7, y: 0 })
        Row()
          .width(28)
          .height(28)
          .borderRadius(14)
          .backgroundColor(appAccent.gradientEnd)
          .opacity(0.84)
          .translate({ x: 7, y: 0 })
      }
      .width(48)
      .height(34)

      Column({ space: 2 }) {
        Text('PodPilot Glass')
          .fontSize($r('app.float.orca_rowtitle_size'))
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
        Text(this.isZh() ? '双色玻璃按钮 · 氛围画布 · 发光描边' : 'Duo-tone glass · Atmospheric canvas')
          .fontSize($r('app.float.orca_meta_size'))
          .fontColor($r('app.color.orca_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row() {
        Text(this.isZh() ? '预览' : 'Live')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
      }
      .height(28)
      .padding({ left: 12, right: 12 })
      .borderRadius(OrcaRadius.PILL)
      .linearGradient({
        angle: 135,
        colors: [[appAccent.gradientStart, 0.0], [appAccent.gradientEnd, 1.0]]
      })
      .shadow({ radius: 10, color: appAccent.glowColor, offsetX: 0, offsetY: 3 })
      .clip(true)
    }
    .width('100%')
    .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: 12, bottom: 12 })
    .borderRadius(OrcaRadius.SURFACE)
    .backgroundColor(appAccent.pageBg)
    .border({ width: 0.5, color: appAccent.cardBorder })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private accentThemeTile(spec: AppAccentThemeSpec) {
    Row({ space: OrcaSpacing.SM }) {
      Stack({ alignContent: Alignment.Center }) {
        Row()
          .width(16)
          .height(16)
          .borderRadius(8)
          .backgroundColor(this.accentSwatchColors(spec).swatchStart)
          .opacity(0.95)
          .translate({ x: -5, y: 0 })
        Row()
          .width(16)
          .height(16)
          .borderRadius(8)
          .backgroundColor(this.accentSwatchColors(spec).swatchEnd)
          .opacity(0.86)
          .translate({ x: 5, y: 0 })
        if (spec.id === 'follow-icon') {
          SymbolGlyph($r('sys.symbol.wand_and_stars'))
            .fontSize(10)
            .fontColor([Color.White])
        }
      }
      .width(38)
      .height(26)
      .borderRadius(8)
      .backgroundColor(
        appAccent.isDark
          ? this.accentSwatchColors(spec).swatchBgDark
          : this.accentSwatchColors(spec).swatchBgLight
      )
      .border({ width: 0.5, color: '#33808080' })
      .clip(true)

      Text(this.accentLabel(spec))
        .fontSize($r('app.float.orca_buttoncompact_size'))
        .fontWeight(appAccent.themeId === spec.id ? FontWeight.Bold : FontWeight.Medium)
        .fontColor($r('app.color.orca_foreground'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      if (appAccent.themeId === spec.id) {
        SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
          .fontSize(16)
          .fontColor([appAccent.accent])
      }
    }
    .layoutWeight(1)
    .height(48)
    .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM })
    .borderRadius(OrcaRadius.CONTROL)
    .backgroundColor(appAccent.themeId === spec.id ? appAccent.selectedBg : appAccent.panelBg)
    .border({
      width: appAccent.themeId === spec.id ? 1.5 : 0.5,
      color: appAccent.themeId === spec.id ? appAccent.accent : appAccent.cardBorder
    })
    .alignItems(VerticalAlign.Center)
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityGroup(true)
    .onClick(() => this.selectAccentTheme(spec))
  }

  build() {
    Column() {
      OrcaSettingsPage({
        title: t('settings.menuItems.appearance'),
        breakpoint: this.breakpoint,
        onBack: () => this.onBack()
      }) {
      if (this.alternateIconSupported) {
        OrcaSettingsSection({
          title: t('settings.harmony.appearance.appIcon.sectionTitle'),
          footer: t('settings.harmony.appearance.appIcon.footer')
        }) {
          Column({ space: OrcaSpacing.MD }) {
            ForEach(APP_ICON_ROWS, (row: AppIconOption[], rowIdx: number) => {
              Row({ space: OrcaSpacing.SM }) {
                ForEach(row, (opt: AppIconOption) => {
                  Column({ space: OrcaSpacing.XS }) {
                    Stack({ alignContent: Alignment.TopEnd }) {
                      Image(appIconPreviewResource(opt.id))
                        .width(56)
                        .height(56)
                        .borderRadius(14)
                        .objectFit(ImageFit.Cover)
                        .border({
                          width: this.activeIconId === opt.id ? 2 : 0.5,
                          color: this.activeIconId === opt.id
                            ? appAccent.accent
                            : $r('app.color.orca_border')
                        })
                      if (this.activeIconId === opt.id) {
                        Stack({ alignContent: Alignment.Center }) {
                          SymbolGlyph($r('sys.symbol.checkmark'))
                            .fontSize(10)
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
                      .fontSize(OrcaTypography.META)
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
                  .padding({ top: OrcaSpacing.XS, bottom: OrcaSpacing.XS })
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
            left: OrcaSpacing.MD,
            right: OrcaSpacing.MD,
            top: OrcaSpacing.MD,
            bottom: OrcaSpacing.MD
          })
        }
      }

      OrcaSettingsSection({
        title: t('settings.harmony.appearance.accent.sectionTitle'),
        footer: t('settings.harmony.appearance.accent.footer'),
        cardPadding: OrcaSpacing.MD
      }) {
        Column({ space: OrcaSpacing.SM }) {
          this.accentHeroPreview()
          ForEach(ACCENT_THEME_ROWS, (row: AppAccentThemeSpec[], rowIdx: number) => {
            Row({ space: OrcaSpacing.SM }) {
              ForEach(row, (spec: AppAccentThemeSpec) => {
                this.accentThemeTile(spec)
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

      OrcaSettingsSection({
        title: t('settings.appearance.theme.heading')
      }) {
        Repeat(THEME_INDICES)
          .each((itemWrap: RepeatItem<number>) => {
            Column() {
              OrcaSelectRow({
                title: this.store.themeName(itemWrap.item),
                selected: this.selectedThemeIndex() === itemWrap.item,
                grouped: true,
                showDivider: false,
                onTap: () => {
                  this.store.setThemeIndex(itemWrap.item);
                  this.syncSystemBarContrast(itemWrap.item);
                }
              })
              if (itemWrap.index < THEME_INDICES.length - 1) {
                OrcaSettingsDivider()
              }
            }
            .width('100%')
          })
          .key((idx: number) => `theme:${idx}`)
      }

      OrcaSettingsSection({
        title: this.isZh() ? '字号与缩放' : 'Text Size',
        footer: this.isZh()
          ? '调整聊天、列表、卡片与弹窗的全局文字比例。顶部标题与按钮会自动限制最大缩放以避免裁切，终端字号可在「终端」设置中单独调整。'
          : 'Scales text across chat, lists, cards, and sheets. Navigation chrome is capped to prevent clipping; terminal font size is configured separately in Terminal settings.'
      }) {
        Repeat(FONT_SCALE_PICKER_OPTIONS)
          .each((scaleWrap: RepeatItem<FontScalePreference>) => {
            Column() {
              OrcaSelectRow({
                title: this.fontScaleOptionTitle(scaleWrap.item),
                selected: this.selectedFontScale() === scaleWrap.item,
                grouped: true,
                showDivider: false,
                onTap: () => {
                  this.store.settingsState.setFontScalePreference(scaleWrap.item);
                }
              })
              if (scaleWrap.index < FONT_SCALE_PICKER_OPTIONS.length - 1) {
                OrcaSettingsDivider()
              }
            }
            .width('100%')
          })
          .key((option: FontScalePreference) => `fontscale:${option}`)

        OrcaSettingsDivider()

        Column({ space: OrcaSpacing.XS }) {
          Text(this.isZh() ? '效果预览' : 'Preview')
            .fontSize(OrcaTypography.META)
            .lineHeight(OrcaTypography.META_LINE)
            .fontColor($r('app.color.orca_muted'))
          Text(this.isZh() ? '已连接到工作区，正在运行测试。' : 'Connected to workspace. Running checks.')
            .fontSize(OrcaTypography.BODY)
            .lineHeight(OrcaTypography.BODY_LINE)
            .fontColor($r('app.color.orca_foreground'))
          Text(this.isZh() ? '聊天消息、列表标题与弹窗说明将按所选比例显示。' : 'Chat messages, list rows, and sheet copy scale together.')
            .fontSize(OrcaTypography.SECONDARY)
            .lineHeight(OrcaTypography.SECONDARY_LINE)
            .fontColor($r('app.color.orca_muted'))
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({
          left: OrcaSpacing.LG,
          right: OrcaSpacing.LG,
          top: OrcaSpacing.MD,
          bottom: OrcaSpacing.MD
        })
      }

      OrcaSettingsSection({
        title: t('settings.harmony.appearance.filesSection')
      }) {
        OrcaToggleRow({
          title: t('settings.harmony.appearance.compactFolders'),
          subtitle: t('settings.harmony.appearance.compactFoldersDesc'),
          isOn: this.store.settingsState.compactFolders,
          grouped: true,
          showDivider: false,
          onChange: (enabled: boolean) => {
            this.store.settingsState.setCompactFolders(enabled);
          }
        })
      }

      OrcaSettingsSection({
        title: t('settings.harmony.appearance.tabBarSection')
      }) {
        SettingsRowItem({
          title: t('settings.harmony.appearance.bottomTabOrder'),
          subtitle: t('settings.harmony.appearance.bottomTabOrderDesc'),
          leadingSymbol: $r('sys.symbol.line_3_horizontal'),
          leadingSymbolColor: appAccent.accent,
          grouped: true,
          onTap: () => {
            this.tabOrderSheetOpen = true;
          }
        })
      }

      OrcaSettingsSection({
        title: t('settings.appearance.language.heading'),
        footer: t('settings.appearance.language.footer')
      }) {
        Repeat(LANGUAGE_PICKER_OPTIONS)
          .each((optWrap: RepeatItem<string>) => {
            Column() {
              OrcaSelectRow({
                title: this.languageOptionTitle(optWrap.item),
                selected: this.selectedLanguagePreference() === optWrap.item,
                grouped: true,
                showDivider: false,
                onTap: () => {
                  void this.store.changeLanguage(optWrap.item);
                }
              })
              if (optWrap.index < LANGUAGE_PICKER_OPTIONS.length - 1) {
                OrcaSettingsDivider()
              }
            }
            .width('100%')
          })
          .key((option: string) => `lang:${option}`)
        }
      }
    }
    .width('100%')
    .height('100%')
    .bindSheet(
      this.tabOrderSheetOpen!!,
      this.tabOrderSheetBuilder(),
      orcaSheetOptions(this.breakpoint, SheetSize.MEDIUM, () => {
        this.tabOrderSheetOpen = false;
      })
    )
  }

  @Builder
  private tabOrderSheetBuilder() {
    TabOrderSheet({
      store: this.store,
      onClose: () => {
        this.tabOrderSheetOpen = false;
      }
    })
  }
}
