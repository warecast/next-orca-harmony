import { common } from '@kit.AbilityKit';
import { LengthMetrics } from '@kit.ArkUI';
import { terminalColorThemeStore } from '../../application/terminal-color-theme-store';
import {
  TERMINAL_MAX_FONT_PX,
  TERMINAL_MIN_FONT_PX
} from '../../application/terminal-font-scale';
import { t } from '../../i18n/harmony-i18n';
import { SmartKey } from '../../mobile/orca-mobile';
import { TerminalCustomKey } from '../../persistence/settings-store';
import { appAccent } from '../../ui/AppAccentTheme';
import { AppFilterChip } from '../../ui/AppPrimitives';
import {
  AppIconSize,
  AppRadius,
  AppShadow,
  AppSpacing,
  AppTouch,
  AppTypography
} from '../../ui/AppTheme';
import {
  DEFAULT_TERMINAL_COLOR_THEME_ID,
  TERMINAL_COLOR_THEMES,
  TerminalColorThemeId,
  TerminalColorThemeSpec
} from './terminal-color-themes';
import {
  AGENT_GRID_ROWS,
  QUICK_PHRASE_STARTERS,
  QuickPhraseStarter,
  SoftKeySpec,
  SoftKeyboardModifierState,
  SoftKeyboardModifiers,
  TERMINAL_BOTTOM_ROW,
  TERMINAL_NUMBER_ROW,
  TERMINAL_QWERTY_ROWS,
  TERMINAL_SYMBOL_ROWS,
  TERMINAL_UTILITY_ROW,
  consumeArmedSoftModifiers,
  defaultSoftKeyboardModifiers,
  encodeSoftKeyboardKey,
  isSoftModifierActive,
  resolveSoftKeyDisplayLabel,
  toggleSoftModifier
} from './terminal-soft-keyboard';
import { TerminalShortcutEditor } from './TerminalShortcutEditor';
import { TerminalSmartRail } from './TerminalSmartRail';

const FONT_FAMILIES: string[] = [
  AppTypography.MONO_FAMILY,
  'HarmonyOS Sans Mono',
  'JetBrains Mono',
  'Menlo'
];

@ComponentV2
struct ExtendedPanelTabItem {
  @Param index: number = 0;
  @Param activeTab: number = 0;
  @Param symbol: Resource = $r('sys.symbol.square_grid_2x2');
  @Param a11y: string = '';
  @Event onSelect: (idx: number) => void = () => {};

  build() {
    Button({ type: ButtonType.Normal }) {
      SymbolGlyph(this.symbol)
        .fontSize(AppIconSize.MD)
        .fontColor([
          this.activeTab === this.index
            ? appAccent.accent
            : $r('app.color.orca_muted')
        ])
    }
    .layoutWeight(1)
    .height(34)
    .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
    .borderRadius(AppRadius.CONTROL)
    .backgroundColor(this.activeTab === this.index ? appAccent.selectedBg : Color.Transparent)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .accessibilityText(this.a11y)
    .focusable(false)
    .onClick(() => this.onSelect(this.index))
  }
}

@ComponentV2
export struct TerminalExtendedPanel {
  @Param smartKeys: SmartKey[] = [];
  @Param customKeys: TerminalCustomKey[] = [];
  @Param fontSize: number = 13;
  @Param fontFamily: string = AppTypography.MONO_FAMILY;
  @Param isDark: boolean = true;
  @Param isWide: boolean = false;
  @Param maxHeightVp: number = 290;
  @Param maxWidthVp: number = 0;
  @Param initialTab: number = 0;
  @Param composerActive: boolean = false;
  @Param bottomSafeInsetVp: number = 8;
  @Param disabled: boolean = false;
  @Param canOpenSnapshot: boolean = false;

  @Event onSendSequence: (bytes: string) => void = () => {};
  @Event onPressSmartKey: (key: SmartKey) => void = () => {};
  @Event onInsertPhrase: (text: string, enter: boolean) => void = () => {};
  @Event onAddCustomKey: (label: string, sequence: string, enter: boolean) => void = () => {};
  @Event onRemoveCustomKey: (id: string) => void = () => {};
  @Event onFontSizeChange: (sizePx: number) => void = () => {};
  @Event onFontFamilyChange: (family: string) => void = () => {};
  @Event onOpenSnapshot: () => void = () => {};
  @Event onHapticTap: () => void = () => {};

