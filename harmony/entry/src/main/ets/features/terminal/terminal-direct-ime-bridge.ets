import { UIContext } from '@kit.ArkUI';
import { inputMethod } from '@kit.IMEKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DirectImeDirection } from './terminal-direct-ime-logic';

export interface DirectImeBridgeCallbacks {
  onInsertText: (text: string) => void;
  onDeleteLeft: (length: number) => void;
  onDeleteRight: (length: number) => void;
  onEnterKey: () => void;
  onMoveCursor: (direction: DirectImeDirection) => void;
  onPreviewTextChange: (preview: string) => void;
  onKeyboardHidden: () => void;
}

const KEYBOARD_HIDE_ATTACH_GRACE_MS = 350;
const IME_LOG_DOMAIN = 0x0001;
const IME_LOG_TAG = 'PodPilotIme';

export class TerminalDirectImeBridge {
  private readonly controller: inputMethod.InputMethodController = inputMethod.getController();
  private readonly callbacks: DirectImeBridgeCallbacks;
  private attached: boolean = false;
  private attaching: boolean = false;
  private attachSeq: number = 0;
  private lastAttachAtMs: number = 0;
  private previewListenersBound: boolean = false;
  private attachedListenersBound: boolean = false;
  private retryTimer: number = -1;

  private readonly handleInsertText = (text: string): void => {
    if (!this.attached) {
      return;
    }
    this.callbacks.onPreviewTextChange('');
    this.callbacks.onInsertText(text);
  };

  private readonly handleDeleteLeft = (length: number): void => {
    if (!this.attached) {
      return;
    }
    this.callbacks.onDeleteLeft(length);
  };

  private readonly handleDeleteRight = (length: number): void => {
    if (!this.attached) {
      return;
    }
    this.callbacks.onDeleteRight(length);
  };

  private readonly handleSendFunctionKey = (_functionKey: inputMethod.FunctionKey): void => {
    if (!this.attached) {
      return;
    }
    this.callbacks.onEnterKey();
  };

  private readonly handleMoveCursor = (direction: inputMethod.Direction): void => {
    if (!this.attached) {
      return;
    }
    if (direction === inputMethod.Direction.CURSOR_UP) {
      this.callbacks.onMoveCursor('up');
    } else if (direction === inputMethod.Direction.CURSOR_DOWN) {
      this.callbacks.onMoveCursor('down');
    } else if (direction === inputMethod.Direction.CURSOR_LEFT) {
      this.callbacks.onMoveCursor('left');
    } else if (direction === inputMethod.Direction.CURSOR_RIGHT) {
      this.callbacks.onMoveCursor('right');
    }
  };

  private readonly handleSetPreviewText = (text: string, _range: inputMethod.Range): void => {
    if (!this.attached) {
      return;
    }
    this.callbacks.onPreviewTextChange(text);
  };

  private readonly handleFinishTextPreview = (): void => {
    if (!this.attached) {
      return;
    }
    this.callbacks.onPreviewTextChange('');
  };

  private readonly handleGetLeftText = (_length: number): string => {
    return '';
  };

  private readonly handleGetRightText = (_length: number): string => {
    return '';
  };

  private readonly handleGetTextIndex = (): number => {
    return 0;
  };

  private readonly handleKeyboardStatus = (status: inputMethod.KeyboardStatus): void => {
    if (
      status === inputMethod.KeyboardStatus.HIDE &&
      this.attached &&
      Date.now() - this.lastAttachAtMs > KEYBOARD_HIDE_ATTACH_GRACE_MS
    ) {
      this.attached = false;
      this.callbacks.onPreviewTextChange('');
      this.unbindListeners();
      this.callbacks.onKeyboardHidden();
    }
  };

  constructor(callbacks: DirectImeBridgeCallbacks) {
    this.callbacks = callbacks;
  }

  getLastAttachAtMs(): number {
    return this.lastAttachAtMs;
  }

  isAttached(): boolean {
    return this.attached;
  }

  isAttaching(): boolean {
    return this.attaching;
  }

  // HarmonyOS IMF requires preview-text callbacks to be registered before attach().
  private bindPreviewListeners(): void {
    if (this.previewListenersBound) {
      return;
    }
    try {
      this.controller.on('setPreviewText', this.handleSetPreviewText);
    } catch (err) {
      hilog.warn(IME_LOG_DOMAIN, IME_LOG_TAG, 'bind setPreviewText failed: %{public}s', String(err));
    }
    try {
      this.controller.on('finishTextPreview', this.handleFinishTextPreview);
    } catch (err) {
      hilog.warn(IME_LOG_DOMAIN, IME_LOG_TAG, 'bind finishTextPreview failed: %{public}s', String(err));
    }
    this.previewListenersBound = true;
  }

