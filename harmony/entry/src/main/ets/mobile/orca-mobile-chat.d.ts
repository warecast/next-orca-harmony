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

export type ChatTaskStatus = 'pending' | 'in_progress' | 'completed' | 'skipped' | 'failed'

export type NormalizedChatTask = {
  content: string
  label: string
  status: ChatTaskStatus
  activeForm?: string
}

export type NormalizedChatTaskList = {
  tasks: NormalizedChatTask[]
  completedCount: number
  explanation?: string
  planId?: string
}

export function normalizeChatTaskList(
  name: string,
  input: object | string | undefined
): NormalizedChatTaskList | null

export function isChatTaskListControlFrame(message: object): boolean

export type ChatStreamingRowSummary = {
  role: string
  text: string
  pending?: boolean
  hasTools?: boolean
}

export function deriveChatStreamingPreview(
  rows: readonly ChatStreamingRowSummary[],
  previewText: string,
  working: boolean,
  previewIsToolOutput: boolean
): string

export type ResolvedMarkdownFileLink = {
  relativePath: string
  line: number
  column: number
  isMarkdown: boolean
}

export function isMarkdownFilePath(filePath: string): boolean

export function extractHostFileLinkPath(rawUrl: string): string | null

export function resolveMarkdownFileLinkTarget(
  rawUrl: string,
  currentRelativePath: string,
  fromChatAttachment: boolean,
  workspaceRootPath?: string
): ResolvedMarkdownFileLink | null

export const AGENT_SESSION_SWITCH_PROVIDER_V2_CAPABILITY: string

export const AGENT_SESSION_STAGED_TARGET_SELECTION_V1_CAPABILITY: string

export const AGENT_SESSION_QUEUE_BATCH_LIVE_V1_CAPABILITY: string

export const AGENT_SESSION_USAGE_LIMIT_PHONE_RESUME_V1_CAPABILITY: string

export const AGENT_SESSION_SET_TARGET_SELECTION_METHOD: string

export const AGENT_SESSION_QUEUE_BATCH_METHOD: string

export const AGENT_SESSION_QUEUED_MESSAGE_SEND_METHOD: string

export const AGENT_SESSION_QUEUED_MESSAGE_DELETE_METHOD: string

export const AGENT_SESSION_QUEUED_MESSAGES_RESUME_METHOD: string

export const AGENT_SESSION_CANCEL_USAGE_LIMIT_CONTINUE_METHOD: string

export const AGENT_SESSION_RESUME_USAGE_LIMIT_CONTINUE_METHOD: string

export type TargetSelectionPermissionMode = 'own' | 'ask' | 'accept-edits' | 'auto' | 'full-access'

export type TargetSelectionPayload = {
  agent: string
  options?: Record<string, string>
  permissionMode?: TargetSelectionPermissionMode
}

export type QueueBatchEligibility = {
  eligible: boolean
  live: boolean
  block: string
}

export type UsageLimitContinueState = 'scheduled' | 'cancelled' | 'failed' | 'off'

export type ParsedUsageLimitContinue = {
  turnItemId: string
  resetsAt: number
  continueAt?: number
  limitedAccount?: string
  state: UsageLimitContinueState
  canCancel: boolean
  canResume: boolean
}

export type UsageLimitContinueRpcParams = {
  sessionId: string
  turnItemId: string
  resetsAt: number
}

export function buildTargetSelection(
  agent: string,
  options?: Record<string, string>,
  permissionMode?: string
): TargetSelectionPayload | null

export function setTargetSelectionRequest(
  sessionId: string,
  fence: number,
  targetSelection: TargetSelectionPayload | null,
  uuid: string
): Record<string, object | null>

export function buildTargetSelectionSendRequest(
  sessionId: string,
  fence: number,
  text: string,
  uuid: string,
  targetSelection: TargetSelectionPayload | null,
  attachments?: { path: string; previewUri: string }[],
  delivery?: 'queue-if-active'
): Record<string, object>

export function canSendQueueBatchLive(
  capabilities: string[],
  runningTurnId: string | null | undefined,
  queueSendsNext?: boolean
): boolean

export function evaluateQueueBatchEligibility(
  capabilities: string[],
  batchRevision: string | undefined,
  messageIds: string[],
  working: boolean,
  runningTurnId: string | null | undefined,
  queueSendsNext?: boolean,
  stopping?: boolean,
  promptOpen?: boolean,
  editing?: boolean,
  unavailable?: boolean
): QueueBatchEligibility

export function buildQueueBatchSendRequest(
  sessionId: string,
  fence: number,
  revision: string,
  messageIds: string[],
  uuid: string
): Record<string, object> | null

export function buildQueuedMessageSendRequest(
  sessionId: string,
  fence: number,
  messageId: string,
  uuid: string
): Record<string, object> | null

export function buildQueuedMessageDeleteRequest(
  sessionId: string,
  fence: number,
  messageId: string,
  uuid: string
): Record<string, object> | null

export function buildQueuedMessagesResumeRequest(
  sessionId: string,
  fence: number,
  uuid: string
): Record<string, object> | null

export function formatQueueBatchBlockReason(reason: string): string

export function parseUsageLimitContinueStatus(
  raw: object | null | undefined,
  capabilities: string[]
): ParsedUsageLimitContinue | null

export function usageLimitContinueMethod(enable: boolean): string

export function usageLimitContinueRequest(
  sessionId: string,
  turnItemId: string,
  resetsAt: number
): UsageLimitContinueRpcParams
