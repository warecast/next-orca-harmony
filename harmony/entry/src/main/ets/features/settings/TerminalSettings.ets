import { common } from '@kit.AbilityKit';
import { LengthMetrics } from '@kit.ArkUI';
import { terminalColorThemeStore } from '../../application/terminal-color-theme-store';
import { TerminalRendererEngine } from '../../application/terminal-renderer-engine';
import { terminalRendererEngineStore } from '../../application/terminal-renderer-engine-store';
import {
  TERMINAL_MAX_FONT_PX,
  TERMINAL_MIN_FONT_PX
} from '../../application/terminal-font-scale';
import { t } from '../../i18n/harmony-i18n';
import {
  BreakpointType,
  ROUTE_SETTINGS_TERMINAL_COMPOSER,
  ROUTE_SETTINGS_TERMINAL_KEYS,
  ROUTE_SETTINGS_TERMINAL_THEME
} from '../../navigation/Routes';
import { buildI18nParams } from '../../state/SettingsState';
import { ShellStore } from '../../state/ShellStore';
import { showToastMessage } from '../../ui/Feedback';
import { KeyEntry, terminalKeys } from '../terminal/terminal-accessory-keys';
import {
  DEFAULT_TERMINAL_COLOR_THEME_ID,
  findTerminalColorTheme,
  resolveTerminalColorPalette,
  TERMINAL_COLOR_THEMES,
  TerminalColorPalette,
  TerminalColorThemeId,
  TerminalColorThemeSpec
} from '../terminal/terminal-color-themes';
import {
  dockShortKeyLabel,
  isWideDockDefaultSelection,
  resolveWideDockKeys,
  WIDE_DOCK_KEY_POOL
} from '../terminal/terminal-dock-layout';
import { AppToggleRow } from '../../ui/AppFormRows';
import { AppFilterChip } from '../../ui/AppPrimitives';
import {
  AppSettingsDivider,
  AppSettingsPage,
  AppSettingsSection
} from '../../ui/AppSettingsShell';
import { AppIconSize, AppRadius, AppSpacing, AppTypography } from '../../ui/AppTheme';
import { SettingsRowItem } from '../../ui/SwipeRows';
import { appAccent } from '../../ui/AppAccentTheme';

const FONT_FAMILIES: string[] = [AppTypography.MONO_FAMILY, 'HarmonyOS Sans Mono', 'JetBrains Mono', 'Menlo'];
const SPLIT_LAYOUTS: string[] = ['auto', 'horizontal', 'vertical'];
const THEME_SWATCH_ROWS: TerminalColorThemeSpec[][] = chunkThemeRows(TERMINAL_COLOR_THEMES, 2);

function chunkThemeRows(
  items: ReadonlyArray<TerminalColorThemeSpec>,
  size: number
): TerminalColorThemeSpec[][] {
  const rows: TerminalColorThemeSpec[][] = [];
  for (let i = 0; i < items.length; i += size) {
    rows.push(items.slice(i, i + size));
  }
  return rows;
}

