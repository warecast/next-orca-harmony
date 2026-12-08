/* oxlint-disable typescript/no-explicit-any, typescript/consistent-type-definitions */
declare const __DEV__: boolean

interface WebSocket {
  send(data: string | ArrayBuffer | ArrayBufferView | Uint8Array | Blob): void
}

declare module 'react-native' {
  import type { Component, ComponentType, ReactNode, Ref } from 'react'

  export type ViewStyle = Record<string, any>
  export type TextStyle = Record<string, any>
  export type ImageStyle = Record<string, any>
  export type StyleProp<T> = T | readonly StyleProp<T>[] | false | null | undefined
  export type ColorValue = string
  export type ImageSourcePropType =
    | number
    | { uri?: string; [key: string]: any }
    | ImageSourcePropType[]
  export type LayoutRectangle = { x: number; y: number; width: number; height: number }
  export type Insets = { top?: number; left?: number; bottom?: number; right?: number }
  export type KeyboardTypeOptions = string
  export type ListRenderItem<ItemT = any> = (info: {
    item: ItemT
    index: number
    separators: any
  }) => ReactNode

  export type LayoutChangeEvent = {
    nativeEvent: { layout: LayoutRectangle }
  }
  export type GestureResponderEvent = {
    nativeEvent: {
      pageX: number
      pageY: number
      locationX: number
      locationY: number
      identifier: number
      timestamp: number
    }
    stopPropagation(): void
    preventDefault(): void
  }
  export type AccessibilityActionEvent = {
    nativeEvent: { actionName: string }
  }
  export type AccessibilityActionInfo = { name: string; label?: string }
  export type NativeSyntheticEvent<T> = { nativeEvent: T }
  export type NativeScrollEvent = {
    contentOffset: { x: number; y: number }
    contentSize: { width: number; height: number }
    layoutMeasurement: { width: number; height: number }
  }
  export type TextInputSelectionChangeEvent = NativeSyntheticEvent<{
    selection: { start: number; end: number }
  }>

  export type HostInstance = {
    measure: (
      callback: (
        x: number,
        y: number,
        width: number,
        height: number,
        pageX: number,
        pageY: number
      ) => void
    ) => void
    measureInWindow: (
      callback: (x: number, y: number, width: number, height: number) => void
    ) => void
    [key: string]: any
  }
  export type ScrollViewInstance = {
    scrollTo: (options: { x?: number; y?: number; animated?: boolean }) => void
    scrollToEnd: (options?: { animated?: boolean }) => void
    getScrollableNode: () => any
    getInnerViewNode: () => any
    measureInWindow: (
      callback: (x: number, y: number, width: number, height: number) => void
    ) => void
    [key: string]: any
  }

