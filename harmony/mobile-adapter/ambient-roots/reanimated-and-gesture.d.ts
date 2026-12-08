/* oxlint-disable typescript/no-explicit-any, typescript/consistent-type-definitions */

declare module 'react-native-reanimated' {
  import type { ComponentType } from 'react'
  import type { ViewProps, TextProps, ScrollViewProps, ScrollViewInstance } from 'react-native'
  export type SharedValue<T = any> = { value: T }
  export type DerivedValue<T = any> = { readonly value: T }
  export type AnimatedRef<T = any> = { current: T | null }
  export type CSSTransitionProperties<T = any> = Record<string, any>
  export enum ReduceMotion {
    System = 'system',
    Always = 'always',
    Never = 'never'
  }
  export const Easing: {
    bezier: (x1: number, y1: number, x2: number, y2: number) => any
    cubic: any
    linear: any
    inOut: (e: any) => any
    out: (e: any) => any
  }
  export function cubicBezier(x1: number, y1: number, x2: number, y2: number): any
  export function useSharedValue<T>(initialValue: T): SharedValue<T>
  export function useDerivedValue<T>(updater: () => T, deps?: any[]): DerivedValue<T>
  export function useAnimatedStyle(updater: () => Record<string, any>, deps?: any[]): any
  export function useAnimatedScrollHandler(
    handlers: ((event: any) => void) | Record<string, (event: any) => void>,
    deps?: any[]
  ): any
  export function useAnimatedRef<T = any>(): AnimatedRef<T>
  export function useAnimatedReaction<T>(
    prepare: () => T,
    react: (prepared: T, previous: T | null) => void,
    deps?: any[]
  ): void
  export function useFrameCallback(callback: (info: any) => void, autostart?: boolean): any
  export function withTiming<T>(
    toValue: T,
    config?: any,
    callback?: (finished?: boolean) => void
  ): T
  export function withSpring<T>(
    toValue: T,
    config?: any,
    callback?: (finished?: boolean) => void
  ): T
  export function cancelAnimation(sharedValue: SharedValue<any>): void
  export function interpolate(
    value: number,
    inputRange: readonly number[],
    outputRange: readonly number[],
    extrapolate?: any
  ): number
  export function interpolateColor(
    value: number,
    inputRange: readonly number[],
    outputRange: readonly string[]
  ): string
  export function measure(ref: AnimatedRef<any>): any
  export function scrollTo(ref: AnimatedRef<any>, x: number, y: number, animated: boolean): void
  export function runOnJS<T extends (...args: any[]) => any>(fn: T): T
  export function runOnUI<T extends (...args: any[]) => any>(fn: T): T
  export namespace Animated {
    export type SharedValue<T = any> = { value: T }
    export type ScrollView = ScrollViewInstance
    export const View: ComponentType<ViewProps>
    export const Text: ComponentType<TextProps>
    export const ScrollView: ComponentType<ScrollViewProps>
    export function createAnimatedComponent<T>(c: T): T
  }
  namespace AnimatedDefault {
    export type SharedValue<T = any> = { value: T }
    export type ScrollView = ScrollViewInstance
  }
  const AnimatedDefault: {
    View: ComponentType<ViewProps>
    Text: ComponentType<TextProps>
    ScrollView: ComponentType<ScrollViewProps>
    createAnimatedComponent: <T>(c: T) => T
  }
  export default AnimatedDefault
}

declare module 'react-native-safe-area-context' {
  import type { Context, ComponentType, ReactNode } from 'react'
  export type EdgeInsets = { top: number; right: number; bottom: number; left: number }
  export type Rect = { x: number; y: number; width: number; height: number }
  export function useSafeAreaInsets(): EdgeInsets
  export function useSafeAreaFrame(): Rect
  export const SafeAreaInsetsContext: Context<EdgeInsets | null>
  export const SafeAreaFrameContext: Context<Rect | null>
  export const SafeAreaView: ComponentType<{ children?: ReactNode; [key: string]: any }>
  export const SafeAreaProvider: ComponentType<{ children?: ReactNode; [key: string]: any }>
}

declare module 'react-native-gesture-handler' {
  import type { ComponentType, ReactNode } from 'react'
  export type LegacyComposedGesture = any
  export type GestureType = {
    onStart(cb: (event: any) => void): GestureType
    onUpdate(cb: (event: any) => void): GestureType
    onEnd(cb: (event: any, success: boolean) => void): GestureType
    onFinalize(cb: (event: any, success: boolean) => void): GestureType
    onBegin(cb: (event: any) => void): GestureType
    onTouchesDown(cb: (event: any, stateManager: any) => void): GestureType
    onTouchesMove(cb: (event: any, stateManager: any) => void): GestureType
    onTouchesUp(cb: (event: any, stateManager: any) => void): GestureType
    enabled(value: boolean): GestureType
    minDistance(value: number): GestureType
    activeOffsetY(value: number | [number, number]): GestureType
    activeOffsetX(value: number | [number, number]): GestureType
    failOffsetY(value: number | [number, number]): GestureType
    failOffsetX(value: number | [number, number]): GestureType
    simultaneousWithExternalGesture(...gestures: any[]): GestureType
    requireExternalGestureToFail(...gestures: any[]): GestureType
    blocksExternalGesture(...gestures: any[]): GestureType
    withRef(ref: any): GestureType
    runOnJS(value: boolean): GestureType
    activateAfterLongPress(ms: number): GestureType
    shouldCancelWhenOutside(value: boolean): GestureType
  }
  export const GestureDetector: ComponentType<{
    gesture: any
    touchAction?: string
    enableContextMenu?: boolean
    children?: ReactNode
  }>
  export const Gesture: {
    Pan: () => GestureType
    Tap: () => GestureType
    Pinch: () => GestureType
    Native: () => GestureType
    Simultaneous: (...gestures: any[]) => GestureType
    Race: (...gestures: any[]) => GestureType
  }
  export const GestureHandlerRootView: ComponentType<{ children?: ReactNode; [key: string]: any }>
}

declare module 'react-native-svg' {
  import type { ComponentType } from 'react'
  const Svg: ComponentType<Record<string, any>>
  export default Svg
  export const Path: ComponentType<Record<string, any>>
  export const Circle: ComponentType<Record<string, any>>
  export const Rect: ComponentType<Record<string, any>>
  export const Line: ComponentType<Record<string, any>>
  export const Polyline: ComponentType<Record<string, any>>
  export const Polygon: ComponentType<Record<string, any>>
  export const Ellipse: ComponentType<Record<string, any>>
  export const G: ComponentType<Record<string, any>>
  export const Defs: ComponentType<Record<string, any>>
  export const LinearGradient: ComponentType<Record<string, any>>
  export const Stop: ComponentType<Record<string, any>>
  export const Mask: ComponentType<Record<string, any>>
}
