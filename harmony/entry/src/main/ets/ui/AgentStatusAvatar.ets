import { appAccent } from './AppAccentTheme';
import { AppIcons } from './AppIcons';
import { appLifecycleBus } from '../transport/network-monitor';
import {
  AppLiveState,
  isListScrolling,
  normalizeAppLiveState,
  subscribeListScroll
} from './AppStatusIndicator';
import { AppIconSize } from './AppTheme';
import { PodPilotIconId, resolvePodPilotGlassMedia } from './icons/AppIconRegistry';
import { PodPilotIcon } from './icons/PodPilotIcon';

function isSpinningState(state: AppLiveState): boolean {
  return state === 'working' || state === 'monitoring';
}

function isBadgeVisibleState(state: AppLiveState): boolean {
  return state === 'needs_you' || state === 'error' || state === 'offline';
}

function ringColorForState(state: AppLiveState): ResourceColor {
  if (state === 'monitoring') {
    return $r('app.color.orca_status_purple');
  }
  if (state === 'working') {
    return appAccent.accent;
  }
  if (state === 'completed') {
    return appAccent.cardBorder;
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
    return 0.65;
  }
  if (state === 'completed') {
    return 0.7;
  }
  return 0.42;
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
    if (isBadgeVisibleState(this.liveState())) {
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
  @Param ringWidth: number = 2.0;
  @Param cutoutColor: ResourceColor = appAccent.cardBg;
  @Param dimmed: boolean = false;
  @BuilderParam content: () => void = this.emptyContent;

  @Local private spinAngle: number = 0;
  @Local private spinActive: boolean = false;
  private ringMounted: boolean = false;
  private isVisibleOnScreen: boolean = false;
  private inBackground: boolean = false;
  private scrollPaused: boolean = false;
  private unsubLifecycle: (() => void) | null = null;
  private unsubScroll: (() => void) | null = null;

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

  private spinAnimationParam(): AnimateParam {
    if (this.spinActive) {
      return {
        duration: 1400,
        curve: Curve.Linear,
        iterations: -1,
        expectedFrameRateRange: { expected: 30, min: 15, max: 30 }
      };
    }
    return { duration: 0 };
  }

  private stopSpin(): void {
    if (this.spinActive || this.spinAngle !== 0) {
      this.spinActive = false;
      this.spinAngle = 0;
    }
  }

  aboutToAppear(): void {
    this.inBackground = appLifecycleBus.isInBackground();
    this.scrollPaused = isListScrolling();
    this.unsubLifecycle = appLifecycleBus.subscribe((fg: boolean) => {
      const nextBg = !fg;
      if (this.inBackground !== nextBg) {
        this.inBackground = nextBg;
        this.syncSpin();
      }
    });
    this.unsubScroll = subscribeListScroll((scrolling: boolean) => {
      if (this.scrollPaused !== scrolling) {
        this.scrollPaused = scrolling;
        this.syncSpin();
      }
    });
  }

  aboutToDisappear(): void {
    if (this.unsubLifecycle) {
      this.unsubLifecycle();
      this.unsubLifecycle = null;
    }
    if (this.unsubScroll) {
      this.unsubScroll();
      this.unsubScroll = null;
    }
    this.isVisibleOnScreen = false;
    this.ringMounted = false;
    this.stopSpin();
  }

  @Monitor('state', 'dimmed')
  private onStateChanged(): void {
    this.syncSpin();
  }

  private syncSpin(): void {
    const shouldSpin =
      isSpinningState(this.liveState()) &&
      !this.dimmed &&
      this.ringMounted &&
      this.isVisibleOnScreen &&
      !this.inBackground &&
      !this.scrollPaused;
    if (shouldSpin && !this.spinActive) {
      this.spinActive = true;
      this.spinAngle = 360;
    } else if (!shouldSpin && this.spinActive) {
      this.stopSpin();
    }
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Stack({ alignContent: Alignment.Center }) {
        if (isSpinningState(this.liveState()) && !this.dimmed) {
          // Scope rotation animation strictly to .rotate() on this node so sibling layout updates cannot be captured into iterations: -1.
          Progress({ value: 26, total: 100, type: ProgressType.Ring })
            .rotate({ angle: this.spinAngle })
            .animation(this.spinAnimationParam())
            .width(this.outerSize())
            .height(this.outerSize())
            .color(ringColorForState(this.liveState()))
            .backgroundColor($r('app.color.orca_border'))
            .style({ strokeWidth: this.ringWidth, enableScanEffect: false })
            .onAppear(() => {
              this.ringMounted = true;
              this.syncSpin();
            })
            .onDisAppear(() => {
              this.ringMounted = false;
              this.stopSpin();
            })
        } else {
          Row()
            .width(this.outerSize())
            .height(this.outerSize())
            .borderRadius(99)
            .border({
              width: this.liveState() === 'needs_you' || this.liveState() === 'error' ? 1.6 : 1.2,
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

      if (isBadgeVisibleState(this.dimmed ? 'offline' : this.liveState())) {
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
    .onVisibleAreaChange([0.0], (isExpanding: boolean, currentRatio: number) => {
      const vis = isExpanding && currentRatio > 0;
      if (this.isVisibleOnScreen !== vis) {
        this.isVisibleOnScreen = vis;
        this.syncSpin();
      }
    })
  }
}

@ComponentV2
export struct AgentStatusAvatar {
  @Param state: string = 'idle';
  @Param agentIcon: Resource | undefined = undefined;
  @Param tintAgentIcon: boolean = false;
  @Param fallbackIconId: PodPilotIconId | null = 'agent_working';
  @Param fallbackSymbol: Resource = AppIcons.AGENT;
  @Param fallbackImage: Resource | undefined = undefined;
  @Param allowFallbackGlass: boolean = true;
  @Param avatarSize: number = 34;
  @Param cutoutColor: ResourceColor = appAccent.cardBg;
  @Param agentSurfaceBg: ResourceColor | null = null;
  @Param dimmed: boolean = false;

  private iconTintSurface(): ResourceColor {
    if (this.agentIcon !== undefined && this.agentSurfaceBg !== null) {
      return this.agentSurfaceBg;
    }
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

  private resolvedFallbackGlassMedia(): Resource | null {
    if (
      this.allowFallbackGlass &&
      this.agentIcon === undefined &&
      this.fallbackImage === undefined &&
      this.fallbackIconId !== null &&
      this.avatarSize >= 28
    ) {
      return resolvePodPilotGlassMedia(this.fallbackIconId);
    }
    return null;
  }

  private glassArtSize(): number {
    return Math.max(22, Math.round(this.avatarSize * 0.92));
  }

  @Builder
  private avatarInner() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.agentIcon !== undefined && this.tintAgentIcon) {
        Image(this.agentIcon)
          .width(this.innerIconSize())
          .height(this.innerIconSize())
          .objectFit(ImageFit.Contain)
          .renderMode(ImageRenderMode.Template)
          .fillColor(appAccent.accent)
      } else if (this.agentIcon !== undefined) {
        Image(this.agentIcon)
          .width(this.innerIconSize())
          .height(this.innerIconSize())
          .objectFit(ImageFit.Contain)
          .renderMode(ImageRenderMode.Original)
      } else if (this.fallbackImage !== undefined) {
        Image(this.fallbackImage)
          .width(this.avatarSize >= 32 ? AppIconSize.LG : AppIconSize.MD)
          .height(this.avatarSize >= 32 ? AppIconSize.LG : AppIconSize.MD)
          .objectFit(ImageFit.Contain)
          .renderMode(ImageRenderMode.Template)
          .fillColor(this.fallbackGlyphColor())
      } else if (this.resolvedFallbackGlassMedia() !== null) {
        Image(this.resolvedFallbackGlassMedia()!)
          .width(this.glassArtSize())
          .height(this.glassArtSize())
          .objectFit(ImageFit.Contain)
          .renderMode(ImageRenderMode.Original)
      } else if (this.fallbackIconId !== null) {
        PodPilotIcon({
          iconId: this.fallbackIconId,
          iconSize: this.avatarSize >= 32 ? AppIconSize.LG : AppIconSize.MD,
          iconColor: this.fallbackGlyphColor()
        })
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