  @Local private activeTab: number = 0;
  @Local private keyboardPage: number = 0;
  @Local private symbolLayer: boolean = false;
  @Local private modifiers: SoftKeyboardModifiers = defaultSoftKeyboardModifiers();
  @Local private phraseFormOpen: boolean = false;
  @Local private selectedThemeId: TerminalColorThemeId = DEFAULT_TERMINAL_COLOR_THEME_ID;
  private readonly swiperController: SwiperController = new SwiperController();
  private hostContext: common.UIAbilityContext | undefined = undefined;
  private unsubTheme: (() => void) | null = null;
  private lastModifierTapKey: string = '';
  private lastModifierTapAt: number = 0;

  aboutToAppear(): void {
    this.activeTab = Math.max(0, Math.min(2, this.initialTab));
    this.keyboardPage = this.composerActive ? 0 : 1;
    try {
      this.hostContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    } catch {
      this.hostContext = undefined;
    }
    this.selectedThemeId = terminalColorThemeStore.ensureLoaded(this.hostContext);
    this.unsubTheme = terminalColorThemeStore.subscribe((next: TerminalColorThemeId) => {
      this.selectedThemeId = next;
    });
  }

  aboutToDisappear(): void {
    if (this.unsubTheme) {
      this.unsubTheme();
      this.unsubTheme = null;
    }
  }

  @Monitor('initialTab')
  private onInitialTabChanged(): void {
    this.activeTab = Math.max(0, Math.min(2, this.initialTab));
  }

  @Monitor('composerActive')
  private onComposerActiveChanged(): void {
    this.keyboardPage = this.composerActive ? 0 : 1;
  }

  private modifierState(id: string): SoftKeyboardModifierState {
    if (id === 'ctrl') {
      return this.modifiers.ctrl;
    }
    if (id === 'shift') {
      return this.modifiers.shift;
    }
    if (id === 'alt') {
      return this.modifiers.alt;
    }
    if (id === 'fn') {
      return this.modifiers.fn;
    }
    return 'off';
  }

  private setModifierState(id: string, next: SoftKeyboardModifierState): void {
    this.modifiers = {
      ctrl: id === 'ctrl' ? next : this.modifiers.ctrl,
      shift: id === 'shift' ? next : this.modifiers.shift,
      alt: id === 'alt' ? next : this.modifiers.alt,
      fn: id === 'fn' ? next : this.modifiers.fn
    };
  }

  private handleSoftKeyTap(spec: SoftKeySpec): void {
    this.onHapticTap();
    if (spec.id === 'layer_sym') {
      this.symbolLayer = true;
      return;
    }
    if (spec.id === 'layer_abc') {
      this.symbolLayer = false;
      return;
    }
    if (spec.kind === 'modifier') {
      const now = Date.now();
      const isDoubleTap = this.lastModifierTapKey === spec.id && now - this.lastModifierTapAt < 380;
      this.lastModifierTapKey = spec.id;
      this.lastModifierTapAt = now;
      this.setModifierState(spec.id, toggleSoftModifier(this.modifierState(spec.id), isDoubleTap));
      return;
    }
    const encoded = encodeSoftKeyboardKey(spec.id, this.modifiers);
    if (encoded.bytes.length > 0) {
      this.onSendSequence(encoded.bytes);
    }
    if (encoded.consumeOneShot) {
      this.modifiers = consumeArmedSoftModifiers(this.modifiers);
    }
  }

  private isKeyHighlighted(spec: SoftKeySpec): boolean {
    if (spec.kind === 'modifier') {
      return isSoftModifierActive(this.modifierState(spec.id));
    }
    if (spec.id === 'layer_sym') {
      return this.symbolLayer;
    }
    return false;
  }

