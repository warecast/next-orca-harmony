import { common } from '@kit.AbilityKit';
import { LengthMetrics } from '@kit.ArkUI';
import {
  readTerminalAutoRestoreFitMs,
  saveTerminalAutoRestoreFitMs
} from '../../application/session-options-service';
import { terminalColorThemeStore } from '../../application/terminal-color-theme-store';
import { t } from '../../i18n/harmony-i18n';
import {
  KeyEntry,
  TERMINAL_MAX_FONT_PX,
  TERMINAL_MIN_FONT_PX,
  terminalKeys
} from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { buildI18nParams } from '../../state/SettingsState';
import { showToastMessage } from '../../ui/Feedback';
import {
  DEFAULT_TERMINAL_COLOR_THEME_ID,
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
import { appAccent } from '../../ui/AppAccentTheme';

const FONT_FAMILIES: string[] = [OrcaTypography.MONO_FAMILY, 'HarmonyOS Sans Mono', 'JetBrains Mono', 'Menlo'];
const SPLIT_LAYOUTS: string[] = ['auto', 'horizontal', 'vertical'];

interface AutoRestorePreset {
  ms: number | null;
  labelKey: 'phoneSize' | 'restoreAfter1m' | 'restoreAfter5m' | 'restoreAfter30m';
}

const AUTO_RESTORE_PRESETS: AutoRestorePreset[] = [
  { ms: null, labelKey: 'phoneSize' },
  { ms: 60000, labelKey: 'restoreAfter1m' },
  { ms: 300000, labelKey: 'restoreAfter5m' },
  { ms: 1800000, labelKey: 'restoreAfter30m' }
];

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
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  @Local private hostRestoreMs: Record<string, number | null | undefined> = {};
  @Local private unsupportedHostIds: string[] = [];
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
    this.loadHostAutoRestoreSettings();
  }

  aboutToDisappear(): void {
    if (this.unsubColorTheme) {
      this.unsubColorTheme();
      this.unsubColorTheme = null;
    }
  }

  private isZh(): boolean {
    return this.store.language.toLowerCase().startsWith('zh');
  }

  private isAppDark(): boolean {
    if (this.store.themeIndex === 2) {
      return true;
    }
    if (this.store.themeIndex === 1) {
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
    this.store.kits?.haptics.impact('selection');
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
    Row({ space: OrcaSpacing.SM }) {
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
          .fontSize(16)
          .fontColor([appAccent.accent])
      }
    }
    .layoutWeight(1)
    .height(48)
    .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM })
    .borderRadius(OrcaRadius.CONTROL)
    .backgroundColor(
      this.selectedColorTheme === spec.id
        ? appAccent.selectedBg
        : $r('app.color.orca_panel')
    )
    .border({
      width: this.selectedColorTheme === spec.id ? 1.5 : 0.5,
      color: this.selectedColorTheme === spec.id
        ? appAccent.accent
        : $r('app.color.orca_border')
    })
    .alignItems(VerticalAlign.Center)
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityGroup(true)
    .onClick(() => this.selectColorTheme(spec))
  }

  private safeHostClient(hostId: string) {
    if (!this.store.service || !this.store.connectedIds.includes(hostId)) {
      return null;
    }
    try {
      return this.store.service.client(hostId);
    } catch {
      return null;
    }
  }

  private loadHostAutoRestoreSettings(): void {
    const hosts = this.store.hosts;
    for (let i = 0; i < hosts.length; i++) {
      const host = hosts[i];
      const client = this.safeHostClient(host.id);
      if (!client) {
        continue;
      }
      const hostId = host.id;
      void readTerminalAutoRestoreFitMs(client).then((ms: number | null) => {
        const next: Record<string, number | null | undefined> = {};
        const keys = Object.keys(this.hostRestoreMs);
        for (let k = 0; k < keys.length; k++) {
          next[keys[k]] = this.hostRestoreMs[keys[k]];
        }
        next[hostId] = ms;
        this.hostRestoreMs = next;
      }).catch(() => {
        if (!this.unsupportedHostIds.includes(hostId)) {
          this.unsupportedHostIds = this.unsupportedHostIds.concat(hostId);
        }
      });
    }
  }

  private setHostRestoreCache(hostId: string, ms: number | null): void {
    const next: Record<string, number | null | undefined> = {};
    const keys = Object.keys(this.hostRestoreMs);
    for (let k = 0; k < keys.length; k++) {
      next[keys[k]] = this.hostRestoreMs[keys[k]];
    }
    next[hostId] = ms;
    this.hostRestoreMs = next;
  }

  private isHostOnline(hostId: string): boolean {
    return this.safeHostClient(hostId) !== null;
  }

  private formatAutoRestoreLabel(hostId: string): string {
    if (!this.isHostOnline(hostId)) {
      return t('settings.harmony.terminal.offline');
    }
    if (this.unsupportedHostIds.includes(hostId)) {
      return '—';
    }
    const ms = this.hostRestoreMs[hostId];
    if (ms === undefined) {
      return '…';
    }
    if (ms === null) {
      return t('settings.harmony.terminal.phoneSize');
    }
    for (let i = 0; i < AUTO_RESTORE_PRESETS.length; i++) {
      if (AUTO_RESTORE_PRESETS[i].ms === ms) {
        return t(`settings.harmony.terminal.${AUTO_RESTORE_PRESETS[i].labelKey}`);
      }
    }
    return t('settings.harmony.terminal.restoreAfter5m');
  }

  private async selectAutoRestorePreset(hostId: string, ms: number | null): Promise<void> {
    const client = this.safeHostClient(hostId);
    if (!client) {
      return;
    }
    const previous = this.hostRestoreMs[hostId];
    this.setHostRestoreCache(hostId, ms);
    try {
      const saved = await saveTerminalAutoRestoreFitMs(client, ms);
      this.setHostRestoreCache(hostId, saved);
    } catch {
      if (previous !== undefined) {
        this.setHostRestoreCache(hostId, previous);
      }
    }
  }

  @Builder
  private autoRestoreMenu(hostId: string) {
    Menu() {
      ForEach(AUTO_RESTORE_PRESETS, (preset: AutoRestorePreset) => {
        MenuItem({
          content: t(`settings.harmony.terminal.${preset.labelKey}`)
        })
          .onClick(() => {
            this.store.kits?.haptics.impact('selection');
            void this.selectAutoRestorePreset(hostId, preset.ms);
          })
      }, (preset: AutoRestorePreset) => `${hostId}:${preset.labelKey}`)
    }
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
        title: t('settings.harmony.terminal.themeSection'),
        footer: t('settings.harmony.terminal.themeFooter'),
        cardPadding: OrcaSpacing.MD
      }) {
        Column({ space: OrcaSpacing.SM }) {
          Column({ space: 4 }) {
            Row({ space: 6 }) {
              Text('~/podpilot')
                .fontFamily(this.store.terminalFontFamily)
                .fontSize(12)
                .fontColor(this.previewPalette().blue)
              Text('main')
                .fontFamily(this.store.terminalFontFamily)
                .fontSize(12)
                .fontColor(this.previewPalette().magenta)
              Text('$ git status')
                .fontFamily(this.store.terminalFontFamily)
                .fontSize(12)
                .fontColor(this.previewPalette().foreground)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')

            Row({ space: 6 }) {
              Text('✓')
                .fontFamily(this.store.terminalFontFamily)
                .fontSize(12)
                .fontColor(this.previewPalette().green)
              Text('3 hosts online · ready')
                .fontFamily(this.store.terminalFontFamily)
                .fontSize(12)
                .fontColor(this.previewPalette().foreground)
                .opacity(0.88)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: 10, bottom: 10 })
          .borderRadius(OrcaRadius.CONTROL)
          .backgroundColor(this.previewPalette().background)
          .border({ width: 0.5, color: '#33808080' })

          ForEach(THEME_SWATCH_ROWS, (row: TerminalColorThemeSpec[], rowIndex: number) => {
            Row({ space: OrcaSpacing.SM }) {
              ForEach(row, (spec: TerminalColorThemeSpec) => {
                this.themeSwatchTile(spec)
              }, (spec: TerminalColorThemeSpec) => `${spec.id}:${this.selectedColorTheme === spec.id ? 1 : 0}`)
            }
            .width('100%')
          }, (_row: TerminalColorThemeSpec[], rowIndex: number) => `row:${rowIndex}:${this.selectedColorTheme}`)
        }
        .width('100%')
      }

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
            .selectedColor(appAccent.accent)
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
                      ? appAccent.primaryBg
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

      if (this.store.hosts.length > 0) {
        OrcaSettingsSection({
          title: t('settings.harmony.terminal.leaveAppHeading'),
          footer: t('settings.harmony.terminal.leaveAppFooter')
        }) {
          ForEach(this.store.hosts, (host: PairedHost, idx: number) => {
            Column() {
              if (idx > 0) {
                OrcaSettingsDivider()
              }
              Row({ space: OrcaSpacing.SM }) {
                Text(this.store.displayHostName(host.id, host.name))
                  .fontSize($r('app.float.orca_rowtitle_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(
                    this.isHostOnline(host.id)
                      ? $r('app.color.orca_foreground')
                      : $r('app.color.orca_muted')
                  )
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)

                Text(this.formatAutoRestoreLabel(host.id))
                  .fontSize($r('app.float.orca_rowsubtitle_size'))
                  .fontColor($r('app.color.orca_muted'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })

                if (this.isHostOnline(host.id) && !this.unsupportedHostIds.includes(host.id)) {
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(14)
                    .fontColor([$r('app.color.orca_muted')])
                }
              }
              .width('100%')
              .constraintSize({ minHeight: 52 })
              .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: 10, bottom: 10 })
              .enabled(this.isHostOnline(host.id) && !this.unsupportedHostIds.includes(host.id))
              .bindMenu(
                this.isHostOnline(host.id) && !this.unsupportedHostIds.includes(host.id)
                  ? this.autoRestoreMenu(host.id)
                  : undefined
              )
            }
            .width('100%')
          }, (host: PairedHost) => `ar:${host.id}:${this.isHostOnline(host.id) ? 1 : 0}`)
        }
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
                  .fontColor(appAccent.accent)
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