  // HarmonyOS IMF throws 12800009 if editor callbacks are registered before attach() resolves.
  private bindAttachedListeners(): boolean {
    if (this.attachedListenersBound) {
      return true;
    }
    let insertBound = false;
    let deleteLeftBound = false;
    try {
      this.controller.on('insertText', this.handleInsertText);
      insertBound = true;
    } catch (err) {
      hilog.warn(IME_LOG_DOMAIN, IME_LOG_TAG, 'bind insertText failed: %{public}s', String(err));
    }
    try {
      this.controller.on('deleteLeft', this.handleDeleteLeft);
      deleteLeftBound = true;
    } catch (err) {
      hilog.warn(IME_LOG_DOMAIN, IME_LOG_TAG, 'bind deleteLeft failed: %{public}s', String(err));
    }
    try {
      this.controller.on('deleteRight', this.handleDeleteRight);
    } catch {
      // Optional callback
    }
    try {
      this.controller.on('sendFunctionKey', this.handleSendFunctionKey);
    } catch {
      // Optional callback
    }
    try {
      this.controller.on('moveCursor', this.handleMoveCursor);
    } catch {
      // Optional callback
    }
    try {
      this.controller.on('getLeftTextOfCursor', this.handleGetLeftText);
    } catch {
      // Optional callback
    }
    try {
      this.controller.on('getRightTextOfCursor', this.handleGetRightText);
    } catch {
      // Optional callback
    }
    try {
      this.controller.on('getTextIndexAtCursor', this.handleGetTextIndex);
    } catch {
      // Optional callback
    }
    try {
      this.controller.on('sendKeyboardStatus', this.handleKeyboardStatus);
    } catch {
      // Optional callback
    }
    const coreBound = insertBound && deleteLeftBound;
    this.attachedListenersBound = coreBound;
    return coreBound;
  }

  private unbindListeners(): void {
    if (this.attachedListenersBound) {
      this.attachedListenersBound = false;
      try {
        this.controller.off('insertText', this.handleInsertText);
      } catch {
        // Ignore detach race
      }
      try {
        this.controller.off('deleteLeft', this.handleDeleteLeft);
      } catch {
        // Ignore detach race
      }
      try {
        this.controller.off('deleteRight', this.handleDeleteRight);
      } catch {
        // Ignore detach race
      }
      try {
        this.controller.off('sendFunctionKey', this.handleSendFunctionKey);
      } catch {
        // Ignore detach race
      }
      try {
        this.controller.off('moveCursor', this.handleMoveCursor);
      } catch {
        // Ignore detach race
      }
      try {
        this.controller.off('getLeftTextOfCursor', this.handleGetLeftText);
      } catch {
        // Ignore detach race
      }
      try {
        this.controller.off('getRightTextOfCursor', this.handleGetRightText);
      } catch {
        // Ignore detach race
      }
      try {
        this.controller.off('getTextIndexAtCursor', this.handleGetTextIndex);
      } catch {
        // Ignore detach race
      }
      try {
        this.controller.off('sendKeyboardStatus', this.handleKeyboardStatus);
      } catch {
        // Ignore detach race
      }
    }
    if (this.previewListenersBound) {
      this.previewListenersBound = false;
      try {
        this.controller.off('setPreviewText', this.handleSetPreviewText);
      } catch {
        // Ignore detach race
      }
      try {
        this.controller.off('finishTextPreview', this.handleFinishTextPreview);
      } catch {
        // Ignore detach race
      }
    }
  }

  async attach(uiContext: UIContext, windowId?: number): Promise<boolean> {
    const seq = ++this.attachSeq;
    clearTimeout(this.retryTimer);
    this.retryTimer = -1;
    this.attaching = true;
    this.lastAttachAtMs = Date.now();
    this.bindPreviewListeners();

    const inputAttr: inputMethod.InputAttribute = {
      textInputType: inputMethod.TextInputType.TEXT,
      enterKeyType: inputMethod.EnterKeyType.NEWLINE
    };
    const textConfig: inputMethod.TextConfig = {
      inputAttribute: inputAttr,
      newEditBox: true,
      capitalizeMode: inputMethod.CapitalizeMode.NONE
    };
    if (windowId !== undefined && windowId >= 0) {
      textConfig.windowId = windowId;
    }
    const options: inputMethod.AttachOptions = {
      showKeyboard: true,
      requestKeyboardReason: inputMethod.RequestKeyboardReason.TOUCH
    };

    let succeeded = false;
    try {
      await this.controller.attachWithUIContext(uiContext, textConfig, options);
      succeeded = true;
    } catch {
      if (seq !== this.attachSeq) {
        this.attaching = false;
        return false;
      }
      try {
        await this.controller.attach(true, textConfig);
        succeeded = true;
      } catch {
        succeeded = false;
      }
    }

    if (seq !== this.attachSeq) {
      if (succeeded) {
        void this.controller.hideTextInput().catch(() => {});
        void this.controller.detach().catch(() => {});
      }
      this.attaching = false;
      return false;
    }

    this.attaching = false;
    if (!succeeded) {
      hilog.warn(IME_LOG_DOMAIN, IME_LOG_TAG, 'attach failed');
      this.attached = false;
      this.unbindListeners();
      return false;
    }
    this.attached = true;
    this.lastAttachAtMs = Date.now();
    const bound = this.bindAttachedListeners();
    if (!bound) {
      this.attached = false;
      this.unbindListeners();
      return false;
    }
    return true;
  }

  detach(): void {
    this.attachSeq++;
    clearTimeout(this.retryTimer);
    this.retryTimer = -1;
    this.attaching = false;
    this.callbacks.onPreviewTextChange('');
    if (this.attached || this.attachedListenersBound || this.previewListenersBound) {
      this.attached = false;
      this.unbindListeners();
      void this.controller.hideTextInput().catch(() => {});
      void this.controller.detach().catch(() => {});
    }
  }

  dispose(): void {
    this.detach();
  }
}
