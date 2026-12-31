import { t } from '../i18n/harmony-i18n';
import { appAccent } from './AppAccentTheme';
import { appLifecycleBus } from '../transport/network-monitor';
import { BANNER_TRANSITION } from './AppMotion';
import { AppPillTone, AppToneColors, resolveAppPillColors } from './AppPrimitives';
import { AppRadius, AppShadow, AppSpacing, AppTypography } from './AppTheme';

export type AppLiveState =
  | 'working'
  | 'monitoring'
  | 'needs_you'
  | 'completed'
  | 'error'
  | 'idle'
  | 'offline';

export function normalizeAppLiveState(rawState: string): AppLiveState {
  const s = (rawState || '').trim().toLowerCase();
  if (
    s === 'working' ||
    s === 'running' ||
    s === 'streaming' ||
    s === 'thinking' ||
    s === 'tool_running' ||
    s === 'in_progress' ||
    s === 'unconfirmed'
  ) {
    return 'working';
  }
  if (s === 'monitoring' || s === 'watching') {
    return 'monitoring';
  }
  if (
    s === 'needs_you' ||
    s === 'needs-you' ||
    s === 'blocked' ||
    s === 'permission' ||
    s === 'waiting' ||
    s === 'waiting_approval' ||
    s === 'approval' ||
    s === 'question'
  ) {
    return 'needs_you';
  }
  if (s === 'completed' || s === 'done' || s === 'active' || s === 'connected' || s === 'ready') {
    return 'completed';
  }
  if (s === 'error' || s === 'failed' || s === 'auth-failed') {
    return 'error';
  }
  if (s === 'offline' || s === 'disconnected') {
    return 'offline';
  }
  return 'idle';
}

export function liveStateToPillTone(state: AppLiveState): AppPillTone {
  if (state === 'needs_you') {
    return 'question';
  }
  if (state === 'working') {
    return 'accent';
  }
  if (state === 'monitoring') {
    return 'purple';
  }
  if (state === 'completed') {
    return 'done';
  }
  if (state === 'error') {
    return 'destructive';
  }
  return 'muted';
}

export function resolveLiveStateColor(state: AppLiveState): ResourceColor {
  if (state === 'working') {
    return appAccent.accent;
  }
  if (state === 'monitoring') {
    return $r('app.color.orca_status_purple');
  }
  if (state === 'needs_you') {
    return $r('app.color.orca_question');
  }
  if (state === 'completed') {
    return $r('app.color.orca_done');
  }
  if (state === 'error') {
    return $r('app.color.orca_destructive');
  }
  if (state === 'offline') {
    return $r('app.color.orca_text_tertiary');
  }
  return $r('app.color.orca_muted');
}

export function defaultLiveStateLabel(state: AppLiveState): string {
  if (state === 'working') {
    return t('common.status.working');
  }
  if (state === 'monitoring') {
    return t('common.status.monitoring');
  }
  if (state === 'needs_you') {
    return t('common.status.needsYou');
  }
  if (state === 'completed') {
    return t('common.status.done');
  }
  if (state === 'error') {
    return t('common.status.error');
  }
  if (state === 'offline') {
    return t('common.status.offline');
  }
  return t('common.status.idle');
}

const WAVE_BAR_FRAMES: ReadonlyArray<ReadonlyArray<number>> = [
  [0.36, 0.94, 0.56],
  [0.88, 0.42, 0.96],
  [0.52, 0.96, 0.36],
  [0.94, 0.60, 0.78]
];

@ObservedV2
class SharedActivityPulseClock {
  @Trace waveStep: number = 0;
  @Trace haloExpanded: boolean = false;

  private waveSubscribers: number = 0;
  private haloSubscribers: number = 0;
  private waveTimerId: number = -1;
  private haloTimerId: number = -1;
  private lifecycleBound: boolean = false;
  private inForeground: boolean = true;
  private activeScrollCount: number = 0;
  private scrollResumeTimerId: number = -1;
  private readonly scrollListeners: Set<(scrolling: boolean) => void> = new Set();

  private emitScrollState(scrolling: boolean): void {
    this.scrollListeners.forEach((listener: (scrolling: boolean) => void) => {
      listener(scrolling);
    });
  }

  isScrolling(): boolean {
    return this.activeScrollCount > 0;
  }

  subscribeScroll(listener: (scrolling: boolean) => void): () => void {
    this.scrollListeners.add(listener);
    return (): void => {
      this.scrollListeners.delete(listener);
    };
  }