  private keyBackground(spec: SoftKeySpec): ResourceColor {
    if (spec.kind === 'enter') {
      return appAccent.primaryBg;
    }
    if (this.isKeyHighlighted(spec)) {
      return appAccent.accent;
    }
    if (spec.kind === 'control' || spec.kind === 'modifier' || spec.kind === 'layer') {
      return $r('app.color.orca_surface_raised');
    }
    return $r('app.color.orca_composer_control');
  }

  private keyTextColor(spec: SoftKeySpec): ResourceColor {
    if (spec.kind === 'enter' || this.isKeyHighlighted(spec)) {
      return $r('app.color.orca_button_primary_fg');
    }
    return $r('app.color.orca_foreground');
  }

  private themeRows(): TerminalColorThemeSpec[][] {
    const cols = this.isWide ? 4 : 3;
    const rows: TerminalColorThemeSpec[][] = [];
    for (let i = 0; i < TERMINAL_COLOR_THEMES.length; i += cols) {
      rows.push(TERMINAL_COLOR_THEMES.slice(i, i + cols));
    }
    return rows;
  }

  private themeLabel(spec: TerminalColorThemeSpec): string {
    return spec.nameZh || spec.nameEn;
  }

  private selectTab(index: number): void {
    this.onHapticTap();
    this.phraseFormOpen = false;
    this.activeTab = index;
  }

