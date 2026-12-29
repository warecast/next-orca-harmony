import { createHash } from 'node:crypto'
import { PUSH_DEFAULTS } from '@orca-cloud/push-contract/push-limits'
import { orcaDataStrings, type PushDelivery } from '../../delivery/push-delivery-message.js'
import { providerRetryAfter } from '../provider-retry-delay.js'
import type { PushProviderOutcome } from '../push-provider-outcome.js'
import type { HmsAccessTokenProvider } from './hms-access-token.js'
import {
  InMemoryHmsDailyQuotaStore,
  type HmsDailyQuotaStore,
  type HmsQuotaScope
} from './hms-daily-quota-store.js'

export type HmsPushType = 0 | 6 | 7

export type HmsRequest = {
  url: string
  accessToken: string
  pushType: HmsPushType
  body: string
}

export type HmsResponse = { status: number; body: string; retryAfterMs?: number }
export type HmsTransport = (request: HmsRequest) => Promise<HmsResponse>

export type HmsClientOptions = {
  projectId: string
  clientId?: string
  accessToken: HmsAccessTokenProvider
  transport: HmsTransport
  category?: string
  testMessage?: boolean
  redactContent?: boolean
  dailyLimitPerDevice?: number
  dailyLimitGlobal?: number
  nonAlertDailyLimitPerDevice?: number
  nonAlertDailyLimitGlobal?: number
  quotaStore?: HmsDailyQuotaStore
  now?: () => number
}

type HmsResponseBody = {
  code?: unknown
  msg?: unknown
}

export function hmsNotifyIdFor(collapseId: string): number {
  const parsed = Number.parseInt(collapseId.slice(0, 8), 16)
  if (!Number.isFinite(parsed)) return 1
  return Math.max(1, parsed & 0x7fffffff)
}

const SHANGHAI_OFFSET_MS = 8 * 60 * 60 * 1000

export function redactedHmsNotificationCopy(delivery: PushDelivery): { title: string; body: string } {
  if (delivery.orca.agentState === 'needs-input') {
    return {
      title: '任务等待审批',
      body: '你的工作区有操作待确认，点击前往 PodPilot 处理。'
    }
  }
  if (delivery.orca.agentState === 'finished' || delivery.orca.source === 'agent-task-complete') {
    return {
      title: '研发任务已完成',
      body: '你的工作区任务已完成，点击前往 PodPilot 查看结果。'
    }
  }
  if (
    delivery.orca.source === 'test' ||
    (delivery.orca.source === 'terminal-bell' &&
      delivery.orca.notificationSeq === 0 &&
      !delivery.orca.worktreeId &&
      !delivery.orca.paneKey)
  ) {
    return {
      title: 'PodPilot 推送测试',
      body: '离线推送通道已连通，点击返回应用。'
    }
  }
  return {
    title: 'PodPilot 任务提醒',
    body: '你的工作区有新动态，点击前往查看。'
  }
}

function shanghaiDayKey(nowMs: number): string {
  return new Date(nowMs + SHANGHAI_OFFSET_MS).toISOString().slice(0, 10)
}

const PODPILOT_LIVE_VIEW_ICON = 'live_view_orca_badge.png'

function liveViewCapsuleFor(
  phase: string,
  agentState: string | null
): { bgColor: string; title: string; content: string } {
  const normalizedPhase = phase.trim().toLowerCase()
  if (normalizedPhase === 'approval' || agentState === 'needs-input') {
    return { bgColor: '#FFEA580C', title: '待审批', content: '1' }
  }
  if (normalizedPhase === 'error' || normalizedPhase === 'failed') {
    return { bgColor: '#FFE40014', title: '异常', content: '!' }
  }
  if (
    normalizedPhase === 'completed' ||
    normalizedPhase === 'finished' ||
    normalizedPhase === 'done' ||
    agentState === 'finished'
  ) {
    return { bgColor: '#FF147638', title: '已完成', content: '0' }
  }
  return { bgColor: '#FF225BE3', title: '运行中', content: '1' }
}

export function hmsRevokePayload(input: {
  delivery: PushDelivery
  token: string
}): { pushType: 0; body: string } {
  return {
    pushType: 0,
    body: JSON.stringify({
      notifyId: hmsNotifyIdFor(input.delivery.collapseId),
      token: [input.token]
    })
  }
}