  export type ViewProps = {
    children?: ReactNode
    style?: StyleProp<ViewStyle>
    onLayout?: (event: LayoutChangeEvent) => void
    ref?: Ref<any>
    accessible?: boolean
    accessibilityLabel?: string
    accessibilityHint?: string
    accessibilityRole?: string
    accessibilityState?: Record<string, any>
    accessibilityValue?: Record<string, any>
    accessibilityActions?: AccessibilityActionInfo[]
    accessibilityElementsHidden?: boolean
    accessibilityViewIsModal?: boolean
    accessibilityLiveRegion?: 'none' | 'polite' | 'assertive'
    importantForAccessibility?: 'auto' | 'yes' | 'no' | 'no-hide-descendants'
    onAccessibilityAction?: (event: AccessibilityActionEvent) => void
    onAccessibilityEscape?: () => void
    'aria-modal'?: boolean
    testID?: string
    nativeID?: string
    pointerEvents?: 'auto' | 'none' | 'box-none' | 'box-only'
    collapsable?: boolean
    hitSlop?: Insets | number
    removeClippedSubviews?: boolean
    needsOffscreenAlphaCompositing?: boolean
    focusable?: boolean
    role?: string
  }
  export type TextProps = {
    children?: ReactNode
    style?: StyleProp<TextStyle>
    ref?: Ref<any>
    onLayout?: (event: LayoutChangeEvent) => void
    onTextLayout?: (event: NativeSyntheticEvent<{ lines: any[] }>) => void
    onPress?: (event: GestureResponderEvent) => void
    onLongPress?: (event: GestureResponderEvent) => void
    numberOfLines?: number
    ellipsizeMode?: 'head' | 'middle' | 'tail' | 'clip'
    selectable?: boolean
    allowFontScaling?: boolean
    maxFontSizeMultiplier?: number
    suppressHighlighting?: boolean
    pointerEvents?: 'auto' | 'none' | 'box-none' | 'box-only'
    accessible?: boolean
    accessibilityLabel?: string
    accessibilityRole?: string
    accessibilityState?: Record<string, any>
    accessibilityLiveRegion?: 'none' | 'polite' | 'assertive'
    accessibilityElementsHidden?: boolean
    importantForAccessibility?: 'auto' | 'yes' | 'no' | 'no-hide-descendants'
    testID?: string
    nativeID?: string
  }
  export type PressableStateCallbackType = { pressed: boolean }
  export type PressableProps = {
    children?: ReactNode | ((state: PressableStateCallbackType) => ReactNode)
    style?: StyleProp<ViewStyle> | ((state: PressableStateCallbackType) => StyleProp<ViewStyle>)
    ref?: Ref<any>
    onPress?: (event: GestureResponderEvent) => void
    onLongPress?: (event: GestureResponderEvent) => void
    onPressIn?: (event: GestureResponderEvent) => void
    onPressOut?: (event: GestureResponderEvent) => void
    onLayout?: (event: LayoutChangeEvent) => void
    onAccessibilityAction?: (event: AccessibilityActionEvent) => void
    delayLongPress?: number
    disabled?: boolean
    focusable?: boolean
    pointerEvents?: 'auto' | 'none' | 'box-none' | 'box-only'
    hitSlop?: Insets | number
    accessible?: boolean
    accessibilityLabel?: string
    accessibilityRole?: string
    accessibilityHint?: string
    accessibilityState?: Record<string, any>
    accessibilityValue?: Record<string, any>
    accessibilityLiveRegion?: 'none' | 'polite' | 'assertive'
    accessibilityActions?: AccessibilityActionInfo[]
    accessibilityElementsHidden?: boolean
    importantForAccessibility?: 'auto' | 'yes' | 'no' | 'no-hide-descendants'
    tabIndex?: number
    testID?: string
    android_ripple?: Record<string, any>
  }
  export type ScrollViewProps = {
    children?: ReactNode
    style?: StyleProp<ViewStyle>
    contentContainerStyle?: StyleProp<ViewStyle>
    onScroll?: (event: NativeSyntheticEvent<NativeScrollEvent>) => void
    onScrollToTop?: (event: NativeSyntheticEvent<NativeScrollEvent>) => void
    onScrollBeginDrag?: (event: NativeSyntheticEvent<NativeScrollEvent>) => void
    onScrollEndDrag?: (event: NativeSyntheticEvent<NativeScrollEvent>) => void
    onMomentumScrollBegin?: (event: NativeSyntheticEvent<NativeScrollEvent>) => void
    onMomentumScrollEnd?: (event: NativeSyntheticEvent<NativeScrollEvent>) => void
    persistentScrollbar?: boolean
    onContentSizeChange?: (w: number, h: number) => void
    onLayout?: (event: LayoutChangeEvent) => void
    ref?: Ref<ScrollViewInstance>
    horizontal?: boolean
    alwaysBounceHorizontal?: boolean
    showsVerticalScrollIndicator?: boolean
    showsHorizontalScrollIndicator?: boolean
    keyboardShouldPersistTaps?: boolean | 'always' | 'never' | 'handled'
    keyboardDismissMode?: 'none' | 'on-drag' | 'interactive'
    scrollEventThrottle?: number
    refreshControl?: ReactNode
    bounces?: boolean
    scrollEnabled?: boolean
    nestedScrollEnabled?: boolean
    contentInsetAdjustmentBehavior?: string
    automaticallyAdjustKeyboardInsets?: boolean
    accessibilityRole?: string
    testID?: string
  }
  export type TextInputProps = {
    value?: string
    defaultValue?: string
    onChangeText?: (text: string) => void
    onSelectionChange?: (event: TextInputSelectionChangeEvent) => void
    onFocus?: (event: NativeSyntheticEvent<Record<string, any>>) => void
    onBlur?: (event: NativeSyntheticEvent<Record<string, any>>) => void
    onSubmitEditing?: (event: NativeSyntheticEvent<{ text: string }>) => void
    onKeyPress?: (event: NativeSyntheticEvent<{ key: string }>) => void
    onContentSizeChange?: (
      event: NativeSyntheticEvent<{ contentSize: { width: number; height: number } }>
    ) => void
    onLayout?: (event: LayoutChangeEvent) => void
    style?: StyleProp<TextStyle>
    ref?: Ref<TextInputInstance>
    placeholder?: string
    placeholderTextColor?: ColorValue
    selectionColor?: ColorValue
    selection?: { start: number; end?: number }
    multiline?: boolean
    editable?: boolean
    autoFocus?: boolean
    autoCapitalize?: 'none' | 'sentences' | 'words' | 'characters'
    autoComplete?: string
    autoCorrect?: boolean
    spellCheck?: boolean
    keyboardType?: KeyboardTypeOptions
    returnKeyType?: string
    secureTextEntry?: boolean
    maxLength?: number
    selectTextOnFocus?: boolean
    blurOnSubmit?: boolean
    submitBehavior?: string
    accessibilityLabel?: string
    accessibilityHint?: string
    testID?: string
    inputAccessoryViewID?: string
    scrollEnabled?: boolean
    textAlignVertical?: 'auto' | 'top' | 'bottom' | 'center'
    underlineColorAndroid?: ColorValue
    allowFontScaling?: boolean
    maxFontSizeMultiplier?: number
    showSoftInputOnFocus?: boolean
    clearButtonMode?: string
  }
  export type FlatListProps<ItemT = any> = {
    data?: readonly ItemT[] | null
    renderItem?: ListRenderItem<ItemT>
    keyExtractor?: (item: ItemT, index: number) => string
    onLayout?: (event: LayoutChangeEvent) => void
    onScroll?: (event: NativeSyntheticEvent<NativeScrollEvent>) => void
    onContentSizeChange?: (w: number, h: number) => void
    [key: string]: any
  }
}