  private ensureLifecycleBound(): void {
    if (this.lifecycleBound) {
      return;
    }
    this.lifecycleBound = true;
    this.inForeground = !appLifecycleBus.isInBackground();
    appLifecycleBus.subscribe((fg: boolean) => {
      this.inForeground = fg;
      if (fg) {
        this.syncTimers();
      } else {
        this.stopAllTimers();
      }
    });
  }

  private stopAllTimers(): void {
    if (this.waveTimerId !== -1) {
      clearInterval(this.waveTimerId);
      this.waveTimerId = -1;
    }
    if (this.haloTimerId !== -1) {
      clearInterval(this.haloTimerId);
      this.haloTimerId = -1;
    }
  }

  private clearScrollResumeTimer(): void {
    if (this.scrollResumeTimerId !== -1) {
      clearTimeout(this.scrollResumeTimerId);
      this.scrollResumeTimerId = -1;
    }
  }

  private syncTimers(): void {
    if (!this.inForeground || this.activeScrollCount > 0) {
      this.stopAllTimers();
      return;
    }
    if (this.waveSubscribers > 0 && this.waveTimerId === -1) {
      this.waveTimerId = setInterval(() => {
        this.waveStep = (this.waveStep + 1) % WAVE_BAR_FRAMES.length;
      }, 750);
    } else if (this.waveSubscribers <= 0 && this.waveTimerId !== -1) {
      clearInterval(this.waveTimerId);
      this.waveTimerId = -1;
    }

    if (this.haloSubscribers > 0 && this.haloTimerId === -1) {
      this.haloTimerId = setInterval(() => {
        this.haloExpanded = !this.haloExpanded;
      }, 1800);
    } else if (this.haloSubscribers <= 0 && this.haloTimerId !== -1) {
      clearInterval(this.haloTimerId);
      this.haloTimerId = -1;
    }
  }

  notifyScrollStart(): void {
    const wasScrolling = this.activeScrollCount > 0;
    this.activeScrollCount++;
    this.clearScrollResumeTimer();
    this.stopAllTimers();
    if (!wasScrolling) {
      this.emitScrollState(true);
    }
    this.scrollResumeTimerId = setTimeout(() => {
      this.scrollResumeTimerId = -1;
      const prevScrolling = this.activeScrollCount > 0;
      this.activeScrollCount = 0;
      this.syncTimers();
      if (prevScrolling) {
        this.emitScrollState(false);
      }
    }, 1500);
  }

  notifyScrollStop(): void {
    const wasScrolling = this.activeScrollCount > 0;
    if (this.activeScrollCount > 0) {
      this.activeScrollCount--;
    }
    if (this.activeScrollCount === 0) {
      this.clearScrollResumeTimer();
      this.syncTimers();
      if (wasScrolling) {
        this.emitScrollState(false);
      }
    }
  }

  acquireWave(): void {
    this.ensureLifecycleBound();
    this.waveSubscribers++;
    this.syncTimers();
  }

  releaseWave(): void {
    if (this.waveSubscribers > 0) {
      this.waveSubscribers--;
    }
    this.syncTimers();
  }

  acquireHalo(): void {
    this.ensureLifecycleBound();
    this.haloSubscribers++;
    this.syncTimers();
  }

  releaseHalo(): void {
    if (this.haloSubscribers > 0) {
      this.haloSubscribers--;
    }
    this.syncTimers();
  }
}

const sharedActivityClock: SharedActivityPulseClock = new SharedActivityPulseClock();

export function notifyListScrollStart(): void {
  sharedActivityClock.notifyScrollStart();
}

export function notifyListScrollStop(): void {
  sharedActivityClock.notifyScrollStop();
}

export function isListScrolling(): boolean {
  return sharedActivityClock.isScrolling();
}

export function subscribeListScroll(listener: (scrolling: boolean) => void): () => void {
  return sharedActivityClock.subscribeScroll(listener);
}

@ComponentV2
export struct AppActivityGlyph {
  @Param state: AppLiveState = 'idle';
  @Param glyphSize: number = 14;
  @Param accentColor: ResourceColor | null = null;

  private readonly pulseClock: SharedActivityPulseClock = sharedActivityClock;
  private activeSlot: 'none' | 'wave' | 'halo' = 'none';
  private isVisibleOnScreen: boolean = false;

  aboutToAppear(): void {
    this.syncSubscription();
  }

  aboutToDisappear(): void {
    this.isVisibleOnScreen = false;
    this.releaseSubscription();
  }

  @Monitor('state')
  private onStateChanged(): void {
    this.syncSubscription();
  }