export function hmsMessagePayload(input: {
  delivery: PushDelivery
  token: string
  category: string
  testMessage: boolean
  redactContent?: boolean
  now?: number
}): { pushType: HmsPushType; body: string } {
  const { delivery } = input
  const now = input.now ?? Date.now()
  const ttl = Math.max(0, Math.ceil((delivery.expiresAt - now) / 1000))
  const pushOptions = {
    ttl,
    ...(input.testMessage ? { testMessage: true } : {})
  }
  const target = { token: [input.token] }
  const copy =
    input.redactContent === true
      ? redactedHmsNotificationCopy(delivery)
      : { title: delivery.title, body: delivery.body }

  if (delivery.orca.kind === 'live-view' && delivery.liveView) {
    const { liveView } = delivery
    const capsule = liveViewCapsuleFor(liveView.phase, delivery.orca.agentState)
    return {
      pushType: 7,
      body: JSON.stringify({
        payload: {
          activityId: liveView.activityId,
          event: liveView.event,
          operation: liveView.operation,
          version: liveView.version,
          ...(liveView.keepTime !== undefined ? { keepTime: liveView.keepTime } : {}),
          activityData: {
            notificationData: {
              type: 0,
              contentTitle: copy.title,
              contentText: [{ text: copy.body || copy.title }],
              clickAction: {
                actionType: 0,
                data: orcaDataStrings(delivery.orca)
              }
            },
            capsuleData: {
              type: 1,
              status: 1,
              icon: PODPILOT_LIVE_VIEW_ICON,
              bgColor: capsule.bgColor,
              title: capsule.title,
              content: capsule.content
            }
          }
        },
        target,
        pushOptions
      })
    }
  }

  if (delivery.orca.kind === 'dismiss') {
    return {
      pushType: 6,
      body: JSON.stringify({
        payload: {
          extraData: JSON.stringify({
            ...orcaDataStrings(delivery.orca),
            notifyId: String(hmsNotifyIdFor(delivery.collapseId))
          })
        },
        target,
        pushOptions
      })
    }
  }

  return {
    pushType: 0,
    body: JSON.stringify({
      payload: {
        notification: {
          category: input.category,
          title: copy.title,
          body: copy.body,
          notifyId: hmsNotifyIdFor(delivery.collapseId),
          clickAction: {
            actionType: 0,
            data: orcaDataStrings(delivery.orca)
          }
        }
      },
      target,
      pushOptions
    })
  }
}

function readHmsCode(body: string): string | undefined {
  try {
    const parsed = JSON.parse(body) as HmsResponseBody
    return typeof parsed.code === 'string' ? parsed.code : undefined
  } catch {
    return undefined
  }
}

function hashHmsToken(token: string): string {
  return createHash('sha256').update(token).digest('hex')
}

export class HmsClient {
  private readonly clientId?: string
  private readonly category: string
  private readonly testMessage: boolean
  private readonly redactContent: boolean
  private readonly dailyLimitPerDevice: number
  private readonly dailyLimitGlobal: number
  private readonly nonAlertDailyLimitPerDevice: number
  private readonly nonAlertDailyLimitGlobal: number
  private readonly quotaStore: HmsDailyQuotaStore
  private readonly now: () => number

  constructor(private readonly options: HmsClientOptions) {
    this.clientId = options.clientId?.trim() || undefined
    this.category = options.category ?? PUSH_DEFAULTS.hmsCategory
    this.testMessage = options.testMessage ?? false
    this.redactContent = options.redactContent ?? false
    this.dailyLimitPerDevice = options.dailyLimitPerDevice ?? 0
    this.dailyLimitGlobal = options.dailyLimitGlobal ?? 0
    this.nonAlertDailyLimitPerDevice = options.nonAlertDailyLimitPerDevice ?? 0
    this.nonAlertDailyLimitGlobal = options.nonAlertDailyLimitGlobal ?? 0
    this.quotaStore = options.quotaStore ?? new InMemoryHmsDailyQuotaStore()
    this.now = options.now ?? Date.now
  }

  private async releaseReservedQuota(
    reserved: boolean,
    dayKey: string,
    tokenHash: string,
    scope: HmsQuotaScope
  ): Promise<void> {
    if (!reserved) return
    try {
      await this.quotaStore.releaseQuota(dayKey, tokenHash, scope, this.now())
    } catch {
      // Preserve primary delivery outcome if quota rollback fails transiently.
    }
  }

