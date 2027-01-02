import { common } from '@kit.AbilityKit';
import { LengthMetrics, SymbolGlyphModifier, window } from '@kit.ArkUI';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import {
  ComposerActionCapabilities,
  ComposerToolbarConfig,
  DEFAULT_COMPOSER_TOOLBAR_CONFIG
} from '../../application/composer-toolbar-config';
import { I18nParams, t } from '../../i18n/harmony-i18n';
import {
  buildTerminalLiveMirrorPayload,
  computeTerminalLiveMirrorStep,
  phoneKey,
  phoneKeyRows,
  SmartKey,
  TERMINAL_LIVE_HELD_PREEDIT_COMMIT_DELAY_MS
} from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { TerminalCustomKey } from '../../persistence/settings-store';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { TerminalShortcutEditor } from './TerminalShortcutEditor';
import { AppIcons } from '../../ui/AppIcons';
import {
  DURATION_PANEL,
  FLUID_CURVE,
  INLINE_SWAP_TRANSITION,
  PANEL_TRANSITION
} from '../../ui/AppMotion';
import { AppFilterChip } from '../../ui/AppPrimitives';
import {
  AppFeedback,
  AppIconSize,
  AppRadius,
  AppShadow,
  AppSpacing,
  AppTouch,
  AppTypography
} from '../../ui/AppTheme';
import { insertTextAtSelection } from './markdown-composer-format';
import { buildTerminalComposerSendPayload } from './terminal-composer-payload';
import { TerminalDpadCrossIcon, TerminalDpadOverlay } from './TerminalDpadOverlay';
import { TerminalLiveInputSession } from './terminal-live-input-session';
import { TerminalExtendedPanel } from './TerminalExtendedPanel';
import { encodeHarmonyHardwareKey } from './terminal-hardware-keyboard';
import { TerminalMarkdownComposer } from './TerminalMarkdownComposer';
import { TerminalSmartRail } from './TerminalSmartRail';
import {
  dockShortKeyLabel,
  formatAdaptiveHostPath,
  resolveTerminalDockLayout,
  TerminalDockLayout
} from './terminal-dock-layout';
import { AppLiveState } from '../../ui/AppStatusIndicator';
import { appAccent } from '../../ui/AppAccentTheme';

interface DpadPopupStateEvent {
  isVisible: boolean;
}

interface SemanticShortcutSpec {
  id: string;
  keyCap: string;
  labelKey: 'shortcutInterrupt' | 'shortcutClearScreen' | 'shortcutSearchHistory' | 'shortcutEndInput' | 'shortcutSuspend' | 'shortcutDeleteWord' | 'shortcutLineStart' | 'shortcutLineEnd';
}

const SEMANTIC_SHORTCUT_ROWS: SemanticShortcutSpec[][] = [
  [
    { id: 'ctrlC', keyCap: '^C', labelKey: 'shortcutInterrupt' },
    { id: 'ctrlL', keyCap: '^L', labelKey: 'shortcutClearScreen' }
  ],
  [
    { id: 'ctrlR', keyCap: '^R', labelKey: 'shortcutSearchHistory' },
    { id: 'ctrlD', keyCap: '^D', labelKey: 'shortcutEndInput' }
  ],
  [
    { id: 'ctrlZ', keyCap: '^Z', labelKey: 'shortcutSuspend' },
    { id: 'ctrlW', keyCap: '^W', labelKey: 'shortcutDeleteWord' }
  ],
  [
    { id: 'ctrlA', keyCap: '^A', labelKey: 'shortcutLineStart' },
    { id: 'ctrlE', keyCap: '^E', labelKey: 'shortcutLineEnd' }
  ]
];

const DPAD_POPUP_NO_SHADOW: ShadowOptions = { radius: -1, color: Color.Transparent };
const MODIFIER_GLOW_SHADOW: ShadowOptions = {
  radius: 8,
  color: appAccent.tokenBg,
  offsetX: 0,
  offsetY: 0
};
const NO_SHADOW: ShadowOptions = { radius: 0, color: Color.Transparent };

const CSI_FINAL_KEYS: Record<string, string> = {
  'arrowUp': 'A',
  'arrowDown': 'B',
  'arrowRight': 'C',
  'arrowLeft': 'D',
  'home': 'H',
  'end': 'F',
  'f1': 'P',
  'f2': 'Q',
  'f3': 'R',
  'f4': 'S'
};

const CSI_TILDE_KEYS: Record<string, number> = {
  'insert': 2,
  'delete': 3,
  'pageUp': 5,
  'pageDown': 6,
  'f5': 15,
  'f6': 17,
  'f7': 18,
  'f8': 19,
  'f9': 20,
  'f10': 21,
  'f11': 23,
  'f12': 24
};

const SHIFTED_PRINTABLE: Record<string, string> = {
  '`': '~',
  '1': '!',
  '2': '@',
  '3': '#',
  '4': '$',
  '5': '%',
  '6': '^',
  '7': '&',
  '8': '*',
  '9': '(',
  '0': ')',
  '-': '_',
  '=': '+',
  '[': '{',
  ']': '}',
  '\\': '|',
  ';': ':',
  '\'': '"',
  ',': '<',
  '.': '>',
  '/': '?'
};

@ComponentV2
export struct TerminalKeyDock {
  @Param hostId: string = '';
  @Param terminalHandle: string = '';
  @Param agentId: string = '';
  @Param smartKeys: SmartKey[] = [];
  @Param showSmartRail: boolean = true;
  @Param markdownComposerEnabled: boolean = false;
  @Param bracketedPasteMode: boolean = false;
  @Param draftText: string = '';
  @Param hiddenKeys: string[] = [];
  @Param wideDockExpanded: boolean = true;
  @Param wideDockKeys: string[] = [];
  @Param customKeys: TerminalCustomKey[] = [];
  @Param breakpoint: BreakpointType = 'sm';
  @Param sending: boolean = false;
  @Param attaching: boolean = false;
  @Param selecting: boolean = false;
  @Param isDark: boolean = true;
  @Param maxDrawerHeight: number = 280;
  @Param availableHeightVp: number = 640;
  @Param liveState: AppLiveState = 'idle';
  @Param statusLabel: string = '';
  @Param branchName: string = '';
  @Param pathBadgeLabel: string = '';
  @Param rttMs: number | null = null;
  @Param rttColor: ResourceColor = $r('app.color.orca_muted');
  @Param composerId: string = 'orca-terminal-live-input';
  @Param keyboardTrigger: number = 0;
  @Param isDictating: boolean = false;
  @Param isDictationTranscribing: boolean = false;
  @Param supportsDictation: boolean = false;
  @Param dictationEngine: 'local' | 'desktop' = 'local';
  @Param externalPanelOpen: boolean = false;
  @Param toolbarConfig: ComposerToolbarConfig = DEFAULT_COMPOSER_TOOLBAR_CONFIG;
  @Param composerCapabilities: ComposerActionCapabilities = {
    canAdd: true,
    canTerminalLink: false,
    canModel: false,
    canEffort: false,
    canVoice: false
  };
  @Param linkedTerminalCount: number = 0;
  @Param modelLabel: string = '';
  @Param effortLabel: string = '';
  @Param fontSize: number = 13;
  @Param fontFamily: string = AppTypography.MONO_FAMILY;
  @Param headerTitle: string = '';
  @Param headerSubtitle: string = '';
  @Param headerHostName: string = '';
  @Param headerPath: string = '';
  @Param showHeaderBack: boolean = false;
  @Param canHeaderInterrupt: boolean = false;
  @Param canHeaderKill: boolean = false;
  @Param showOverviewHandle: boolean = false;
  @Param agentActionBarVisible: boolean = false;

