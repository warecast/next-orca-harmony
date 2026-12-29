import { common } from '@kit.AbilityKit';
import { LengthMetrics, SymbolGlyphModifier, window } from '@kit.ArkUI';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { KeyCode } from '@kit.InputKit';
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
import { OrcaIcons } from '../../ui/OrcaIcons';
import { BANNER_TRANSITION, SPRING_SNAPPY } from '../../ui/OrcaMotion';
import { OrcaFilterChip } from '../../ui/OrcaPrimitives';
import {
  OrcaFeedback,
  OrcaIconSize,
  OrcaRadius,
  OrcaShadow,
  OrcaSpacing,
  OrcaTouch,
  OrcaTypography
} from '../../ui/OrcaTheme';
import { insertTextAtSelection } from './markdown-composer-format';
import { buildTerminalComposerSendPayload } from './terminal-composer-payload';
import { TerminalDpadCrossIcon, TerminalDpadOverlay } from './TerminalDpadOverlay';
import { TerminalLiveInputSession } from './terminal-live-input-session';
import { TerminalMarkdownComposer } from './TerminalMarkdownComposer';
import { TerminalSmartRail } from './TerminalSmartRail';
import {
  dockShortKeyLabel,
  resolveTerminalDockLayout,
  TerminalDockLayout
} from './terminal-dock-layout';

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
  color: $r('app.color.orca_skill_token_bg'),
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
  @Param markdownComposerEnabled: boolean = true;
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
  @Param composerId: string = 'orca-terminal-live-input';
  @Param keyboardTrigger: number = 0;
  @Param isDictating: boolean = false;
  @Param isDictationTranscribing: boolean = false;
  @Param supportsDictation: boolean = false;
  @Param dictationEngine: 'local' | 'desktop' = 'local';
  @Param externalPanelOpen: boolean = false;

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
  @Event onMoreToggle: (open: boolean) => void = () => {};
  @Event onKeyboardVisibleChange: (visible: boolean) => void = () => {};
  @Event onAttachImage: () => void = () => {};
  @Event onAttachFile: () => void = () => {};
  @Param canAcceptText: () => boolean = () => true;
  @Event onHapticTap: () => void = () => {};
  @Event onError: (message: string) => void = () => {};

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
  @Local private keyboardHeightVp: number = 0;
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
  private dpadClosedByAutoCancelAt: number = 0;
  private trackedWindow: window.Window | null = null;
  private readonly onKeyboardHeightChange = (heightPx: number): void => {
    if (heightPx <= 0) {
      this.keyboardHeightVp = 0;
      return;
    }
    try {
      this.keyboardHeightVp = this.getUIContext().px2vp(heightPx);
    } catch {
      this.keyboardHeightVp = heightPx;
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
    if (this.externalPanelOpen && this.dpadOpen) {
      this.dpadOpen = false;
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
      this.getUIContext().animateTo({ curve: SPRING_SNAPPY }, () => {
        this.moreOpen = false;
      });
      this.onMoreToggle(false);
    }
    this.keyboardOpen = true;
    this.onKeyboardVisibleChange(true);
    const wantMarkdown = targetMarkdown !== undefined ? targetMarkdown : this.markdownComposerEnabled;
    if (wantMarkdown && this.markdownComposerEnabled) {
      this.markdownFocusTrigger++;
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
  }

  private toggleKeyboard(): void {
    this.keyboardBounceTrigger++;
    this.onHapticTap();
    if (this.keyboardOpen && !this.markdownComposerEnabled) {
      this.closeKeyboard();
      return;
    }
    if (this.markdownComposerEnabled) {
      this.resetLiveInputSession(false);
      this.onToggleMarkdownComposer(false);
    }
    this.openKeyboard(false);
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

  private liveInputPlaceholder(): string {
    const prefix = this.activeModifierPrefix();
    if (!prefix) {
      return t('terminal.keyDock.liveInputPlaceholder');
    }
    const params: I18nParams = {};
    params['prefix'] = prefix;
    return t('terminal.keyDock.armedPlaceholder', params);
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
    if (this.keyboardOpen && this.markdownComposerEnabled) {
      this.closeKeyboard();
      return;
    }
    if (!this.markdownComposerEnabled) {
      this.focusingKeyboard = true;
      clearTimeout(this.focusGuardTimer);
      this.focusGuardTimer = setTimeout(() => {
        this.focusingKeyboard = false;
      }, 400);
      this.resetLiveInputSession(true);
      this.onToggleMarkdownComposer(true);
    }
    this.openKeyboard(true);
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

  private handleLiveHardwareKey(event: KeyEvent): void {
    if (event.type !== KeyType.Down) {
      return;
    }
    const fieldHasText = this.liveInputText.length > 0;
    let keyId = '';
    switch (event.keyCode) {
      case KeyCode.KEYCODE_FORWARD_DEL:
        if (!fieldHasText) {
          keyId = 'delete';
        }
        break;
      case KeyCode.KEYCODE_DEL:
        if (!fieldHasText) {
          keyId = 'backspace';
        }
        break;
      case KeyCode.KEYCODE_ESCAPE:
        keyId = 'escape';
        break;
      case KeyCode.KEYCODE_DPAD_UP:
        keyId = 'arrowUp';
        break;
      case KeyCode.KEYCODE_DPAD_DOWN:
        keyId = 'arrowDown';
        break;
      case KeyCode.KEYCODE_DPAD_LEFT:
        if (!fieldHasText) {
          keyId = 'arrowLeft';
        }
        break;
      case KeyCode.KEYCODE_DPAD_RIGHT:
        if (!fieldHasText) {
          keyId = 'arrowRight';
        }
        break;
      case KeyCode.KEYCODE_MOVE_HOME:
        if (!fieldHasText) {
          keyId = 'home';
        }
        break;
      case KeyCode.KEYCODE_MOVE_END:
        if (!fieldHasText) {
          keyId = 'end';
        }
        break;
      default:
        break;
    }
    if (!keyId) {
      return;
    }
    if (fieldHasText) {
      this.resetLiveInputSession(true);
    }
    const bytes = this.resolveDockKeyBytes(keyId);
    if (bytes) {
      this.clearModifiers();
      this.onSendSequence(bytes);
    }
  }

  private handleLiveInputChange(value: string, previewText?: PreviewText): void {
    const composing = previewText !== undefined && previewText.value.length > 0;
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
    this.getUIContext().animateTo({ curve: SPRING_SNAPPY }, () => {
      if (nextOpen) {
        this.dpadOpen = false;
        this.drawerTab = 0;
        this.customFormOpen = false;
      }
      this.moreOpen = nextOpen;
    });
    this.onMoreToggle(nextOpen);
    this.onKeyboardVisibleChange(this.keyboardOpen || nextOpen);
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
    Column({ space: OrcaSpacing.XSM }) {
      Text(t('terminal.keyDock.shortcuts'))
        .fontSize($r('app.float.orca_code_size'))
        .fontColor($r('app.color.orca_muted'))
        .margin({ top: OrcaSpacing.XS })

      ForEach(SEMANTIC_SHORTCUT_ROWS, (row: SemanticShortcutSpec[], rowIdx: number) => {
        Row({ space: OrcaSpacing.XSM }) {
          ForEach(row, (spec: SemanticShortcutSpec) => {
            Button({ type: ButtonType.Normal }) {
              Row({ space: OrcaSpacing.XS }) {
                Text(this.semanticShortcutLabel(spec))
                  .fontSize($r('app.float.orca_code_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_foreground'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text(spec.keyCap)
                  .fontFamily(OrcaTypography.MONO_FAMILY)
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_muted'))
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(OrcaRadius.MARK)
                  .backgroundColor($r('app.color.orca_panel'))
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
            .height(OrcaTouch.MIN_TARGET)
            .layoutWeight(1)
            .borderRadius(OrcaRadius.CONTROL)
            .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM })
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_border') })
            .stateEffect(false)
            .stateStyles({
              normal: { .opacity(1) },
              pressed: { .opacity(OrcaFeedback.PRESSED_OPACITY) }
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
    Row({ space: OrcaSpacing.XSM }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: OrcaSpacing.XS }) {
          SymbolGlyph($r('sys.symbol.picture'))
            .fontSize(OrcaIconSize.SM)
            .fontColor([$r('app.color.orca_foreground')])
          Text(t('terminal.keyDock.attachImage'))
            .fontSize($r('app.float.orca_code_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
        }
        .alignItems(VerticalAlign.Center)
        .justifyContent(FlexAlign.Center)
      }
      .height(OrcaTouch.MIN_TARGET)
      .layoutWeight(1)
      .borderRadius(OrcaRadius.CONTROL)
      .enabled(!this.sending && !this.attaching)
      .opacity(this.sending || this.attaching ? 0.45 : 1)
      .backgroundColor($r('app.color.orca_composer_control'))
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .focusable(false)
      .onClick(() => this.triggerDrawerAttach('photos'))

      Button({ type: ButtonType.Normal }) {
        Row({ space: OrcaSpacing.XS }) {
          SymbolGlyph($r('sys.symbol.doc_text'))
            .fontSize(OrcaIconSize.SM)
            .fontColor([$r('app.color.orca_foreground')])
          Text(t('terminal.keyDock.attachFile'))
            .fontSize($r('app.float.orca_code_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
        }
        .alignItems(VerticalAlign.Center)
        .justifyContent(FlexAlign.Center)
      }
      .height(OrcaTouch.MIN_TARGET)
      .layoutWeight(1)
      .borderRadius(OrcaRadius.CONTROL)
      .enabled(!this.sending && !this.attaching)
      .opacity(this.sending || this.attaching ? 0.45 : 1)
      .backgroundColor($r('app.color.orca_composer_control'))
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .focusable(false)
      .onClick(() => this.triggerDrawerAttach('files'))
    }
    .width('100%')
    .padding({ top: OrcaSpacing.XS })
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
    Column({ space: OrcaSpacing.XSM }) {
      Text(title)
        .fontSize($r('app.float.orca_code_size'))
        .fontColor($r('app.color.orca_muted'))
        .margin({ top: OrcaSpacing.XS })
      ForEach(this.chunkRows(ids, columns), (row: string[], _rowIndex: number) => {
        Row({ space: OrcaSpacing.XSM }) {
          ForEach(row, (id: string) => {
            Button(phoneKey(id).label, { type: ButtonType.Normal })
              .height(OrcaTouch.MIN_TARGET)
              .layoutWeight(1)
              .borderRadius(OrcaRadius.CONTROL)
              .padding(0)
              .fontFamily(OrcaTypography.MONO_FAMILY)
              .fontSize($r('app.float.orca_code_size'))
              .fontWeight(this.isModifierActive(id) ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(
                this.isModifierActive(id)
                  ? $r('app.color.orca_button_primary_fg')
                  : $r('app.color.orca_foreground')
              )
              .backgroundColor(
                this.isModifierActive(id)
                  ? $r('app.color.orca_blue')
                  : $r('app.color.orca_composer_control')
              )
              .border({
                width: this.isModifierActive(id) ? 1 : 0.5,
                color: this.isModifierActive(id) ? $r('app.color.orca_blue') : $r('app.color.orca_border')
              })
              .shadow(this.isModifierActive(id) ? MODIFIER_GLOW_SHADOW : NO_SHADOW)
              .stateEffect(false)
              .stateStyles({
                normal: { .opacity(1) },
                pressed: { .opacity(OrcaFeedback.PRESSED_OPACITY) }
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
    Column({ space: OrcaSpacing.SM }) {
      Row({ space: OrcaSpacing.SM }) {
        Text(t('terminal.keyDock.customShortcuts'))
          .fontSize($r('app.float.orca_code_size'))
          .fontColor($r('app.color.orca_muted'))
          .layoutWeight(1)
        OrcaFilterChip({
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
            Row({ space: OrcaSpacing.XS }) {
              Button({ type: ButtonType.Normal }) {
                Row({ space: OrcaSpacing.XS }) {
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
                      .fontFamily(OrcaTypography.MONO_FAMILY)
                      .fontColor($r('app.color.orca_muted'))
                      .maxFontScale(1.25)
                  }
                }
              }
              .height(OrcaTouch.MIN_TARGET)
              .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.XSM })
              .backgroundColor(Color.Transparent)
              .hoverEffect(HoverEffect.Scale)
              .focusable(false)
              .onClick(() => this.sendCustomKey(key))

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(OrcaIconSize.XS)
                  .fontColor([$r('app.color.orca_muted')])
              }
              .width(30)
              .height(30)
              .padding(0)
              .margin({ right: OrcaSpacing.XS })
              .responseRegion({ x: -7, y: -7, width: OrcaTouch.MIN_TARGET, height: OrcaTouch.MIN_TARGET })
              .backgroundColor(Color.Transparent)
              .hoverEffect(HoverEffect.Scale)
              .focusable(false)
              .accessibilityText(this.deleteShortcutA11y(key.label))
              .onClick(() => {
                this.onHapticTap();
                this.onRemoveCustomKey(key.id);
              })
            }
            .height(OrcaTouch.MIN_TARGET)
            .borderRadius(OrcaRadius.CARD)
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_border') })
          }, (key: TerminalCustomKey) => key.id)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding({ top: OrcaSpacing.XS })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private attachMenu() {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.picture')),
        content: t('terminal.keyDock.attachImage')
      })
        .onClick(() => {
          this.onHapticTap();
          this.onAttachImage();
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
      this.getUIContext().animateTo({ curve: SPRING_SNAPPY }, () => {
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
        Row({ space: OrcaSpacing.XS }) {
          SymbolGlyph($r('sys.symbol.picture'))
            .fontSize(OrcaIconSize.SM)
            .fontColor([$r('app.color.orca_foreground')])
          Text(t('terminal.keyDock.attachImage'))
            .fontSize($r('app.float.orca_code_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxFontScale(1.25)
        }
        .alignItems(VerticalAlign.Center)
      }
      .height(OrcaTouch.MIN_TARGET)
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
        Row({ space: OrcaSpacing.XS }) {
          SymbolGlyph($r('sys.symbol.doc_text'))
            .fontSize(OrcaIconSize.SM)
            .fontColor([$r('app.color.orca_foreground')])
          Text(t('terminal.keyDock.attachFile'))
            .fontSize($r('app.float.orca_code_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxFontScale(1.25)
        }
        .alignItems(VerticalAlign.Center)
      }
      .height(OrcaTouch.MIN_TARGET)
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
        .height(OrcaTouch.MIN_TARGET)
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
        .height(OrcaTouch.MIN_TARGET)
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
      .height(OrcaTouch.ICON_BUTTON)
      .responseRegion({ x: 0, y: -2, width: '100%', height: OrcaTouch.MIN_TARGET })
      .layoutWeight(1)
      .padding(0)
      .fontSize($r('app.float.orca_code_size'))
      .maxFontScale(1.25)
      .backgroundColor(this.drawerTab === index ? $r('app.color.orca_button_primary_bg') : Color.Transparent)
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
      .height(OrcaTouch.MIN_TARGET)
      .layoutWeight(1)
      .padding(0)
      .borderRadius(OrcaRadius.CONTROL)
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
      Row({ space: OrcaSpacing.XSM }) {
        ForEach(['Codex', 'Claude', 'agy'], (name: string) => {
          OrcaFilterChip({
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
      Row({ space: OrcaSpacing.XSM }) {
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
            .height(OrcaTouch.MIN_TARGET)
            .layoutWeight(1)
            .borderRadius(OrcaRadius.CONTROL)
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
        Row({ space: OrcaSpacing.XSM }) {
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
      Row({ space: OrcaSpacing.XSM }) {
        this.actionKey('↑', () => this.onSendSequence(phoneKey('arrowUp').bytes))
        this.actionKey('↓', () => this.onSendSequence(phoneKey('arrowDown').bytes))
        this.actionKey('Tab', () => this.onSendSequence(phoneKey('tab').bytes))
        this.actionKey('Enter', () => this.onSendSequence(phoneKey('enter').bytes))
      }
      .width('100%')
    }
  }

  build() {
    Column({ space: OrcaSpacing.XSM }) {
      if (this.selecting) {
        Row({ space: OrcaSpacing.SM }) {
          Text(t('terminal.keyDock.selectionActive'))
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_muted'))
            .layoutWeight(1)
          Button(t('terminal.keyDock.selectAll'), { type: ButtonType.Capsule })
            .height(OrcaTouch.ICON_BUTTON)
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
            .height(OrcaTouch.ICON_BUTTON)
            .padding({ left: 14, right: 14 })
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .backgroundColor($r('app.color.orca_button_primary_bg'))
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
        .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.XS, bottom: OrcaSpacing.XS })
        .transition(BANNER_TRANSITION)
      } else if (
        this.showSmartRail &&
        this.dockLayout().showSmartRailInline &&
        !this.moreOpen &&
        this.smartKeys.length > 0
      ) {
        Column() {
          this.contextKeys()
        }
        .width('100%')
        .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM })
      }

      if (this.markdownComposerEnabled) {
        TerminalMarkdownComposer({
          draftText: this.draftText,
          editorOpen: this.keyboardOpen,
          sending: this.sending || this.draftSending,
          isDark: this.isDark,
          isWide: this.dockLayout().isWideDrawer,
          maxWidthVp: this.dockLayout().inputMaxWidthVp,
          composerId: this.composerId + '-md',
          focusTrigger: this.markdownFocusTrigger,
          sentSeq: this.draftSentSeq,
          breakpoint: this.breakpoint,
          isDictating: this.isDictating,
          isDictationTranscribing: this.isDictationTranscribing,
          supportsDictation: this.supportsDictation,
          dictationEngine: this.dictationEngine,
          armedPrefix: this.activeModifierPrefix(),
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
          onOpenLink: this.onOpenLink
        })
      } else if (this.keyboardOpen) {
        Row({ space: OrcaSpacing.XS }) {
          TextArea({
            controller: this.inputController,
            text: this.liveInputText,
            placeholder: this.liveInputPlaceholder()
          })
            .id(this.composerId)
            .layoutWeight(1)
            .height(34)
            .maxLines(1)
            .fontSize($r('app.float.orca_code_size'))
            .fontFamily(OrcaTypography.MONO_FAMILY)
            .enterKeyType(EnterKeyType.Send)
            .enablePreviewText(true)
            .backgroundColor(Color.Transparent)
            .fontColor($r('app.color.orca_foreground'))
            .placeholderColor($r('app.color.orca_muted'))
            .padding({ left: 6, right: 6, top: 6, bottom: 6 })
            .onChange((value: string, previewText?: PreviewText) => this.handleLiveInputChange(value, previewText))
            .onKeyEvent((event: KeyEvent) => this.handleLiveHardwareKey(event))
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
              }
            })

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.return_down_left'))
              .fontSize(OrcaIconSize.MD)
              .fontColor([$r('app.color.orca_button_primary_fg')])
          }
          .width(32)
          .height(32)
          .padding(0)
          .responseRegion({ x: -6, y: -6, width: 44, height: 44 })
          .backgroundColor($r('app.color.orca_button_primary_bg'))
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .hoverEffect(HoverEffect.Scale)
          .focusable(false)
          .accessibilityText(t('terminal.keyDock.enter'))
          .onClick(() => this.submitLiveInput())
        }
        .width('100%')
        .constraintSize(
          this.dockLayout().inputMaxWidthVp > 0
            ? { maxWidth: this.dockLayout().inputMaxWidthVp }
            : {}
        )
        .alignItems(VerticalAlign.Center)
        .padding({ left: 10, right: 4, top: 3, bottom: 3 })
        .borderRadius(OrcaRadius.CONTROL)
        .backgroundColor(Color.Transparent)
        .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
        .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
        .shadow(OrcaShadow.RAISED)
        .transition(BANNER_TRANSITION)
      }

      if (this.moreOpen) {
        Column({ space: OrcaSpacing.SM }) {
          if (this.customFormOpen) {
            TerminalShortcutEditor({
              maxHeight: this.maxDrawerHeight,
              onCancel: () => { this.customFormOpen = false; },
              onSave: (label: string, sequence: string, enter: boolean) => {
                this.onHapticTap();
                this.onAddCustomKey(label, sequence, enter);
                this.customFormOpen = false;
              }
            })
          } else {
            Row({ space: OrcaSpacing.XS }) {
              this.tabButton(0, t('terminal.keyDock.recommended'))
              this.tabButton(1, t('terminal.keyDock.keyTab'))
              this.tabButton(2, 'F1–12')
              this.tabButton(3, t('terminal.keyDock.customTab'))
            }
            .width('100%')
            Scroll(this.drawerScroll) {
              Column({ space: OrcaSpacing.SM }) {
                if (this.drawerTab === 0) {
                  this.contextKeys()
                  this.recommendations()
                  this.terminalActions()
                } else if (this.drawerTab === 1) {
                  this.semanticShortcutsGrid()
                  this.keyGroup(t('terminal.keyDock.keys'), phoneKeyRows.keys, this.dockLayout().keyColumns)
                  this.drawerQuickAttachRow()
                } else if (this.drawerTab === 2) {
                  this.keyGroup(
                    t('terminal.keyDock.functionKeys'),
                    phoneKeyRows.functionKeys,
                    this.dockLayout().functionKeyColumns
                  )
                } else {
                  this.customPanel()
                }
              }
              .width('100%')
              .padding({ bottom: OrcaSpacing.XS })
              .alignItems(HorizontalAlign.Start)
            }
            .align(Alignment.TopStart)
            .width('100%')
            .constraintSize({ maxHeight: Math.max(132, this.maxDrawerHeight - OrcaTouch.ICON_BUTTON - OrcaSpacing.SM) })
            .scrollBar(BarState.Auto)
            .edgeEffect(EdgeEffect.Spring)
            .nestedScroll({
              scrollForward: NestedScrollMode.SELF_ONLY,
              scrollBackward: NestedScrollMode.SELF_ONLY
            })
          }
        }
        .width('100%')
        .constraintSize(
          this.dockLayout().drawerMaxWidthVp > 0
            ? { maxWidth: this.dockLayout().drawerMaxWidthVp }
            : {}
        )
        .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: 10, bottom: OrcaSpacing.SM })
        .borderRadius(OrcaRadius.CARD)
        .backgroundColor(Color.Transparent)
        .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
        .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
        .shadow(OrcaShadow.RAISED)
        .alignItems(HorizontalAlign.Start)
        .transition(
          TransitionEffect.OPACITY
            .combine(TransitionEffect.move(TransitionEdge.BOTTOM))
            .animation({ curve: SPRING_SNAPPY })
        )
      }

      Row({ space: OrcaSpacing.XS }) {
        Scroll() {
          Row({ space: OrcaSpacing.XS }) {
            Button({ type: ButtonType.Circle }) {
              if (this.attaching) {
                LoadingProgress()
                  .width(OrcaIconSize.MD)
                  .height(OrcaIconSize.MD)
                  .color($r('app.color.orca_foreground'))
              } else {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(OrcaIconSize.MD)
                  .fontColor([$r('app.color.orca_foreground')])
              }
            }
            .height(36)
            .width(36)
            .padding(0)
            .responseRegion({ x: -4, y: -4, width: 44, height: 44 })
            .enabled(!this.sending && !this.attaching)
            .opacity(this.sending || this.attaching ? 0.45 : 1)
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_border') })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .hoverEffect(HoverEffect.Scale)
            .focusable(false)
            .accessibilityText(
              this.attaching
                ? t('terminal.keyDock.uploadingAttachment')
                : t('terminal.keyDock.attach')
            )
            .bindMenu(this.attachMenu())

            PasteButton({ icon: PasteIconStyle.LINES, buttonType: ButtonType.Circle })
              .height(36)
              .width(36)
              .iconSize(OrcaIconSize.MD)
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
                .height(36)
                .width(36)
                .padding(0)
                .borderRadius(8)
                .responseRegion({ x: -4, y: -4, width: 44, height: 44 })
                .backgroundColor(
                  this.dpadOpen
                    ? $r('app.color.orca_button_primary_bg')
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
                  radius: OrcaRadius.FLOATING,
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
                  .height(36)
                  .constraintSize({ minWidth: 34 })
                  .padding({ left: 8, right: 8 })
                  .borderRadius(8)
                  .responseRegion({ x: 0, y: -4, width: '100%', height: 44 })
                  .fontFamily(OrcaTypography.MONO_FAMILY)
                  .fontSize($r('app.float.orca_code_size'))
                  .fontWeight(this.isModifierActive(id) ? FontWeight.Bold : FontWeight.Medium)
                  .backgroundColor(
                    this.isModifierActive(id)
                      ? $r('app.color.orca_blue')
                      : $r('app.color.orca_composer_control')
                  )
                  .fontColor(
                    this.isModifierActive(id)
                      ? $r('app.color.orca_button_primary_fg')
                      : $r('app.color.orca_foreground')
                  )
                  .border({
                    width: this.isModifierActive(id) ? 1 : 0.5,
                    color: this.isModifierActive(id) ? $r('app.color.orca_blue') : $r('app.color.orca_border')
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
                .height(36)
                .constraintSize({ minWidth: 34 })
                .padding({ left: 10, right: 10 })
                .borderRadius(8)
                .responseRegion({ x: 0, y: -4, width: '100%', height: 44 })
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
          .padding({ left: OrcaSpacing.XXS, right: OrcaSpacing.XS })
        }
        .align(Alignment.Start)
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .fadingEdge(true)
        .edgeEffect(EdgeEffect.Spring)
        .constraintSize({ maxWidth: this.maxKeyStripWidth() })

        Divider()
          .vertical(true)
          .height(20)
          .color($r('app.color.orca_separator'))

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(OrcaIcons.MD_NOTE)
            .fontSize(OrcaIconSize.MD)
            .fontColor([
              this.markdownComposerEnabled && this.keyboardOpen
                ? $r('app.color.orca_button_primary_fg')
                : $r('app.color.orca_foreground')
            ])
        }
        .height(36)
        .width(36)
        .padding(0)
        .flexShrink(0)
        .responseRegion({ x: -4, y: -4, width: 44, height: 44 })
        .accessibilityText(t('terminal.keyDock.toggleMarkdownMode'))
        .backgroundColor(
          this.markdownComposerEnabled && this.keyboardOpen
            ? $r('app.color.orca_blue')
            : $r('app.color.orca_composer_control')
        )
        .border({
          width: this.markdownComposerEnabled && this.keyboardOpen ? 1 : 0.5,
          color: this.markdownComposerEnabled && this.keyboardOpen
            ? $r('app.color.orca_blue')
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
            .fontSize(OrcaIconSize.MD)
            .fontColor([
              this.moreOpen
                ? $r('app.color.orca_button_primary_fg')
                : $r('app.color.orca_foreground')
            ])
        }
        .height(36)
        .width(36)
        .padding(0)
        .flexShrink(0)
        .responseRegion({ x: -4, y: -4, width: 44, height: 44 })
        .accessibilityText(t('terminal.keyDock.moreKeys'))
        .backgroundColor(
          this.moreOpen
            ? $r('app.color.orca_button_primary_bg')
            : $r('app.color.orca_composer_control')
        )
        .border({ width: 0.5, color: $r('app.color.orca_border') })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .hoverEffect(HoverEffect.Scale)
        .focusable(false)
        .onClick(() => this.toggleMore())

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.keyboard'))
            .fontSize(OrcaIconSize.LG)
            .fontColor([
              !this.markdownComposerEnabled && this.keyboardOpen
                ? $r('app.color.orca_button_primary_fg')
                : $r('app.color.orca_foreground')
            ])
            .symbolEffect(
              new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP),
              this.keyboardBounceTrigger
            )
        }
        .width(36)
        .height(36)
        .flexShrink(0)
        .responseRegion({ x: -4, y: -4, width: 44, height: 44 })
        .backgroundColor(
          !this.markdownComposerEnabled && this.keyboardOpen
            ? $r('app.color.orca_button_primary_bg')
            : $r('app.color.orca_composer_control')
        )
        .border({ width: 0.5, color: $r('app.color.orca_border') })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .hoverEffect(HoverEffect.Scale)
        .focusable(false)
        .accessibilityText(t('terminal.keyDock.toggleKeyboard'))
        .onClick(() => this.toggleKeyboard())
      }
      .constraintSize({ maxWidth: '100%' })
      .padding({ left: OrcaSpacing.XSM, right: OrcaSpacing.XSM, top: OrcaSpacing.XS, bottom: OrcaSpacing.XS })
      .borderRadius(OrcaRadius.SURFACE)
      .backgroundColor(Color.Transparent)
      .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
      .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
      .shadow(OrcaShadow.RAISED)
      .visibility(this.moreOpen && this.customFormOpen ? Visibility.None : Visibility.Visible)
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
    .padding({
      left: 10,
      right: 10,
      top: OrcaSpacing.XS,
      bottom: this.keyboardHeightVp > 0
        ? OrcaSpacing.XS
        : (getWindowMetrics().navIndicatorHeightVp > 0 ? getWindowMetrics().navIndicatorHeightVp + 4 : 10)
    })
    .backgroundColor(Color.Transparent)
  }
}