  async send(delivery: PushDelivery, device: { token: string }): Promise<PushProviderOutcome> {
    const nowMs = this.now()
    if (delivery.expiresAt <= nowMs) {
      return { status: 'error', reason: 'expired' }
    }
    if (delivery.orca.kind === 'live-view' && !delivery.liveView) {
      return { status: 'error', reason: 'missing_live_view_payload', retryable: false }
    }
    const isAlertPush =
      delivery.orca.kind !== 'dismiss' &&
      delivery.orca.kind !== 'live-view' &&
      delivery.orca.kind !== 'badge'
    const scope: HmsQuotaScope = isAlertPush ? 'alert' : 'non-alert'
    const perDeviceLimit = isAlertPush
      ? this.dailyLimitPerDevice
      : this.nonAlertDailyLimitPerDevice
    const globalLimit = isAlertPush ? this.dailyLimitGlobal : this.nonAlertDailyLimitGlobal
    const dayKey = shanghaiDayKey(nowMs)
    const tokenHash = hashHmsToken(device.token)
    let reserved = false
    if (perDeviceLimit > 0 || globalLimit > 0) {
      const verdict = await this.quotaStore.reserveQuota(
        dayKey,
        tokenHash,
        scope,
        perDeviceLimit,
        globalLimit,
        nowMs
      )
      if (!verdict.allowed) {
        return { status: 'error', reason: verdict.reason, retryable: false }
      }
      reserved = true
    }
    let response: HmsResponse
    try {
      const accessToken = await this.options.accessToken.getToken()
      const now = this.now()
      if (delivery.expiresAt <= now) {
        await this.releaseReservedQuota(reserved, dayKey, tokenHash, scope)
        return { status: 'error', reason: 'expired' }
      }
      if (delivery.orca.kind === 'dismiss' && this.clientId) {
        const { pushType, body } = hmsRevokePayload({ delivery, token: device.token })
        response = await this.options.transport({
          url: `https://push-api.cloud.huawei.com/v1/${encodeURIComponent(this.clientId)}/messages:revoke`,
          accessToken,
          pushType,
          body
        })
      } else {
        const { pushType, body } = hmsMessagePayload({
          delivery,
          token: device.token,
          category: this.category,
          testMessage: this.testMessage,
          redactContent: this.redactContent,
          now
        })
        response = await this.options.transport({
          url: `https://push-api.cloud.huawei.com/v3/${encodeURIComponent(this.options.projectId)}/messages:send`,
          accessToken,
          pushType,
          body
        })
      }
    } catch (error) {
      await this.releaseReservedQuota(reserved, dayKey, tokenHash, scope)
      return {
        status: 'error',
        reason: error instanceof Error ? error.name : 'transport_failed',
        retryable: true
      }
    }

    const code = readHmsCode(response.body)
    if (response.status >= 200 && response.status < 300 && code === '80000000') {
      return { status: 'sent' }
    }
    await this.releaseReservedQuota(reserved, dayKey, tokenHash, scope)
    if (code === '80300007') {
      return { status: 'dead', reason: '80300007' }
    }
    if (code === '80200001' || code === '80200003' || response.status === 401) {
      this.options.accessToken.invalidate()
      return {
        status: 'error',
        reason: code ?? 'http_401',
        retryable: true,
        ...(response.retryAfterMs === undefined ? {} : { retryAfterMs: response.retryAfterMs })
      }
    }
    if (code === '80300002' || code === '80100003' || code === '80100027') {
      return { status: 'error', reason: code, retryable: false }
    }
    if (response.status === 429 || response.status >= 500 || code === '80300010') {
      const minBackoffMs = response.status === 429 || code === '80300010' ? 60_000 : 10_000
      return {
        status: 'error',
        reason: code ?? `http_${response.status}`,
        retryable: true,
        retryAfterMs: Math.max(minBackoffMs, response.retryAfterMs ?? 0)
      }
    }
    return {
      status: 'error',
      reason: code ?? `http_${response.status}`,
      retryable: false
    }
  }
}

export function createHmsFetchTransport(fetchImpl: typeof fetch = fetch): HmsTransport {
  return async (request) => {
    const response = await fetchImpl(request.url, {
      method: 'POST',
      headers: {
        authorization: `Bearer ${request.accessToken}`,
        'content-type': 'application/json',
        'push-type': String(request.pushType)
      },
      body: request.body,
      redirect: 'error',
      signal: AbortSignal.timeout(10_000)
    })
    return {
      status: response.status,
      body: await response.text(),
      retryAfterMs: providerRetryAfter(response.headers.get('retry-after') ?? undefined)
    }
  }
}
