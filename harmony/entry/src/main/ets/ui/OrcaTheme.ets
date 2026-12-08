import { BreakpointType } from '../navigation/Routes';

export class OrcaSpacing {
  static readonly XXS: number = 2;
  static readonly XS: number = 4;
  static readonly XSM: number = 6;
  static readonly SM: number = 8;
  static readonly MD: number = 12;
  static readonly LG: number = 16;
  static readonly LGX: number = 20;
  static readonly XL: number = 24;
  static readonly XXL: number = 32;
}

export class OrcaRadius {
  static readonly MARK: number = 4;
  static readonly TILE: number = 10;
  static readonly CONTROL: number = 12;
  static readonly SURFACE: number = 16;
  static readonly CARD: number = 20;
  static readonly FLOATING: number = 24;
  static readonly PILL: number = 999;
}

export class OrcaIconSize {
  static readonly XS: number = 12;
  static readonly SM: number = 14;
  static readonly MD: number = 16;
  static readonly LG: number = 18;
  static readonly XL: number = 20;
  static readonly XXL: number = 24;
}

export class OrcaTouch {
  static readonly MIN_TARGET: number = 48;
  static readonly ICON_BUTTON: number = 44;
  static readonly COMPACT_CHIP: number = 40;
}

export class OrcaFeedback {
  static readonly PRESSED_OPACITY: number = 0.72;
  static readonly DISABLED_OPACITY: number = 0.4;
}

export class OrcaTypography {
  static readonly MAX_CHROME_SCALE: number = 1.4;
}

export class OrcaShadow {
  static readonly HAIRLINE: ShadowOptions = {
    radius: 4,
    color: $r('app.color.orca_shadow_floating'),
    offsetX: 0,
    offsetY: 1
  };
  static readonly RAISED: ShadowOptions = {
    radius: 12,
    color: $r('app.color.orca_shadow_floating'),
    offsetX: 0,
    offsetY: 4
  };
  static readonly FLOATING: ShadowOptions = {
    radius: 20,
    color: $r('app.color.orca_shadow_floating'),
    offsetX: 0,
    offsetY: 6
  };
  static readonly FAB: ShadowOptions = {
    radius: 24,
    color: $r('app.color.orca_shadow_fab'),
    offsetX: 0,
    offsetY: 8
  };
}

export function concentricRadius(parentRadius: number, inset: number): number {
  return Math.max(OrcaRadius.MARK, parentRadius - inset);
}

export function contentMaxWidth(breakpoint: BreakpointType): Length {
  if (breakpoint === 'lg') {
    return 720;
  }
  if (breakpoint === 'md') {
    return 640;
  }
  return '100%';
}

export function horizontalInset(breakpoint: BreakpointType): number {
  return breakpoint === 'sm' ? OrcaSpacing.LG : OrcaSpacing.XL;
}

export function gridLanes(breakpoint: BreakpointType, inSplitPane: boolean = false): number {
  if (breakpoint === 'sm' || inSplitPane) {
    return 1;
  }
  return 2;
}

export function floatingTabBottomClearance(navIndicatorHeightVp: number): number {
  return 88 + navIndicatorHeightVp;
}

export function safeBottomInset(navIndicatorHeightVp: number, extra: number = OrcaSpacing.LG): number {
  return Math.max(extra, navIndicatorHeightVp + extra);
}