@ComponentV2
export struct TerminalSettings {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};
  @Event onNavigate: (route: string) => void = () => {};

  @Local private selectedColorTheme: TerminalColorThemeId = DEFAULT_TERMINAL_COLOR_THEME_ID;
  @Local private rendererEngine: TerminalRendererEngine = 'arkweb';
  private hostContext: common.UIAbilityContext | undefined = undefined;
  private unsubColorTheme: (() => void) | null = null;
  private unsubRendererEngine: (() => void) | null = null;

  aboutToAppear(): void {
    try {
      this.hostContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    } catch {
      this.hostContext = undefined;
    }
    this.selectedColorTheme = terminalColorThemeStore.ensureLoaded(this.hostContext);
    this.rendererEngine = terminalRendererEngineStore.ensureLoaded(this.hostContext);
    this.unsubColorTheme = terminalColorThemeStore.subscribe((next: TerminalColorThemeId) => {
      this.selectedColorTheme = next;
    });
    this.unsubRendererEngine = terminalRendererEngineStore.subscribe((next: TerminalRendererEngine) => {
      this.rendererEngine = next;
    });
  }

  aboutToDisappear(): void {
    if (this.unsubColorTheme) {
      this.unsubColorTheme();
      this.unsubColorTheme = null;
    }
    if (this.unsubRendererEngine) {
      this.unsubRendererEngine();
      this.unsubRendererEngine = null;
    }
  }

  private isZh(): boolean {
    return this.shell.settingsState.language.toLowerCase().startsWith('zh');
  }

  private colorThemeSummary(): string {
    const spec = findTerminalColorTheme(this.selectedColorTheme);
    return this.isZh() ? spec.nameZh : spec.nameEn;
  }

  private keysSummary(): string {
    const pinnedCount = resolveWideDockKeys(this.shell.settingsState.wideDockKeys).length;
    const hiddenCount = this.shell.settingsState.hiddenKeys.length;
    if (this.isZh()) {
      return hiddenCount > 0 ? `固定 ${pinnedCount} · 隐藏 ${hiddenCount}` : `固定 ${pinnedCount}`;
    }
    return hiddenCount > 0 ? `${pinnedCount} pinned · ${hiddenCount} hidden` : `${pinnedCount} pinned`;
  }

  private splitLayoutLabel(layout: string): string {
    if (layout === 'horizontal') {
      return t('settings.harmony.terminal.layoutHorizontal');
    }
    if (layout === 'vertical') {
      return t('settings.harmony.terminal.layoutVertical');
    }
    return t('settings.harmony.terminal.layoutAuto');
  }

  build() {
    AppSettingsPage({
      title: t('settings.menuItems.terminal'),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      AppSettingsSection({
        title: this.isZh() ? '视觉与排版' : 'Visual & Typography'
      }) {
        SettingsRowItem({
          title: t('settings.harmony.terminal.themeSection'),
          trailingValue: this.colorThemeSummary(),
          leadingSymbol: $r('sys.symbol.paintpalette_fill'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'tinted',
          grouped: true,
          onTap: () => this.onNavigate(ROUTE_SETTINGS_TERMINAL_THEME)
        })

        AppSettingsDivider()

        Column({ space: AppSpacing.XSM }) {
          Row() {
            Text(t('settings.harmony.terminal.fontSize', buildI18nParams('size', this.shell.settingsState.terminalFont)))
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .layoutWeight(1)
            Text('Aa 123')
              .fontFamily(this.shell.settingsState.terminalFontFamily)
              .fontSize(this.shell.settingsState.terminalFont)
              .fontColor($r('app.color.orca_muted'))
          }
          .width('100%')

          Slider({
            value: this.shell.settingsState.terminalFont,
            min: TERMINAL_MIN_FONT_PX,
            max: TERMINAL_MAX_FONT_PX,
            step: 1
          })
            .width('100%')
            .selectedColor(appAccent.accent)
            .onChange((value: number, mode: SliderChangeMode) => {
              if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click || mode === SliderChangeMode.Moving) {
                this.shell.settingsState.setTerminalFont(Math.round(value));
              }
            })
        }
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: 10 })
        .hoverEffect(HoverEffect.Highlight)

        AppSettingsDivider()

        Row({ space: AppSpacing.SM }) {
          Text(t('settings.harmony.terminal.fontFamily'))
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .layoutWeight(1)
          Select(FONT_FAMILIES.map((f: string): SelectOption => ({ value: f })))
            .constraintSize({ maxWidth: '55%' })
            .selected(Math.max(0, FONT_FAMILIES.indexOf(this.shell.settingsState.terminalFontFamily)))
            .value(this.shell.settingsState.terminalFontFamily)
            .onSelect((idx: number) => {
              this.shell.kits?.haptics.impact('selection');
              this.shell.settingsState.setTerminalFontFamily(FONT_FAMILIES[idx] ?? AppTypography.MONO_FAMILY);
            })
        }
        .width('100%')
        .constraintSize({ minHeight: 54 })
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 8, bottom: 8 })
        .hoverEffect(HoverEffect.Highlight)

        AppSettingsDivider()

        Column({ space: 10 }) {
          Row() {
            Text(t('settings.harmony.terminal.splitLayout'))
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .layoutWeight(1)
          }
          .width('100%')

          Row({ space: 2 }) {
            Repeat(SPLIT_LAYOUTS)
              .each((itemWrap: RepeatItem<string>) => {
                Text(this.splitLayoutLabel(itemWrap.item))
                  .layoutWeight(1)
                  .height(34)
                  .textAlign(TextAlign.Center)
                  .fontSize($r('app.float.orca_buttoncompact_size'))
                  .fontWeight(FontWeight.Medium)
                  .maxLines(1)
                  .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .fontColor(
                    (this.shell.settingsState.splitLayout || 'auto') === itemWrap.item
                      ? $r('app.color.orca_button_primary_fg')
                      : $r('app.color.orca_muted')
                  )
                  .backgroundColor(
                    (this.shell.settingsState.splitLayout || 'auto') === itemWrap.item
                      ? appAccent.primaryBg
                      : Color.Transparent
                  )
                  .borderRadius(AppRadius.PILL)
                  .hoverEffect(HoverEffect.Highlight)
                  .onClick(() => {
                    this.shell.kits?.haptics.impact('selection');
                    this.shell.settingsState.setSplitLayout(itemWrap.item);
                  })
              })
              .key((layout: string) => layout)
          }
          .width('100%')
          .padding(3)
          .borderRadius(AppRadius.PILL)
          .backgroundColor(appAccent.panelBg)
          .border({ width: 0.5, color: appAccent.cardBorder })
        }
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: 14 })
      }

      AppSettingsSection({
        title: t('settings.harmony.terminal.behavior')
      }) {
        AppToggleRow({
          title: t('settings.harmony.terminal.markdownComposer'),
          subtitle: t('settings.harmony.terminal.markdownComposerDesc'),
          isOn: this.shell.settingsState.terminalMarkdownComposer,
          grouped: true,
          showDivider: false,
          onChange: (enabled: boolean) => this.shell.settingsState.setTerminalMarkdownComposer(enabled)
        })
        AppSettingsDivider()
        AppToggleRow({
          title: t('components.smartRailRow.title'),
          isOn: this.shell.settingsState.smartRail,
          grouped: true,
          showDivider: false,
          onChange: (enabled: boolean) => this.shell.settingsState.setSmartRail(enabled)
        })
        AppSettingsDivider()
        AppToggleRow({
          title: t('settings.harmony.terminal.keepScreenAwake'),
          isOn: this.shell.settingsState.keepScreenOn,
          grouped: true,
          showDivider: false,
          onChange: (enabled: boolean) => this.shell.settingsState.setKeepScreenOn(enabled)
        })
        AppSettingsDivider()
        AppToggleRow({
          title: t('settings.harmony.terminal.haptics'),
          isOn: this.shell.settingsState.hapticsEnabled,
          grouped: true,
          showDivider: false,
          onChange: (enabled: boolean) => this.shell.settingsState.setHapticsEnabled(enabled)
        })
      }

      AppSettingsSection({
        title: this.isZh() ? '工具栏与快捷键' : 'Toolbar & Keys'
      }) {
        SettingsRowItem({
          title: this.isZh() ? '宽屏工具栏与快捷键' : 'Wide Dock & Visible Keys',
          trailingValue: this.keysSummary(),
          leadingSymbol: $r('sys.symbol.keyboard'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'tinted',
          grouped: true,
          onTap: () => this.onNavigate(ROUTE_SETTINGS_TERMINAL_KEYS)
        })
        AppSettingsDivider()
        SettingsRowItem({
          title: t('settings.harmony.terminal.composer.title'),
          subtitle: t('settings.harmony.terminal.composer.menuSubtitle'),
          leadingSymbol: $r('sys.symbol.slider_horizontal_2'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'tinted',
          grouped: true,
          onTap: () => this.onNavigate(ROUTE_SETTINGS_TERMINAL_COMPOSER)
        })
      }

      AppSettingsSection({
        title: t('settings.harmony.terminal.experimentalSection')
      }) {
        AppToggleRow({
          title: t('settings.harmony.terminal.ghosttyEngine'),
          subtitle: t('settings.harmony.terminal.ghosttyEngineDesc'),
          isOn: this.rendererEngine === 'ghostty',
          grouped: true,
          showDivider: false,
          onChange: (enabled: boolean) => {
            const next: TerminalRendererEngine = enabled ? 'ghostty' : 'arkweb';
            this.rendererEngine = next;
            terminalRendererEngineStore.setEngine(next, this.hostContext);
          }
        })
      }
    }
  }
}