  @Builder
  private agentKeyboardPage() {
    Column({ space: 6 }) {
      if (this.smartKeys.length > 0) {
        TerminalSmartRail({
          keys: this.smartKeys,
          disabled: this.disabled,
          onPressKey: (key: SmartKey) => {
            this.onHapticTap();
            this.onPressSmartKey(key);
          }
        })
      }

      Column({ space: 5 }) {
        ForEach(
          AGENT_GRID_ROWS.slice(),
          (row: readonly SoftKeySpec[], rIdx: number) => {
            Row({ space: 5 }) {
              ForEach(
                row.slice(),
                (spec: SoftKeySpec) => {
                  Button(resolveSoftKeyDisplayLabel(spec, this.modifiers), { type: ButtonType.Normal })
                    .layoutWeight(1)
                    .height('100%')
                    .borderRadius(AppRadius.CONTROL)
                    .fontFamily(AppTypography.MONO_FAMILY)
                    .fontSize(spec.kind === 'arrow' ? 17 : $r('app.float.orca_meta_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.keyTextColor(spec))
                    .backgroundColor(this.keyBackground(spec))
                    .border({ width: 0.5, color: $r('app.color.orca_border') })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                    .focusable(false)
                    .onClick(() => this.handleSoftKeyTap(spec))
                },
                (spec: SoftKeySpec) => `ag:${rIdx}:${spec.id}`
              )
            }
            .width('100%')
            .layoutWeight(1)
            .constraintSize({ minHeight: 36 })
          },
          (_row: readonly SoftKeySpec[], rIdx: number) => `ag-row:${rIdx}`
        )
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding({ left: AppSpacing.XS, right: AppSpacing.XS })
  }

  @Builder
  private terminalKeyboardPage() {
    Column({ space: 4 }) {
      Row({ space: 3 }) {
        ForEach(
          TERMINAL_UTILITY_ROW.slice(),
          (spec: SoftKeySpec) => {
            Button(spec.label, { type: ButtonType.Normal })
              .layoutWeight(1)
              .height('100%')
              .padding(0)
              .borderRadius(6)
              .fontFamily(AppTypography.MONO_FAMILY)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.keyTextColor(spec))
              .backgroundColor(this.keyBackground(spec))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .focusable(false)
              .onClick(() => this.handleSoftKeyTap(spec))
          },
          (spec: SoftKeySpec) => `tu:${spec.id}`
        )
      }
      .width('100%')
      .layoutWeight(0.85)

      Row({ space: 3 }) {
        ForEach(
          TERMINAL_NUMBER_ROW.slice(),
          (spec: SoftKeySpec) => {
            Button(resolveSoftKeyDisplayLabel(spec, this.modifiers), { type: ButtonType.Normal })
              .layoutWeight(1)
              .height('100%')
              .padding(0)
              .borderRadius(6)
              .fontFamily(AppTypography.MONO_FAMILY)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.keyTextColor(spec))
              .backgroundColor(this.keyBackground(spec))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .focusable(false)
              .onClick(() => this.handleSoftKeyTap(spec))
          },
          (spec: SoftKeySpec) =>
            `tn:${spec.id}:${isSoftModifierActive(this.modifiers.shift) ? 1 : 0}:${isSoftModifierActive(this.modifiers.fn) ? 1 : 0}`
        )
      }
      .width('100%')
      .layoutWeight(0.95)

      ForEach(
        (this.symbolLayer ? TERMINAL_SYMBOL_ROWS : TERMINAL_QWERTY_ROWS).slice(),
        (row: readonly SoftKeySpec[], rIdx: number) => {
          Row({ space: 3 }) {
            ForEach(
              row.slice(),
              (spec: SoftKeySpec) => {
                Button(resolveSoftKeyDisplayLabel(spec, this.modifiers), { type: ButtonType.Normal })
                  .layoutWeight(spec.flex ?? 1)
                  .height('100%')
                  .padding(0)
                  .borderRadius(6)
                  .fontFamily(AppTypography.MONO_FAMILY)
                  .fontSize(spec.kind === 'modifier' || spec.kind === 'layer' ? 12 : 13)
                  .fontWeight(this.isKeyHighlighted(spec) ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.keyTextColor(spec))
                  .backgroundColor(this.keyBackground(spec))
                  .border({ width: 0.5, color: $r('app.color.orca_border') })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .focusable(false)
                  .onClick(() => this.handleSoftKeyTap(spec))
              },
              (spec: SoftKeySpec) =>
                `tk:${this.symbolLayer ? 1 : 0}:${rIdx}:${spec.id}:${this.modifierState(spec.id)}:${isSoftModifierActive(this.modifiers.shift) ? 1 : 0}`
            )
          }
          .width('100%')
          .layoutWeight(1.05)
        },
        (_row: readonly SoftKeySpec[], rIdx: number) => `tk-row:${this.symbolLayer ? 1 : 0}:${rIdx}`
      )

      Row({ space: 3 }) {
        ForEach(
          TERMINAL_BOTTOM_ROW.slice(),
          (spec: SoftKeySpec) => {
            Button(spec.id === 'layer_sym' && this.symbolLayer ? 'abc' : spec.label, { type: ButtonType.Normal })
              .layoutWeight(spec.flex ?? 1)
              .height('100%')
              .padding(0)
              .borderRadius(6)
              .fontFamily(AppTypography.MONO_FAMILY)
              .fontSize(spec.kind === 'arrow' ? 14 : 11)
              .fontWeight(this.isKeyHighlighted(spec) ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.keyTextColor(spec))
              .backgroundColor(this.keyBackground(spec))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .focusable(false)
              .onClick(() => {
                if (spec.id === 'layer_sym') {
                  this.onHapticTap();
                  this.symbolLayer = !this.symbolLayer;
                } else {
                  this.handleSoftKeyTap(spec);
                }
              })
          },
          (spec: SoftKeySpec) =>
            `tb:${spec.id}:${this.modifierState(spec.id)}:${this.symbolLayer ? 1 : 0}`
        )
      }
      .width('100%')
      .layoutWeight(1.08)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 2, right: 2 })
  }

  @Builder
  private keyboardTabContent() {
    Column({ space: 4 }) {
      if (this.composerActive) {
        Row({ space: 12 }) {
          Text(t('terminal.keyDock.layoutAgent'))
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(this.keyboardPage === 0 ? FontWeight.Bold : FontWeight.Regular)
            .fontColor(this.keyboardPage === 0 ? $r('app.color.orca_foreground') : $r('app.color.orca_muted'))
            .onClick(() => {
              this.onHapticTap();
              this.keyboardPage = 0;
              this.swiperController.changeIndex(0, true);
            })

          Row({ space: 5 }) {
            Row()
              .width(6)
              .height(6)
              .borderRadius(3)
              .backgroundColor(this.keyboardPage === 0 ? appAccent.accent : $r('app.color.orca_border'))
            Row()
              .width(6)
              .height(6)
              .borderRadius(3)
              .backgroundColor(this.keyboardPage === 1 ? appAccent.accent : $r('app.color.orca_border'))
          }

          Text(t('terminal.keyDock.layoutTerminal'))
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(this.keyboardPage === 1 ? FontWeight.Bold : FontWeight.Regular)
            .fontColor(this.keyboardPage === 1 ? $r('app.color.orca_foreground') : $r('app.color.orca_muted'))
            .onClick(() => {
              this.onHapticTap();
              this.keyboardPage = 1;
              this.swiperController.changeIndex(1, true);
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .height(20)

        Swiper(this.swiperController) {
          this.agentKeyboardPage()
          this.terminalKeyboardPage()
        }
        .index(this.keyboardPage)
        .indicator(false)
        .loop(false)
        .layoutWeight(1)
        .width('100%')
        .onChange((idx: number) => {
          this.keyboardPage = idx;
        })
      } else {
        this.terminalKeyboardPage()
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private phrasesTabContent() {
    Column({ space: AppSpacing.SM }) {
      if (this.phraseFormOpen) {
        TerminalShortcutEditor({
          maxHeight: Math.max(180, this.maxHeightVp - 48),
          onCancel: () => {
            this.phraseFormOpen = false;
          },
          onSave: (label: string, sequence: string, enter: boolean) => {
            this.onHapticTap();
            this.onAddCustomKey(label, sequence, enter);
            this.phraseFormOpen = false;
          }
        })
      } else if (this.customKeys.length === 0) {
        Column({ space: AppSpacing.SM }) {
          Text(t('terminal.keyDock.noPhrasesTitle'))
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.orca_foreground'))
          Text(t('terminal.keyDock.noPhrasesDesc'))
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
            .textAlign(TextAlign.Center)
            .constraintSize({ maxWidth: 260 })
          Button({ type: ButtonType.Capsule }) {
            Row({ space: 5 }) {
              SymbolGlyph($r('sys.symbol.plus'))
                .fontSize(AppIconSize.SM)
                .fontColor([Color.White])
              Text(t('terminal.keyDock.addPhrase'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor(Color.White)
            }
          }
          .height(36)
          .padding({ left: 16, right: 16 })
          .backgroundColor(appAccent.accent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            this.onHapticTap();
            this.phraseFormOpen = true;
          })

          Flex({
            wrap: FlexWrap.Wrap,
            justifyContent: FlexAlign.Center,
            space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) }
          }) {
            if (this.canOpenSnapshot) {
              AppFilterChip({
                label: t('terminal.snapshot.title'),
                leadingSymbol: $r('sys.symbol.doc_text'),
                selected: false,
                onTap: () => {
                  this.onHapticTap();
                  this.onOpenSnapshot();
                }
              })
            }
            ForEach(
              QUICK_PHRASE_STARTERS.slice(),
              (starter: QuickPhraseStarter) => {
                AppFilterChip({
                  label: starter.label,
                  selected: false,
                  onTap: () => {
                    this.onHapticTap();
                    this.onInsertPhrase(starter.sequence, starter.enter);
                  }
                })
              },
              (starter: QuickPhraseStarter) => `starter:${starter.label}`
            )
          }
          .width('100%')
          .padding({ top: AppSpacing.XS })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        Row({ space: AppSpacing.SM }) {
          Text(t('terminal.keyDock.tabPhrases'))
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_muted'))
            .layoutWeight(1)
          if (this.canOpenSnapshot) {
            AppFilterChip({
              label: t('terminal.snapshot.title'),
              leadingSymbol: $r('sys.symbol.doc_text'),
              selected: false,
              onTap: () => {
                this.onHapticTap();
                this.onOpenSnapshot();
              }
            })
          }
          AppFilterChip({
            label: t('terminal.keyDock.addPhrase'),
            leadingSymbol: $r('sys.symbol.plus'),
            selected: true,
            onTap: () => {
              this.onHapticTap();
              this.phraseFormOpen = true;
            }
          })
        }
        .width('100%')

        Scroll() {
          Flex({
            wrap: FlexWrap.Wrap,
            space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) }
          }) {
            ForEach(
              this.customKeys,
              (key: TerminalCustomKey) => {
                Row({ space: 4 }) {
                  Button({ type: ButtonType.Normal }) {
                    Row({ space: 4 }) {
                      Text(key.label)
                        .fontSize($r('app.float.orca_code_size'))
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('app.color.orca_foreground'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (key.enter) {
                        Text('↵')
                          .fontSize($r('app.float.orca_badge_size'))
                          .fontFamily(AppTypography.MONO_FAMILY)
                          .fontColor($r('app.color.orca_muted'))
                      }
                    }
                  }
                  .height(AppTouch.MIN_TARGET - 4)
                  .padding({ left: 12, right: 4 })
                  .backgroundColor(Color.Transparent)
                  .focusable(false)
                  .onClick(() => {
                    this.onHapticTap();
                    this.onInsertPhrase(key.sequence, key.enter);
                  })

                  Button({ type: ButtonType.Circle }) {
                    SymbolGlyph($r('sys.symbol.xmark'))
                      .fontSize(AppIconSize.XS)
                      .fontColor([$r('app.color.orca_muted')])
                  }
                  .width(26)
                  .height(26)
                  .padding(0)
                  .margin({ right: 6 })
                  .backgroundColor(Color.Transparent)
                  .focusable(false)
                  .onClick(() => {
                    this.onHapticTap();
                    this.onRemoveCustomKey(key.id);
                  })
                }
                .borderRadius(AppRadius.CONTROL)
                .backgroundColor($r('app.color.orca_composer_control'))
                .border({ width: 0.5, color: $r('app.color.orca_border') })
              },
              (key: TerminalCustomKey) => key.id
            )
          }
          .width('100%')
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: AppSpacing.XS, right: AppSpacing.XS })
  }

  @Builder
  private appearanceTabContent() {
    Column({ space: AppSpacing.SM }) {
      Row({ space: AppSpacing.SM }) {
        Row({ space: 2 }) {
          Button(t('terminal.keyDock.fontSmaller'), { type: ButtonType.Normal })
            .height(34)
            .padding({ left: 10, right: 10 })
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .backgroundColor(Color.Transparent)
            .enabled(this.fontSize > TERMINAL_MIN_FONT_PX)
            .opacity(this.fontSize > TERMINAL_MIN_FONT_PX ? 1 : 0.4)
            .onClick(() => {
              this.onHapticTap();
              this.onFontSizeChange(Math.max(TERMINAL_MIN_FONT_PX, this.fontSize - 1));
            })
          Text(`${this.fontSize}px`)
            .fontFamily(AppTypography.MONO_FAMILY)
            .fontSize(11)
            .fontColor($r('app.color.orca_muted'))
            .padding({ left: 2, right: 2 })
          Button(t('terminal.keyDock.fontLarger'), { type: ButtonType.Normal })
            .height(34)
            .padding({ left: 10, right: 10 })
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.orca_foreground'))
            .backgroundColor(Color.Transparent)
            .enabled(this.fontSize < TERMINAL_MAX_FONT_PX)
            .opacity(this.fontSize < TERMINAL_MAX_FONT_PX ? 1 : 0.4)
            .onClick(() => {
              this.onHapticTap();
              this.onFontSizeChange(Math.min(TERMINAL_MAX_FONT_PX, this.fontSize + 1));
            })
        }
        .borderRadius(AppRadius.CONTROL)
        .backgroundColor($r('app.color.orca_composer_control'))
        .border({ width: 0.5, color: $r('app.color.orca_border') })

        Select(FONT_FAMILIES.map((f: string): SelectOption => ({ value: f })))
          .layoutWeight(1)
          .selected(Math.max(0, FONT_FAMILIES.indexOf(this.fontFamily)))
          .value(this.fontFamily)
          .onSelect((idx: number) => {
            this.onHapticTap();
            this.onFontFamilyChange(FONT_FAMILIES[idx] ?? AppTypography.MONO_FAMILY);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column({ space: 8 }) {
          ForEach(
            this.themeRows(),
            (row: TerminalColorThemeSpec[], rIdx: number) => {
              Row({ space: 8 }) {
                ForEach(
                  row,
                  (spec: TerminalColorThemeSpec) => {
                    Column({ space: 4 }) {
                      Column({ space: 4 }) {
                        Row({ space: 4 }) {
                          Row().width('48%').height(4).borderRadius(2).backgroundColor(spec.swatchFg).opacity(0.9)
                          Row().width('26%').height(4).borderRadius(2).backgroundColor(spec.swatchAccents[0])
                        }
                        .width('100%')
                        Row({ space: 4 }) {
                          Row().width('36%').height(3.5).borderRadius(2).backgroundColor(spec.swatchAccents[1])
                          Row().width('30%').height(3.5).borderRadius(2).backgroundColor(spec.swatchFg).opacity(0.6)
                        }
                        .width('100%')
                        Row({ space: 5 }) {
                          Row().width(5).height(5).borderRadius(2.5).backgroundColor(spec.swatchAccents[2])
                          Row().width('40%').height(3).borderRadius(1.5).backgroundColor(spec.swatchFg).opacity(0.4)
                        }
                        .width('100%')
                      }
                      .width('100%')
                      .height(48)
                      .padding(8)
                      .justifyContent(FlexAlign.SpaceBetween)
                      .borderRadius(8)
                      .backgroundColor(spec.swatchBg)
                      .border({
                        width: this.selectedThemeId === spec.id ? 2 : 0.5,
                        color: this.selectedThemeId === spec.id ? appAccent.accent : $r('app.color.orca_border')
                      })

                      Text(this.themeLabel(spec))
                        .fontSize(11)
                        .fontWeight(this.selectedThemeId === spec.id ? FontWeight.Bold : FontWeight.Regular)
                        .fontColor(
                          this.selectedThemeId === spec.id
                            ? appAccent.accent
                            : $r('app.color.orca_muted')
                        )
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Center)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      this.onHapticTap();
                      this.selectedThemeId = spec.id;
                      terminalColorThemeStore.setThemeId(spec.id, this.hostContext);
                    })
                  },
                  (spec: TerminalColorThemeSpec) => `tp:${spec.id}:${this.selectedThemeId === spec.id ? 1 : 0}`
                )
                if (row.length < (this.isWide ? 4 : 3)) {
                  Blank().layoutWeight((this.isWide ? 4 : 3) - row.length)
                }
              }
              .width('100%')
            },
            (_row: TerminalColorThemeSpec[], rIdx: number) => `tp-row:${rIdx}:${this.selectedThemeId}`
          )
        }
        .width('100%')
        .padding({ bottom: 4 })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: AppSpacing.XS, right: AppSpacing.XS })
  }

  build() {
    Column() {
      Column({ space: 6 }) {
        Column() {
          if (this.activeTab === 0) {
            this.keyboardTabContent()
          } else if (this.activeTab === 1) {
            this.phrasesTabContent()
          } else {
            this.appearanceTabContent()
          }
        }
        .layoutWeight(1)
        .width('100%')

        Row({ space: 6 }) {
          ExtendedPanelTabItem({
            index: 0,
            activeTab: this.activeTab,
            symbol: $r('sys.symbol.square_grid_2x2'),
            a11y: t('terminal.keyDock.tabKeyboard'),
            onSelect: (idx: number) => this.selectTab(idx)
          })
          ExtendedPanelTabItem({
            index: 1,
            activeTab: this.activeTab,
            symbol: $r('sys.symbol.ellipsis_bubble'),
            a11y: t('terminal.keyDock.tabPhrases'),
            onSelect: (idx: number) => this.selectTab(idx)
          })
          ExtendedPanelTabItem({
            index: 2,
            activeTab: this.activeTab,
            symbol: $r('sys.symbol.paintpalette'),
            a11y: t('terminal.keyDock.tabAppearance'),
            onSelect: (idx: number) => this.selectTab(idx)
          })
        }
        .width('100%')
      }
      .width('100%')
      .height('100%')
      .constraintSize(this.maxWidthVp > 0 ? { maxWidth: this.maxWidthVp } : {})
    }
    .width('100%')
    .height(this.maxHeightVp + this.bottomSafeInsetVp)
    .alignItems(HorizontalAlign.Center)
    .padding({
      left: AppSpacing.SM,
      right: AppSpacing.SM,
      top: 6,
      bottom: this.bottomSafeInsetVp
    })
    .backgroundColor($r('app.color.orca_background'))
  }
}
