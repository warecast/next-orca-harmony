import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { OrcaFeedback, OrcaRadius, OrcaShadow, OrcaSpacing } from '../../ui/OrcaTheme';

export type DpadDirection = 'up' | 'down' | 'left' | 'right';
export type DpadRepeatKey = DpadDirection | 'backspace';

const DPAD_PAN_STEP_VP = 24;
const DPAD_REPEAT_MS = 90;
const DPAD_GLOW_SHADOW: ShadowOptions = {
  radius: 8,
  color: $r('app.color.orca_skill_token_bg'),
  offsetX: 0,
  offsetY: 0
};
const NO_SHADOW: ShadowOptions = { radius: 0, color: Color.Transparent };

@ComponentV2
export struct TerminalDpadCrossIcon {
  @Param active: boolean = false;
  @Param iconColor: ResourceColor = $r('app.color.orca_foreground');

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width(6)
        .height(18)
        .borderRadius(2)
        .backgroundColor(this.iconColor)
      Row()
        .width(18)
        .height(6)
        .borderRadius(2)
        .backgroundColor(this.iconColor)
      Row()
        .width(3.5)
        .height(3.5)
        .borderRadius(99)
        .backgroundColor(this.active ? $r('app.color.orca_primary') : $r('app.color.orca_composer_control'))
    }
    .width(20)
    .height(20)
  }
}

@ComponentV2
export struct TerminalDpadOverlay {
  @Param breakpoint: BreakpointType = 'sm';
  @Param modifierParam: number = 1;
  @Param open: boolean = true;
  @Param locked: boolean = false;

  @Event onSendSequence: (bytes: string) => void = () => {};
  @Event onHapticTap: () => void = () => {};
  @Event onToggleLock: () => void = () => {};

  @Local private activeDpadAction: string = '';

  private dpadRepeatTimer: number = -1;
  private dpadLongPressActive: boolean = false;
  private dpadSuppressNextClickAt: number = 0;
  private panLastStepX: number = 0;
  private panLastStepY: number = 0;
  private panDidTrigger: boolean = false;

  aboutToDisappear(): void {
    this.stopDpadRepeat();
  }

  private dpadContainerSize(): number {
    return this.breakpoint === 'sm' ? 134 : 146;
  }

  private dpadCellSize(): number {
    return this.breakpoint === 'sm' ? 38 : 42;
  }

  private dpadIconSize(): number {
    return this.breakpoint === 'sm' ? 16 : 18;
  }

  private dpadArrowSequence(dir: DpadDirection): string {
    let finalChar = 'A';
    if (dir === 'down') {
      finalChar = 'B';
    } else if (dir === 'right') {
      finalChar = 'C';
    } else if (dir === 'left') {
      finalChar = 'D';
    }
    if (this.modifierParam === 1) {
      return '\x1b[' + finalChar;
    }
    return '\x1b[1;' + String(this.modifierParam) + finalChar;
  }

  private dpadRepeatSequence(key: DpadRepeatKey): string {
    if (key === 'backspace') {
      return '\x7f';
    }
    return this.dpadArrowSequence(key);
  }

  private triggerDpadRepeatStep(key: DpadRepeatKey, highlight: boolean = false): void {
    if (highlight && this.activeDpadAction !== key) {
      this.activeDpadAction = key;
    }
    this.onHapticTap();
    this.onSendSequence(this.dpadRepeatSequence(key));
  }

  private stopDpadRepeat(): void {
    if (this.dpadRepeatTimer >= 0) {
      clearInterval(this.dpadRepeatTimer);
      this.dpadRepeatTimer = -1;
    }
    if (this.activeDpadAction !== '') {
      this.activeDpadAction = '';
    }
  }

  private startDpadRepeat(key: DpadRepeatKey): void {
    this.stopDpadRepeat();
    this.triggerDpadRepeatStep(key, true);
    this.dpadRepeatTimer = setInterval(() => {
      if (!this.open) {
        this.stopDpadRepeat();
        return;
      }
      this.triggerDpadRepeatStep(key, true);
    }, DPAD_REPEAT_MS);
  }