  @Event onSendText: (text: string, enter: boolean) => void = () => {};
  @Event onSendSequence: (bytes: string) => void = () => {};
  @Event onDraftChange: (text: string) => void = () => {};
  @Event onDraftSelectionChange: (start: number, end: number) => void = () => {};
  @Param sendMarkdownDraft: (rawDraft: string, payload: string, enter: boolean) => Promise<boolean> = async () => false;
  @Event onToggleMarkdownComposer: (enabled: boolean) => void = () => {};
  @Event onToggleDictation: () => void = () => {};
  @Event onToggleDictationEngine: () => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};
  @Event onPressSmartKey: (key: SmartKey) => void = () => {};
  @Event onAddCustomKey: (label: string, sequence: string, enter: boolean) => void = () => {};
  @Event onRemoveCustomKey: (id: string) => void = () => {};
  @Event onSelectAll: () => void = () => {};
  @Event onCancelSelect: () => void = () => {};
  @Event onScrollToBottom: () => void = () => {};
  @Event onOpenSnapshot: () => void = () => {};
  @Event onOpenOverview: () => void = () => {};
  @Event onShortcutKey: (event: KeyEvent) => boolean = () => false;
  @Event onMoreToggle: (open: boolean) => void = () => {};
  @Event onKeyboardVisibleChange: (visible: boolean) => void = () => {};
  @Event onAttachImage: () => void = () => {};
  @Event onCapturePhoto: () => void = () => {};
  @Event onAttachFile: () => void = () => {};
  @Event onOpenTerminalLink: () => void = () => {};
  @Event onOpenModelPicker: () => void = () => {};
  @Event onOpenEffortPicker: () => void = () => {};
  @Event onFontSizeChange: (sizePx: number) => void = () => {};
  @Event onFontFamilyChange: (family: string) => void = () => {};
  @Param canAcceptText: () => boolean = () => true;
  @Event onHapticTap: () => void = () => {};
  @Event onError: (message: string) => void = () => {};
  @Event onReturnFocusToTerminal: () => void = () => {};
  @Event onHeaderBack: () => void = () => {};
  @Event onHeaderInterrupt: () => void = () => {};
  @Event onHeaderKill: () => void = () => {};

  @Local private drawerTab: number = 0;
  @Local private profileOverride: string = '';
  private readonly drawerScroll: Scroller = new Scroller();
  @Local private moreOpen: boolean = false;
  @Local private dpadOpen: boolean = false;
  @Local private dpadLocked: boolean = true;
  @Local private ctrlActive: boolean = false;
  @Local private shiftActive: boolean = false;
  @Local private altActive: boolean = false;
  @Local private keyboardOpen: boolean = false;
  @Local private liveInputText: string = '';
  @Local private markdownFocusTrigger: number = 0;
  @Local private draftSending: boolean = false;
  @Local private draftSentSeq: number = 0;
  @Local private keyboardBounceTrigger: number = 0;
  @Local private customFormOpen: boolean = false;
  @Local private extendedInitialTab: number = 0;
  @Local private keyboardHeightVp: number = 0;
  @Local private lastObservedImeHeightVp: number = 0;
  @Local private dockWidthVp: number = 0;

  private readonly inputController: TextAreaController = new TextAreaController();
  private readonly liveSession: TerminalLiveInputSession = new TerminalLiveInputSession(
    computeTerminalLiveMirrorStep,
    buildTerminalLiveMirrorPayload
  );
  private draftSelStart: number = -1;
  private draftSelEnd: number = -1;
  private focusRequestTimer: number = -1;
  private focusGuardTimer: number = -1;
  private liveSettleTimer: number = -1;
  private focusingKeyboard: boolean = false;
  private liveComposing: boolean = false;
  private readonly interceptedPreImeKeys: Set<number> = new Set<number>();
  private dpadClosedByAutoCancelAt: number = 0;
  private trackedWindow: window.Window | null = null;
  private readonly onKeyboardHeightChange = (heightPx: number): void => {
    if (heightPx <= 0) {
      this.keyboardHeightVp = 0;
      return;
    }
    try {
      const vp = this.getUIContext().px2vp(heightPx);
      this.keyboardHeightVp = vp;
      if (vp >= 180) {
        this.lastObservedImeHeightVp = Math.round(vp);
      }
    } catch {
      this.keyboardHeightVp = heightPx;
      if (heightPx >= 180) {
        this.lastObservedImeHeightVp = Math.round(heightPx);
      }
    }
  };

  aboutToAppear(): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      void window.getLastWindow(ctx).then((win: window.Window) => {
        this.trackedWindow = win;
        win.on('keyboardHeightChange', this.onKeyboardHeightChange);
      }).catch(() => {});
    } catch {
      // Ignore if host context is unavailable
    }
  }

  aboutToDisappear(): void {
    clearTimeout(this.focusRequestTimer);
    clearTimeout(this.focusGuardTimer);
    clearTimeout(this.liveSettleTimer);
    this.interceptedPreImeKeys.clear();
    this.liveSession.resetSession();
    if (this.trackedWindow) {
      try {
        this.trackedWindow.off('keyboardHeightChange', this.onKeyboardHeightChange);
      } catch {
        // Ignore if window is already destroyed
      }
      this.trackedWindow = null;
    }
  }

  private effectiveDockWidth(): number {
    return this.dockWidthVp > 0 ? this.dockWidthVp : getWindowMetrics().windowWidthVp;
  }

  private dockLayout(): TerminalDockLayout {
    return resolveTerminalDockLayout(
      this.effectiveDockWidth(),
      this.wideDockExpanded,
      this.wideDockKeys,
      this.hiddenKeys,
      this.keyboardOpen
    );
  }

  private maxKeyStripWidth(): number {
    const available = this.effectiveDockWidth();
    if (available <= 0) {
      return 200;
    }
    return Math.max(100, Math.floor(available) - 160);
  }

  private shownKeys(ids: string[]): string[] {
    return ids.filter((id: string) => !this.hiddenKeys.includes(id));
  }

  private shortKeyLabel(id: string): string {
    const short = dockShortKeyLabel(id);
    if (short !== undefined) {
      return short;
    }
    return phoneKey(id).label;
  }

  private chunkRows(ids: string[], columns: number): string[][] {
    const visible = this.shownKeys(ids);
    const rows: string[][] = [];
    for (let i = 0; i < visible.length; i += columns) {
      rows.push(visible.slice(i, i + columns));
    }
    return rows;
  }

  @Monitor('hostId', 'terminalHandle')
  private resetTerminalInput(): void {
    this.profileOverride = '';
    this.drawerTab = 0;
    this.customFormOpen = false;
    this.extendedInitialTab = 0;
    this.draftSelStart = -1;
    this.draftSelEnd = -1;
    this.resetLiveInputSession(false);
    this.clearModifiers();
    this.dpadOpen = false;
    if (this.keyboardOpen) {
      this.closeKeyboard();
    }
  }

  @Monitor('externalPanelOpen')
  private onExternalPanelOpenChanged(): void {
    if (this.externalPanelOpen) {
      if (this.dpadOpen) {
        this.dpadOpen = false;
      }
      if (!this.markdownComposerEnabled && this.keyboardOpen) {
        this.closeKeyboard();
      }
    }
  }

  @Monitor('selecting')
  private onSelectingChanged(): void {
    if (this.selecting && !this.markdownComposerEnabled && this.keyboardOpen) {
      this.closeKeyboard();
    }
  }

  @Monitor('markdownComposerEnabled')
  private onMarkdownComposerModeChanged(): void {
    if (this.markdownComposerEnabled) {
      this.resetLiveInputSession(true);
      if (this.keyboardOpen) {
        this.markdownFocusTrigger++;
      }
    } else {
      this.resetLiveInputSession(false);
      if (this.keyboardOpen) {
        this.requestLiveInputFocus();
      }
    }
  }

  @Monitor('keyboardTrigger')
  private onKeyboardTriggerChanged(): void {
    if (this.keyboardTrigger > 0) {
      this.openKeyboard();
    }
  }

  private requestLiveInputFocus(): void {
    this.focusingKeyboard = true;
    clearTimeout(this.focusGuardTimer);
    clearTimeout(this.focusRequestTimer);
    this.focusRequestTimer = setTimeout(() => {
      if (!this.keyboardOpen || this.markdownComposerEnabled) {
        return;
      }
      try {
        this.getUIContext().getFocusController().requestFocus(this.composerId);
      } catch {
        // Ignore if focus controller is temporarily unavailable
      }
    }, 40);
    this.focusGuardTimer = setTimeout(() => {
      this.focusingKeyboard = false;
    }, 350);
  }

  private openKeyboard(targetMarkdown?: boolean): void {
    if (this.moreOpen) {
      this.getUIContext().animateTo({ duration: DURATION_PANEL, curve: FLUID_CURVE }, () => {
        this.moreOpen = false;
      });
      this.onMoreToggle(false);
    }
    const wasOpen = this.keyboardOpen;
    this.keyboardOpen = true;
    this.onKeyboardVisibleChange(true);
    const wantMarkdown = targetMarkdown !== undefined ? targetMarkdown : this.markdownComposerEnabled;
    if (wantMarkdown && this.markdownComposerEnabled) {
      if (!wasOpen) {
        this.markdownFocusTrigger++;
      }
    } else if (!wantMarkdown && !this.markdownComposerEnabled) {
      this.requestLiveInputFocus();
    }
  }

  private closeKeyboard(): void {
    clearTimeout(this.focusGuardTimer);
    this.focusingKeyboard = false;
    clearTimeout(this.focusRequestTimer);
    if (!this.markdownComposerEnabled) {
      this.resetLiveInputSession(true);
    }
    this.keyboardOpen = false;
    this.onKeyboardVisibleChange(this.moreOpen);
    try {
      this.inputController.stopEditing();
      this.getUIContext().getFocusController().clearFocus();
    } catch {
      // Ignore if focus controller is temporarily unavailable
    }
    if (!this.markdownComposerEnabled && !this.moreOpen) {
      this.onReturnFocusToTerminal();
    }
  }

  private toggleKeyboard(): void {
    this.keyboardBounceTrigger++;
    this.onHapticTap();
    if (this.keyboardOpen) {
      this.closeKeyboard();
      return;
    }
    this.openKeyboard(this.markdownComposerEnabled);
  }

  private modifierParam(): number {
    return 1 + (this.shiftActive ? 1 : 0) + (this.altActive ? 2 : 0) + (this.ctrlActive ? 4 : 0);
  }

  private isModifierActive(id: string): boolean {
    return (
      (id === 'ctrl' && this.ctrlActive) ||
      (id === 'shift' && this.shiftActive) ||
      (id === 'alt' && this.altActive)
    );
  }

  private clearModifiers(): void {
    this.ctrlActive = false;
    this.shiftActive = false;
    this.altActive = false;
  }

  private applyShiftToChar(ch: string): string {
    if (ch >= 'a' && ch <= 'z') {
      return ch.toUpperCase();
    }
    const mapped = SHIFTED_PRINTABLE[ch];
    return mapped !== undefined ? mapped : ch;
  }

  private activeModifierPrefix(): string {
    const parts: string[] = [];
    if (this.ctrlActive) {
      parts.push('Ctrl');
    }
    if (this.shiftActive) {
      parts.push('Shift');
    }
    if (this.altActive) {
      parts.push('Alt');
    }
    return parts.join('+');
  }

  private deleteShortcutA11y(label: string): string {
    const params: I18nParams = {};
    params['label'] = label;
    return t('terminal.keyDock.deleteShortcut', params);
  }

  private clearLiveInputPreview(): void {
    try {
      this.inputController.clearPreviewText();
    } catch {
      // Ignore when live TextArea is unmounted or not editing
    }
  }

  private resetLiveInputSession(flushHeld: boolean): void {
    clearTimeout(this.liveSettleTimer);
    this.liveSettleTimer = -1;
    this.liveComposing = false;
    this.interceptedPreImeKeys.clear();
    const ended = this.liveSession.endSession(flushHeld);
    if (flushHeld && ended.flushPayload.length > 0 && this.canAcceptText()) {
      this.onSendSequence(ended.flushPayload);
    }
    this.clearLiveInputPreview();
    if (this.liveInputText.length > 0) {
      this.liveInputText = '';
    }
  }

  private flushLiveHeldPreedit(): void {
    this.liveSettleTimer = -1;
    if (this.markdownComposerEnabled) {
      return;
    }
    const update = this.liveSession.commitHeld();
    if (update.payload.length > 0) {
      if (!this.canAcceptText()) {
        this.resetLiveInputSession(false);
        this.onError(t('terminal.keyDock.desktopDisconnected'));
        return;
      }
      this.onSendSequence(update.payload);
      if (update.heldText.length === 0 && this.liveInputText.length > 0) {
        this.liveSession.clearCommitted();
        this.liveInputText = '';
      }
    }
  }

  private toggleMarkdownComposerMode(): void {
    this.onHapticTap();
    if (this.markdownComposerEnabled) {
      const shouldKeepLiveInputOpen = !this.moreOpen;
      this.focusingKeyboard = shouldKeepLiveInputOpen;
      clearTimeout(this.focusGuardTimer);
      if (shouldKeepLiveInputOpen) {
        this.focusGuardTimer = setTimeout(() => {
          this.focusingKeyboard = false;
        }, 400);
      }
      this.resetLiveInputSession(true);
      this.getUIContext().animateTo({ duration: DURATION_PANEL, curve: FLUID_CURVE }, () => {
        this.onToggleMarkdownComposer(false);
      });
      if (shouldKeepLiveInputOpen) {
        this.keyboardOpen = true;
        this.onKeyboardVisibleChange(true);
        this.requestLiveInputFocus();
      }
      return;
    }
    this.focusingKeyboard = true;
    clearTimeout(this.focusGuardTimer);
    this.focusGuardTimer = setTimeout(() => {
      this.focusingKeyboard = false;
    }, 400);
    this.resetLiveInputSession(true);
    this.getUIContext().animateTo({ duration: DURATION_PANEL, curve: FLUID_CURVE }, () => {
      this.onToggleMarkdownComposer(true);
    });
    if (!this.moreOpen) {
      this.openKeyboard(true);
    }
  }

  private async handleSendMarkdownDraft(enter: boolean): Promise<void> {
    if (this.draftSending || this.sending) {
      return;
    }
    const rawDraft = this.draftText;
    if (rawDraft.length === 0) {
      return;
    }
    if (!this.canAcceptText()) {
      this.onError(t('terminal.keyDock.desktopDisconnected'));
      return;
    }
    const built = buildTerminalComposerSendPayload(rawDraft, this.bracketedPasteMode, false);
    if (!built.ok) {
      if (built.reason === 'too-large') {
        this.onError(t('terminal.keyDock.inputTooLarge'));
      }
      return;
    }
    this.draftSending = true;
    try {
      const accepted = await this.sendMarkdownDraft(rawDraft, built.payload, enter);
      if (accepted) {
        this.draftSentSeq++;
        this.draftSelStart = 0;
        this.draftSelEnd = 0;
        this.closeKeyboard();
      }
    } finally {
      this.draftSending = false;
    }
  }

  private pasteFromClipboard(): void {
    this.onHapticTap();
    pasteboard.getSystemPasteboard().getData().then((data: pasteboard.PasteData) => {
      const text = data.getPrimaryText() ?? '';
      if (text.length === 0) {
        this.onError(t('home.pairing.clipboardEmpty'));
        return;
      }
      if (this.markdownComposerEnabled) {
        const edited = insertTextAtSelection(this.draftText, this.draftSelStart, this.draftSelEnd, text);
        this.draftSelStart = edited.selectionStart;
        this.draftSelEnd = edited.selectionEnd;
        this.onDraftChange(edited.text);
        this.onDraftSelectionChange(edited.selectionStart, edited.selectionEnd);
        this.openKeyboard();
        return;
      }
      if (!this.canAcceptText()) {
        this.onError(t('terminal.keyDock.desktopDisconnected'));
        return;
      }
      this.resetLiveInputSession(true);
      const built = buildTerminalComposerSendPayload(text, this.bracketedPasteMode, true);
      if (!built.ok) {
        if (built.reason === 'too-large') {
          this.onError(t('terminal.keyDock.inputTooLarge'));
        }
        return;
      }
      this.onSendText(built.payload, false);
    }).catch((err: BusinessError) => {
      const code = err?.code ?? 0;
      const message = err?.message ?? String(err);
      const denied = code === 201 || code === 12900003 || message.toLowerCase().includes('permission');
      this.onError(
        denied ? t('terminal.keyDock.clipboardDeniedManual') : (message || t('home.pairing.clipboardReadFailed'))
      );
    });
  }

  private resolveDockKeyBytes(id: string): string {
    if (!this.shiftActive || id === 'enter') {
      return phoneKey(id, this.ctrlActive, this.altActive, this.shiftActive).bytes;
    }
    if (id === 'tab') {
      if (!this.ctrlActive && !this.altActive) {
        return '\x1b[Z';
      }
      return this.altActive ? '\x1b\t' : '\t';
    }
    if (id === 'escape') {
      return this.altActive ? '\x1b\x1b' : '\x1b';
    }
    const csiFinal = CSI_FINAL_KEYS[id];
    if (csiFinal !== undefined) {
      return '\x1b[1;' + String(this.modifierParam()) + csiFinal;
    }
    const csiTilde = CSI_TILDE_KEYS[id];
    if (csiTilde !== undefined) {
      return '\x1b[' + String(csiTilde) + ';' + String(this.modifierParam()) + '~';
    }
    return phoneKey(id, this.ctrlActive, this.altActive).bytes;
  }

  private pressDockKey(id: string): void {
    this.onHapticTap();
    if (id === 'ctrl') {
      this.ctrlActive = !this.ctrlActive;
      return;
    }
    if (id === 'shift') {
      this.shiftActive = !this.shiftActive;
      return;
    }
    if (id === 'alt') {
      this.altActive = !this.altActive;
      return;
    }
    const bytes = this.resolveDockKeyBytes(id);
    if (bytes) {
      if (!this.markdownComposerEnabled) {
        this.resetLiveInputSession(true);
      }
      this.clearModifiers();
      this.onSendSequence(bytes);
    }
  }

  private sendCustomKey(key: TerminalCustomKey): void {
    this.onHapticTap();
    if (!this.markdownComposerEnabled) {
      this.resetLiveInputSession(true);
    }
    const payload = key.enter ? key.sequence + '\r' : key.sequence;
    if (payload.length > 0) {
      this.onSendSequence(payload);
    }
  }

  private readKeyModifier(event: KeyEvent, name: string): boolean {
    try {
      if (event.getModifierKeyState) {
        return event.getModifierKeyState([name]);
      }
    } catch {
      // Ignore if modifier query is unsupported on this event source
    }
    return false;
  }

  private handleLiveKeyPreIme(event: KeyEvent): boolean {
    if (event.type === KeyType.Up) {
      if (this.interceptedPreImeKeys.delete(event.keyCode)) {
        event.stopPropagation();
        return true;
      }
      return false;
    }
    if (event.type !== KeyType.Down) {
      return false;
    }
    if (this.onShortcutKey(event)) {
      this.interceptedPreImeKeys.add(event.keyCode);
      event.stopPropagation();
      return true;
    }
    const ctrl = this.ctrlActive || this.readKeyModifier(event, 'Ctrl');
    const alt = this.altActive || this.readKeyModifier(event, 'Alt');
    const shift = this.shiftActive || this.readKeyModifier(event, 'Shift');
    const encoded = encodeHarmonyHardwareKey({
      keyCode: event.keyCode,
      unicode: event.unicode,
      ctrl,
      alt,
      shift
    });
    if (encoded.bytes.length === 0) {
      return false;
    }
    const hasComposingOrText =
      this.liveComposing || this.liveInputText.length > 0 || this.liveSession.hasActiveText();
    if (encoded.interceptPreIme && !hasComposingOrText) {
      this.interceptedPreImeKeys.add(event.keyCode);
      if (encoded.consumeDockModifiers) {
        this.clearModifiers();
      }
      if (!this.canAcceptText()) {
        this.onError(t('terminal.keyDock.desktopDisconnected'));
        event.stopPropagation();
        return true;
      }
      this.onSendSequence(encoded.bytes);
      event.stopPropagation();
      return true;
    }
    return false;
  }

  private handleLiveInputChange(value: string, previewText?: PreviewText): void {
    const composing = previewText !== undefined && previewText.value.length > 0;
    this.liveComposing = composing;
    if (
      !composing &&
      (this.ctrlActive || this.shiftActive || this.altActive) &&
      value.startsWith(this.liveInputText) &&
      value.length === this.liveInputText.length + 1
    ) {
      const ch = value.slice(-1);
      const effectiveChar = this.shiftActive ? this.applyShiftToChar(ch) : ch;
      if (this.ctrlActive || this.altActive) {
        const combo = phoneKey(effectiveChar, this.ctrlActive, this.altActive);
        if (combo.bytes) {
          this.resetLiveInputSession(true);
          this.clearModifiers();
          this.onHapticTap();
          this.onSendSequence(combo.bytes);
          return;
        }
      } else if (this.shiftActive) {
        this.resetLiveInputSession(true);
        this.clearModifiers();
        this.onHapticTap();
        this.onSendSequence(effectiveChar);
        return;
      }
    }

    const update = this.liveSession.handleTextChange(value, composing);
    if (update.ignoredAsLateEcho) {
      this.liveInputText = '';
      return;
    }
    this.liveInputText = value;
    clearTimeout(this.liveSettleTimer);
    this.liveSettleTimer = -1;

    if (update.payload.length > 0) {
      if (!this.canAcceptText()) {
        this.resetLiveInputSession(false);
        this.onError(t('terminal.keyDock.desktopDisconnected'));
        return;
      }
      this.onSendSequence(update.payload);
    }

    if (!composing && update.heldText.length === 0 && value.length > 0) {
      this.liveSession.clearCommitted();
      this.liveInputText = '';
    } else if (update.needsSettleTimer) {
      this.liveSettleTimer = setTimeout(() => {
        this.flushLiveHeldPreedit();
      }, TERMINAL_LIVE_HELD_PREEDIT_COMMIT_DELAY_MS);
    }
  }

  private submitLiveInput(): void {
    this.onHapticTap();
    if (!this.canAcceptText()) {
      this.resetLiveInputSession(false);
      this.onError(t('terminal.keyDock.desktopDisconnected'));
      return;
    }
    this.resetLiveInputSession(true);
    this.onSendSequence('\r');
  }

  private toggleMore(): void {
    this.onHapticTap();
    if (!this.moreOpen && this.keyboardOpen) {
      this.closeKeyboard();
    }
    const nextOpen = !this.moreOpen;
    this.getUIContext().animateTo({ duration: DURATION_PANEL, curve: FLUID_CURVE }, () => {
      if (nextOpen) {
        this.dpadOpen = false;
        this.drawerTab = 0;
        this.customFormOpen = false;
      } else {
        this.extendedInitialTab = 0;
      }
      this.moreOpen = nextOpen;
    });
    this.onMoreToggle(nextOpen);
    this.onKeyboardVisibleChange(this.keyboardOpen || nextOpen);
    if (!nextOpen && !this.markdownComposerEnabled && !this.keyboardOpen) {
      this.onReturnFocusToTerminal();
    }
  }

  private toggleDpad(): void {
    this.onHapticTap();
    if (!this.dpadOpen && Date.now() - this.dpadClosedByAutoCancelAt < 250) {
      return;
    }
    const nextOpen = !this.dpadOpen;
    if (nextOpen && this.moreOpen) {
      this.moreOpen = false;
      this.onMoreToggle(false);
    }
    this.dpadOpen = nextOpen;
  }

  private semanticShortcutLabel(spec: SemanticShortcutSpec): string {
    return t(`terminal.keyDock.${spec.labelKey}`);
  }

  @Builder
  private semanticShortcutsGrid() {
    Column({ space: AppSpacing.XSM }) {
      Text(t('terminal.keyDock.shortcuts'))
        .fontSize($r('app.float.orca_code_size'))
        .fontColor($r('app.color.orca_muted'))
        .margin({ top: AppSpacing.XS })

      ForEach(SEMANTIC_SHORTCUT_ROWS, (row: SemanticShortcutSpec[], rowIdx: number) => {
        Row({ space: AppSpacing.XSM }) {
          ForEach(row, (spec: SemanticShortcutSpec) => {
            Button({ type: ButtonType.Normal }) {
              Row({ space: AppSpacing.XS }) {
                Text(this.semanticShortcutLabel(spec))
                  .fontSize($r('app.float.orca_code_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_foreground'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text(spec.keyCap)
                  .fontFamily(AppTypography.MONO_FAMILY)
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_muted'))
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(AppRadius.MARK)
                  .backgroundColor($r('app.color.orca_panel'))
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
            .height(AppTouch.MIN_TARGET)
            .layoutWeight(1)
            .borderRadius(AppRadius.CONTROL)
            .padding({ left: AppSpacing.SM, right: AppSpacing.SM })
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_border') })
            .stateEffect(false)
            .stateStyles({
              normal: { .opacity(1) },
              pressed: { .opacity(AppFeedback.PRESSED_OPACITY) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .hoverEffect(HoverEffect.Highlight)
            .focusable(false)
            .onClick(() => this.pressDockKey(spec.id))
          }, (spec: SemanticShortcutSpec) => spec.id)
        }
        .width('100%')
      }, (_row: SemanticShortcutSpec[], rowIdx: number) => `sc-row-${rowIdx}`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private drawerQuickAttachRow() {
    Row({ space: AppSpacing.XSM }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: AppSpacing.XS }) {
          SymbolGlyph($r('sys.symbol.picture'))
            .fontSize(AppIconSize.SM)
            .fontColor([$r('app.color.orca_foreground')])
          Text(t('terminal.keyDock.attachImage'))
            .fontSize($r('app.float.orca_code_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
        }
        .alignItems(VerticalAlign.Center)
        .justifyContent(FlexAlign.Center)
      }
      .height(AppTouch.MIN_TARGET)
      .layoutWeight(1)
      .borderRadius(AppRadius.CONTROL)
      .enabled(!this.sending && !this.attaching)
      .opacity(this.sending || this.attaching ? 0.45 : 1)
      .backgroundColor($r('app.color.orca_composer_control'))
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .focusable(false)
      .onClick(() => this.triggerDrawerAttach('photos'))

      Button({ type: ButtonType.Normal }) {
        Row({ space: AppSpacing.XS }) {
          SymbolGlyph($r('sys.symbol.doc_text'))
            .fontSize(AppIconSize.SM)
            .fontColor([$r('app.color.orca_foreground')])
          Text(t('terminal.keyDock.attachFile'))
            .fontSize($r('app.float.orca_code_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
        }
        .alignItems(VerticalAlign.Center)
        .justifyContent(FlexAlign.Center)
      }
      .height(AppTouch.MIN_TARGET)
      .layoutWeight(1)
      .borderRadius(AppRadius.CONTROL)
      .enabled(!this.sending && !this.attaching)
      .opacity(this.sending || this.attaching ? 0.45 : 1)
      .backgroundColor($r('app.color.orca_composer_control'))
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .focusable(false)
      .onClick(() => this.triggerDrawerAttach('files'))
    }
    .width('100%')
    .padding({ top: AppSpacing.XS })
  }

  @Builder
  private dpadPopupBuilder() {
    TerminalDpadOverlay({
      breakpoint: this.breakpoint,
      modifierParam: this.modifierParam(),
      open: this.dpadOpen,
      locked: this.dpadLocked,
      onToggleLock: () => {
        this.dpadLocked = !this.dpadLocked;
      },
      onSendSequence: (bytes: string) => this.onSendSequence(bytes),
      onHapticTap: () => this.onHapticTap()
    })
  }

  @Builder
  private keyGroup(title: string, ids: string[], columns: number) {
    Column({ space: AppSpacing.XSM }) {
      Text(title)
        .fontSize($r('app.float.orca_code_size'))
        .fontColor($r('app.color.orca_muted'))
        .margin({ top: AppSpacing.XS })
      ForEach(this.chunkRows(ids, columns), (row: string[], _rowIndex: number) => {
        Row({ space: AppSpacing.XSM }) {
          ForEach(row, (id: string) => {
            Button(phoneKey(id).label, { type: ButtonType.Normal })
              .height(AppTouch.MIN_TARGET)
              .layoutWeight(1)
              .borderRadius(AppRadius.CONTROL)
              .padding(0)
              .fontFamily(AppTypography.MONO_FAMILY)
              .fontSize($r('app.float.orca_code_size'))
              .fontWeight(this.isModifierActive(id) ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(
                this.isModifierActive(id)
                  ? $r('app.color.orca_button_primary_fg')
                  : $r('app.color.orca_foreground')
              )
              .backgroundColor(
                this.isModifierActive(id)
                  ? appAccent.accent
                  : $r('app.color.orca_composer_control')
              )
              .border({
                width: this.isModifierActive(id) ? 1 : 0.5,
                color: this.isModifierActive(id) ? appAccent.accent : $r('app.color.orca_border')
              })
              .shadow(this.isModifierActive(id) ? MODIFIER_GLOW_SHADOW : NO_SHADOW)
              .stateEffect(false)
              .stateStyles({
                normal: { .opacity(1) },
                pressed: { .opacity(AppFeedback.PRESSED_OPACITY) }
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .hoverEffect(HoverEffect.Scale)
              .maxFontScale(1.25)
              .focusable(false)
              .onClick(() => this.pressDockKey(id))
          }, (id: string) => id)
        }
        .width('100%')
      }, (_row: string[], idx: number) => title + '-' + String(idx))
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private customPanel() {
    Column({ space: AppSpacing.SM }) {
      Row({ space: AppSpacing.SM }) {
        Text(t('terminal.keyDock.customShortcuts'))
          .fontSize($r('app.float.orca_code_size'))
          .fontColor($r('app.color.orca_muted'))
          .layoutWeight(1)
        AppFilterChip({
          label: t('terminal.keyDock.addShortcut'),
          leadingSymbol: $r('sys.symbol.plus'),
          selected: true,
          onTap: () => { this.customFormOpen = true; }
        })
      }
      .width('100%')

      if (this.customKeys.length > 0) {
        Flex({
          wrap: FlexWrap.Wrap,
          space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) }
        }) {
          ForEach(this.customKeys, (key: TerminalCustomKey) => {
            Row({ space: AppSpacing.XS }) {
              Button({ type: ButtonType.Normal }) {
                Row({ space: AppSpacing.XS }) {
                  Text(key.label)
                    .fontSize($r('app.float.orca_code_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .flexShrink(1)
                    .constraintSize({ minWidth: 0, maxWidth: 200 })
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .maxFontScale(1.25)
                  if (key.enter) {
                    Text('↵')
                      .fontSize($r('app.float.orca_badge_size'))
                      .fontFamily(AppTypography.MONO_FAMILY)
                      .fontColor($r('app.color.orca_muted'))
                      .maxFontScale(1.25)
                  }
                }
              }
              .height(AppTouch.MIN_TARGET)
              .padding({ left: AppSpacing.MD, right: AppSpacing.XSM })
              .backgroundColor(Color.Transparent)
              .hoverEffect(HoverEffect.Scale)
              .focusable(false)
              .onClick(() => this.sendCustomKey(key))

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(AppIconSize.XS)
                  .fontColor([$r('app.color.orca_muted')])
              }
              .width(30)
              .height(30)
              .padding(0)
              .margin({ right: AppSpacing.XS })
              .responseRegion({ x: -7, y: -7, width: AppTouch.MIN_TARGET, height: AppTouch.MIN_TARGET })
              .backgroundColor(Color.Transparent)
              .hoverEffect(HoverEffect.Scale)
              .focusable(false)
              .accessibilityText(this.deleteShortcutA11y(key.label))
              .onClick(() => {
                this.onHapticTap();
                this.onRemoveCustomKey(key.id);
              })
            }
            .height(AppTouch.MIN_TARGET)
            .borderRadius(AppRadius.CARD)
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_border') })
          }, (key: TerminalCustomKey) => key.id)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding({ top: AppSpacing.XS })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private attachMenu() {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.ellipsis_bubble')),
        content: t('terminal.keyDock.tabPhrases')
      })
        .onClick(() => {
          this.onHapticTap();
          this.extendedInitialTab = 1;
          if (!this.moreOpen) {
            this.toggleMore();
          }
        })
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.doc_text')),
        content: t('terminal.snapshot.title')
      })
        .onClick(() => {
          this.onHapticTap();
          if (this.moreOpen) {
            this.moreOpen = false;
            this.onMoreToggle(false);
          }
          this.onOpenSnapshot();
        })
      if (this.showOverviewHandle) {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier(AppIcons.TABS),
          content: t('terminal.keyDock.overviewHandleA11y')
        })
          .onClick(() => {
            this.onHapticTap();
            this.onOpenOverview();
          })
      }
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.picture')),
        content: t('terminal.keyDock.attachImage')
      })
        .onClick(() => {
          this.onHapticTap();
          this.onAttachImage();
        })
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.camera')),
        content: t('terminal.keyDock.capturePhoto')
      })
        .onClick(() => {
          this.onHapticTap();
          this.onCapturePhoto();
        })
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.doc_text')),
        content: t('terminal.keyDock.attachFile')
      })
        .onClick(() => {
          this.onHapticTap();
          this.onAttachFile();
        })
    }
  }

  private triggerDrawerAttach(source: 'photos' | 'files'): void {
    this.onHapticTap();
    if (this.moreOpen) {
      this.getUIContext().animateTo({ duration: DURATION_PANEL, curve: FLUID_CURVE }, () => {
        this.moreOpen = false;
      });
      this.onMoreToggle(false);
    }
    if (source === 'photos') {
      this.onAttachImage();
    } else {
      this.onAttachFile();
    }
  }

  @Builder
  private terminalActions() {
    Flex({
      wrap: FlexWrap.Wrap,
      space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) }
    }) {
      Button({ type: ButtonType.Capsule }) {
        Row({ space: AppSpacing.XS }) {
          SymbolGlyph($r('sys.symbol.picture'))
            .fontSize(AppIconSize.SM)
            .fontColor([$r('app.color.orca_foreground')])
          Text(t('terminal.keyDock.attachImage'))
            .fontSize($r('app.float.orca_code_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxFontScale(1.25)
        }
        .alignItems(VerticalAlign.Center)
      }
      .height(AppTouch.MIN_TARGET)
      .padding({ left: 14, right: 14 })
      .enabled(!this.sending && !this.attaching)
      .opacity(this.sending || this.attaching ? 0.45 : 1)
      .backgroundColor($r('app.color.orca_composer_control'))
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
      .hoverEffect(HoverEffect.Scale)
      .focusable(false)
      .onClick(() => this.triggerDrawerAttach('photos'))

      Button({ type: ButtonType.Capsule }) {
        Row({ space: AppSpacing.XS }) {
          SymbolGlyph($r('sys.symbol.doc_text'))
            .fontSize(AppIconSize.SM)
            .fontColor([$r('app.color.orca_foreground')])
          Text(t('terminal.keyDock.attachFile'))
            .fontSize($r('app.float.orca_code_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxFontScale(1.25)
        }
        .alignItems(VerticalAlign.Center)
      }
      .height(AppTouch.MIN_TARGET)
      .padding({ left: 14, right: 14 })
      .enabled(!this.sending && !this.attaching)
      .opacity(this.sending || this.attaching ? 0.45 : 1)
      .backgroundColor($r('app.color.orca_composer_control'))
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
      .hoverEffect(HoverEffect.Scale)
      .focusable(false)
      .onClick(() => this.triggerDrawerAttach('files'))

      Button(t('terminal.keyDock.scrollBottom'), { type: ButtonType.Capsule })
        .height(AppTouch.MIN_TARGET)
        .padding({ left: 14, right: 14 })
        .fontSize($r('app.float.orca_code_size'))
        .fontWeight(FontWeight.Medium)
        .backgroundColor($r('app.color.orca_composer_control'))
        .fontColor($r('app.color.orca_foreground'))
        .border({ width: 0.5, color: $r('app.color.orca_border') })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
        .hoverEffect(HoverEffect.Scale)
        .maxFontScale(1.25)
        .focusable(false)
        .onClick(() => {
          this.onHapticTap();
          this.onScrollToBottom();
        })
      Button(t('terminal.keyDock.selectAllText'), { type: ButtonType.Capsule })
        .height(AppTouch.MIN_TARGET)
        .padding({ left: 14, right: 14 })
        .fontSize($r('app.float.orca_code_size'))
        .fontWeight(FontWeight.Medium)
        .backgroundColor($r('app.color.orca_composer_control'))
        .fontColor($r('app.color.orca_foreground'))
        .border({ width: 0.5, color: $r('app.color.orca_border') })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
        .hoverEffect(HoverEffect.Scale)
        .maxFontScale(1.25)
        .focusable(false)
        .onClick(() => {
          this.onHapticTap();
          this.onSelectAll();
        })
    }
    .width('100%')
  }

  @Builder
  private contextKeys() {
    if (this.smartKeys.length > 0) {
      TerminalSmartRail({
        keys: this.smartKeys,
        disabled: this.sending,
        onPressKey: (key: SmartKey) => {
          if (!this.markdownComposerEnabled) {
            this.resetLiveInputSession(true);
          }
          this.clearModifiers();
          if (key.id === 'agy-btw') {
            this.insertCommand('/btw');
          } else {
            this.onPressSmartKey(key);
          }
        }
      })
    }
  }

  @Builder
  private tabButton(index: number, label: string) {
    Button(label, { type: ButtonType.Capsule })
      .height(AppTouch.ICON_BUTTON)
      .responseRegion({ x: 0, y: -2, width: '100%', height: AppTouch.MIN_TARGET })
      .layoutWeight(1)
      .padding(0)
      .fontSize($r('app.float.orca_code_size'))
      .maxFontScale(1.25)
      .backgroundColor(this.drawerTab === index ? appAccent.primaryBg : Color.Transparent)
      .fontColor(this.drawerTab === index ? $r('app.color.orca_button_primary_fg') : $r('app.color.orca_foreground'))
      .focusable(false)
      .onClick(() => {
        this.drawerTab = index;
        this.drawerScroll.scrollEdge(Edge.Top);
      })
  }

  private profile(): string {
    const id = this.agentId.toLowerCase() || this.profileOverride;
    return id === 'antigravity' ? 'agy' : id;
  }

  private insertCommand(command: string): void {
    if (this.markdownComposerEnabled) {
      if (!this.draftText.startsWith(command + ' ')) {
        this.onDraftChange(command + ' ' + this.draftText);
      }
      this.openKeyboard();
      return;
    }
    this.resetLiveInputSession(true);
    if (this.canAcceptText()) {
      this.onSendSequence(command + ' ');
    }
    this.openKeyboard();
  }

  @Builder
  private actionKey(label: string, action: () => void) {
    Button(label, { type: ButtonType.Normal })
      .height(AppTouch.MIN_TARGET)
      .layoutWeight(1)
      .padding(0)
      .borderRadius(AppRadius.CONTROL)
      .fontSize($r('app.float.orca_code_size'))
      .maxFontScale(1.25)
      .backgroundColor($r('app.color.orca_composer_control'))
      .fontColor($r('app.color.orca_foreground'))
      .focusable(false)
      .onClick(() => {
        this.onHapticTap();
        this.clearModifiers();
        action();
      })
  }

  @Builder
  private recommendations() {
    if (!this.agentId) {
      Row({ space: AppSpacing.XSM }) {
        ForEach(['Codex', 'Claude', 'agy'], (name: string) => {
          AppFilterChip({
            label: name,
            selected: this.profile() === name.toLowerCase(),
            onTap: () => {
              this.profileOverride = this.profile() === name.toLowerCase() ? 'none' : name.toLowerCase();
            }
          })
        })
      }
      .width('100%')
    }
    if (this.profile() === 'codex' || this.profile() === 'claude' || this.profile() === 'agy') {
      Row({ space: AppSpacing.XSM }) {
        if (!this.smartKeys.some((key: SmartKey) => key.id === 'agy-btw')) {
          this.actionKey('/btw', () => this.insertCommand('/btw'))
        }
        if (this.profile() === 'agy') {
          this.actionKey(t('terminal.keyDock.expandSide'), () => this.onSendSequence(phoneKey('tab').bytes))
          if (!this.smartKeys.some((key: SmartKey) => key.id === 'agy-board')) {
            this.actionKey('Swarm Alt+S', () => this.onSendSequence(phoneKey('s', false, true).bytes))
          }
        } else if (this.profile() === 'claude') {
          this.actionKey('/tasks', () => this.insertCommand('/tasks'))
        } else {
          Button(t('terminal.keyDock.sideReturn'), { type: ButtonType.Normal })
            .height(AppTouch.MIN_TARGET)
            .layoutWeight(1)
            .borderRadius(AppRadius.CONTROL)
            .fontSize($r('app.float.orca_code_size'))
            .backgroundColor($r('app.color.orca_composer_control'))
            .fontColor($r('app.color.orca_foreground'))
            .bindMenu([{
              value: t('terminal.keyDock.confirmInterrupt'),
              action: () => {
                this.clearModifiers();
                this.onSendSequence(phoneKey('ctrlC').bytes);
              }
            }])
        }
      }
      .width('100%')
      if (this.profile() !== 'codex') {
        Row({ space: AppSpacing.XSM }) {
          this.actionKey(t('terminal.keyDock.prevSide') + (this.profile() === 'agy' ? ' ←' : ' ['),
            () => this.onSendSequence(this.profile() === 'agy' ? phoneKey('arrowLeft').bytes : '['))
          this.actionKey(t('terminal.keyDock.nextSide') + (this.profile() === 'agy' ? ' →' : ' ]'),
            () => this.onSendSequence(this.profile() === 'agy' ? phoneKey('arrowRight').bytes : ']'))
          this.actionKey('Esc', () => this.onSendSequence(phoneKey('escape').bytes))
        }
        .width('100%')
      }
    }
    if (!this.smartKeys.some((key: SmartKey) => key.id === 'arrowUp' || key.id === 'answer')) {
      Row({ space: AppSpacing.XSM }) {
        this.actionKey('↑', () => this.onSendSequence(phoneKey('arrowUp').bytes))
        this.actionKey('↓', () => this.onSendSequence(phoneKey('arrowDown').bytes))
        this.actionKey('Tab', () => this.onSendSequence(phoneKey('tab').bytes))
        this.actionKey('Enter', () => this.onSendSequence(phoneKey('enter').bytes))
      }
      .width('100%')
    }
  }

  private extendedPanelContentHeightVp(): number {
    const avail = this.availableHeightVp > 0 ? this.availableHeightVp : 640;
    const safeBottom =
      this.keyboardHeightVp > 0 ? 4 : Math.max(6, getWindowMetrics().navIndicatorHeightVp);
    const fallbackTotal = this.dockLayout().isWideDrawer ? 264 : 284;
    const targetTotal =
      this.lastObservedImeHeightVp >= 180
        ? Math.min(340, this.lastObservedImeHeightVp)
        : fallbackTotal;
    const abovePanel = (this.markdownComposerEnabled ? 156 : 114) + (this.agentActionBarVisible ? 38 : 0);
    const maxTotalStack = Math.floor(avail * 0.60);
    const maxPanelTotal = Math.max(220, maxTotalStack - abovePanel);
    const finalTotal = Math.min(maxPanelTotal, Math.max(220, targetTotal));
    return Math.max(196, finalTotal - safeBottom);
  }

  @Builder
  private dockedHeaderActionsMenu() {
    Menu() {
      if (this.showOverviewHandle) {
        MenuItem({ content: t('terminal.keyDock.overviewHandleA11y') })
          .onClick(() => {
            this.onHapticTap();
            this.onOpenOverview();
          })
      }
      MenuItem({ content: t('terminal.snapshot.title') })
        .onClick(() => {
          this.onHapticTap();
          this.onOpenSnapshot();
        })
      if (this.canHeaderInterrupt) {
        MenuItem({ content: t('ssh.host.actionInterrupt') })
          .onClick(() => {
            this.onHapticTap();
            this.onHeaderInterrupt();
          })
      }
      if (this.canHeaderKill) {
        MenuItem({ content: t('ssh.host.actionKill') })
          .onClick(() => {
            this.onHapticTap();
            this.onHeaderKill();
          })
      }
    }
  }

  private dockedHeaderTextWidthVp(): number {
    const dockW = this.effectiveDockWidth();
    const shortcutsW = 3 * 32 + 2 * 6 + (this.showOverviewHandle ? 38 : 0);
    const hasHeader = this.showHeaderBack || this.headerTitle.length > 0;
    const dividerW = hasHeader ? 12 : 0;
    const backW = this.showHeaderBack ? 36 : 0;
    const actionsW = this.canHeaderInterrupt || this.canHeaderKill
      ? (dockW >= 420
          ? ((this.canHeaderInterrupt ? 36 : 0) + (this.canHeaderKill ? 36 : 0))
          : 36)
      : 0;
    return Math.max(80, dockW - 40 - shortcutsW - dividerW - backW - actionsW);
  }

  private resolvedHeaderSubtitle(): string {
    if (this.headerHostName.length > 0 || this.headerPath.length > 0) {
      return formatAdaptiveHostPath(
        this.headerHostName,
        this.headerPath,
        this.dockedHeaderTextWidthVp()
      );
    }
    return this.headerSubtitle;
  }

  @Builder
  private modeControlsRow() {
    Row({ space: 6 }) {
      if (this.showHeaderBack || this.headerTitle.length > 0) {
        if (this.showHeaderBack) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.chevron_backward'))
              .fontSize(AppIconSize.SM)
              .fontColor([$r('app.color.orca_foreground')])
          }
          .width(30)
          .height(30)
          .padding(0)
          .flexShrink(0)
          .responseRegion({ x: -7, y: -7, width: 44, height: 44 })
          .backgroundColor($r('app.color.orca_composer_control'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .hoverEffect(HoverEffect.Scale)
          .focusable(false)
          .accessibilityText(t('common.back'))
          .onClick(() => {
            this.onHapticTap();
            this.onHeaderBack();
          })
        }

        Column({ space: 0 }) {
          if (this.headerTitle.length > 0) {
            Text(this.headerTitle)
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          }
          if (this.resolvedHeaderSubtitle().length > 0) {
            Text(this.resolvedHeaderSubtitle())
              .fontSize(10)
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          }
        }
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })
        .alignItems(HorizontalAlign.Start)

        if (this.canHeaderInterrupt || this.canHeaderKill) {
          if (this.effectiveDockWidth() >= 420) {
            if (this.canHeaderInterrupt) {
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.stop_circle'))
                  .fontSize(AppIconSize.SM)
                  .fontColor([$r('app.color.orca_foreground')])
              }
              .width(30)
              .height(30)
              .padding(0)
              .flexShrink(0)
              .responseRegion({ x: -7, y: -7, width: 44, height: 44 })
              .backgroundColor($r('app.color.orca_composer_control'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .hoverEffect(HoverEffect.Scale)
              .focusable(false)
              .accessibilityText(t('ssh.host.actionInterrupt'))
              .onClick(() => {
                this.onHapticTap();
                this.onHeaderInterrupt();
              })
            }
            if (this.canHeaderKill) {
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.trash'))
                  .fontSize(AppIconSize.SM)
                  .fontColor([$r('app.color.orca_destructive')])
              }
              .width(30)
              .height(30)
              .padding(0)
              .flexShrink(0)
              .responseRegion({ x: -7, y: -7, width: 44, height: 44 })
              .backgroundColor($r('app.color.orca_composer_control'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .hoverEffect(HoverEffect.Scale)
              .focusable(false)
              .accessibilityText(t('ssh.host.actionKill'))
              .onClick(() => {
                this.onHapticTap();
                this.onHeaderKill();
              })
            }
          } else {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.ellipsis_circle'))
                .fontSize(AppIconSize.SM)
                .fontColor([$r('app.color.orca_foreground')])
            }
            .width(30)
            .height(30)
            .padding(0)
            .flexShrink(0)
            .responseRegion({ x: -7, y: -7, width: 44, height: 44 })
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_border') })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .hoverEffect(HoverEffect.Scale)
            .focusable(false)
            .accessibilityText(t('terminal.keyDock.quickActions'))
            .bindMenu(this.dockedHeaderActionsMenu())
          }
        }

        Divider()
          .vertical(true)
          .height(22)
          .strokeWidth(1)
          .color($r('app.color.orca_border'))
          .margin({ left: 2, right: 2 })
      } else {
        Blank()
      }

      if (this.showOverviewHandle) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(AppIcons.TABS)
            .fontSize(AppIconSize.SM)
            .fontColor([$r('app.color.orca_foreground')])
            .accessibilityLevel('no')
        }
        .height(32)
        .width(32)
        .padding(0)
        .flexShrink(0)
        .responseRegion({ x: -8, y: -8, width: AppTouch.MIN_TARGET, height: AppTouch.MIN_TARGET })
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(t('terminal.keyDock.overviewHandleA11y'))
        .backgroundColor($r('app.color.orca_composer_control'))
        .border({ width: 0.5, color: $r('app.color.orca_border') })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .hoverEffect(HoverEffect.Scale)
        .focusable(false)
        .onClick(() => {
          this.onHapticTap();
          this.onOpenOverview();
        })
      }

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph(
          this.markdownComposerEnabled
            ? AppIcons.TERMINAL
            : $r('sys.symbol.square_and_pencil')
        )
          .fontSize(AppIconSize.SM)
          .fontColor([
            this.markdownComposerEnabled
              ? $r('app.color.orca_button_primary_fg')
              : $r('app.color.orca_foreground')
          ])
      }
      .height(32)
      .width(32)
      .padding(0)
      .flexShrink(0)
      .responseRegion({ x: -6, y: -6, width: 44, height: 44 })
      .accessibilityText(
        this.markdownComposerEnabled
          ? t('terminal.keyDock.switchToLive')
          : t('terminal.keyDock.switchToComposer')
      )
      .backgroundColor(
        this.markdownComposerEnabled
          ? appAccent.accent
          : $r('app.color.orca_composer_control')
      )
      .border({
        width: this.markdownComposerEnabled ? 1 : 0.5,
        color: this.markdownComposerEnabled
          ? appAccent.accent
          : $r('app.color.orca_border')
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .hoverEffect(HoverEffect.Scale)
      .focusable(false)
      .onClick(() => this.toggleMarkdownComposerMode())

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph(
          this.moreOpen
            ? $r('sys.symbol.square_fill_grid_2x2')
            : $r('sys.symbol.square_grid_2x2')
        )
          .fontSize(AppIconSize.SM)
          .fontColor([
            this.moreOpen
              ? $r('app.color.orca_button_primary_fg')
              : $r('app.color.orca_foreground')
          ])
      }
      .height(32)
      .width(32)
      .padding(0)
      .flexShrink(0)
      .responseRegion({ x: -6, y: -6, width: 44, height: 44 })
      .accessibilityText(t('terminal.keyDock.extendedPanel'))
      .backgroundColor(
        this.moreOpen
          ? appAccent.primaryBg
          : $r('app.color.orca_composer_control')
      )
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .hoverEffect(HoverEffect.Scale)
      .focusable(false)
      .onClick(() => this.toggleMore())

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.keyboard'))
          .fontSize(AppIconSize.MD)
          .fontColor([
            this.keyboardOpen
              ? $r('app.color.orca_button_primary_fg')
              : $r('app.color.orca_foreground')
          ])
          .symbolEffect(
            new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP),
            this.keyboardBounceTrigger
          )
      }
      .width(32)
      .height(32)
      .padding(0)
      .flexShrink(0)
      .responseRegion({ x: -6, y: -6, width: 44, height: 44 })
      .backgroundColor(
        this.keyboardOpen
          ? appAccent.primaryBg
          : $r('app.color.orca_composer_control')
      )
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .hoverEffect(HoverEffect.Scale)
      .focusable(false)
      .accessibilityText(t('terminal.keyDock.toggleKeyboard'))
      .onClick(() => this.toggleKeyboard())
    }
    .width('100%')
    .height(38)
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column({ space: 0 }) {
      if (!this.markdownComposerEnabled && this.keyboardOpen) {
        TextArea({
          controller: this.inputController,
          text: this.liveInputText
        })
          .id(this.composerId)
          .width(2)
          .height(2)
          .position({ x: 0, y: 0 })
          .opacity(0.01)
          .focusable(true)
          .tabIndex(-1)
          .hitTestBehavior(HitTestMode.None)
          .maxLines(1)
          .enterKeyType(EnterKeyType.Send)
          .enablePreviewText(true)
          .caretColor(Color.Transparent)
          .fontColor(Color.Transparent)
          .backgroundColor(Color.Transparent)
          .padding(0)
          .onKeyPreIme((event: KeyEvent): boolean => this.handleLiveKeyPreIme(event))
          .onChange((value: string, previewText?: PreviewText) => this.handleLiveInputChange(value, previewText))
          .onSubmit(() => this.submitLiveInput())
          .onEditChange((isEditing: boolean) => {
            if (
              !isEditing &&
              this.keyboardOpen &&
              !this.focusingKeyboard &&
              !this.markdownComposerEnabled
            ) {
              this.resetLiveInputSession(true);
              this.keyboardOpen = false;
              this.onKeyboardVisibleChange(this.moreOpen);
              if (!this.moreOpen && !this.markdownComposerEnabled) {
                this.onReturnFocusToTerminal();
              }
            }
          })
      }

      Column({ space: 6 }) {
        if (this.selecting) {
          Row({ space: AppSpacing.SM }) {
            Text(t('terminal.keyDock.selectionActive'))
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_muted'))
              .layoutWeight(1)
            Button(t('terminal.keyDock.selectAll'), { type: ButtonType.Capsule })
              .height(AppTouch.ICON_BUTTON)
              .padding({ left: 14, right: 14 })
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(FontWeight.Medium)
              .backgroundColor($r('app.color.orca_composer_control'))
              .fontColor($r('app.color.orca_foreground'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .hoverEffect(HoverEffect.Scale)
              .maxFontScale(1.25)
              .focusable(false)
              .onClick(() => {
                this.onHapticTap();
                this.onSelectAll();
              })
            Button(t('terminal.keyDock.done'), { type: ButtonType.Capsule })
              .height(AppTouch.ICON_BUTTON)
              .padding({ left: 14, right: 14 })
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(FontWeight.Medium)
              .backgroundColor(appAccent.primaryBg)
              .fontColor($r('app.color.orca_button_primary_fg'))
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .hoverEffect(HoverEffect.Scale)
              .maxFontScale(1.25)
              .focusable(false)
              .onClick(() => {
                this.onHapticTap();
                this.onCancelSelect();
              })
          }
          .width('100%')
          .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.XS, bottom: AppSpacing.XS })
          .transition(INLINE_SWAP_TRANSITION)
        }

        if (
          !this.selecting &&
          !this.markdownComposerEnabled &&
          this.showSmartRail &&
          this.dockLayout().showSmartRailInline &&
          !this.moreOpen &&
          this.smartKeys.length > 0
        ) {
          Column() {
            this.contextKeys()
          }
          .width('100%')
          .padding({ left: AppSpacing.XS, right: AppSpacing.XS })
        }

        Column({ space: 0 }) {
          if (this.markdownComposerEnabled) {
            Column() {
              TerminalMarkdownComposer({
                draftText: this.draftText,
                editorOpen: true,
                embeddedInDock: true,
                compactHeight: this.moreOpen,
                sending: this.sending || this.draftSending,
                isDark: this.isDark,
                isWide: this.dockLayout().isWideDrawer,
                maxWidthVp: 0,
                composerId: this.composerId + '-md',
                focusTrigger: this.markdownFocusTrigger,
                sentSeq: this.draftSentSeq,
                breakpoint: this.breakpoint,
                isDictating: this.isDictating,
                isDictationTranscribing: this.isDictationTranscribing,
                supportsDictation: this.supportsDictation,
                dictationEngine: this.dictationEngine,
                armedPrefix: this.activeModifierPrefix(),
                toolbarConfig: this.toolbarConfig,
                capabilities: this.composerCapabilities,
                linkedTerminalCount: this.linkedTerminalCount,
                modelLabel: this.modelLabel,
                effortLabel: this.effortLabel,
                onDraftChange: (text: string) => this.onDraftChange(text),
                onSelectionChange: (start: number, end: number) => {
                  this.draftSelStart = start;
                  this.draftSelEnd = end;
                  this.onDraftSelectionChange(start, end);
                },
                onSendDraft: (enter: boolean) => {
                  void this.handleSendMarkdownDraft(enter);
                },
                onOpenEditor: () => this.openKeyboard(),
                onCloseEditor: () => this.closeKeyboard(),
                onToggleDictation: this.onToggleDictation,
                onToggleDictationEngine: this.onToggleDictationEngine,
                onHapticTap: this.onHapticTap,
                onOpenLink: this.onOpenLink,
                onAttachImage: this.onAttachImage,
                onCapturePhoto: this.onCapturePhoto,
                onAttachFile: this.onAttachFile,
                onOpenTerminalLink: this.onOpenTerminalLink,
                onOpenModelPicker: this.onOpenModelPicker,
                onOpenEffortPicker: this.onOpenEffortPicker
              })
            }
            .width('100%')
            .padding({ top: 2, bottom: 0 })
            .transition(INLINE_SWAP_TRANSITION)
          } else {
            Row({ space: 8 }) {
              Scroll() {
                Row({ space: AppSpacing.XS }) {
                  PasteButton({ icon: PasteIconStyle.LINES, buttonType: ButtonType.Circle })
                    .height(34)
                    .width(34)
                    .iconSize(AppIconSize.SM)
                    .iconColor($r('app.color.orca_foreground'))
                    .backgroundColor($r('app.color.orca_composer_control'))
                    .borderWidth(0.5)
                    .borderColor($r('app.color.orca_border'))
                    .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                      if (result === PasteButtonOnClickResult.SUCCESS) {
                        this.pasteFromClipboard();
                      } else {
                        this.onError(t('terminal.keyDock.clipboardDeniedManual'));
                      }
                    })

                  ForEach(this.dockLayout().stripKeys, (id: string) => {
                    if (id === 'dpad') {
                      Button({ type: ButtonType.Normal }) {
                        TerminalDpadCrossIcon({
                          active: this.dpadOpen,
                          iconColor: this.dpadOpen
                            ? $r('app.color.orca_button_primary_fg')
                            : $r('app.color.orca_foreground')
                        })
                      }
                      .height(34)
                      .width(34)
                      .padding(0)
                      .borderRadius(8)
                      .responseRegion({ x: -4, y: -5, width: 42, height: 44 })
                      .backgroundColor(
                        this.dpadOpen
                          ? appAccent.primaryBg
                          : $r('app.color.orca_composer_control')
                      )
                      .border({ width: 0.5, color: $r('app.color.orca_border') })
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .hoverEffect(HoverEffect.Scale)
                      .focusable(false)
                      .accessibilityText(t('terminal.keyDock.dpadController'))
                      .bindPopup(this.dpadOpen, {
                        builder: () => {
                          this.dpadPopupBuilder();
                        },
                        placement: Placement.Top,
                        enableArrow: false,
                        autoCancel: !this.dpadLocked,
                        mask: false,
                        targetSpace: 22,
                        radius: AppRadius.FLOATING,
                        popupColor: Color.Transparent,
                        backgroundBlurStyle: BlurStyle.NONE,
                        shadow: DPAD_POPUP_NO_SHADOW,
                        onStateChange: (event: DpadPopupStateEvent) => {
                          if (!event.isVisible && this.dpadOpen) {
                            this.dpadOpen = false;
                            this.dpadClosedByAutoCancelAt = Date.now();
                          }
                        }
                      })
                      .onClick(() => this.toggleDpad())
                    } else {
                      Button(this.shortKeyLabel(id), { type: ButtonType.Normal })
                        .height(34)
                        .constraintSize({ minWidth: 34 })
                        .padding({ left: 8, right: 8 })
                        .borderRadius(8)
                        .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
                        .fontFamily(AppTypography.MONO_FAMILY)
                        .fontSize($r('app.float.orca_code_size'))
                        .fontWeight(this.isModifierActive(id) ? FontWeight.Bold : FontWeight.Medium)
                        .backgroundColor(
                          this.isModifierActive(id)
                            ? appAccent.accent
                            : $r('app.color.orca_composer_control')
                        )
                        .fontColor(
                          this.isModifierActive(id)
                            ? $r('app.color.orca_button_primary_fg')
                            : $r('app.color.orca_foreground')
                        )
                        .border({
                          width: this.isModifierActive(id) ? 1 : 0.5,
                          color: this.isModifierActive(id) ? appAccent.accent : $r('app.color.orca_border')
                        })
                        .shadow(this.isModifierActive(id) ? MODIFIER_GLOW_SHADOW : NO_SHADOW)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                        .hoverEffect(HoverEffect.Scale)
                        .maxFontScale(1.25)
                        .focusable(false)
                        .onClick(() => this.pressDockKey(id))
                    }
                  }, (id: string) => id)

                  ForEach(this.customKeys, (key: TerminalCustomKey) => {
                    Button(key.enter ? key.label + ' ↵' : key.label, { type: ButtonType.Normal })
                      .height(34)
                      .constraintSize({ minWidth: 34 })
                      .padding({ left: 10, right: 10 })
                      .borderRadius(8)
                      .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
                      .fontSize($r('app.float.orca_code_size'))
                      .fontWeight(FontWeight.Medium)
                      .backgroundColor($r('app.color.orca_composer_control'))
                      .fontColor($r('app.color.orca_foreground'))
                      .border({ width: 0.5, color: $r('app.color.orca_border') })
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .hoverEffect(HoverEffect.Scale)
                      .maxFontScale(1.25)
                      .focusable(false)
                      .onClick(() => this.sendCustomKey(key))
                  }, (key: TerminalCustomKey) => key.id)
                }
                .padding({ left: AppSpacing.XXS, right: AppSpacing.XS })
              }
              .layoutWeight(1)
              .align(Alignment.Start)
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .fadingEdge(true)
              .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })

              Button('Enter', { type: ButtonType.Normal })
                .height(34)
                .padding({ left: 10, right: 10 })
                .borderRadius(8)
                .flexShrink(0)
                .fontFamily(AppTypography.MONO_FAMILY)
                .fontSize($r('app.float.orca_code_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_foreground'))
                .backgroundColor($r('app.color.orca_composer_control'))
                .border({ width: 0.5, color: $r('app.color.orca_border') })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .focusable(false)
                .onClick(() => this.pressDockKey('enter'))

              Button({ type: ButtonType.Circle }) {
                if (this.attaching) {
                  LoadingProgress()
                    .width(AppIconSize.SM)
                    .height(AppIconSize.SM)
                    .color($r('app.color.orca_foreground'))
                } else {
                  SymbolGlyph($r('sys.symbol.plus'))
                    .fontSize(AppIconSize.MD)
                    .fontColor([$r('app.color.orca_foreground')])
                }
              }
              .height(34)
              .width(34)
              .padding(0)
              .flexShrink(0)
              .responseRegion({ x: -5, y: -5, width: 44, height: 44 })
              .enabled(!this.sending && !this.attaching)
              .opacity(this.sending || this.attaching ? 0.45 : 1)
              .backgroundColor($r('app.color.orca_composer_control'))
              .border({ width: 0.5, color: $r('app.color.orca_border') })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .focusable(false)
              .accessibilityText(
                this.attaching
                  ? t('terminal.keyDock.uploadingAttachment')
                  : t('terminal.keyDock.quickActions')
              )
              .bindMenu(this.attachMenu())
            }
            .width('100%')
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .alignItems(VerticalAlign.Center)
            .transition(INLINE_SWAP_TRANSITION)
          }

          Divider()
            .color($r('app.color.orca_separator'))
            .strokeWidth(0.5)

          Row() {
            this.modeControlsRow()
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 3, bottom: 3 })
          .backgroundColor($r('app.color.orca_surface_raised'))
        }
        .width('100%')
        .clip(true)
        .borderRadius(AppRadius.CARD)
        .backgroundColor($r('app.color.orca_composer_surface'))
        .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({
        left: 10,
        right: 10,
        top: 2,
        bottom: this.moreOpen || this.keyboardHeightVp > 0
          ? 2
          : (getWindowMetrics().navIndicatorHeightVp > 0
            ? Math.max(2, getWindowMetrics().navIndicatorHeightVp - 4)
            : 4)
      })

      if (this.moreOpen) {
        TerminalExtendedPanel({
          smartKeys: this.smartKeys,
          customKeys: this.customKeys,
          fontSize: this.fontSize,
          fontFamily: this.fontFamily,
          isDark: this.isDark,
          isWide: this.dockLayout().isWideDrawer,
          maxHeightVp: this.extendedPanelContentHeightVp(),
          maxWidthVp: this.dockLayout().drawerMaxWidthVp,
          initialTab: this.extendedInitialTab,
          composerActive: this.markdownComposerEnabled,
          disabled: this.sending,
          canOpenSnapshot: true,
          bottomSafeInsetVp: this.keyboardHeightVp > 0
            ? 4
            : Math.max(6, getWindowMetrics().navIndicatorHeightVp),
          onSendSequence: (bytes: string) => {
            if (!this.markdownComposerEnabled) {
              this.resetLiveInputSession(true);
            }
            this.clearModifiers();
            this.onSendSequence(bytes);
          },
          onPressSmartKey: (key: SmartKey) => {
            if (!this.markdownComposerEnabled) {
              this.resetLiveInputSession(true);
            }
            this.clearModifiers();
            if (key.id === 'agy-btw') {
              this.insertCommand('/btw');
            } else {
              this.onPressSmartKey(key);
            }
          },
          onInsertPhrase: (text: string, enter: boolean) => {
            if (this.markdownComposerEnabled) {
              const edited = insertTextAtSelection(this.draftText, this.draftSelStart, this.draftSelEnd, text);
              this.draftSelStart = edited.selectionStart;
              this.draftSelEnd = edited.selectionEnd;
              this.onDraftChange(edited.text);
              this.onDraftSelectionChange(edited.selectionStart, edited.selectionEnd);
              return;
            }
            if (!this.canAcceptText()) {
              this.onError(t('terminal.keyDock.desktopDisconnected'));
              return;
            }
            this.resetLiveInputSession(true);
            this.onSendSequence(enter ? text + '\r' : text);
          },
          onAddCustomKey: this.onAddCustomKey,
          onRemoveCustomKey: this.onRemoveCustomKey,
          onFontSizeChange: this.onFontSizeChange,
          onFontFamilyChange: this.onFontFamilyChange,
          onOpenSnapshot: () => {
            if (this.moreOpen) {
              this.moreOpen = false;
              this.onMoreToggle(false);
            }
            this.onOpenSnapshot();
          },
          onHapticTap: this.onHapticTap
        })
          .transition(PANEL_TRANSITION)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .onAreaChange((_oldValue: Area, newValue: Area) => {
      const nextWidth = Number(newValue.width);
      if (Number.isFinite(nextWidth) && nextWidth > 0) {
        const quantized = Math.floor(nextWidth / 4) * 4;
        if (quantized !== this.dockWidthVp) {
          this.dockWidthVp = quantized;
        }
      }
    })
    .backgroundColor(Color.Transparent)
  }
}
