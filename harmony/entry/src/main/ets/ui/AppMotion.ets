import { curves } from '@kit.ArkUI';

export const DURATION_FAST: number = 160;
export const DURATION_STANDARD: number = 220;
export const DURATION_PANEL: number = 240;

export const FLUID_CURVE: ICurve = curves.cubicBezierCurve(0.2, 0.0, 0.0, 1.0);
export const SPRING_SNAPPY: ICurve = curves.springMotion(0.22, 1.0);
export const SPRING_SMOOTH: ICurve = curves.springMotion(0.28, 1.0);
export const SPRING_BOUNCY: ICurve = curves.springMotion(0.28, 0.96);

export const INLINE_SWAP_TRANSITION: TransitionEffect = TransitionEffect.OPACITY
  .animation({ duration: DURATION_FAST, curve: FLUID_CURVE });

export const PANEL_TRANSITION: TransitionEffect = TransitionEffect.OPACITY
  .combine(TransitionEffect.translate({ y: 10 }))
  .animation({ duration: DURATION_PANEL, curve: FLUID_CURVE });

export const CARD_APPEAR_TRANSITION: TransitionEffect = TransitionEffect.OPACITY
  .combine(TransitionEffect.translate({ y: 6 }))
  .animation({ duration: DURATION_STANDARD, curve: FLUID_CURVE });

export const CONTROL_SWAP_TRANSITION: TransitionEffect = TransitionEffect.OPACITY
  .animation({ duration: DURATION_FAST, curve: FLUID_CURVE });

export const BANNER_TRANSITION: TransitionEffect = TransitionEffect.OPACITY
  .combine(TransitionEffect.translate({ y: 10 }))
  .animation({ duration: DURATION_STANDARD, curve: FLUID_CURVE });

export const TOP_BANNER_TRANSITION: TransitionEffect = TransitionEffect.OPACITY
  .combine(TransitionEffect.translate({ y: -8 }))
  .animation({ duration: DURATION_STANDARD, curve: FLUID_CURVE });

export const STEP_SLIDE_TRANSITION: TransitionEffect = TransitionEffect.OPACITY
  .combine(TransitionEffect.translate({ x: 12 }))
  .animation({ duration: DURATION_PANEL, curve: FLUID_CURVE });

export const SCRIM_TRANSITION: TransitionEffect = TransitionEffect.OPACITY
  .animation({ duration: DURATION_STANDARD, curve: Curve.EaseOut });

export const START_DRAWER_TRANSITION: TransitionEffect = TransitionEffect
  .move(TransitionEdge.START)
  .animation({ duration: DURATION_PANEL, curve: FLUID_CURVE });

export function appContextMenuOptions(): ContextMenuOptions {
  return {
    preview: MenuPreviewMode.IMAGE,
    hapticFeedbackMode: HapticFeedbackMode.ENABLED,
    backgroundBlurStyle: BlurStyle.COMPONENT_ULTRA_THICK
  };
}

export class AppMotion {
  static readonly DURATION_FAST: number = DURATION_FAST;
  static readonly DURATION_STANDARD: number = DURATION_STANDARD;
  static readonly DURATION_PANEL: number = DURATION_PANEL;
  static readonly FLUID_CURVE: ICurve = FLUID_CURVE;
  static readonly SPRING_SNAPPY: ICurve = SPRING_SNAPPY;
  static readonly SPRING_SMOOTH: ICurve = SPRING_SMOOTH;
  static readonly SPRING_BOUNCY: ICurve = SPRING_BOUNCY;
  static readonly INLINE_SWAP_TRANSITION: TransitionEffect = INLINE_SWAP_TRANSITION;
  static readonly PANEL_TRANSITION: TransitionEffect = PANEL_TRANSITION;
  static readonly CARD_APPEAR_TRANSITION: TransitionEffect = CARD_APPEAR_TRANSITION;
  static readonly CONTROL_SWAP_TRANSITION: TransitionEffect = CONTROL_SWAP_TRANSITION;
  static readonly BANNER_TRANSITION: TransitionEffect = BANNER_TRANSITION;
  static readonly TOP_BANNER_TRANSITION: TransitionEffect = TOP_BANNER_TRANSITION;
  static readonly STEP_SLIDE_TRANSITION: TransitionEffect = STEP_SLIDE_TRANSITION;
  static readonly SCRIM_TRANSITION: TransitionEffect = SCRIM_TRANSITION;
  static readonly START_DRAWER_TRANSITION: TransitionEffect = START_DRAWER_TRANSITION;
}
