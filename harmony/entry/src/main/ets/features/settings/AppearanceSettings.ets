import { common, ConfigurationConstant } from '@kit.AbilityKit';
import {
  ItemRestriction,
  SegmentButton,
  SegmentButtonOptions,
  SegmentButtonTextItem,
  window
} from '@kit.ArkUI';
import {
  HARMONY_SUPPORTED_LOCALES,
  getHarmonyLocaleNativeName,
  resolveHarmonySystemLocale,
  t
} from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { AppStore } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { OrcaSelectRow } from '../../ui/OrcaFormRows';
import { OrcaGroupedCard } from '../../ui/OrcaPrimitives';
import {
  OrcaSpacing,
  OrcaTypography,
  contentMaxWidth,
  horizontalInset,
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

@Component
export struct AppearanceSettings {
  store: AppStore = new AppStore();
  @Watch('onRevChanged') @Prop rev: number = 0;
  onBack: () => void = () => {};

  @State private themeIndexes: number[] = [0];
  @State private languagePreference: string = 'system';
  @State private themeOptions: SegmentButtonOptions = this.buildThemeOptions();
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;
  @StorageProp('windowBreakpoint') private breakpoint: BreakpointType = 'sm';

  aboutToAppear(): void {
    this.syncFromStore();
  }

  private onRevChanged(): void {
    this.syncFromStore();
  }

  private syncFromStore(): void {
    const clampedTheme = Math.max(0, Math.min(2, this.store.themeIndex));
    this.themeIndexes = [clampedTheme];
    this.languagePreference = this.store.languagePreference || 'system';
    this.themeOptions = this.buildThemeOptions();
  }

  private buildThemeOptions(): SegmentButtonOptions {
    const buttons: ItemRestriction<SegmentButtonTextItem> = [
      { text: this.store.themeName(0) },
      { text: this.store.themeName(1) },
      { text: this.store.themeName(2) }
    ];
    return SegmentButtonOptions.capsule({
      buttons: buttons,
      multiply: false,
      fontColor: $r('app.color.orca_muted'),
      selectedFontColor: $r('app.color.orca_button_primary_fg'),
      backgroundColor: $r('app.color.orca_panel'),
      selectedBackgroundColor: $r('app.color.orca_button_primary_bg'),
      fontSize: OrcaTypography.BUTTON_COMPACT,
      selectedFontSize: OrcaTypography.BUTTON_COMPACT,
      fontWeight: FontWeight.Medium,
      selectedFontWeight: FontWeight.Medium
    });
  }

  private languageOptionTitle(option: string): string {
    if (option === 'system') {
      const currentSystem = getHarmonyLocaleNativeName(resolveHarmonySystemLocale());
      return t('settings.appearance.language.systemWithCurrent', buildI18nParams('language', currentSystem));
    }
    return getHarmonyLocaleNativeName(option);
  }

  private currentLanguageLabel(): string {
    return this.languageOptionTitle(this.languagePreference);
  }

  private syncSystemBarContrast(themeIndex: number): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const isDark = themeIndex === 2
        ? true
        : themeIndex === 1
          ? false
          : (ctx.config?.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      AppStorage.setOrCreate('isDarkMode', isDark);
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

                  SegmentButton({
                    options: this.themeOptions,
                    selectedIndexes: $themeIndexes,
                    maxFontScale: OrcaTypography.MAX_CHROME_SCALE,
                    enableStateAnimation: true,
                    onItemClicked: (index: number) => {
                      this.store.kits?.haptics.impact('selection');
                      this.themeIndexes = [index];
                      this.store.setThemeIndex(index);
                      this.syncSystemBarContrast(index);
                    }
                  })
                }
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: 14, bottom: 14 })
                .width('100%')
                .hoverEffect(HoverEffect.Highlight)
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
                ForEach(LANGUAGE_PICKER_OPTIONS, (option: string, idx: number) => {
                  OrcaSelectRow({
                    title: this.languageOptionTitle(option),
                    selected: this.languagePreference === option,
                    grouped: true,
                    showDivider: idx < LANGUAGE_PICKER_OPTIONS.length - 1,
                    onTap: () => {
                      this.languagePreference = option;
                      void this.store.changeLanguage(option).then(() => {
                        this.themeOptions = this.buildThemeOptions();
                      });
                    }
                  })
                }, (option: string) => `lang:${option}:${this.rev}`)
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
          .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
          .padding({
            left: horizontalInset(this.breakpoint),
            right: horizontalInset(this.breakpoint),
            top: OrcaSpacing.SM,
            bottom: safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.XL)
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
  }
}