@ComponentV2
export struct TerminalThemeSettings {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  @Local private selectedColorTheme: TerminalColorThemeId = DEFAULT_TERMINAL_COLOR_THEME_ID;
  private hostContext: common.UIAbilityContext | undefined = undefined;
  private unsubColorTheme: (() => void) | null = null;

  aboutToAppear(): void {
    try {
      this.hostContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    } catch {
      this.hostContext = undefined;
    }
    this.selectedColorTheme = terminalColorThemeStore.ensureLoaded(this.hostContext);
    this.unsubColorTheme = terminalColorThemeStore.subscribe((next: TerminalColorThemeId) => {
      this.selectedColorTheme = next;
    });
  }

  aboutToDisappear(): void {
    if (this.unsubColorTheme) {
      this.unsubColorTheme();
      this.unsubColorTheme = null;
    }
  }

  private isZh(): boolean {
    return this.shell.settingsState.language.toLowerCase().startsWith('zh');
  }

  private isAppDark(): boolean {
    if (this.shell.themeIndex === 2) {
      return true;
    }
    if (this.shell.themeIndex === 1) {
      return false;
    }
    const mode = this.hostContext?.config?.colorMode;
    return mode === undefined || mode === 0;
  }

  private themeLabel(spec: TerminalColorThemeSpec): string {
    return this.isZh() ? spec.nameZh : spec.nameEn;
  }

