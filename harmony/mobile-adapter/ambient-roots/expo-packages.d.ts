/* oxlint-disable typescript/no-explicit-any, typescript/consistent-type-definitions */

declare module 'expo-crypto' {
  export function getRandomBytes(byteCount: number): Uint8Array
  export function randomUUID(): string
  export enum AESKeySize {
    AES128 = 128,
    AES192 = 192,
    AES256 = 256
  }
  export class AESEncryptionKey {
    static import(bytes: Uint8Array | string, encoding?: string): Promise<AESEncryptionKey>
    static generate(size?: AESKeySize): Promise<AESEncryptionKey>
    bytes(): Promise<Uint8Array>
    encoded(encoding: string): Promise<string>
  }
  export class AESSealedData {
    static fromCombined(bytes: Uint8Array | string): AESSealedData
    static fromParts(iv: Uint8Array, ciphertext: Uint8Array, tag?: Uint8Array): AESSealedData
    combined(encoding?: string): Promise<Uint8Array>
  }
  export function aesEncryptAsync(
    plaintext: Uint8Array | string,
    key: AESEncryptionKey,
    options?: Record<string, any>
  ): Promise<AESSealedData>
  export function aesDecryptAsync(
    sealed: AESSealedData,
    key: AESEncryptionKey,
    options?: Record<string, any>
  ): Promise<any>
}

declare module 'expo-secure-store' {
  export const WHEN_UNLOCKED_THIS_DEVICE_ONLY: string
  export type SecureStoreOptions = Record<string, any>
  export function getItemAsync(key: string, options?: SecureStoreOptions): Promise<string | null>
  export function setItemAsync(
    key: string,
    value: string,
    options?: SecureStoreOptions
  ): Promise<void>
  export function deleteItemAsync(key: string, options?: SecureStoreOptions): Promise<void>
}

declare module '@react-native-async-storage/async-storage' {
  const AsyncStorage: {
    getItem(key: string): Promise<string | null>
    setItem(key: string, value: string): Promise<void>
    removeItem(key: string): Promise<void>
    multiGet(keys: readonly string[]): Promise<readonly [string, string | null][]>
    multiSet(keyValuePairs: readonly [string, string][]): Promise<void>
    multiRemove(keys: readonly string[]): Promise<void>
    getAllKeys(): Promise<readonly string[]>
  }
  export default AsyncStorage
}

declare module 'expo-localization' {
  export function getLocales(): {
    languageTag: string
    languageCode?: string | null
    regionCode?: string | null
    textDirection?: 'ltr' | 'rtl' | null
  }[]
}

declare module 'expo-modules-core' {
  export type EventSubscription = { remove(): void }
  export function requireOptionalNativeModule<T = Record<string, unknown>>(name: string): T | null
  export class NativeModule<
    TEvents extends Record<string, (...args: never[]) => void> = Record<
      string,
      (...args: never[]) => void
    >
  > {
    addListener<K extends keyof TEvents>(eventName: K, listener: TEvents[K]): EventSubscription
  }
}

declare module 'expo-router' {
  export type Href =
    | string
    | {
        pathname: string
        params?: Record<string, string | number | undefined | (string | number | null)[]>
      }
  export const router: {
    push(href: Href, options?: any): void
    replace(href: Href, options?: any): void
    navigate(href: Href, options?: any): void
    dismissTo(href: Href, options?: any): void
    setParams(params: Record<string, any>): void
    back(): void
    canGoBack(): boolean
  }
  export function useFocusEffect(effect: () => void | (() => void)): void
  export function useRouter(): typeof router
  export function useLocalSearchParams<
    T extends Record<string, string | string[] | undefined> = Record<string, string | string[]>
  >(): T
  export function useGlobalSearchParams<
    T extends Record<string, string | string[] | undefined> = Record<string, string | string[]>
  >(): T
  export function useNavigation<T = Record<string, any>>(): T
}

declare module 'expo-clipboard' {
  export function setStringAsync(text: string): Promise<boolean>
  export function getStringAsync(): Promise<string>
  export function hasStringAsync(): Promise<boolean>
  export function hasImageAsync(): Promise<boolean>
  export function getImageAsync(options?: Record<string, any>): Promise<{
    data: string
    size: { width: number; height: number }
  } | null>
}

