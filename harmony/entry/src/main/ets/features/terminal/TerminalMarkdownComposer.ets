import { LengthMetrics } from '@kit.ArkUI';
import { HarmonyI18nKey, I18nParams, t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { showConfirmDialog } from '../../ui/Feedback';
import { AppIcons } from '../../ui/AppIcons';
import { BANNER_TRANSITION, CONTROL_SWAP_TRANSITION } from '../../ui/AppMotion';
import { AppSheetHeader, appSheetOptions } from '../../ui/AppSheet';
import { AppActivityGlyph } from '../../ui/AppStatusIndicator';
import {
  AppFeedback,
  AppIconSize,
  AppRadius,
  AppShadow,
  AppSpacing,
  AppTouch,
  AppTypography,
  safeBottomInset
} from '../../ui/AppTheme';
import { MarkdownMessageView } from '../markdown/MarkdownMessageView';
import {
  applyMarkdownFormat,
  extractDraftPreviewLine,
  MarkdownFormatAction,
  summarizeDraftMetrics
} from './markdown-composer-format';
import { appAccent } from '../../ui/AppAccentTheme';

interface FormatShortcutChip {
  readonly action: MarkdownFormatAction;
  readonly symbol: string;
  readonly a11yKey: HarmonyI18nKey;
}

const FORMAT_CHIPS: FormatShortcutChip[] = [
  { action: 'code-block', symbol: '```', a11yKey: 'terminal.keyDock.formatCodeBlock' },
  { action: 'inline-code', symbol: '`code`', a11yKey: 'terminal.keyDock.formatInlineCode' },
  { action: 'bullet', symbol: '- ', a11yKey: 'terminal.keyDock.formatBullet' },
  { action: 'quote', symbol: '> ', a11yKey: 'terminal.keyDock.formatQuote' },
  { action: 'heading', symbol: '##', a11yKey: 'terminal.keyDock.formatHeading' }
];

@ComponentV2
export struct TerminalMarkdownComposer {
  @Param draftText: string = '';
  @Param editorOpen: boolean = false;
  @Param sending: boolean = false;
  @Param isDark: boolean = true;
  @Param isWide: boolean = false;
  @Param maxWidthVp: number = 0;
  @Param composerId: string = 'orca-terminal-markdown-input';
  @Param focusTrigger: number = 0;
  @Param sentSeq: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Param isDictating: boolean = false;
  @Param isDictationTranscribing: boolean = false;
  @Param supportsDictation: boolean = false;
  @Param dictationEngine: 'local' | 'desktop' = 'local';
  @Param armedPrefix: string = '';

  @Event onDraftChange: (text: string) => void = () => {};
  @Event onSelectionChange: (start: number, end: number) => void = () => {};
  @Event onSendDraft: (enter: boolean) => void = () => {};
  @Event onOpenEditor: () => void = () => {};
  @Event onCloseEditor: () => void = () => {};
  @Event onToggleDictation: () => void = () => {};
  @Event onToggleDictationEngine: () => void = () => {};
  @Event onHapticTap: () => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};

  @Local private previewMode: boolean = false;
  @Local private sheetOpen: boolean = false;

  private readonly inlineController: TextAreaController = new TextAreaController();
  private readonly sheetController: TextAreaController = new TextAreaController();
  private selStart: number = -1;
  private selEnd: number = -1;
  private focusTimer: number = -1;
  private caretTimer: number = -1;
  private pendingSentDraft: string = '';
  private pendingSentAtMs: number = 0;
  private suppressEchoText: string = '';
  private suppressEchoUntilMs: number = 0;

  aboutToAppear(): void {
    if (this.editorOpen && !this.previewMode && !this.sheetOpen) {
      this.requestInlineFocus();
    }
  }

  aboutToDisappear(): void {
    clearTimeout(this.focusTimer);
    clearTimeout(this.caretTimer);
  }

  @Monitor('focusTrigger')
  private onFocusTriggerChanged(): void {
    if (this.focusTrigger <= 0 || !this.editorOpen || this.previewMode || this.sheetOpen) {
      return;
    }
    this.requestInlineFocus();
  }

  @Monitor('sentSeq')
  private onSentSeqChanged(): void {
    if (this.sentSeq > 0) {
      if (this.pendingSentDraft.length > 0) {
        this.suppressEchoText = this.pendingSentDraft;
        this.suppressEchoUntilMs = Date.now() + 450;
        this.pendingSentDraft = '';
      }
      this.clearComposerPreviewsAndStop();
      this.sheetOpen = false;
      this.previewMode = false;
    }
  }

  private clearComposerPreviewsAndStop(): void {
    try {
      this.inlineController.clearPreviewText();
      this.inlineController.stopEditing();
    } catch {
      // Ignore if inline TextArea is not editing
    }
    try {
      this.sheetController.clearPreviewText();
      this.sheetController.stopEditing();
    } catch {
      // Ignore if sheet TextArea is not editing
    }
  }

  private triggerSendDraft(enter: boolean): void {
    this.pendingSentDraft = this.draftText;
    this.pendingSentAtMs = Date.now();
    this.onSendDraft(enter);
  }

  private handleDraftEditorChange(value: string, fromSheet: boolean): void {
    if (this.sending) {
      return;
    }
    if (fromSheet ? !this.sheetOpen : !this.editorOpen) {
      return;
    }
    const now = Date.now();
    if (
      (now < this.suppressEchoUntilMs && value === this.suppressEchoText) ||
      (this.draftText.length === 0 &&
        this.pendingSentDraft.length > 0 &&
        now - this.pendingSentAtMs < 1500 &&
        value === this.pendingSentDraft)
    ) {
      return;
    }
    if (value !== this.draftText) {
      this.onDraftChange(value);
    }
  }

  private requestInlineFocus(): void {
    clearTimeout(this.focusTimer);
    this.focusTimer = setTimeout(() => {
      if (!this.editorOpen || this.previewMode || this.sheetOpen) {
        return;
      }
      try {
        this.getUIContext().getFocusController().requestFocus(this.composerId);
      } catch {
        // Ignore if focus controller is temporarily unavailable
      }
    }, 40);
  }

  private effectivePlaceholder(): string {
    if (this.armedPrefix.length > 0) {
      const params: I18nParams = {};
      params['prefix'] = this.armedPrefix;
      return t('terminal.keyDock.armedPlaceholder', params);
    }
    if (this.isDictationTranscribing) {
      return t('session.composer.transcribingPlaceholder');
    }
    if (this.isDictating) {
      return this.dictationEngine === 'desktop'
        ? t('session.composer.listeningDesktopPlaceholder')
        : t('session.composer.listeningPlaceholder');
    }
    return t('terminal.keyDock.markdownPlaceholder');
  }

  private metricsLabel(): string {
    const metrics = summarizeDraftMetrics(this.draftText);
    if (metrics.chars === 0) {
      return '';
    }
    const params: I18nParams = {};
    params['lines'] = metrics.lines;
    params['chars'] = metrics.chars;
    return t('terminal.keyDock.linesCharsCount', params);
  }

  private canSendDraft(): boolean {
    return !this.sending && this.draftText.length > 0;
  }

  private activeController(): TextAreaController {
    return this.sheetOpen ? this.sheetController : this.inlineController;
  }

  private applyFormat(action: MarkdownFormatAction): void {
    this.onHapticTap();
    if (this.previewMode) {
      this.previewMode = false;
    }
    const controller = this.activeController();
    let start = this.selStart;
    let end = this.selEnd;
    try {
      const range = controller.getSelection();
      if (range && typeof range.start === 'number' && typeof range.end === 'number') {
        start = range.start;
        end = range.end;
      }
    } catch {
      // Fall back to tracked selection offsets
    }
    const edited = applyMarkdownFormat(this.draftText, start, end, action);
    this.selStart = edited.selectionStart;
    this.selEnd = edited.selectionEnd;
    this.onDraftChange(edited.text);
    this.onSelectionChange(edited.selectionStart, edited.selectionEnd);
    clearTimeout(this.caretTimer);
    this.caretTimer = setTimeout(() => {
      try {
        if (edited.selectionStart === edited.selectionEnd) {
          controller.caretPosition(edited.selectionStart);
        } else {
          controller.setTextSelection(edited.selectionStart, edited.selectionEnd);
        }
      } catch {
        // Ignore if TextArea is not currently focused
      }
    }, 24);
  }

  private clearDraftNow(): void {
    const cleared = this.draftText;
    if (cleared.length > 0) {
      this.suppressEchoText = cleared;
      this.suppressEchoUntilMs = Date.now() + 300;
    }
    try {
      this.activeController().clearPreviewText();
    } catch {
      // Ignore if TextArea is not editing
    }
    this.selStart = 0;
    this.selEnd = 0;
    this.onDraftChange('');
    this.onSelectionChange(0, 0);
  }

  private requestClearDraft(): void {
    this.onHapticTap();
    if (this.draftText.length === 0) {
      return;
    }
    if (this.draftText.length <= 40) {
      this.clearDraftNow();
      return;
    }
    showConfirmDialog(
      {
        title: t('terminal.keyDock.clearDraftConfirmTitle'),
        message: t('terminal.keyDock.clearDraftConfirmMessage'),
        confirmLabel: t('terminal.keyDock.clearDraft'),
        cancelLabel: t('terminal.keyDock.cancel'),
        destructive: true,
        onConfirm: () => {
          this.clearDraftNow();
        }
      },
      this.getUIContext()
    );
  }

  private openExpandedWorkbench(): void {
    this.onHapticTap();
    try {
      this.inlineController.stopEditing();
    } catch {
      // Ignore if inline TextArea is not editing
    }
    this.sheetOpen = true;
  }

  private closeInlineEditor(): void {
    this.onHapticTap();
    this.previewMode = false;
    try {
      this.inlineController.stopEditing();
      this.getUIContext().getFocusController().clearFocus();
    } catch {
      // Ignore if focus controller is unavailable
    }
    this.onCloseEditor();
  }

  @Builder
  private modeTabs() {
    Row({ space: 2 }) {
      Button(t('terminal.keyDock.editTab'), { type: ButtonType.Capsule })
        .height(26)
        .padding({ left: 10, right: 10 })
        .fontSize($r('app.float.orca_badge_size'))
        .fontWeight(FontWeight.Medium)
        .maxFontScale(AppTypography.MAX_CHROME_SCALE)
        .backgroundColor(!this.previewMode ? appAccent.primaryBg : Color.Transparent)
        .fontColor(!this.previewMode ? $r('app.color.orca_button_primary_fg') : $r('app.color.orca_muted'))
        .focusable(false)
        .onClick(() => {
          if (this.previewMode) {
            this.onHapticTap();
            this.previewMode = false;
            if (!this.sheetOpen) {
              this.requestInlineFocus();
            }
          }
        })

      Button(t('terminal.keyDock.previewTab'), { type: ButtonType.Capsule })
        .height(26)
        .padding({ left: 10, right: 10 })
        .fontSize($r('app.float.orca_badge_size'))
        .fontWeight(FontWeight.Medium)
        .maxFontScale(AppTypography.MAX_CHROME_SCALE)
        .backgroundColor(this.previewMode ? appAccent.primaryBg : Color.Transparent)
        .fontColor(this.previewMode ? $r('app.color.orca_button_primary_fg') : $r('app.color.orca_muted'))
        .focusable(false)
        .onClick(() => {
          if (!this.previewMode) {
            this.onHapticTap();
            this.previewMode = true;
            try {
              this.activeController().stopEditing();
            } catch {
              // Ignore if not editing
            }
          }
        })
    }
    .padding(2)
    .borderRadius(AppRadius.PILL)
    .backgroundColor($r('app.color.orca_composer_control'))
    .border({ width: 0.5, color: $r('app.color.orca_border') })
  }

  @Builder
  private formatStrip() {
    Scroll() {
      Row({ space: AppSpacing.XS }) {
        ForEach(FORMAT_CHIPS, (chip: FormatShortcutChip) => {
          Button(chip.symbol, { type: ButtonType.Capsule })
            .height(26)
            .padding({ left: 9, right: 9 })
            .fontFamily(AppTypography.MONO_FAMILY)
            .fontSize($r('app.float.orca_badge_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_border') })
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .focusable(false)
            .accessibilityText(t(chip.a11yKey))
            .onClick(() => this.applyFormat(chip.action))
        }, (chip: FormatShortcutChip) => chip.action)
      }
    }
    .align(Alignment.Start)
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .fadingEdge(true)
    .layoutWeight(1)
      .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  private dictationButton() {
    if (this.supportsDictation) {
      Button({ type: ButtonType.Circle }) {
        Stack({ alignContent: Alignment.Center }) {
          if (this.isDictationTranscribing) {
            AppActivityGlyph({
              state: 'working',
              glyphSize: AppIconSize.SM,
              accentColor: $r('app.color.orca_foreground')
            })
          } else {
            SymbolGlyph(this.isDictating ? AppIcons.VOICE_STOP : AppIcons.VOICE)
              .fontSize(this.isDictating ? AppIconSize.XS : AppIconSize.MD)
              .fontColor([
                this.isDictating
                  ? $r('app.color.orca_on_destructive')
                  : $r('app.color.orca_foreground')
              ])
              .symbolEffect(new PulseSymbolEffect(), this.isDictating)
          }
        }
        .width('100%')
        .height('100%')
      }
      .width(34)
      .height(34)
      .padding(0)
      .flexShrink(0)
      .backgroundColor(
        this.isDictating
          ? $r('app.color.orca_destructive')
          : $r('app.color.orca_composer_control')
      )
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .enabled(!this.sending && !this.isDictationTranscribing)
      .opacity(!this.sending && !this.isDictationTranscribing ? 1 : AppFeedback.DISABLED_OPACITY)
      .responseRegion({ x: -3, y: -5, width: 40, height: AppTouch.ICON_BUTTON })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .focusable(false)
      .accessibilityText(
        this.isDictationTranscribing
          ? t('session.composer.transcribingPlaceholder')
          : (this.isDictating
            ? t('session.composer.stopDictation')
            : (this.dictationEngine === 'desktop'
              ? t('session.composer.startDesktopDictation')
              : t('session.composer.startDictation')))
      )
      .gesture(
        LongPressGesture({ repeat: false }).onAction(() => {
          if (!this.isDictating && !this.isDictationTranscribing) {
            systemKits.haptics.impact('selection');
            this.onToggleDictationEngine();
          }
        })
      )
      .onClick(() => {
        systemKits.haptics.impact('light');
        this.onToggleDictation();
      })
    }
  }

  @Builder
  private sendActions(expanded: boolean) {
    Row({ space: AppSpacing.XSM }) {
      this.dictationButton()

      Button(t('terminal.keyDock.writeOnly'), { type: ButtonType.Capsule })
        .height(expanded ? 36 : 32)
        .padding({ left: 11, right: 11 })
        .fontSize($r('app.float.orca_meta_size'))
        .fontWeight(FontWeight.Medium)
        .maxFontScale(AppTypography.MAX_CHROME_SCALE)
        .backgroundColor($r('app.color.orca_composer_control'))
        .fontColor($r('app.color.orca_foreground'))
        .border({ width: 0.5, color: $r('app.color.orca_border') })
        .enabled(this.canSendDraft())
        .opacity(this.canSendDraft() ? 1 : AppFeedback.DISABLED_OPACITY)
        .responseRegion({ x: 0, y: -4, width: '100%', height: AppTouch.MIN_TARGET })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
        .focusable(false)
        .accessibilityText(t('terminal.keyDock.writeOnlyA11y'))
        .onClick(() => {
          this.onHapticTap();
          this.triggerSendDraft(false);
        })

      Button({ type: ButtonType.Capsule }) {
        Row({ space: 4 }) {
          if (this.sending) {
            AppActivityGlyph({
              state: 'working',
              glyphSize: AppIconSize.XS,
              accentColor: $r('app.color.orca_button_primary_fg')
            })
              .transition(CONTROL_SWAP_TRANSITION)
          } else {
            SymbolGlyph($r('sys.symbol.arrow_up'))
              .fontSize(AppIconSize.SM)
              .fontWeight(FontWeight.Bold)
              .fontColor([
                this.canSendDraft()
                  ? $r('app.color.orca_button_primary_fg')
                  : $r('app.color.orca_button_disabled_fg')
              ])
          }
          Text(t('terminal.keyDock.sendWithEnter'))
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor(
              this.canSendDraft()
                ? $r('app.color.orca_button_primary_fg')
                : $r('app.color.orca_button_disabled_fg')
            )
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
        }
        .alignItems(VerticalAlign.Center)
      }
      .height(expanded ? 36 : 32)
      .padding({ left: 12, right: 12 })
      .backgroundColor(this.canSendDraft() ? appAccent.primaryBg : $r('app.color.orca_button_disabled_bg'))
      .enabled(this.canSendDraft())
      .opacity(1)
      .responseRegion({ x: 0, y: -4, width: '100%', height: AppTouch.MIN_TARGET })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .focusable(false)
      .accessibilityText(t('terminal.keyDock.sendToTerminal'))
      .onClick(() => {
        this.onHapticTap();
        this.triggerSendDraft(true);
      })
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private markdownPreviewBody(maxHeightVp: number) {
    Scroll() {
      Column() {
        if (this.draftText.trim().length > 0) {
          MarkdownMessageView({
            content: this.draftText,
            isDark: this.isDark,
            fontSize: 14,
            role: 'user',
            showBubble: false,
            onOpenLink: (url: string) => this.onOpenLink(url)
          })
            .width('100%')
        } else {
          Text(t('terminal.keyDock.previewEmpty'))
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
            .padding({ top: AppSpacing.MD, bottom: AppSpacing.MD })
        }
      }
      .width('100%')
      .padding({ left: AppSpacing.XS, right: AppSpacing.XS, top: AppSpacing.XS, bottom: AppSpacing.XS })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .align(Alignment.TopStart)
    .scrollBar(BarState.Auto)
    .constraintSize(maxHeightVp > 0 ? { minHeight: 56, maxHeight: maxHeightVp } : {})
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }

  @Builder
  private expandedWorkbenchSheet() {
    Column({ space: 0 }) {
      AppSheetHeader({
        title: t('terminal.keyDock.markdownTitle'),
        cancelLabel: t('terminal.keyDock.collapseEditor'),
        actionLabel: this.draftText.length > 0 ? t('terminal.keyDock.clearDraft') : '',
        actionEnabled: this.draftText.length > 0 && !this.sending,
        actionDestructive: true,
        onCancel: () => {
          this.sheetOpen = false;
        },
        onAction: () => {
          this.requestClearDraft();
        }
      })

      Row({ space: AppSpacing.SM }) {
        this.modeTabs()
        if (!this.previewMode) {
          this.formatStrip()
        } else {
          Blank()
        }
      }
      .width('100%')
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
      .alignItems(VerticalAlign.Center)

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)

      if (this.previewMode) {
        Column() {
          this.markdownPreviewBody(0)
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
      } else {
        TextArea({
          controller: this.sheetController,
          text: this.draftText,
          placeholder: this.effectivePlaceholder()
        })
          .layoutWeight(1)
          .width('100%')
          .fontSize($r('app.float.orca_field_size'))
          .fontColor($r('app.color.orca_foreground'))
          .placeholderColor($r('app.color.orca_muted'))
          .backgroundColor(Color.Transparent)
          .enterKeyType(EnterKeyType.NEW_LINE)
          .enablePreviewText(true)
          .lineSpacing(LengthMetrics.vp(4))
          .barState(BarState.Auto)
          .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
          .onTextSelectionChange((start: number, end: number) => {
            this.selStart = start;
            this.selEnd = end;
            this.onSelectionChange(start, end);
          })
          .onChange((value: string) => {
            this.handleDraftEditorChange(value, true);
          })
      }

      Divider()
        .color($r('app.color.orca_separator'))
        .strokeWidth(0.5)

      Row({ space: AppSpacing.SM }) {
        Text(this.metricsLabel())
          .fontSize($r('app.float.orca_badge_size'))
          .fontColor($r('app.color.orca_muted'))
          .maxLines(1)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
        Blank()
        this.sendActions(true)
      }
      .width('100%')
      .padding({
        left: AppSpacing.MD,
        right: AppSpacing.MD,
        top: AppSpacing.SM,
        bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.MD)
      })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Column() {
      if (this.editorOpen) {
        Column({ space: AppSpacing.XS }) {
          Row({ space: AppSpacing.XS }) {
            this.modeTabs()

            if (!this.previewMode) {
              this.formatStrip()
            } else {
              Blank()
            }

            if (this.draftText.length > 0) {
              Button(t('terminal.keyDock.clearDraft'), { type: ButtonType.Capsule })
                .height(26)
                .padding({ left: 8, right: 8 })
                .fontSize($r('app.float.orca_badge_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .backgroundColor(Color.Transparent)
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                .focusable(false)
                .onClick(() => this.requestClearDraft())
            }

            Row({ space: AppSpacing.SM }) {
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                  .fontSize(AppIconSize.XS)
                  .fontColor([$r('app.color.orca_foreground')])
              }
              .width(30)
              .height(30)
              .padding(0)
              .flexShrink(0)
              .responseRegion({ x: -4, y: -7, width: 38, height: AppTouch.ICON_BUTTON })
              .backgroundColor($r('app.color.orca_composer_control'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .focusable(false)
              .accessibilityText(t('terminal.keyDock.expandEditor'))
              .onClick(() => this.openExpandedWorkbench())

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.chevron_down'))
                  .fontSize(AppIconSize.SM)
                  .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                  .fontColor([$r('app.color.orca_muted')])
              }
              .width(30)
              .height(30)
              .padding(0)
              .flexShrink(0)
              .responseRegion({ x: -4, y: -7, width: 38, height: AppTouch.ICON_BUTTON })
              .backgroundColor($r('app.color.orca_composer_control'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .focusable(false)
              .accessibilityText(t('terminal.keyDock.hideKeyboard'))
              .onClick(() => this.closeInlineEditor())
            }
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.previewMode) {
            this.markdownPreviewBody(this.isWide ? 196 : 148)
          } else {
            TextArea({
              controller: this.inlineController,
              text: this.draftText,
              placeholder: this.effectivePlaceholder()
            })
              .id(this.composerId)
              .width('100%')
              .constraintSize({ minHeight: 48, maxHeight: this.isWide ? 180 : 136 })
              .fontSize($r('app.float.orca_field_size'))
              .fontColor($r('app.color.orca_foreground'))
              .placeholderColor($r('app.color.orca_muted'))
              .backgroundColor(Color.Transparent)
              .enterKeyType(EnterKeyType.NEW_LINE)
              .enablePreviewText(true)
              .lineSpacing(LengthMetrics.vp(3))
              .barState(BarState.Auto)
              .padding({ left: AppSpacing.XS, right: AppSpacing.XS, top: 6, bottom: 6 })
              .onTextSelectionChange((start: number, end: number) => {
                this.selStart = start;
                this.selEnd = end;
                this.onSelectionChange(start, end);
              })
              .onChange((value: string) => {
                this.handleDraftEditorChange(value, false);
              })
          }

          Row({ space: AppSpacing.SM }) {
            Text(this.metricsLabel())
              .fontSize($r('app.float.orca_badge_size'))
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            Blank()
            this.sendActions(false)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .constraintSize(this.maxWidthVp > 0 ? { maxWidth: this.maxWidthVp } : {})
        .padding({ left: 10, right: 10, top: AppSpacing.SM, bottom: AppSpacing.SM })
        .borderRadius(AppRadius.CARD)
        .backgroundColor(Color.Transparent)
        .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
        .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
        .shadow(AppShadow.HAIRLINE)
        .transition(BANNER_TRANSITION)
      } else if (this.draftText.length > 0) {
        Row({ space: AppSpacing.SM }) {
          Row({ space: AppSpacing.XS }) {
            Text(t('terminal.keyDock.draftBadge'))
              .fontSize($r('app.float.orca_badge_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor(appAccent.accent)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(AppRadius.PILL)
              .backgroundColor(appAccent.tokenBg)
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)

            Text(extractDraftPreviewLine(this.draftText))
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
              .constraintSize({ minWidth: 0 })
          }
          .layoutWeight(1)
          .alignItems(VerticalAlign.Center)
          .accessibilityText(t('terminal.keyDock.draftResume'))
          .onClick(() => {
            this.onHapticTap();
            this.onOpenEditor();
          })

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.arrow_up_left_and_arrow_down_right'))
              .fontSize(AppIconSize.XS)
              .fontColor([$r('app.color.orca_foreground')])
          }
          .width(30)
          .height(30)
          .padding(0)
          .flexShrink(0)
          .responseRegion({ x: -4, y: -7, width: 38, height: AppTouch.ICON_BUTTON })
          .backgroundColor($r('app.color.orca_composer_control'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .focusable(false)
          .accessibilityText(t('terminal.keyDock.expandEditor'))
          .onClick(() => this.openExpandedWorkbench())

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.arrow_up'))
              .fontSize(AppIconSize.SM)
              .fontWeight(FontWeight.Bold)
              .fontColor([
                this.canSendDraft()
                  ? $r('app.color.orca_button_primary_fg')
                  : $r('app.color.orca_button_disabled_fg')
              ])
          }
          .width(30)
          .height(30)
          .padding(0)
          .flexShrink(0)
          .responseRegion({ x: -4, y: -7, width: 38, height: AppTouch.ICON_BUTTON })
          .backgroundColor(this.canSendDraft() ? appAccent.primaryBg : $r('app.color.orca_button_disabled_bg'))
          .enabled(this.canSendDraft())
          .opacity(1)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .focusable(false)
          .accessibilityText(t('terminal.keyDock.sendToTerminal'))
          .onClick(() => {
            this.onHapticTap();
            this.triggerSendDraft(true);
          })
        }
        .width('100%')
        .constraintSize(this.maxWidthVp > 0 ? { maxWidth: this.maxWidthVp } : {})
        .padding({ left: 10, right: AppSpacing.SM, top: AppSpacing.XS, bottom: AppSpacing.XS })
        .borderRadius(AppRadius.CARD)
        .backgroundColor(Color.Transparent)
        .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
        .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
        .shadow(AppShadow.HAIRLINE)
        .alignItems(VerticalAlign.Center)
        .transition(BANNER_TRANSITION)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .bindSheet(
      this.sheetOpen!!,
      this.expandedWorkbenchSheet(),
      appSheetOptions(this.breakpoint, SheetSize.LARGE, () => {
        this.sheetOpen = false;
      })
    )
  }
}
