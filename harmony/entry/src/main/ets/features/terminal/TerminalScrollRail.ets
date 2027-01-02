import { t } from '../../i18n/harmony-i18n';
import { systemKits } from '../../platform/system-kits-facade';
import { BANNER_TRANSITION } from '../../ui/AppMotion';
import { AppIconSize, AppRadius, AppShadow, AppSpacing, AppTouch, AppTypography } from '../../ui/AppTheme';
import { appAccent } from '../../ui/AppAccentTheme';
import { TerminalScrollbarState } from './terminal-bridge';

function clampNumber(val: number, min: number, max: number): number {
  if (val < min) {
    return min;
  }
  if (val > max) {
    return max;
  }
  return val;
}

@ComponentV2
export struct TerminalScrollRail {
  @Param scrollbar: TerminalScrollbarState = { total: 0, offset: 0, len: 0, atBottom: true, promptRows: [] };
  @Param hasUnread: boolean = false;
  @Param isWide: boolean = false;
  @Param topInsetVp: number = 44;
  @Param bottomInsetVp: number = 12;
  @Param liveTailPinned: boolean = false;
  @Param canPinLiveTail: boolean = true;
  @Event onScrollToRow: (row: number) => void = () => {};
  @Event onScrollToTop: () => void = () => {};
  @Event onScrollToBottom: () => void = () => {};
  @Event onScrollByPrompt: (delta: number) => void = () => {};
  @Event onToggleLiveTailPin: () => void = () => {};

  @Local private railHeightVp: number = 240;
  @Local private scrubbing: boolean = false;
  @Local private lastTapAtMs: number = 0;

  private maxOffset(): number {
    return Math.max(0, this.scrollbar.total - this.scrollbar.len);
  }

  private hasScrollback(): boolean {
    return this.scrollbar.total > this.scrollbar.len && this.scrollbar.len > 0;
  }

  private showJumpCluster(): boolean {
    return !this.scrollbar.atBottom || this.scrubbing;
  }

  private promptList(): number[] {
    return this.scrollbar.promptRows ? this.scrollbar.promptRows : [];
  }

  private thumbHeightVp(): number {
    if (!this.hasScrollback() || this.railHeightVp <= 0) {
      return 0;
    }
    const ratio = this.scrollbar.len / Math.max(1, this.scrollbar.total);
    return clampNumber(Math.round(this.railHeightVp * ratio), 26, Math.max(26, this.railHeightVp * 0.6));
  }

  private thumbTopVp(): number {
    const maxOff = this.maxOffset();
    if (maxOff <= 0) {
      return 0;
    }
    const trackUsable = Math.max(0, this.railHeightVp - this.thumbHeightVp());
    const frac = clampNumber(this.scrollbar.offset / maxOff, 0, 1);
    return trackUsable * frac;
  }

  private percentText(): string {
    const maxOff = this.maxOffset();
    if (maxOff <= 0) {
      return '100%';
    }
    const pct = Math.round(clampNumber(this.scrollbar.offset / maxOff, 0, 1) * 100);
    return `${pct}%`;
  }

  private rowProgressText(): string {
    const cur = Math.max(1, Math.min(this.scrollbar.total, this.scrollbar.offset + this.scrollbar.len));
    return `${cur}/${this.scrollbar.total}`;
  }

  private promptTickTopVp(row: number): number {
    if (this.scrollbar.total <= 0 || this.railHeightVp <= 0) {
      return 0;
    }
    const frac = clampNumber(row / Math.max(1, this.scrollbar.total), 0, 1);
    return Math.max(0, Math.min(this.railHeightVp - 2, frac * this.railHeightVp));
  }

  private scrubToLocalY(localY: number): void {
    const maxOff = this.maxOffset();
    if (maxOff <= 0 || this.railHeightVp <= 0) {
      return;
    }
    const thumbH = this.thumbHeightVp();
    const usable = Math.max(1, this.railHeightVp - thumbH);
    const frac = clampNumber((localY - thumbH * 0.5) / usable, 0, 1);
    const targetRow = Math.round(frac * maxOff);
    this.onScrollToRow(targetRow);
  }