  private handleDpadPanUpdate(offsetX: number, offsetY: number): void {
    let steps = 0;
    while (steps < 4) {
      const dx = offsetX - this.panLastStepX;
      const dy = offsetY - this.panLastStepY;
      if (Math.abs(dx) < DPAD_PAN_STEP_VP && Math.abs(dy) < DPAD_PAN_STEP_VP) {
        break;
      }
      if (this.dpadRepeatTimer >= 0) {
        clearInterval(this.dpadRepeatTimer);
        this.dpadRepeatTimer = -1;
      }
      this.panDidTrigger = true;
      this.dpadSuppressNextClickAt = Date.now();
      if (Math.abs(dx) >= Math.abs(dy)) {
        const dir: DpadDirection = dx > 0 ? 'right' : 'left';
        this.panLastStepX += dx > 0 ? DPAD_PAN_STEP_VP : -DPAD_PAN_STEP_VP;
        this.panLastStepY = offsetY;
        this.triggerDpadRepeatStep(dir, true);
      } else {
        const dir: DpadDirection = dy > 0 ? 'down' : 'up';
        this.panLastStepY += dy > 0 ? DPAD_PAN_STEP_VP : -DPAD_PAN_STEP_VP;
        this.panLastStepX = offsetX;
        this.triggerDpadRepeatStep(dir, true);
      }
      steps++;
    }
  }

