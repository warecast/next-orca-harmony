import { appAccent } from './AppAccentTheme';
import { AppIcons } from './AppIcons';
import { AppLiveState, normalizeAppLiveState } from './AppStatusIndicator';
import { AppIconSize } from './AppTheme';

function isSpinningState(state: AppLiveState): boolean {
  return state === 'working' || state === 'monitoring';
}

function ringColorForState(state: AppLiveState): ResourceColor {
  if (state === 'monitoring') {
    return $r('app.color.orca_status_purple');
  }
  if (state === 'working') {
    return appAccent.accent;
  }
  if (state === 'completed') {
    return $r('app.color.orca_done');
  }
  if (state === 'needs_you') {
    return $r('app.color.orca_question');
  }
  if (state === 'error') {
    return $r('app.color.orca_destructive');
  }
  return $r('app.color.orca_input_border');
}

function ringOpacityForState(state: AppLiveState): number {
  if (state === 'working' || state === 'monitoring') {
    return 1;
  }
  if (state === 'needs_you' || state === 'error') {
    return 0.92;
  }
  if (state === 'completed') {
    return 0.85;
  }
  if (state === 'offline') {
    return 0.42;
  }
  return 0.48;
}

@ComponentV2
export struct AvatarStatusBadge {
  @Param state: string = 'idle';
  @Param badgeSize: number = 14;
  @Param cutoutColor: ResourceColor = appAccent.cardBg;

  private liveState(): AppLiveState {
    return normalizeAppLiveState(this.state);
  }

  private innerSize(): number {
    const s = this.liveState();
    if (s === 'needs_you' || s === 'error') {
      return Math.max(10, this.badgeSize - 3);
    }
    if (s === 'completed') {
      return Math.max(7, this.badgeSize - 5);
    }
    return Math.max(6, this.badgeSize - 7);
  }

  private badgeBgColor(): ResourceColor {
    const s = this.liveState();
    if (s === 'needs_you') {
      return $r('app.color.orca_question');
    }
    if (s === 'error') {
      return $r('app.color.orca_destructive');
    }
    if (s === 'completed') {
      return $r('app.color.orca_done');
    }
    if (s === 'offline') {
      return $r('app.color.orca_text_tertiary');
    }
    return $r('app.color.orca_muted');
  }

  private showExclamation(): boolean {
    const s = this.liveState();
    return s === 'needs_you' || s === 'error';
  }

  build() {
    if (!isSpinningState(this.liveState())) {
      Stack({ alignContent: Alignment.Center }) {
        Stack({ alignContent: Alignment.Center }) {
          if (this.showExclamation()) {
            Text('!')
              .fontSize(Math.max(8, Math.round(this.innerSize() * 0.78)))
              .fontWeight(FontWeight.Bolder)
              .fontColor(Color.White)
              .lineHeight(this.innerSize())
              .textAlign(TextAlign.Center)
          }
        }
        .width(this.innerSize())
        .height(this.innerSize())
        .borderRadius(99)
        .backgroundColor(this.badgeBgColor())
      }
      .width(this.badgeSize)
      .height(this.badgeSize)
      .borderRadius(99)
      .backgroundColor(this.cutoutColor)
      .accessibilityLevel('no')
    }
  }
}

@ComponentV2
export struct AgentStatusRingWrapper {
  @Param state: string = 'idle';
  @Param avatarSize: number = 36;
  @Param ringWidth: number = 2.5;
  @Param cutoutColor: ResourceColor = appAccent.cardBg;
  @Param dimmed: boolean = false;
  @BuilderParam content: () => void = this.emptyContent;

  @Local private spinAngle: number = 0;
  private spinStarted: boolean = false;

  @Builder
  private emptyContent() {}

  private liveState(): AppLiveState {
    return normalizeAppLiveState(this.state);
  }

  private outerSize(): number {
    return this.avatarSize + 8;
  }

  private badgeSize(): number {
    return this.avatarSize >= 32 ? 15 : 13;
  }

  aboutToDisappear(): void {
    this.spinStarted = false;
  }

  @Monitor('state', 'dimmed')
  private onStateChanged(): void {
    this.syncSpin();
  }