  private releaseSubscription(): void {
    if (this.activeSlot === 'wave') {
      this.pulseClock.releaseWave();
    } else if (this.activeSlot === 'halo') {
      this.pulseClock.releaseHalo();
    }
    this.activeSlot = 'none';
  }

  private syncSubscription(): void {
    const desired: 'none' | 'wave' | 'halo' = !this.isVisibleOnScreen
      ? 'none'
      : (this.state === 'working'
        ? 'wave'
        : (this.state === 'monitoring' || this.state === 'needs_you' ? 'halo' : 'none'));
    if (desired === this.activeSlot) {
      return;
    }
    this.releaseSubscription();
    if (desired === 'wave') {
      this.pulseClock.acquireWave();
    } else if (desired === 'halo') {
      this.pulseClock.acquireHalo();
    }
    this.activeSlot = desired;
  }

  private resolveColor(): ResourceColor {
    if (this.accentColor !== null) {
      return this.accentColor;
    }
    return resolveLiveStateColor(this.state);
  }

  private barWidth(): number {
    return Math.max(2, Math.round(this.glyphSize * 0.18));
  }

  private barGap(): number {
    return Math.max(1.5, Math.round(this.glyphSize * 0.12));
  }

  private barScale(barIndex: number): number {
    const frame = WAVE_BAR_FRAMES[this.pulseClock.waveStep % WAVE_BAR_FRAMES.length];
    return frame[barIndex] ?? 0.5;
  }

  private fullBarHeight(): number {
    return Math.max(4, Math.round(this.glyphSize * 0.88));
  }

  build() {
    if (this.state === 'working') {
      Row({ space: this.barGap() }) {
        Column()
          .width(this.barWidth())
          .height(this.fullBarHeight())
          .borderRadius(AppRadius.PILL)
          .backgroundColor(this.resolveColor())
          .scale({ y: this.barScale(0), centerY: '50%' })
          .animation({
            duration: 300,
            curve: Curve.EaseInOut,
            expectedFrameRateRange: { expected: 20, min: 15, max: 30 }
          })
        Column()
          .width(this.barWidth())
          .height(this.fullBarHeight())
          .borderRadius(AppRadius.PILL)
          .backgroundColor(this.resolveColor())
          .scale({ y: this.barScale(1), centerY: '50%' })
          .animation({
            duration: 300,
            curve: Curve.EaseInOut,
            expectedFrameRateRange: { expected: 20, min: 15, max: 30 }
          })
        Column()
          .width(this.barWidth())
          .height(this.fullBarHeight())
          .borderRadius(AppRadius.PILL)
          .backgroundColor(this.resolveColor())
          .scale({ y: this.barScale(2), centerY: '50%' })
          .animation({
            duration: 300,
            curve: Curve.EaseInOut,
            expectedFrameRateRange: { expected: 20, min: 15, max: 30 }
          })
      }
      .width(this.glyphSize)
      .height(this.glyphSize)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .onVisibleAreaChange([0.0], (isExpanding: boolean, currentRatio: number) => {
        const vis = isExpanding && currentRatio > 0;
        if (this.isVisibleOnScreen !== vis) {
          this.isVisibleOnScreen = vis;
          this.syncSubscription();
        }
      })
    } else if (this.state === 'monitoring' || this.state === 'needs_you') {
      Stack({ alignContent: Alignment.Center }) {
        Row()
          .width(this.glyphSize)
          .height(this.glyphSize)
          .borderRadius(99)
          .backgroundColor(this.resolveColor())
          .scale({
            x: this.pulseClock.haloExpanded ? 1 : 0.72,
            y: this.pulseClock.haloExpanded ? 1 : 0.72
          })
          .opacity(this.pulseClock.haloExpanded ? 0.16 : 0.34)
          .animation({
            duration: 650,
            curve: Curve.EaseInOut,
            expectedFrameRateRange: { expected: 20, min: 15, max: 30 }
          })
        Row()
          .width(Math.max(5, Math.round(this.glyphSize * 0.48)))
          .height(Math.max(5, Math.round(this.glyphSize * 0.48)))
          .borderRadius(99)
          .backgroundColor(this.resolveColor())
      }
      .width(this.glyphSize)
      .height(this.glyphSize)
      .onVisibleAreaChange([0.0], (isExpanding: boolean, currentRatio: number) => {
        const vis = isExpanding && currentRatio > 0;
        if (this.isVisibleOnScreen !== vis) {
          this.isVisibleOnScreen = vis;
          this.syncSubscription();
        }
      })
    } else if (this.state === 'completed') {
      SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
        .fontSize(this.glyphSize)
        .fontColor([this.resolveColor()])
    } else if (this.state === 'error') {
      SymbolGlyph($r('sys.symbol.exclamationmark_triangle_fill'))
        .fontSize(this.glyphSize)
        .fontColor([this.resolveColor()])
    } else if (this.state === 'offline') {
      Stack({ alignContent: Alignment.Center }) {
        Row()
          .width(Math.max(6, Math.round(this.glyphSize * 0.56)))
          .height(Math.max(6, Math.round(this.glyphSize * 0.56)))
          .borderRadius(99)
          .backgroundColor(Color.Transparent)
          .border({ width: 1.5, color: this.resolveColor() })
          .opacity(0.7)
      }
      .width(this.glyphSize)
      .height(this.glyphSize)
    } else {
      Stack({ alignContent: Alignment.Center }) {
        Row()
          .width(Math.max(6, Math.round(this.glyphSize * 0.54)))
          .height(Math.max(6, Math.round(this.glyphSize * 0.54)))
          .borderRadius(99)
          .backgroundColor(this.resolveColor())
          .opacity(0.55)
      }
      .width(this.glyphSize)
      .height(this.glyphSize)
    }
  }
}

