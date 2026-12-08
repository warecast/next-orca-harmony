import type {
  MobileChatSubscriptionController,
  MobileStructuredChatControllerArgs,
  MobileNativeChatControllerArgs,
  OfficialE2eeV2Session,
  HarmonyE2eeV2SessionArgs,
  ParsedRelayHelloFrame,
  MobileDictationAnchor,
  DictationInsertResult
} from './orca-mobile-session-contracts'

export const MOBILE_PICKED_FILE_MAX_BYTES: number

export function mobileFileExtensionForMime(mime: string): string

export function mobilePickedFileFallbackName(mime: string, index: number): string

export function isPickedImageMime(mime: string | null | undefined): boolean

export function matchUiLocaleParts(parts: {
  language: string
  script?: string | null
  region?: string | null
}): string | null

export function normalizeUiLocaleTag(value: string | undefined): string | null

export function detectUiLanguage(
  preferences: readonly string[],
  source: 'native' | 'browser' | 'browser-fallback'
): {
  detectedTag: string | null
  status: 'supported' | 'unsupported' | 'unknown'
  locale: string
  source: 'native' | 'browser' | 'browser-fallback'
}

export function getMobileUiLocale(): string

export function isMethodNotFoundError(error: object | string | null | undefined): boolean

export function createMobileStructuredChatController(
  args: MobileStructuredChatControllerArgs
): MobileChatSubscriptionController

export function createMobileNativeChatController(
  args: MobileNativeChatControllerArgs
): MobileChatSubscriptionController

export function createOfficialE2eeV2Session(args: HarmonyE2eeV2SessionArgs): OfficialE2eeV2Session

export function relayConnectWebSocketUrl(baseUrl: string, relayHostId: string): string

export const RELAY_PHONE_AUTH_HEADER: string

export const RELAY_PHONE_E2EE_HELLO_HEADER: string

export function encodeRelayPhoneAuthHeader(credential: string): string

export function encodeRelayHelloHeaderValue(helloText: string): string

export function relayHostCloseReasonFrom(reason: string): string | null

export function parseOfficialRelayPhoneHello(rawJson: string): ParsedRelayHelloFrame | null

export function insertDictationText(
  draft: string,
  text: string,
  anchor: MobileDictationAnchor | null
): DictationInsertResult

export function splitDraftForDictation(
  draft: string,
  text: string,
  anchor: MobileDictationAnchor | null
): { before: string; after: string }