  private syncSpin(): void {
    const shouldSpin = isSpinningState(this.liveState()) && !this.dimmed;
    if (shouldSpin && !this.spinStarted) {
      this.spinStarted = true;
      this.spinAngle = 0;
      try {
        this.getUIContext().animateTo(
          { duration: 1100, curve: Curve.Linear, iterations: -1 },
          () => {
            this.spinAngle = 360;
          }
        );
      } catch {
        this.spinStarted = false;
      }
    } else if (!shouldSpin && this.spinStarted) {
      this.spinStarted = false;
      try {
        this.getUIContext().animateTo({ duration: 0 }, () => {
          this.spinAngle = 0;
        });
      } catch {
        this.spinAngle = 0;
      }
    }
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Stack({ alignContent: Alignment.Center }) {
        if (isSpinningState(this.liveState()) && !this.dimmed) {
          Progress({ value: 26, total: 100, type: ProgressType.Ring })
            .width(this.outerSize())
            .height(this.outerSize())
            .color(ringColorForState(this.liveState()))
            .backgroundColor($r('app.color.orca_border'))
            .style({ strokeWidth: this.ringWidth, enableScanEffect: false })
            .rotate({ angle: this.spinAngle })
            .onAppear(() => {
              this.syncSpin();
            })
        } else {
          Row()
            .width(this.outerSize())
            .height(this.outerSize())
            .borderRadius(99)
            .border({
              width: this.liveState() === 'idle' || this.liveState() === 'offline' ? 1.8 : 2.2,
              color: this.dimmed ? $r('app.color.orca_muted') : ringColorForState(this.liveState())
            })
            .opacity(this.dimmed ? 0.42 : ringOpacityForState(this.liveState()))
        }

        Stack({ alignContent: Alignment.Center }) {
          this.content()
        }
        .width(this.avatarSize)
        .height(this.avatarSize)
        .borderRadius(99)
        .clip(true)
        .opacity(this.dimmed ? 0.55 : 1)
      }
      .width(this.outerSize())
      .height(this.outerSize())

      if (!isSpinningState(this.liveState()) || this.dimmed) {
        AvatarStatusBadge({
          state: this.dimmed ? 'offline' : this.state,
          badgeSize: this.badgeSize(),
          cutoutColor: this.cutoutColor
        })
          .translate({ x: 2, y: 2 })
      }
    }
    .width(this.outerSize())
    .height(this.outerSize())
  }
}

@ComponentV2
export struct AgentStatusAvatar {
  @Param state: string = 'idle';
  @Param agentIcon: Resource | undefined = undefined;
  @Param fallbackSymbol: Resource = AppIcons.AGENT;
  @Param fallbackImage: Resource | undefined = undefined;
  @Param avatarSize: number = 34;
  @Param cutoutColor: ResourceColor = appAccent.cardBg;
  @Param dimmed: boolean = false;

  private iconTintSurface(): ResourceColor {
    const s = normalizeAppLiveState(this.state);
    if (this.dimmed) {
      return appAccent.panelBg;
    }
    if (s === 'needs_you') {
      return $r('app.color.orca_question_tint');
    }
    return appAccent.tokenBg;
  }

  private fallbackGlyphColor(): ResourceColor {
    const s = normalizeAppLiveState(this.state);
    if (this.dimmed) {
      return $r('app.color.orca_muted');
    }
    if (s === 'needs_you') {
      return $r('app.color.orca_question');
    }
    if (s === 'error') {
      return $r('app.color.orca_destructive');
    }
    if (s === 'completed') {
      return $r('app.color.orca_done');
    }
    return appAccent.accent;
  }

  private innerIconSize(): number {
    return Math.max(16, Math.round(this.avatarSize * 0.6));
  }

  @Builder
  private avatarInner() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.agentIcon !== undefined) {
        Image(this.agentIcon)
          .width(this.innerIconSize())
          .height(this.innerIconSize())
          .objectFit(ImageFit.Contain)
      } else if (this.fallbackImage !== undefined) {
        Image(this.fallbackImage)
          .width(this.avatarSize >= 32 ? AppIconSize.LG : AppIconSize.MD)
          .height(this.avatarSize >= 32 ? AppIconSize.LG : AppIconSize.MD)
          .objectFit(ImageFit.Contain)
          .fillColor(this.fallbackGlyphColor())
      } else {
        SymbolGlyph(this.fallbackSymbol)
          .fontSize(this.avatarSize >= 32 ? AppIconSize.LG : AppIconSize.MD)
          .fontColor([this.fallbackGlyphColor()])
      }
    }
    .width(this.avatarSize)
    .height(this.avatarSize)
    .borderRadius(99)
    .backgroundColor(this.iconTintSurface())
  }

  build() {
    AgentStatusRingWrapper({
      state: this.state,
      avatarSize: this.avatarSize,
      cutoutColor: this.cutoutColor,
      dimmed: this.dimmed
    }) {
      this.avatarInner()
    }
  }
}