@ComponentV2
export struct AppActivityPill {
  @Param state: AppLiveState = 'idle';
  @Param label: string = '';
  @Param solid: boolean = false;
  @Param compact: boolean = false;

  private resolvedLabel(): string {
    return this.label || defaultLiveStateLabel(this.state);
  }

  private pillColors(): AppToneColors {
    return resolveAppPillColors(liveStateToPillTone(this.state), this.solid);
  }

  build() {
    Row({ space: this.compact ? 4 : 5 }) {
      AppActivityGlyph({
        state: this.state,
        glyphSize: this.compact ? 11 : 13,
        accentColor: this.pillColors().fg
      })
      Text(this.resolvedLabel())
        .fontSize($r('app.float.orca_badge_size'))
        .lineHeight($r('app.float.orca_badge_line'))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.pillColors().fg)
        .flexShrink(1)
        .constraintSize({ minWidth: 0 })
        .maxLines(1)
        .maxFontScale(AppTypography.MAX_CHROME_SCALE)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .padding({
      left: this.compact ? 7 : 9,
      right: this.compact ? 7 : 9,
      top: this.compact ? 2.5 : 3.5,
      bottom: this.compact ? 2.5 : 3.5
    })
    .backgroundColor(this.pillColors().bg)
    .border({ width: 0.5, color: $r('app.color.orca_border') })
    .borderRadius(AppRadius.PILL)
    .alignItems(VerticalAlign.Center)
    .accessibilityGroup(true)
    .accessibilityText(this.resolvedLabel())
  }
}

@ComponentV2
export struct AppStreamingBanner {
  @Param visible: boolean = true;
  @Param state: AppLiveState = 'working';
  @Param label: string = '';
  @Param detail: string = '';
  @Param compact: boolean = false;

  private resolvedLabel(): string {
    if (this.label) {
      return this.label;
    }
    if (this.state === 'monitoring') {
      return t('common.status.monitoringProgress');
    }
    if (this.state === 'needs_you') {
      return t('common.status.waitingForInput');
    }
    return t('common.status.responding');
  }

  build() {
    if (this.visible) {
      Row({ space: AppSpacing.SM }) {
        AppActivityGlyph({
          state: this.state,
          glyphSize: this.compact ? 13 : 15
        })
        Text(this.resolvedLabel())
          .fontSize(this.compact ? $r('app.float.orca_meta_size') : $r('app.float.orca_rowsubtitle_size'))
          .lineHeight(this.compact ? $r('app.float.orca_meta_line') : $r('app.float.orca_rowsubtitle_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (this.detail) {
          Text(this.detail)
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_text_tertiary'))
            .flexShrink(1)
            .constraintSize({ maxWidth: '45%' })
            .maxLines(1)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .padding({
        left: this.compact ? AppSpacing.MD : 14,
        right: this.compact ? AppSpacing.MD : 14,
        top: this.compact ? 6 : 8,
        bottom: this.compact ? 6 : 8
      })
      .backgroundColor($r('app.color.orca_composer_surface'))
      .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
      .border({ width: 0.5, color: $r('app.color.orca_floating_border') })
      .borderRadius(AppRadius.PILL)
      .shadow(AppShadow.HAIRLINE)
      .alignItems(VerticalAlign.Center)
      .transition(BANNER_TRANSITION)
      .accessibilityGroup(true)
      .accessibilityText(this.detail ? `${this.resolvedLabel()} ${this.detail}` : this.resolvedLabel())
    }
  }
}