  @Builder
  private dpadRepeatButton(key: DpadRepeatKey, symbol: Resource, a11y: string) {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph(symbol)
        .fontSize(this.dpadIconSize())
        .fontColor([
          this.activeDpadAction === key
            ? $r('app.color.orca_button_primary_fg')
            : $r('app.color.orca_foreground')
        ])
    }
    .width(this.dpadCellSize())
    .height(this.dpadCellSize())
    .padding(0)
    .responseRegion({
      x: -3,
      y: -3,
      width: this.dpadCellSize() + 6,
      height: this.dpadCellSize() + 6
    })
    .backgroundColor(
      this.activeDpadAction === key
        ? $r('app.color.orca_blue')
        : $r('app.color.orca_dpad_key_bg')
    )
    .border({
      width: this.activeDpadAction === key ? 1 : 0.5,
      color: this.activeDpadAction === key ? $r('app.color.orca_blue') : $r('app.color.orca_floating_border')
    })
    .shadow(this.activeDpadAction === key ? DPAD_GLOW_SHADOW : NO_SHADOW)
    .stateEffect(false)
    .stateStyles({
      normal: { .opacity(1) },
      pressed: { .opacity(OrcaFeedback.PRESSED_OPACITY) }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
    .hoverEffect(HoverEffect.Scale)
    .accessibilityText(a11y)
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        if (this.dpadRepeatTimer >= 0) {
          this.dpadSuppressNextClickAt = Date.now();
        }
        this.dpadLongPressActive = false;
        this.stopDpadRepeat();
      }
    })
    .onClick(() => {
      if (this.dpadLongPressActive || Date.now() - this.dpadSuppressNextClickAt < 250) {
        this.dpadLongPressActive = false;
        return;
      }
      this.triggerDpadRepeatStep(key, false);
    })
    .gesture(
      LongPressGesture({ repeat: false, duration: 280 })
        .onAction(() => {
          this.dpadLongPressActive = true;
          this.startDpadRepeat(key);
        })
        .onActionEnd(() => {
          if (this.dpadLongPressActive) {
            this.dpadSuppressNextClickAt = Date.now();
          }
          this.dpadLongPressActive = false;
          this.stopDpadRepeat();
        })
        .onActionCancel(() => {
          if (this.dpadLongPressActive) {
            this.dpadSuppressNextClickAt = Date.now();
          }
          this.dpadLongPressActive = false;
          this.stopDpadRepeat();
        })
    )
  }

  @Builder
  private dpadActionButton(actionId: 'clear' | 'clearScreen' | 'enter', symbol: Resource, a11y: string) {
    Button({ type: ButtonType.Circle }) {
      if (actionId === 'clearScreen') {
        Text('^L')
          .fontFamily('monospace')
          .fontSize(this.breakpoint === 'sm' ? 11 : 12)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
      } else {
        SymbolGlyph(symbol)
          .fontSize(this.dpadIconSize())
          .fontColor([
            actionId === 'enter'
              ? $r('app.color.orca_button_primary_fg')
              : $r('app.color.orca_foreground')
          ])
      }
    }
    .width(this.dpadCellSize())
    .height(this.dpadCellSize())
    .padding(0)
    .responseRegion({
      x: -3,
      y: -3,
      width: this.dpadCellSize() + 6,
      height: this.dpadCellSize() + 6
    })
    .backgroundColor(
      actionId === 'enter'
        ? $r('app.color.orca_button_primary_bg')
        : $r('app.color.orca_dpad_key_bg')
    )
    .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
    .stateEffect(false)
    .stateStyles({
      normal: { .opacity(1) },
      pressed: { .opacity(OrcaFeedback.PRESSED_OPACITY) }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
    .hoverEffect(HoverEffect.Scale)
    .accessibilityText(a11y)
    .onClick(() => {
      if (Date.now() - this.dpadSuppressNextClickAt < 250) {
        return;
      }
      this.onHapticTap();
      if (actionId === 'clearScreen') {
        this.onSendSequence('\x0c');
      } else {
        this.onSendSequence(actionId === 'clear' ? '\x15' : '\r');
      }
    })
  }

  @Builder
  private dpadLockButton() {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph(this.locked ? $r('sys.symbol.pin_fill') : $r('sys.symbol.pin'))
        .fontSize(this.dpadIconSize() - 1)
        .fontColor([
          this.locked
            ? $r('app.color.orca_button_primary_fg')
            : $r('app.color.orca_foreground')
        ])
    }
    .width(this.dpadCellSize())
    .height(this.dpadCellSize())
    .padding(0)
    .responseRegion({
      x: -3,
      y: -3,
      width: this.dpadCellSize() + 6,
      height: this.dpadCellSize() + 6
    })
    .backgroundColor(
      this.locked
        ? $r('app.color.orca_blue')
        : $r('app.color.orca_dpad_key_bg')
    )
    .border({
      width: this.locked ? 1 : 0.5,
      color: this.locked ? $r('app.color.orca_blue') : $r('app.color.orca_floating_border')
    })
    .stateEffect(false)
    .stateStyles({
      normal: { .opacity(1) },
      pressed: { .opacity(OrcaFeedback.PRESSED_OPACITY) }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
    .hoverEffect(HoverEffect.Scale)
    .accessibilityText(this.locked ? t('terminal.keyDock.dpadUnpin') : t('terminal.keyDock.dpadPin'))
    .onClick(() => {
      if (Date.now() - this.dpadSuppressNextClickAt < 250) {
        return;
      }
      this.onHapticTap();
      this.onToggleLock();
    })
  }

  build() {
    Column({ space: OrcaSpacing.XS }) {
      Row({ space: OrcaSpacing.XS }) {
        this.dpadRepeatButton('backspace', $r('sys.symbol.delete_left'), t('terminal.keyDock.backspace'))
        this.dpadRepeatButton('up', $r('sys.symbol.chevron_up'), t('terminal.keyDock.arrowUp'))
        this.dpadActionButton('clear', $r('sys.symbol.eraser_line'), t('terminal.keyDock.clearInput'))
      }
      .justifyContent(FlexAlign.Center)
      .width('100%')

      Row({ space: OrcaSpacing.XS }) {
        this.dpadRepeatButton('left', $r('sys.symbol.chevron_left'), t('terminal.keyDock.arrowLeft'))
        this.dpadActionButton('enter', $r('sys.symbol.return_down_left'), t('terminal.keyDock.enter'))
        this.dpadRepeatButton('right', $r('sys.symbol.chevron_right'), t('terminal.keyDock.arrowRight'))
      }
      .justifyContent(FlexAlign.Center)
      .width('100%')

      Row({ space: OrcaSpacing.XS }) {
        this.dpadLockButton()
        this.dpadRepeatButton('down', $r('sys.symbol.chevron_down'), t('terminal.keyDock.arrowDown'))
        this.dpadActionButton('clearScreen', $r('sys.symbol.eraser_line'), t('terminal.keyDock.dpadClearScreen'))
      }
      .justifyContent(FlexAlign.Center)
      .width('100%')
    }
    .width(this.dpadContainerSize())
    .height(this.dpadContainerSize())
    .padding(OrcaSpacing.XSM)
    .justifyContent(FlexAlign.Center)
    .borderRadius(OrcaRadius.FLOATING)
    .backgroundColor($r('app.color.orca_dpad_surface'))
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
    .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
    .shadow(OrcaShadow.FLOATING)
    .parallelGesture(
      PanGesture({ direction: PanDirection.All, distance: 10 })
        .onActionStart(() => {
          this.panLastStepX = 0;
          this.panLastStepY = 0;
          this.panDidTrigger = false;
          this.dpadLongPressActive = false;
          this.stopDpadRepeat();
        })
        .onActionUpdate((event: GestureEvent) => {
          this.handleDpadPanUpdate(event.offsetX, event.offsetY);
        })
        .onActionEnd(() => {
          if (this.panDidTrigger) {
            this.dpadSuppressNextClickAt = Date.now();
          }
          this.panDidTrigger = false;
          if (this.activeDpadAction !== '') {
            this.activeDpadAction = '';
          }
        })
        .onActionCancel(() => {
          if (this.panDidTrigger) {
            this.dpadSuppressNextClickAt = Date.now();
          }
          this.panDidTrigger = false;
          if (this.activeDpadAction !== '') {
            this.activeDpadAction = '';
          }
        })
    )
  }
}
