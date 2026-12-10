import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import {
  HARMONY_SUPPORTED_LOCALES,
  getHarmonyLocaleNativeName,
  resolveHarmonySystemLocale,
  t
} from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { AppStore } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { setWindowStorageBoolean, WINDOW_STORAGE_KEYS } from '../../state/WindowStorageKeys';
import { OrcaSelectRow } from '../../ui/OrcaFormRows';
import { OrcaGroupedCard } from '../../ui/OrcaPrimitives';
import {
  OrcaRadius,
  OrcaSpacing,
  OrcaTypography,
  contentMaxWidth,
  horizontalInset,
  orcaScrollBarState,
  orcaScrollBarWidth,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { PageHeaderBar } from '../../ui/StatusViews';

function buildLocaleOptions(): string[] {
  const options: string[] = ['system'];
  for (let i = 0; i < HARMONY_SUPPORTED_LOCALES.length; i++) {
    options.push(HARMONY_SUPPORTED_LOCALES[i]);
  }
  return options;
}

const LANGUAGE_PICKER_OPTIONS: string[] = buildLocaleOptions();
const THEME_INDICES: number[] = [0, 1, 2];

@ComponentV2
export struct AppearanceSettings {
  @Param store: AppStore = new AppStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  private selectedThemeIndex(): number {
    return Math.max(0, Math.min(2, this.store.themeIndex));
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

  private currentLanguageLabel(): string {
    return this.languageOptionTitle(this.selectedLanguagePreference());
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

  build() {
    Column({ space: 0 }) {
      PageHeaderBar({
        title: t('settings.menuItems.appearance'),
        onBack: () => this.onBack()
      })

      Scroll() {
        Column() {
          Column({ space: OrcaSpacing.LG }) {
            Column() {
              Text(t('settings.appearance.theme.heading'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard() {
                Column({ space: 10 }) {
                  Row() {
                    Text(t('settings.appearance.theme.heading'))
                      .fontSize($r('app.float.orca_rowtitle_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.orca_foreground'))
                      .layoutWeight(1)
                    Text(this.store.themeName(this.store.themeIndex))
                      .fontSize($r('app.float.orca_rowsubtitle_size'))
                      .fontColor($r('app.color.orca_muted'))
                      .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
                  }
                  .width('100%')

                  Row({ space: 2 }) {
                    Repeat(THEME_INDICES)
                      .each((itemWrap: RepeatItem<number>) => {
                        Text(this.store.themeName(itemWrap.item))
                          .layoutWeight(1)
                          .height(34)
                          .textAlign(TextAlign.Center)
                          .fontSize($r('app.float.orca_buttoncompact_size'))
                          .fontWeight(FontWeight.Medium)
                          .maxLines(1)
                          .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .fontColor(
                            this.selectedThemeIndex() === itemWrap.item
                              ? $r('app.color.orca_button_primary_fg')
                              : $r('app.color.orca_muted')
                          )
                          .backgroundColor(
                            this.selectedThemeIndex() === itemWrap.item
                              ? $r('app.color.orca_button_primary_bg')
                              : Color.Transparent
                          )
                          .borderRadius(OrcaRadius.PILL)
                          .hoverEffect(HoverEffect.Highlight)
                          .onClick(() => {
                            this.store.kits?.haptics.impact('selection');
                            this.store.setThemeIndex(itemWrap.item);
                            this.syncSystemBarContrast(itemWrap.item);
                          })
                      })
                      .key((idx: number) => `theme:${idx}`)
                  }
                  .width('100%')
                  .padding(3)
                  .borderRadius(OrcaRadius.PILL)
                  .backgroundColor($r('app.color.orca_panel'))
                  .border({ width: 0.5, color: $r('app.color.orca_border') })
                }
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: 14, bottom: 14 })
                .width('100%')
              }
            }
            .width('100%')

            Column() {
              Row() {
                Text(t('settings.appearance.language.heading'))
                  .fontSize($r('app.float.orca_sectionheader_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_muted'))
                  .layoutWeight(1)
                Text(this.currentLanguageLabel())
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontColor($r('app.color.orca_muted'))
                  .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
              }
              .width('100%')
              .padding({ left: OrcaSpacing.XS, right: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard() {
                Repeat(LANGUAGE_PICKER_OPTIONS)
                  .each((optWrap: RepeatItem<string>) => {
                    OrcaSelectRow({
                      title: this.languageOptionTitle(optWrap.item),
                      selected: this.selectedLanguagePreference() === optWrap.item,
                      grouped: true,
                      showDivider: optWrap.index < LANGUAGE_PICKER_OPTIONS.length - 1,
                      onTap: () => {
                        void this.store.changeLanguage(optWrap.item);
                      }
                    })
                  })
                  .key((option: string) => `lang:${option}`)
              }

              Text(t('settings.appearance.language.footer'))
                .fontSize($r('app.float.orca_meta_size'))
                .lineHeight($r('app.float.orca_meta_line'))
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, top: OrcaSpacing.SM })
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
          .padding({
            left: horizontalInset(this.effectiveBreakpoint()),
            right: horizontalInset(this.effectiveBreakpoint()),
            top: OrcaSpacing.SM,
            bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, OrcaSpacing.XL)
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
      .scrollBar(orcaScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .scrollBarWidth(orcaScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
  }
}
