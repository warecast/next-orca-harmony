import { LengthMetrics } from '@kit.ArkUI';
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
import {
  dockShortKeyLabel,
  isWideDockDefaultSelection,
  resolveWideDockKeys,
  WIDE_DOCK_KEY_POOL
} from '../terminal/terminal-dock-layout';
import { OrcaToggleRow } from '../../ui/OrcaFormRows';
import { OrcaFilterChip } from '../../ui/OrcaPrimitives';
import {
  OrcaSettingsDivider,
  OrcaSettingsPage,
  OrcaSettingsSection
} from '../../ui/OrcaSettingsShell';
import {
  OrcaRadius,
  OrcaSpacing,
  OrcaTypography
} from '../../ui/OrcaTheme';

const FONT_FAMILIES: string[] = [OrcaTypography.MONO_FAMILY, 'HarmonyOS Sans Mono', 'JetBrains Mono', 'Menlo'];
const SPLIT_LAYOUTS: string[] = ['auto', 'horizontal', 'vertical'];

@ComponentV2
export struct TerminalSettings {
  @Param store: AppStore = new AppStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  private splitLayoutLabel(layout: string): string {
    if (layout === 'horizontal') {
      return t('settings.harmony.terminal.layoutHorizontal');
    }
    if (layout === 'vertical') {
      return t('settings.harmony.terminal.layoutVertical');
    }
    return t('settings.harmony.terminal.layoutAuto');
  }

  private activeWideDockKeys(): string[] {
    return resolveWideDockKeys(this.store.wideDockKeys);
  }

  private wideDockKeyLabel(id: string): string {
    return dockShortKeyLabel(id) ?? id;
  }

  build() {
    OrcaSettingsPage({
      title: t('settings.menuItems.terminal'),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      OrcaSettingsSection({
        title: t('settings.harmony.terminal.typography')
      }) {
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

        OrcaSettingsDivider()

        Row({ space: OrcaSpacing.SM }) {
          Text(t('settings.harmony.terminal.fontFamily'))
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .layoutWeight(1)
          Select(FONT_FAMILIES.map((f: string): SelectOption => ({ value: f })))
            .constraintSize({ maxWidth: '55%' })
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

        OrcaSettingsDivider()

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
                  .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .fontColor(
                    (this.store.splitLayout || 'auto') === itemWrap.item
                      ? $r('app.color.orca_button_primary_fg')
                      : $r('app.color.orca_muted')
                  )
                  .backgroundColor(
                    (this.store.splitLayout || 'auto') === itemWrap.item
                      ? $r('app.color.orca_button_primary_bg')
                      : Color.Transparent
                  )
                  .borderRadius(OrcaRadius.PILL)
                  .hoverEffect(HoverEffect.Highlight)
                  .onClick(() => {
                    this.store.kits?.haptics.impact('selection');
                    this.store.setSplitLayout(itemWrap.item);
                  })
              })
              .key((layout: string) => layout)
          }
          .width('100%')
          .padding(3)
          .borderRadius(OrcaRadius.PILL)
          .backgroundColor($r('app.color.orca_panel'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })
        }
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: 14 })
      }

      OrcaSettingsSection({
        title: t('settings.harmony.terminal.behavior')
      }) {
        OrcaToggleRow({
          title: t('settings.harmony.terminal.markdownComposer'),
          subtitle: t('settings.harmony.terminal.markdownComposerDesc'),
          isOn: this.store.terminalMarkdownComposer,
          grouped: true,
          showDivider: false,
          onChange: (enabled: boolean) => this.store.setTerminalMarkdownComposer(enabled)
        })
        OrcaSettingsDivider()
        OrcaToggleRow({
          title: t('components.smartRailRow.title'),
          isOn: this.store.smartRail,
          grouped: true,
          showDivider: false,
          onChange: (enabled: boolean) => this.store.setSmartRail(enabled)
        })
        OrcaSettingsDivider()
        OrcaToggleRow({
          title: t('settings.harmony.terminal.keepScreenAwake'),
          isOn: this.store.keepScreenOn,
          grouped: true,
          showDivider: false,
          onChange: (enabled: boolean) => this.store.setKeepScreenOn(enabled)
        })
        OrcaSettingsDivider()
        OrcaToggleRow({
          title: t('settings.harmony.terminal.haptics'),
          isOn: this.store.hapticsEnabled,
          grouped: true,
          showDivider: false,
          onChange: (enabled: boolean) => this.store.setHapticsEnabled(enabled)
        })
      }

      OrcaSettingsSection({
        title: t('settings.harmony.terminal.wideDockSection'),
        footer: t('settings.harmony.terminal.wideDockFooter')
      }) {
        OrcaToggleRow({
          title: t('settings.harmony.terminal.wideDockExpanded'),
          subtitle: t('settings.harmony.terminal.wideDockExpandedDesc'),
          isOn: this.store.wideDockExpanded,
          grouped: true,
          showDivider: false,
          onChange: (enabled: boolean) => this.store.setWideDockExpanded(enabled)
        })

        if (this.store.wideDockExpanded) {
          OrcaSettingsDivider()

          Column({ space: OrcaSpacing.SM }) {
            Row({ space: OrcaSpacing.SM }) {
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
              if (!isWideDockDefaultSelection(this.store.wideDockKeys)) {
                Button(t('settings.harmony.terminal.wideDockResetDefault'), { type: ButtonType.Capsule })
                  .height(30)
                  .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM })
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_blue'))
                  .backgroundColor($r('app.color.orca_composer_control'))
                  .border({ width: 0.5, color: $r('app.color.orca_border') })
                  .hoverEffect(HoverEffect.Highlight)
                  .onClick(() => {
                    this.store.kits?.haptics.impact('selection');
                    this.store.resetWideDockKeys();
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
                OrcaFilterChip({
                  label: this.wideDockKeyLabel(keyId),
                  selected: this.activeWideDockKeys().includes(keyId),
                  onTap: () => {
                    this.store.kits?.haptics.impact('selection');
                    const selected = this.activeWideDockKeys().includes(keyId);
                    this.store.toggleWideDockKey(keyId, !selected);
                  }
                })
              }, (keyId: string) => keyId)
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: OrcaSpacing.MD })
        }
      }

      OrcaSettingsSection({
        title: t('settings.harmony.terminal.visibleKeys')
      }) {
        Repeat(terminalKeys)
          .each((keyWrap: RepeatItem<KeyEntry>) => {
            Column() {
              OrcaToggleRow({
                title: keyWrap.item.label,
                isOn: !this.store.hiddenKeys.includes(keyWrap.item.id),
                monospaceTitle: true,
                grouped: true,
                showDivider: false,
                onChange: (show: boolean) => this.store.toggleHiddenKey(keyWrap.item.id, show)
              })
              if (keyWrap.index < terminalKeys.length - 1) {
                OrcaSettingsDivider()
              }
            }
            .width('100%')
          })
          .key((key: KeyEntry) => key.id)
      }
    }
  }
}
