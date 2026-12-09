import {
  ItemRestriction,
  SegmentButton,
  SegmentButtonOptions,
  SegmentButtonTextItem
} from '@kit.ArkUI';
import { t } from '../../i18n/harmony-i18n';
import {
  KeyEntry,
  TERMINAL_MAX_FONT_PX,
  TERMINAL_MIN_FONT_PX,
  terminalKeys
} from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { AppStore } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { OrcaToggleRow } from '../../ui/OrcaFormRows';
import { OrcaGroupedCard } from '../../ui/OrcaPrimitives';
import {
  OrcaSpacing,
  OrcaTypography,
  contentMaxWidth,
  horizontalInset,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { PageHeaderBar } from '../../ui/StatusViews';

const FONT_FAMILIES: string[] = [OrcaTypography.MONO_FAMILY, 'HarmonyOS Sans Mono', 'JetBrains Mono', 'Menlo'];
const SPLIT_LAYOUTS: string[] = ['auto', 'horizontal', 'vertical'];

@Component
export struct TerminalSettings {
  store: AppStore = new AppStore();
  @Watch('onRevChanged') @Prop rev: number = 0;
  onBack: () => void = () => {};

  @State private splitIndexes: number[] = [0];
  @State private splitOptions: SegmentButtonOptions = this.buildSplitOptions();
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;
  @StorageProp('windowBreakpoint') private breakpoint: BreakpointType = 'sm';

  aboutToAppear(): void {
    this.syncFromStore();
  }

  private onRevChanged(): void {
    this.syncFromStore();
  }

  private syncFromStore(): void {
    const idx = SPLIT_LAYOUTS.indexOf(this.store.splitLayout);
    this.splitIndexes = [idx >= 0 ? idx : 0];
    this.splitOptions = this.buildSplitOptions();
  }

  private buildSplitOptions(): SegmentButtonOptions {
    const buttons: ItemRestriction<SegmentButtonTextItem> = [
      { text: t('settings.harmony.terminal.layoutAuto') },
      { text: t('settings.harmony.terminal.layoutHorizontal') },
      { text: t('settings.harmony.terminal.layoutVertical') }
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

  build() {
    Column({ space: 0 }) {
      PageHeaderBar({
        title: t('settings.menuItems.terminal'),
        onBack: () => this.onBack()
      })

      Scroll() {
        Column() {
          Column({ space: OrcaSpacing.LG }) {
            // Font & display group
            Column() {
              Text(t('settings.harmony.terminal.typography'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard() {
                Column({ space: OrcaSpacing.XSM }) {
                  Row() {
                    Text(t('settings.harmony.terminal.fontSize', buildI18nParams('size', this.store.terminalFont)))
                      .fontSize($r('app.float.orca_rowtitle_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.orca_foreground'))
                      .layoutWeight(1)
                    Text('Aa 123')
                      .fontFamily(this.store.terminalFontFamily)
                      .fontSize(this.store.terminalFont)
                      .fontColor($r('app.color.orca_muted'))
                  }
                  .width('100%')

                  Slider({
                    value: this.store.terminalFont,
                    min: TERMINAL_MIN_FONT_PX,
                    max: TERMINAL_MAX_FONT_PX,
                    step: 1
                  })
                    .width('100%')
                    .selectedColor($r('app.color.orca_blue'))
                    .onChange((value: number, mode: SliderChangeMode) => {
                      if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click || mode === SliderChangeMode.Moving) {
                        this.store.setTerminalFont(Math.round(value));
                      }
                    })
                }
                .width('100%')
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: 10 })
                .hoverEffect(HoverEffect.Highlight)

                Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

                Row() {
                  Text(t('settings.harmony.terminal.fontFamily'))
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .layoutWeight(1)
                  Select(FONT_FAMILIES.map((f: string): SelectOption => ({ value: f })))
                    .selected(Math.max(0, FONT_FAMILIES.indexOf(this.store.terminalFontFamily)))
                    .value(this.store.terminalFontFamily)
                    .onSelect((idx: number) => {
                      this.store.kits?.haptics.impact('selection');
                      this.store.setTerminalFontFamily(FONT_FAMILIES[idx] ?? OrcaTypography.MONO_FAMILY);
                    })
                }
                .width('100%')
                .constraintSize({ minHeight: 56 })
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: 10, bottom: 10 })
                .hoverEffect(HoverEffect.Highlight)

                Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

                Column({ space: 10 }) {
                  Row() {
                    Text(t('settings.harmony.terminal.splitLayout'))
                      .fontSize($r('app.float.orca_rowtitle_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.orca_foreground'))
                      .layoutWeight(1)
                  }
                  .width('100%')

                  SegmentButton({
                    options: this.splitOptions,
                    selectedIndexes: $splitIndexes,
                    maxFontScale: OrcaTypography.MAX_CHROME_SCALE,
                    enableStateAnimation: true,
                    onItemClicked: (index: number) => {
                      this.store.kits?.haptics.impact('selection');
                      this.splitIndexes = [index];
                      this.store.setSplitLayout(SPLIT_LAYOUTS[index] ?? 'auto');
                    }
                  })
                }
                .width('100%')
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: 14 })
                .hoverEffect(HoverEffect.Highlight)
              }
            }
            .width('100%')

            // Behavior & toggles group
            Column() {
              Text(t('settings.harmony.terminal.behavior'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard() {
                OrcaToggleRow({
                  title: t('components.smartRailRow.title'),
                  isOn: this.store.smartRail,
                  grouped: true,
                  showDivider: true,
                  onChange: (enabled: boolean) => this.store.setSmartRail(enabled)
                })
                OrcaToggleRow({
                  title: t('settings.harmony.terminal.keepScreenAwake'),
                  isOn: this.store.keepScreenOn,
                  grouped: true,
                  showDivider: true,
                  onChange: (enabled: boolean) => this.store.setKeepScreenOn(enabled)
                })
                OrcaToggleRow({
                  title: t('settings.harmony.terminal.haptics'),
                  isOn: this.store.hapticsEnabled,
                  grouped: true,
                  showDivider: false,
                  onChange: (enabled: boolean) => this.store.setHapticsEnabled(enabled)
                })
              }
            }
            .width('100%')

            // Phone keys visibility group
            Column() {
              Text(t('settings.harmony.terminal.visibleKeys'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard() {
                ForEach(terminalKeys, (key: KeyEntry, idx: number) => {
                  OrcaToggleRow({
                    title: key.label,
                    isOn: !this.store.hiddenKeys.includes(key.id),
                    monospaceTitle: true,
                    grouped: true,
                    showDivider: idx < terminalKeys.length - 1,
                    onChange: (show: boolean) => this.store.toggleHiddenKey(key.id, show)
                  })
                }, (key: KeyEntry) => key.id)
              }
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