  private previewPalette(): TerminalColorPalette {
    return resolveTerminalColorPalette(this.selectedColorTheme, this.isAppDark()).palette;
  }

  private selectColorTheme(spec: TerminalColorThemeSpec): void {
    this.shell.kits?.haptics.impact('selection');
    this.selectedColorTheme = spec.id;
    terminalColorThemeStore.setThemeId(spec.id, this.hostContext);
    showToastMessage(
      t('settings.harmony.terminal.themeSelected', buildI18nParams('name', this.themeLabel(spec))),
      1600,
      this.getUIContext()
    );
  }

  @Builder
  private themeSwatchGlyph(spec: TerminalColorThemeSpec) {
    if (spec.id === 'auto') {
      Row({ space: 0 }) {
        Column({ space: 3 }) {
          Row()
            .width(6)
            .height(6)
            .borderRadius(3)
            .backgroundColor(spec.swatchAccents[0])
          Row()
            .width(10)
            .height(2)
            .borderRadius(1)
            .backgroundColor(spec.swatchAccents[1])
        }
        .layoutWeight(1)
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor('#0D1120')

        Column({ space: 3 }) {
          Row()
            .width(6)
            .height(6)
            .borderRadius(3)
            .backgroundColor(spec.swatchAccents[2])
          Row()
            .width(10)
            .height(2)
            .borderRadius(1)
            .backgroundColor('#525B75')
        }
        .layoutWeight(1)
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor('#F7F9FE')
      }
      .width(40)
      .height(26)
      .borderRadius(6)
      .clip(true)
      .border({ width: 0.5, color: '#33808080' })
    } else {
      Column({ space: 3 }) {
        Row({ space: 3 }) {
          Row().width(7).height(4).borderRadius(2).backgroundColor(spec.swatchAccents[0])
          Row().width(7).height(4).borderRadius(2).backgroundColor(spec.swatchAccents[1])
          Row().width(7).height(4).borderRadius(2).backgroundColor(spec.swatchAccents[2])
        }
        Row({ space: 2 }) {
          Row().width(14).height(2).borderRadius(1).backgroundColor(spec.swatchFg).opacity(0.85)
          Row().width(6).height(2).borderRadius(1).backgroundColor(spec.swatchFg).opacity(0.45)
        }
      }
      .width(40)
      .height(26)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 6, right: 6 })
      .borderRadius(6)
      .backgroundColor(spec.swatchBg)
      .border({ width: 0.5, color: '#33808080' })
    }
  }

  @Builder
  private themeSwatchTile(spec: TerminalColorThemeSpec) {
    Row({ space: AppSpacing.SM }) {
      this.themeSwatchGlyph(spec)
      Text(this.themeLabel(spec))
        .fontSize($r('app.float.orca_buttoncompact_size'))
        .fontWeight(this.selectedColorTheme === spec.id ? FontWeight.Bold : FontWeight.Medium)
        .fontColor($r('app.color.orca_foreground'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.selectedColorTheme === spec.id) {
        SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
          .fontSize(AppIconSize.MD)
          .fontColor([appAccent.accent])
      }
    }
    .layoutWeight(1)
    .height(48)
    .padding({ left: AppSpacing.SM, right: AppSpacing.SM })
    .borderRadius(AppRadius.CONTROL)
    .backgroundColor(this.selectedColorTheme === spec.id ? appAccent.selectedBg : appAccent.panelBg)
    .border({
      width: this.selectedColorTheme === spec.id ? 1.5 : 0.5,
      color: this.selectedColorTheme === spec.id ? appAccent.accent : appAccent.cardBorder
    })
    .alignItems(VerticalAlign.Center)
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityGroup(true)
    .onClick(() => this.selectColorTheme(spec))
  }

  build() {
    AppSettingsPage({
      title: t('settings.harmony.terminal.themeSection'),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      AppSettingsSection({
        footer: t('settings.harmony.terminal.themeFooter'),
        cardPadding: AppSpacing.MD
      }) {
        Column({ space: AppSpacing.SM }) {
          Column({ space: 4 }) {
            Row({ space: 6 }) {
              Text('~/podpilot')
                .fontFamily(this.shell.settingsState.terminalFontFamily)
                .fontSize(AppTypography.CODE_DENSE)
                .fontColor(this.previewPalette().blue)
              Text('main')
                .fontFamily(this.shell.settingsState.terminalFontFamily)
                .fontSize(AppTypography.CODE_DENSE)
                .fontColor(this.previewPalette().magenta)
              Text('$ git status')
                .fontFamily(this.shell.settingsState.terminalFontFamily)
                .fontSize(AppTypography.CODE_DENSE)
                .fontColor(this.previewPalette().foreground)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')

            Row({ space: 6 }) {
              Text('✓')
                .fontFamily(this.shell.settingsState.terminalFontFamily)
                .fontSize(AppTypography.CODE_DENSE)
                .fontColor(this.previewPalette().green)
              Text('3 hosts online · ready')
                .fontFamily(this.shell.settingsState.terminalFontFamily)
                .fontSize(AppTypography.CODE_DENSE)
                .fontColor(this.previewPalette().foreground)
                .opacity(0.88)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: 10, bottom: 10 })
          .borderRadius(AppRadius.CONTROL)
          .backgroundColor(this.previewPalette().background)
          .border({ width: 0.5, color: '#33808080' })

          ForEach(THEME_SWATCH_ROWS, (row: TerminalColorThemeSpec[], _rowIndex: number) => {
            Row({ space: AppSpacing.SM }) {
              ForEach(row, (spec: TerminalColorThemeSpec) => {
                this.themeSwatchTile(spec)
              }, (spec: TerminalColorThemeSpec) => `${spec.id}:${this.selectedColorTheme === spec.id ? 1 : 0}`)
            }
            .width('100%')
          }, (_row: TerminalColorThemeSpec[], rowIndex: number) => `row:${rowIndex}:${this.selectedColorTheme}`)
        }
        .width('100%')
      }
    }
  }
}

@ComponentV2
export struct TerminalKeysSettings {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  private isZh(): boolean {
    return this.shell.settingsState.language.toLowerCase().startsWith('zh');
  }

  private activeWideDockKeys(): string[] {
    return resolveWideDockKeys(this.shell.settingsState.wideDockKeys);
  }

  private wideDockKeyLabel(id: string): string {
    return dockShortKeyLabel(id) ?? id;
  }

  build() {
    AppSettingsPage({
      title: this.isZh() ? '宽屏工具栏与快捷键' : 'Wide Dock & Visible Keys',
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      AppSettingsSection({
        title: t('settings.harmony.terminal.wideDockSection'),
        footer: t('settings.harmony.terminal.wideDockFooter')
      }) {
        AppToggleRow({
          title: t('settings.harmony.terminal.wideDockExpanded'),
          subtitle: t('settings.harmony.terminal.wideDockExpandedDesc'),
          isOn: this.shell.settingsState.wideDockExpanded,
          grouped: true,
          showDivider: false,
          onChange: (enabled: boolean) => this.shell.settingsState.setWideDockExpanded(enabled)
        })

        if (this.shell.settingsState.wideDockExpanded) {
          AppSettingsDivider()

          Column({ space: AppSpacing.SM }) {
            Row({ space: AppSpacing.SM }) {
              Text(t('settings.harmony.terminal.wideDockPinnedKeys'))
                .fontSize($r('app.float.orca_rowtitle_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_foreground'))
                .layoutWeight(1)
              Text(
                t(
                  'settings.harmony.terminal.wideDockPinnedCount',
                  buildI18nParams('count', this.activeWideDockKeys().length)
                )
              )
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
              if (!isWideDockDefaultSelection(this.shell.settingsState.wideDockKeys)) {
                Button(t('settings.harmony.terminal.wideDockResetDefault'), { type: ButtonType.Capsule })
                  .height(30)
                  .padding({ left: AppSpacing.SM, right: AppSpacing.SM })
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(appAccent.accent)
                  .backgroundColor(appAccent.panelBg)
                  .border({ width: 0.5, color: appAccent.cardBorder })
                  .hoverEffect(HoverEffect.Highlight)
                  .onClick(() => {
                    this.shell.kits?.haptics.impact('selection');
                    this.shell.settingsState.resetWideDockKeys();
                  })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Flex({
              wrap: FlexWrap.Wrap,
              space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(8) }
            }) {
              ForEach(WIDE_DOCK_KEY_POOL, (keyId: string) => {
                AppFilterChip({
                  label: this.wideDockKeyLabel(keyId),
                  selected: this.activeWideDockKeys().includes(keyId),
                  onTap: () => {
                    this.shell.kits?.haptics.impact('selection');
                    const selected = this.activeWideDockKeys().includes(keyId);
                    this.shell.settingsState.toggleWideDockKey(keyId, !selected);
                  }
                })
              }, (keyId: string) => keyId)
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })
        }
      }

      AppSettingsSection({
        title: t('settings.harmony.terminal.visibleKeys')
      }) {
        Repeat(terminalKeys)
          .each((keyWrap: RepeatItem<KeyEntry>) => {
            Column() {
              AppToggleRow({
                title: keyWrap.item.label,
                isOn: !this.shell.settingsState.hiddenKeys.includes(keyWrap.item.id),
                monospaceTitle: true,
                grouped: true,
                showDivider: false,
                onChange: (show: boolean) => this.shell.settingsState.toggleHiddenKey(keyWrap.item.id, show)
              })
              if (keyWrap.index < terminalKeys.length - 1) {
                AppSettingsDivider()
              }
            }
            .width('100%')
          })
          .key((key: KeyEntry) => key.id)
      }
    }
  }
}