  private handleRailTouch(event?: TouchEvent): void {
    if (!event || !event.touches || event.touches.length === 0 || !this.hasScrollback()) {
      return;
    }
    const touch = event.touches[0];
    if (event.type === TouchType.Down) {
      const now = Date.now();
      if (now - this.lastTapAtMs < 320) {
        this.lastTapAtMs = 0;
        systemKits.haptics.impact('selection');
        this.onScrollToTop();
        return;
      }
      this.lastTapAtMs = now;
      this.scrubbing = true;
      systemKits.haptics.impact('selection');
      this.scrubToLocalY(touch.y);
      return;
    }
    if (event.type === TouchType.Move) {
      if (!this.scrubbing) {
        this.scrubbing = true;
      }
      this.scrubToLocalY(touch.y);
      return;
    }
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.scrubbing = false;
    }
  }

  @Builder
  private jumpTopIcon() {
    Column({ space: 1 }) {
      Row()
        .width(11)
        .height(1.5)
        .borderRadius(1)
        .backgroundColor($r('app.color.orca_foreground'))
      SymbolGlyph($r('sys.symbol.chevron_up'))
        .fontSize(AppIconSize.XS)
        .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
        .fontWeight(FontWeight.Bold)
        .fontColor([$r('app.color.orca_foreground')])
    }
    .alignItems(HorizontalAlign.Center)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  private jumpBottomIcon() {
    Column({ space: 1 }) {
      SymbolGlyph($r('sys.symbol.chevron_down'))
        .fontSize(AppIconSize.XS)
        .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
        .fontWeight(FontWeight.Bold)
        .fontColor([$r('app.color.orca_foreground')])
      Row()
        .width(11)
        .height(1.5)
        .borderRadius(1)
        .backgroundColor($r('app.color.orca_foreground'))
    }
    .alignItems(HorizontalAlign.Center)
    .justifyContent(FlexAlign.Center)
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      // Right-edge draggable scroll rail + OSC 133 prompt ticks
      if (this.hasScrollback() && (this.isWide || !this.scrollbar.atBottom || this.scrubbing)) {
        Stack({ alignContent: Alignment.TopEnd }) {
          // Track backdrop (expands subtly while scrubbing)
          Stack({ alignContent: Alignment.TopEnd }) {
            Row()
              .width(this.scrubbing ? 6 : 3)
              .height('100%')
              .borderRadius(3)
              .backgroundColor($r('app.color.orca_floating_border'))
              .opacity(this.scrubbing ? 0.55 : (this.isWide ? 0.35 : 0.25))
              .margin({ right: 3 })

            // OSC 133 semantic prompt tick marks
            ForEach(this.promptList().slice(-40), (row: number, idx: number) => {
              Row()
                .width(this.scrubbing ? 8 : 5)
                .height(2)
                .borderRadius(1)
                .backgroundColor(appAccent.accent)
                .opacity(this.scrubbing ? 0.9 : 0.55)
                .position({
                  right: 2,
                  top: this.promptTickTopVp(row)
                })
            }, (row: number, idx: number) => `${row}-${idx}`)

            // Draggable thumb
            Row()
              .width(this.scrubbing ? 8 : 4)
              .height(this.thumbHeightVp())
              .borderRadius(4)
              .backgroundColor(this.scrubbing ? appAccent.accent : $r('app.color.orca_muted'))
              .opacity(this.scrubbing ? 1.0 : 0.72)
              .position({
                right: this.scrubbing ? 2 : 3,
                top: this.thumbTopVp()
              })
          }
          .width(14)
          .height('100%')

          if (this.scrubbing) {
            Row({ space: 6 }) {
              Text(this.percentText())
                .fontFamily(AppTypography.MONO_FAMILY)
                .fontSize($r('app.float.orca_badge_size'))
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.orca_foreground'))
                .fontFeature('"tnum" on')
              Text(this.rowProgressText())
                .fontFamily(AppTypography.MONO_FAMILY)
                .fontSize($r('app.float.orca_badge_size'))
                .fontColor($r('app.color.orca_muted'))
                .fontFeature('"tnum" on')
            }
            .height(24)
            .padding({ left: 8, right: 8 })
            .borderRadius(AppRadius.PILL)
            .backgroundColor($r('app.color.orca_composer_surface'))
            .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
            .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
            .shadow(AppShadow.FLOATING)
            .position({
              right: 26,
              top: clampNumber(this.thumbTopVp() + this.thumbHeightVp() * 0.5 - 12, 0, Math.max(0, this.railHeightVp - 24))
            })
          }
        }
        .width(this.scrubbing ? 28 : 20)
        .position({
          right: 2,
          top: this.topInsetVp,
          bottom: this.bottomInsetVp + (this.showJumpCluster() ? 48 : 8)
        })
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const h = Number(newArea.height);
          if (h > 0) {
            this.railHeightVp = h;
          }
        })
        .onTouch((event?: TouchEvent) => {
          this.handleRailTouch(event);
        })
        .hitTestBehavior(HitTestMode.Block)
        .zIndex(9)
      }

      // Floating jump pill cluster: ⤒, optional ▲/▼ OSC 133 turn jump, pin tail, ⤓
      if (this.showJumpCluster()) {
        Row({ space: 4 }) {
          Button({ type: ButtonType.Circle }) {
            this.jumpTopIcon()
          }
          .width(32)
          .height(32)
          .padding(0)
          .backgroundColor(Color.Transparent)
          .responseRegion({ x: -3, y: -6, width: 38, height: AppTouch.MIN_TARGET })
          .stateEffect(false)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .accessibilityText(t('terminal.nav.scrollTop'))
          .onClick(() => {
            systemKits.haptics.impact('light');
            this.onScrollToTop();
          })

          if (this.promptList().length > 0) {
            Row()
              .width(0.5)
              .height(16)
              .backgroundColor($r('app.color.orca_separator'))

            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.chevron_up'))
                .fontSize(AppIconSize.XS)
                .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                .fontWeight(FontWeight.Bold)
                .fontColor([$r('app.color.orca_foreground')])
            }
            .width(30)
            .height(32)
            .padding(0)
            .backgroundColor(Color.Transparent)
            .responseRegion({ x: -2, y: -6, width: 34, height: AppTouch.MIN_TARGET })
            .stateEffect(false)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .accessibilityText(t('terminal.nav.prevTurn'))
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.onScrollByPrompt(-1);
            })

            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.chevron_down'))
                .fontSize(AppIconSize.XS)
                .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                .fontWeight(FontWeight.Bold)
                .fontColor([$r('app.color.orca_foreground')])
            }
            .width(30)
            .height(32)
            .padding(0)
            .backgroundColor(Color.Transparent)
            .responseRegion({ x: -2, y: -6, width: 34, height: AppTouch.MIN_TARGET })
            .stateEffect(false)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .accessibilityText(t('terminal.nav.nextTurn'))
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.onScrollByPrompt(1);
            })
          }

          if (this.canPinLiveTail && !this.scrollbar.atBottom) {
            Row()
              .width(0.5)
              .height(16)
              .backgroundColor($r('app.color.orca_separator'))

            Button({ type: ButtonType.Circle }) {
              SymbolGlyph(this.liveTailPinned ? $r('sys.symbol.pin_fill') : $r('sys.symbol.pin'))
                .fontSize(AppIconSize.XS)
                .fontColor([this.liveTailPinned ? appAccent.accent : $r('app.color.orca_muted')])
            }
            .width(30)
            .height(32)
            .padding(0)
            .backgroundColor(Color.Transparent)
            .responseRegion({ x: -2, y: -6, width: 34, height: AppTouch.MIN_TARGET })
            .stateEffect(false)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .accessibilityText(t('terminal.liveTail.label'))
            .onClick(() => {
              systemKits.haptics.impact('light');
              this.onToggleLiveTailPin();
            })
          }

          Row()
            .width(0.5)
            .height(16)
            .backgroundColor($r('app.color.orca_separator'))

          Button({ type: ButtonType.Capsule }) {
            Row({ space: 4 }) {
              if (this.hasUnread) {
                Row()
                  .width(6)
                  .height(6)
                  .borderRadius(3)
                  .backgroundColor(appAccent.accent)
              }
              this.jumpBottomIcon()
            }
            .alignItems(VerticalAlign.Center)
          }
          .height(32)
          .padding({ left: 8, right: 9 })
          .backgroundColor(Color.Transparent)
          .responseRegion({ x: -3, y: -6, width: '115%', height: AppTouch.MIN_TARGET })
          .stateEffect(false)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .accessibilityText(t('terminal.nav.scrollBottom'))
          .onClick(() => {
            systemKits.haptics.impact('light');
            this.onScrollToBottom();
          })
        }
        .height(36)
        .padding({ left: 4, right: 4 })
        .margin({ right: AppSpacing.MD, bottom: this.bottomInsetVp })
        .borderRadius(AppRadius.PILL)
        .backgroundColor($r('app.color.orca_composer_surface'))
        .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
        .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
        .shadow(AppShadow.FLOATING)
        .alignItems(VerticalAlign.Center)
        .transition(BANNER_TRANSITION)
        .zIndex(11)
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