declare module 'expo-haptics' {
  export enum ImpactFeedbackStyle {
    Light = 'light',
    Medium = 'medium',
    Heavy = 'heavy'
  }
  export enum NotificationFeedbackType {
    Success = 'success',
    Warning = 'warning',
    Error = 'error'
  }
  export enum AndroidHaptics {
    Clock_Tick = 'clock-tick',
    Context_Click = 'context-click',
    Keyboard_Tap = 'keyboard-tap',
    Long_Press = 'long-press',
    Confirm = 'confirm',
    Reject = 'reject',
    Gesture_Start = 'gesture-start'
  }
  export function impactAsync(style?: ImpactFeedbackStyle): Promise<void>
  export function notificationAsync(type?: NotificationFeedbackType): Promise<void>
  export function selectionAsync(): Promise<void>
  export function performAndroidHapticsAsync(type: AndroidHaptics): Promise<void>
}

declare module 'expo-document-picker' {
  export type DocumentPickerAsset = {
    uri: string
    name: string
    size?: number
    mimeType?: string
  }
  export function getDocumentAsync(
    options?: Record<string, unknown>
  ): Promise<{ canceled: true; assets: null } | { canceled: false; assets: DocumentPickerAsset[] }>
}

declare module 'expo-file-system' {
  export const Paths: Record<string, any>
  export class Directory {
    constructor(...uris: unknown[])
    readonly exists: boolean
    readonly uri: string
    readonly name: string
    create(options?: Record<string, any>): void
    list(): File[]
    info(): { modificationTime?: number | null; size?: number | null; files?: any[] }
    delete(): void
    copySync(destination: File | Directory): void
    moveSync(destination: File | Directory): void
  }
  export class File {
    constructor(...uris: unknown[])
    readonly exists: boolean
    readonly size: number
    readonly uri: string
    readonly name: string
    readonly modificationTime: number
    readonly parentDirectory: Directory
    open(): any
    create(options?: Record<string, any>): void
    delete(): void
    writeSync(data: string | Uint8Array): void
    copySync(destination: File | Directory): void
    moveSync(destination: File | Directory): void
    base64(): Promise<string>
    text(): Promise<string>
    bytes(): Promise<Uint8Array>
  }
}

declare module 'expo-image-picker' {
  export type ImagePickerOptions = Record<string, any>
  export const UIImagePickerPreferredAssetRepresentationMode: Record<string, any>
  export type ImagePickerAsset = {
    uri: string
    fileName?: string | null
    fileSize?: number
    mimeType?: string
    width: number
    height: number
    base64?: string | null
  }
  export function launchImageLibraryAsync(
    options?: ImagePickerOptions
  ): Promise<{ canceled: true; assets: null } | { canceled: false; assets: ImagePickerAsset[] }>
  export function launchCameraAsync(
    options?: ImagePickerOptions
  ): Promise<{ canceled: true; assets: null } | { canceled: false; assets: ImagePickerAsset[] }>
  export function requestCameraPermissionsAsync(): Promise<{ granted: boolean }>
  export function requestMediaLibraryPermissionsAsync(): Promise<{ granted: boolean }>
}

declare module 'expo-constants' {
  const Constants: Record<string, any>
  export default Constants
}

declare module 'expo-keep-awake' {
  export function activateKeepAwakeAsync(tag?: string): Promise<void>
  export function deactivateKeepAwake(tag?: string): Promise<void>
}

declare module 'expo-network' {
  export const NetworkStateType: Record<string, any>
  export function getNetworkStateAsync(): Promise<Record<string, any>>
  export function getIpAddressAsync(): Promise<string>
  export function addNetworkStateListener(listener: (state: any) => void): { remove(): void }
}

declare module 'expo-notifications' {
  export const AndroidImportance: Record<string, any>
  export function addPushTokenListener(listener: (token: { data: string; type: string }) => void): {
    remove(): void
  }
  export const [
    addNotificationReceivedListener,
    addNotificationResponseReceivedListener,
    getPermissionsAsync,
    requestPermissionsAsync,
    setNotificationHandler,
    setNotificationChannelAsync,
    setBadgeCountAsync,
    getDevicePushTokenAsync
  ]: any[]
}

declare module '@orca/expo-two-way-audio' {
  export function addExpoTwoWayAudioEventListener(
    eventName: string,
    listener: (event: any) => void
  ): { remove(): void }
  export const [
    startRecording,
    stopRecording,
    toggleRecording,
    playAudio,
    setMuted,
    initialize,
    tearDown,
    requestMicrophonePermissionsAsync,
    speechFeed
  ]: any[]
}
