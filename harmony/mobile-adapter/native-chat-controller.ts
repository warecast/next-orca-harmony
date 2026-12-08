import type { RpcClient } from '../../mobile/src/transport/rpc/rpc-client-contract'
import {
  createNativeChatMerger,
  replaceList
} from '../../src/shared/native-chat/transcript/streaming/native-chat-merge'
import {
  applyMobileNativeChatStreamFrame,
  type MobileNativeChatStreamFrame
} from '../../mobile/src/session/native-chat/transcript/ingestion/mobile-native-chat-stream-frame'
import { buildNativeChatSubscriptionId } from '../../src/shared/native-chat/transcript/streaming/native-chat-stream-unsubscribe'
import { nativeChatSessionPageRead } from '../../mobile/src/session/native-chat/agent-session/mobile-native-chat-page-read-operations'
import type { NativeChatMessage } from '../../src/shared/native-chat/native-chat-types'
import type { NativeChatTranscriptPage } from '../../src/shared/native-chat/transcript/streaming/native-chat-transcript-frames'
import {
  isMethodNotFoundError,
  type MobileChatSubscriptionController
} from './structured-chat-controller'

const NATIVE_CHAT_INITIAL_LIMIT = 40
const NATIVE_CHAT_PAGE_SIZE = 60
const NATIVE_CHAT_MAX_MESSAGES = 2000

export type MobileNativeChatSnapshot = {
  messages: Record<string, object>[]
  hasMore: boolean
  status: string
  error?: string
}

export function createMobileNativeChatController(args: {
  client: RpcClient
  agent: string
  sessionId: string
  transcriptPath?: string
  subscriptionNonce: string
  onUpdate: (snapshot: MobileNativeChatSnapshot) => void
  onMethodNotFound: () => void
}): MobileChatSubscriptionController {
  const {
    client,
    agent,
    sessionId,
    transcriptPath,
    subscriptionNonce,
    onUpdate,
    onMethodNotFound
  } = args
  const merger = createNativeChatMerger()
  let limit = NATIVE_CHAT_INITIAL_LIMIT
  let beforeOffset: number | null = null
  let hasMore = false
  let snapshotSeen = false
  let ended = false
  let loadingEarlier = false
  let fallbackTriggered = false

  const close = client.subscribe(
    'nativeChat.subscribe',
    {
      agent,
      sessionId,
      limit,
      subscriptionId: buildNativeChatSubscriptionId(agent, sessionId, subscriptionNonce),
      capabilities: { transcriptPending: 1, transcriptSourceOrder: 1 },
      ...(transcriptPath ? { transcriptPath } : {})
    },
    (raw) => {
      if (ended) {
        return
      }
      const frame = raw as MobileNativeChatStreamFrame
      if (frame.type === 'error' && isMethodNotFoundError(raw) && !fallbackTriggered) {
        fallbackTriggered = true
        ended = true
        close()
        onMethodNotFound()
        return
      }
      const applied = applyMobileNativeChatStreamFrame({
        merger,
        frame,
        limit: NATIVE_CHAT_MAX_MESSAGES,
        replaceSnapshot: !snapshotSeen
      })
      if (applied.kind === 'ignored') {
        return
      }
      if (applied.kind === 'error') {
        onUpdate({
          messages: merger.list as unknown as Record<string, object>[],
          hasMore,
          status: 'error',
          error: applied.error
        })
        return
      }
      if (frame.type === 'snapshot' && !applied.pending) {
        snapshotSeen = true
      }
      if (applied.windowReplaced) {
        limit = NATIVE_CHAT_INITIAL_LIMIT
        beforeOffset = applied.beforeOffset ?? null
        hasMore = applied.hasMore ?? applied.messages.length >= NATIVE_CHAT_INITIAL_LIMIT
      } else {
        if (applied.hasMore != null) {
          hasMore = applied.hasMore
        }
        if (applied.beforeOffset != null) {
          beforeOffset = applied.beforeOffset
        }
        if (applied.cursorInvalidated) {
          beforeOffset = null
        }
      }
      onUpdate({
        messages: applied.messages as unknown as Record<string, object>[],
        hasMore,
        status: applied.pending ? 'awaiting-transcript' : 'ready'
      })
    }
  )

  return {
    loadEarlier: async () => {
      if (ended || loadingEarlier || !hasMore) {
        return false
      }
      const held = Math.max(limit, merger.list.length)
      const nextLimit = Math.min(held + NATIVE_CHAT_PAGE_SIZE, NATIVE_CHAT_MAX_MESSAGES)
      if (nextLimit <= held) {
        hasMore = false
        onUpdate({
          messages: merger.list as unknown as Record<string, object>[],
          hasMore: false,
          status: 'ready'
        })
        return false
      }
      loadingEarlier = true
      const pageLimit = nextLimit - held
      const capturedBefore = beforeOffset
      try {
        const response = await nativeChatSessionPageRead.request(
          client,
          {
            agent,
            sessionId,
            limit: capturedBefore === null ? nextLimit : pageLimit,
            capabilities: { transcriptSourceOrder: 1 },
            ...(capturedBefore === null ? {} : { beforeOffset: capturedBefore }),
            ...(transcriptPath ? { transcriptPath } : {})
          },
          { timeoutMs: 15_000, budgetSpansConnect: true }
        )
        if (ended || beforeOffset !== capturedBefore) {
          return false
        }
        const accepted = nativeChatSessionPageRead.interpret(response)
        const payload = accepted.accepted ? accepted.value : null
        if (payload === null || typeof payload !== 'object') {
          return false
        }
        const result = payload as Pick<NativeChatTranscriptPage, 'messages'> &
          Partial<Pick<NativeChatTranscriptPage, 'hasMore' | 'beforeOffset'>> & { error?: string }
        if (result.error || !Array.isArray(result.messages)) {
          return false
        }
        limit = nextLimit
        if (capturedBefore !== null && result.beforeOffset != null) {
          beforeOffset = result.beforeOffset
          replaceList(merger, [...(result.messages as NativeChatMessage[]), ...merger.list])
          hasMore =
            nextLimit < NATIVE_CHAT_MAX_MESSAGES &&
            (result.hasMore ?? result.messages.length >= pageLimit)
        } else {
          beforeOffset = result.beforeOffset ?? null
          replaceList(merger, result.messages as NativeChatMessage[])
          hasMore =
            nextLimit < NATIVE_CHAT_MAX_MESSAGES &&
            (result.hasMore ?? result.messages.length >= nextLimit)
        }
        onUpdate({
          messages: merger.list as unknown as Record<string, object>[],
          hasMore,
          status: 'ready'
        })
        return true
      } catch {
        return false
      } finally {
        loadingEarlier = false
      }
    },
    dispose: () => {
      if (ended) {
        return
      }
      ended = true
      close()
    }
  }
}
