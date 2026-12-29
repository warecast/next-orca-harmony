import { constants, generateKeyPairSync, verify } from 'node:crypto'
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { describe, expect, it } from 'vitest'
import { PushDeviceRegistrationRequestSchema } from '@orca-cloud/push-contract/device-registration-messages'
import { PushNotificationSchema } from '@orca-cloud/push-contract/send-messages'
import { HMS_DEFAULT_TOKEN_URI, loadPushConfig, type HmsCredentials } from '../../config.js'
import { openInMemoryPushDatabase } from '../../database/push-database.js'
import { buildPushDelivery, type PushDelivery } from '../../delivery/push-delivery-message.js'
import {
  HMS_TOKEN_REFRESH_EARLY_MS,
  HMS_TOKEN_TTL_SECONDS,
  HmsServiceAccountToken
} from './hms-access-token.js'
import { HmsClient, hmsMessagePayload, hmsNotifyIdFor, type HmsRequest } from './hms-client.js'
import { DatabaseHmsDailyQuotaStore } from './hms-daily-quota-store.js'

const RSA_KEYPAIR = generateKeyPairSync('rsa', {
  modulusLength: 2048,
  privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
  publicKeyEncoding: { type: 'spki', format: 'pem' }
})

const HMS_CREDENTIALS: HmsCredentials = {
  projectId: '104912345678901234',
  subAccount: '104912345678901234',
  keyId: 'hms-key-1',
  privateKeyPem: RSA_KEYPAIR.privateKey,
  tokenUri: HMS_DEFAULT_TOKEN_URI
}

const HMS_TOKEN = 'IQAAAACy0b1234567890abcdefghijklmnopqrstuvwxyz_:/+-0123456789'

function alertDelivery(overrides: Partial<PushDelivery> = {}): PushDelivery {
  return {
    ...buildPushDelivery({
      expiresAt: 1_700_000_300_000,
      registrationId: 'reg-hms-1',
      hostFingerprint: 'host-fp-1',
      notification: {
        notificationId: 'note-1',
        notificationSeq: 7,
        notificationEpoch: 'epoch-1',
        source: 'agent-task-complete',
        agentState: 'needs-input',
        title: 'Agent needs input',
        body: 'Approve the migration plan',
        worktreeId: 'wt-1',
        paneKey: 'pane-1'
      }
    }),
    ...overrides
  }
}

function liveViewDelivery(): PushDelivery {
  return buildPushDelivery({
    expiresAt: 1_700_000_300_000,
    registrationId: 'reg-hms-1',
    hostFingerprint: 'host-fp-1',
    notification: {
      kind: 'live-view',
      notificationId: 'lv-1',
      notificationSeq: 8,
      notificationEpoch: 'epoch-1',
      source: 'agent-task-complete',
      agentState: 'needs-input',
      title: 'Building project',
      body: 'Running tests (3/5)',
      liveView: {
        event: 'PROGRESS',
        operation: 1,
        activityId: 42,
        version: 3,
        phase: 'testing',
        keepTime: 120
      }
    }
  })
}

describe('HmsServiceAccountToken', () => {
  it('signs valid RS256 and PS256 JWTs, caches until 300s before expiry, and refreshes after invalidate', () => {
    let nowMs = 1_700_000_000_000
    const rs256 = new HmsServiceAccountToken(HMS_CREDENTIALS, () => nowMs)
    const token1 = rs256.getToken()
    const [headerB64 = '', payloadB64 = '', sigB64 = ''] = token1.split('.')
    expect(sigB64).toBeTruthy()

    const header = JSON.parse(Buffer.from(headerB64, 'base64url').toString('utf8')) as Record<
      string,
      unknown
    >
    const payload = JSON.parse(Buffer.from(payloadB64, 'base64url').toString('utf8')) as Record<
      string,
      unknown
    >
    expect(header).toEqual({ alg: 'RS256', kid: 'hms-key-1', typ: 'JWT' })
    expect(payload).toEqual({
      iss: HMS_CREDENTIALS.subAccount,
      aud: HMS_CREDENTIALS.tokenUri,
      iat: 1_700_000_000,
      exp: 1_700_000_000 + HMS_TOKEN_TTL_SECONDS
    })
    expect(
      verify(
        'sha256',
        Buffer.from(`${headerB64}.${payloadB64}`, 'utf8'),
        RSA_KEYPAIR.publicKey,
        Buffer.from(sigB64, 'base64url')
      )
    ).toBe(true)

    // Still cached just before the 300s early-refresh window.
    nowMs += HMS_TOKEN_TTL_SECONDS * 1000 - HMS_TOKEN_REFRESH_EARLY_MS - 1_000
    expect(rs256.getToken()).toBe(token1)

    // Enters the 300s early-refresh window -> re-mints.
    nowMs += 1_000
    const token2 = rs256.getToken()
    expect(token2).not.toBe(token1)

    // invalidate() forces an immediate re-mint on the next call.
    nowMs += 1_000
    rs256.invalidate()
    const token3 = rs256.getToken()
    expect(token3).not.toBe(token2)

    // Verify PS256 signature as well.
    const ps256 = new HmsServiceAccountToken(HMS_CREDENTIALS, () => nowMs, { algorithm: 'PS256' })
    const psToken = ps256.getToken()
    const [psHeaderB64 = '', psPayloadB64 = '', psSigB64 = ''] = psToken.split('.')
    expect(
      verify(
        'sha256',
        Buffer.from(`${psHeaderB64}.${psPayloadB64}`, 'utf8'),
        {
          key: RSA_KEYPAIR.publicKey,
          padding: constants.RSA_PKCS1_PSS_PADDING,
          saltLength: 32
        },
        Buffer.from(psSigB64, 'base64url')
      )
    ).toBe(true)
  })
})

describe('hmsMessagePayload', () => {
  it('encodes alert payload with push-type 0, category, notifyId, clickAction, ttl, and optional testMessage', () => {
    const delivery = alertDelivery()
    const encoded = hmsMessagePayload({
      delivery,
      token: HMS_TOKEN,
      category: 'WORK',
      testMessage: true,
      now: 1_700_000_000_000
    })
    expect(encoded.pushType).toBe(0)
    const body = JSON.parse(encoded.body) as {
      payload: {
        notification: {
          category: string
          title: string
          body: string
          notifyId: number
          clickAction: { actionType: number; data: Record<string, string> }
        }
      }
      target: { token: string[] }
      pushOptions: { ttl: number; testMessage?: boolean }
    }
    expect(body.target).toEqual({ token: [HMS_TOKEN] })
    expect(body.pushOptions).toEqual({ ttl: 300, testMessage: true })
    expect(body.payload.notification).toEqual({
      category: 'WORK',
      title: 'Agent needs input',
      body: 'Approve the migration plan',
      notifyId: hmsNotifyIdFor(delivery.collapseId),
      clickAction: {
        actionType: 0,
        data: {
          hostFingerprint: 'host-fp-1',
          paneKey: 'pane-1',
          worktreeId: 'wt-1',
          notificationId: 'note-1',
          notificationSeq: '7',
          notificationEpoch: 'epoch-1',
          source: 'agent-task-complete',
          agentState: 'needs-input'
        }
      }
    })
  })

  it('encodes live-view payload with push-type 7 and real HMS V3 notificationData + capsuleData fields', () => {
    const delivery = liveViewDelivery()
    const encoded = hmsMessagePayload({
      delivery,
      token: HMS_TOKEN,
      category: 'WORK',
      testMessage: false,
      now: 1_700_000_000_000
    })
    expect(encoded.pushType).toBe(7)
    const body = JSON.parse(encoded.body) as {
      payload: {
        activityId: number
        event: string
        operation: number
        version: number
        keepTime?: number
        activityData: {
          notificationData: {
            type: number
            contentTitle: string
            contentText: Array<{ text: string }>
            clickAction: { actionType: number; data: Record<string, string> }
          }
          capsuleData: {
            type: number
            status: number
            icon: string
            bgColor: string
            title: string
            content: string
          }
        }
      }
      target: { token: string[] }
      pushOptions: { ttl: number; testMessage?: boolean }
    }
    expect(body.target).toEqual({ token: [HMS_TOKEN] })
    expect(body.pushOptions).toEqual({ ttl: 300 })
    expect(body.payload.activityId).toBe(42)
    expect(body.payload.event).toBe('PROGRESS')
    expect(body.payload.operation).toBe(1)
    expect(body.payload.version).toBe(3)
    expect(body.payload.keepTime).toBe(120)
    expect(body.payload.activityData.notificationData.contentTitle).toBe('Building project')
    expect(body.payload.activityData.notificationData.contentText).toEqual([
      { text: 'Running tests (3/5)' }
    ])
    expect(body.payload.activityData.notificationData.clickAction).toEqual({
      actionType: 0,
      data: {
        kind: 'live-view',
        hostFingerprint: 'host-fp-1',
        notificationId: 'lv-1',
        notificationSeq: '8',
        notificationEpoch: 'epoch-1',
        source: 'agent-task-complete',
        agentState: 'needs-input'
      }
    })
    expect(body.payload.activityData.capsuleData).toEqual({
      type: 1,
      status: 1,
      icon: 'live_view_orca_badge.png',
      bgColor: '#FFEA580C',
      title: '待审批',
      content: '1'
    })

    const redactedLive = hmsMessagePayload({
      delivery: liveViewDelivery(),
      token: HMS_TOKEN,
      category: 'WORK',
      testMessage: false,
      redactContent: true,
      now: 1_700_000_000_000
    })
    const redactedBody = JSON.parse(redactedLive.body) as {
      payload: {
        activityData: {
          notificationData: { contentTitle: string; contentText: Array<{ text: string }> }
        }
      }
    }
    expect(redactedBody.payload.activityData.notificationData.contentTitle).toBe('任务等待审批')
    expect(redactedBody.payload.activityData.notificationData.contentText[0]?.text).not.toContain(
      'Running tests'
    )
  })

  it('encodes dismiss payload with push-type 6 and matching notifyId inside extraData', () => {
    const alert = alertDelivery()
    const dismiss = buildPushDelivery({
      expiresAt: 1_700_000_300_000,
      registrationId: 'reg-hms-1',
      hostFingerprint: 'host-fp-1',
      notification: {
        kind: 'dismiss',
        notificationId: 'note-1',
        notificationSeq: 7,
        notificationEpoch: 'epoch-1',
        source: 'agent-task-complete',
        agentState: null,
        title: 'Orca',
        body: ''
      }
    })
    const encoded = hmsMessagePayload({
      delivery: dismiss,
      token: HMS_TOKEN,
      category: 'WORK',
      testMessage: false,
      now: 1_700_000_000_000
    })
    expect(encoded.pushType).toBe(6)
    const parsed = JSON.parse(encoded.body) as { payload: { extraData: string } }
    const extra = JSON.parse(parsed.payload.extraData) as Record<string, string>
    expect(extra.kind).toBe('dismiss')
    expect(extra.notifyId).toBe(String(hmsNotifyIdFor(alert.collapseId)))
  })

  it('redacts plaintext title and body when redactContent is enabled while keeping routing metadata', () => {
    const needsInput = hmsMessagePayload({
      delivery: alertDelivery({ title: 'SecretRepo: rm -rf', body: 'Top secret prompt text' }),
      token: HMS_TOKEN,
      category: 'WORK',
      testMessage: false,
      redactContent: true,
      now: 1_700_000_000_000
    })
    const parsedNeedsInput = JSON.parse(needsInput.body) as {
      payload: {
        notification: {
          title: string
          body: string
          clickAction: { data: Record<string, string> }
        }
      }
    }
    expect(parsedNeedsInput.payload.notification.title).toBe('任务等待审批')
    expect(parsedNeedsInput.payload.notification.body).not.toContain('SecretRepo')
    expect(parsedNeedsInput.payload.notification.body).not.toContain('Top secret')
    expect(parsedNeedsInput.payload.notification.clickAction.data.hostFingerprint).toBe('host-fp-1')
    expect(parsedNeedsInput.payload.notification.clickAction.data.paneKey).toBe('pane-1')

    const finished = hmsMessagePayload({
      delivery: buildPushDelivery({
        expiresAt: 1_700_000_300_000,
        registrationId: 'reg-hms-1',
        hostFingerprint: 'host-fp-1',
        notification: {
          notificationSeq: 9,
          notificationEpoch: 'epoch-1',
          source: 'agent-task-complete',
          agentState: 'finished',
          title: 'Private project done',
          body: 'Finished private diff'
        }
      }),
      token: HMS_TOKEN,
      category: 'WORK',
      testMessage: false,
      redactContent: true,
      now: 1_700_000_000_000
    })
    const parsedFinished = JSON.parse(finished.body) as {
      payload: { notification: { title: string; body: string } }
    }
    expect(parsedFinished.payload.notification.title).toBe('研发任务已完成')
    expect(parsedFinished.payload.notification.body).not.toContain('Private')

    const testPush = hmsMessagePayload({
      delivery: buildPushDelivery({
        expiresAt: 1_700_000_300_000,
        registrationId: 'reg-hms-1',
        hostFingerprint: 'host-fp-1',
        notification: {
          notificationSeq: 0,
          notificationEpoch: 'epoch-test',
          source: 'terminal-bell',
          agentState: null,
          title: 'Test notification',
          body: ''
        }
      }),
      token: HMS_TOKEN,
      category: 'WORK',
      testMessage: false,
      redactContent: true,
      now: 1_700_000_000_000
    })
    const parsedTestPush = JSON.parse(testPush.body) as {
      payload: { notification: { title: string; body: string } }
    }
    expect(parsedTestPush.payload.notification.title).toBe('PodPilot 推送测试')
  })
})

describe('HmsClient', () => {
  it('maps 80000000 to sent, 80300007 to dead, and 80300002 to non-retryable error', async () => {
    const requests: HmsRequest[] = []
    let response = { status: 200, body: JSON.stringify({ code: '80000000', msg: 'Success' }) }
    const client = new HmsClient({
      projectId: HMS_CREDENTIALS.projectId,
      accessToken: { getToken: () => 'jwt-token', invalidate: () => undefined },
      transport: async (req) => {
        requests.push(req)
        return response
      },
      now: () => 1_700_000_000_000
    })

    expect(await client.send(alertDelivery(), { token: HMS_TOKEN })).toEqual({ status: 'sent' })
    expect(requests[0]?.url).toBe(
      `https://push-api.cloud.huawei.com/v3/${HMS_CREDENTIALS.projectId}/messages:send`
    )
    expect(requests[0]?.pushType).toBe(0)

    response = { status: 200, body: JSON.stringify({ code: '80300007', msg: 'Invalid token' }) }
    expect(await client.send(alertDelivery(), { token: HMS_TOKEN })).toEqual({
      status: 'dead',
      reason: '80300007'
    })

    response = { status: 200, body: JSON.stringify({ code: '80300002', msg: 'Invalid param' }) }
    expect(await client.send(alertDelivery(), { token: HMS_TOKEN })).toEqual({
      status: 'error',
      reason: '80300002',
      retryable: false
    })

    response = {
      status: 200,
      body: JSON.stringify({ code: '80100027', msg: 'Can not remote create the event of this type' })
    }
    expect(await client.send(liveViewDelivery(), { token: HMS_TOKEN })).toEqual({
      status: 'error',
      reason: '80100027',
      retryable: false
    })
  })

  it('invalidates cached token and marks retryable on 80200001 and 80200003', async () => {
    let invalidations = 0
    let code = '80200001'
    const client = new HmsClient({
      projectId: HMS_CREDENTIALS.projectId,
      accessToken: {
        getToken: () => 'jwt-token',
        invalidate: () => {
          invalidations += 1
        }
      },
      transport: async () => ({ status: 200, body: JSON.stringify({ code }) }),
      now: () => 1_700_000_000_000
    })

    expect(await client.send(alertDelivery(), { token: HMS_TOKEN })).toEqual({
      status: 'error',
      reason: '80200001',
      retryable: true
    })
    expect(invalidations).toBe(1)

    code = '80200003'
    expect(await client.send(alertDelivery(), { token: HMS_TOKEN })).toEqual({
      status: 'error',
      reason: '80200003',
      retryable: true
    })
    expect(invalidations).toBe(2)
  })

  it('returns retryable backoff on 429, 5xx, and 80300010', async () => {
    let response: { status: number; body: string; retryAfterMs?: number } = {
      status: 429,
      body: '{}',
      retryAfterMs: 90_000
    }
    const client = new HmsClient({
      projectId: HMS_CREDENTIALS.projectId,
      accessToken: { getToken: () => 'jwt-token', invalidate: () => undefined },
      transport: async () => response,
      now: () => 1_700_000_000_000
    })

    expect(await client.send(alertDelivery(), { token: HMS_TOKEN })).toEqual({
      status: 'error',
      reason: 'http_429',
      retryable: true,
      retryAfterMs: 90_000
    })

    response = { status: 200, body: JSON.stringify({ code: '80300010' }) }
    expect(await client.send(alertDelivery(), { token: HMS_TOKEN })).toEqual({
      status: 'error',
      reason: '80300010',
      retryable: true,
      retryAfterMs: 60_000
    })

    response = { status: 503, body: 'unavailable' }
    expect(await client.send(alertDelivery(), { token: HMS_TOKEN })).toEqual({
      status: 'error',
      reason: 'http_503',
      retryable: true,
      retryAfterMs: 10_000
    })
  })

  it('enforces per-device Asia/Shanghai daily alert quota, ignores failed attempts and dismiss, and resets next day', async () => {
    // 2026-12-26 23:55:00+08:00
    let nowMs = Date.parse('2026-12-26T23:55:00+08:00')
    let status = 200
    let body = JSON.stringify({ code: '80000000', msg: 'Success' })
    const client = new HmsClient({
      projectId: HMS_CREDENTIALS.projectId,
      accessToken: { getToken: () => 'jwt-token', invalidate: () => undefined },
      transport: async () => ({ status, body }),
      redactContent: true,
      dailyLimitPerDevice: 2,
      now: () => nowMs
    })

    const makeAlert = () => alertDelivery({ expiresAt: nowMs + 300_000 })
    // Failed transient attempt must not burn quota
    status = 503
    body = 'unavailable'
    expect((await client.send(makeAlert(), { token: HMS_TOKEN })).status).toBe('error')

    status = 200
    body = JSON.stringify({ code: '80000000', msg: 'Success' })
    expect(await client.send(makeAlert(), { token: HMS_TOKEN })).toEqual({ status: 'sent' })
    expect(await client.send(makeAlert(), { token: HMS_TOKEN })).toEqual({ status: 'sent' })
    expect(await client.send(makeAlert(), { token: HMS_TOKEN })).toEqual({
      status: 'error',
      reason: 'hms_daily_limit_exceeded',
      retryable: false
    })

    // Dismiss (push-type 6) is exempt from daily alert quota
    const dismiss = buildPushDelivery({
      expiresAt: nowMs + 300_000,
      registrationId: 'reg-hms-1',
      hostFingerprint: 'host-fp-1',
      notification: {
        kind: 'dismiss',
        notificationSeq: 10,
        notificationEpoch: 'epoch-1',
        source: 'agent-task-complete',
        agentState: null,
        title: '',
        body: ''
      }
    })
    expect(await client.send(dismiss, { token: HMS_TOKEN })).toEqual({ status: 'sent' })

    // Advance 10 minutes into 2026-12-27 00:05:00+08:00 -> quota resets
    nowMs += 10 * 60_000
    expect(await client.send(makeAlert(), { token: HMS_TOKEN })).toEqual({ status: 'sent' })
  })

  it('uses Huawei v1 messages:revoke for dismiss when clientId is configured and falls back to push-type 6 otherwise', async () => {
    const requests: Array<{ url: string; pushType: number; body: string }> = []
    const transport = async (req: { url: string; pushType: number; body: string }) => {
      requests.push(req)
      return { status: 200, body: JSON.stringify({ code: '80000000', msg: 'Success' }) }
    }
    const dismiss = buildPushDelivery({
      expiresAt: 1_700_000_300_000,
      registrationId: 'reg-hms-1',
      hostFingerprint: 'host-fp-1',
      notification: {
        kind: 'dismiss',
        notificationId: 'note-1',
        notificationSeq: 8,
        notificationEpoch: 'epoch-1',
        source: 'agent-task-complete',
        agentState: null,
        title: '',
        body: ''
      }
    })
    const expectedNotifyId = hmsNotifyIdFor(alertDelivery().collapseId)

    const withClientId = new HmsClient({
      projectId: HMS_CREDENTIALS.projectId,
      clientId: '6917000000000000001',
      accessToken: { getToken: () => 'jwt-token', invalidate: () => undefined },
      transport,
      now: () => 1_700_000_000_000
    })
    expect(await withClientId.send(dismiss, { token: HMS_TOKEN })).toEqual({ status: 'sent' })
    expect(requests[0]?.url).toBe(
      'https://push-api.cloud.huawei.com/v1/6917000000000000001/messages:revoke'
    )
    expect(requests[0]?.pushType).toBe(0)
    expect(JSON.parse(requests[0]?.body ?? '{}')).toEqual({
      notifyId: expectedNotifyId,
      token: [HMS_TOKEN]
    })

    const withoutClientId = new HmsClient({
      projectId: HMS_CREDENTIALS.projectId,
      accessToken: { getToken: () => 'jwt-token', invalidate: () => undefined },
      transport,
      now: () => 1_700_000_000_000
    })
    expect(await withoutClientId.send(dismiss, { token: HMS_TOKEN })).toEqual({ status: 'sent' })
    expect(requests[1]?.url).toBe(
      `https://push-api.cloud.huawei.com/v3/${HMS_CREDENTIALS.projectId}/messages:send`
    )
    expect(requests[1]?.pushType).toBe(6)
  })
})

describe('HMS config & contract validation', () => {
  const baseEnv: NodeJS.ProcessEnv = {
    ORCA_PUSH_PUBLIC_URL: 'https://push.onorca.dev',
    ORCA_PUSH_FCM_PROJECT_ID: 'onorca-cloud'
  }

  it('parses HMS service account JSON, validates Huawei HTTPS token URI, and enforces all-or-nothing', () => {
    const config = loadPushConfig({
      ...baseEnv,
      ORCA_PUSH_HMS_CLIENT_ID: '6917000000000000001',
      ORCA_PUSH_HMS_SERVICE_ACCOUNT_JSON: JSON.stringify({
        project_id: HMS_CREDENTIALS.projectId,
        sub_account: HMS_CREDENTIALS.subAccount,
        key_id: HMS_CREDENTIALS.keyId,
        private_key: HMS_CREDENTIALS.privateKeyPem,
        token_uri: HMS_DEFAULT_TOKEN_URI
      })
    })
    expect(config.hms?.projectId).toBe(HMS_CREDENTIALS.projectId)
    expect(config.hmsClientId).toBe('6917000000000000001')
    expect(config.hmsCategory).toBe('WORK')
    expect(config.hmsTestMessage).toBe(false)
    expect(config.hmsRedactContent).toBe(true)
    expect(config.hmsDailyLimitPerDevice).toBe(30)

    // Supports HMS-only deployment (no FCM project ID) and service account JSON file path
    const tempDir = mkdtempSync(join(tmpdir(), 'orca-hms-config-'))
    try {
      const saPath = join(tempDir, 'hms-sa.json')
      writeFileSync(
        saPath,
        JSON.stringify({
          project_id: HMS_CREDENTIALS.projectId,
          sub_account: HMS_CREDENTIALS.subAccount,
          key_id: HMS_CREDENTIALS.keyId,
          private_key: HMS_CREDENTIALS.privateKeyPem,
          token_uri: HMS_DEFAULT_TOKEN_URI
        })
      )
      const hmsOnly = loadPushConfig({
        ORCA_PUSH_PUBLIC_URL: 'https://push.example.com',
        ORCA_PUSH_HMS_SERVICE_ACCOUNT_JSON: saPath,
        ORCA_PUSH_HMS_REDACT_CONTENT: 'false',
        ORCA_PUSH_HMS_DAILY_LIMIT_PER_DEVICE: '50',
        ORCA_PUSH_HMS_DAILY_LIMIT_GLOBAL: '5000'
      })
      expect(hmsOnly.fcmProjectId).toBeUndefined()
      expect(hmsOnly.hms?.projectId).toBe(HMS_CREDENTIALS.projectId)
      expect(hmsOnly.hmsRedactContent).toBe(false)
      expect(hmsOnly.hmsDailyLimitPerDevice).toBe(50)
      expect(hmsOnly.hmsDailyLimitGlobal).toBe(5000)
    } finally {
      rmSync(tempDir, { recursive: true, force: true })
    }

    expect(() =>
      loadPushConfig({
        ORCA_PUSH_PUBLIC_URL: 'https://push.example.com'
      })
    ).toThrow(/At least one push provider/)

    expect(() =>
      loadPushConfig({
        ...baseEnv,
        ORCA_PUSH_HMS_PROJECT_ID: HMS_CREDENTIALS.projectId
      })
    ).toThrow(/configured together/)

    expect(() =>
      loadPushConfig({
        ...baseEnv,
        ORCA_PUSH_HMS_PROJECT_ID: HMS_CREDENTIALS.projectId,
        ORCA_PUSH_HMS_SUB_ACCOUNT: HMS_CREDENTIALS.subAccount,
        ORCA_PUSH_HMS_KEY_ID: HMS_CREDENTIALS.keyId,
        ORCA_PUSH_HMS_PRIVATE_KEY: HMS_CREDENTIALS.privateKeyPem,
        ORCA_PUSH_HMS_TOKEN_URI: 'https://evil.example.com/oauth2/v3/token'
      })
    ).toThrow(/Huawei domain/)
  })

  it('validates harmony registration and live-view notification contracts', () => {
    expect(
      PushDeviceRegistrationRequestSchema.safeParse({
        v: 1,
        deviceId: 'dev-1',
        platform: 'harmony',
        token: HMS_TOKEN,
        liveView: { enabled: true, activityId: 42 }
      }).success
    ).toBe(true)

    expect(
      PushDeviceRegistrationRequestSchema.safeParse({
        v: 1,
        deviceId: 'dev-1',
        platform: 'harmony',
        token: HMS_TOKEN,
        apnsEnvironment: 'production'
      }).success
    ).toBe(false)

    expect(
      PushDeviceRegistrationRequestSchema.safeParse({
        v: 1,
        deviceId: 'dev-1',
        platform: 'android',
        token: 'cQ1abcDEF_gh:APA91bZZ-zz0123456789abcdefghijklmnopqrstuvwxyz',
        liveView: { enabled: true }
      }).success
    ).toBe(false)

    expect(
      PushNotificationSchema.safeParse({
        kind: 'live-view',
        notificationSeq: 1,
        notificationEpoch: 'epoch-1',
        source: 'agent-task-complete',
        agentState: 'needs-input',
        title: 'Working',
        body: 'Step 1',
        liveView: {
          event: 'PROGRESS',
          operation: 0,
          activityId: 100,
          version: 1,
          phase: 'running'
        }
      }).success
    ).toBe(true)

      expect(
      PushNotificationSchema.safeParse({
        kind: 'live-view',
        notificationSeq: 1,
        notificationEpoch: 'epoch-1',
        source: 'agent-task-complete',
        agentState: 'needs-input',
        title: 'Working',
        body: 'Step 1'
      }).success
    ).toBe(false)
  })

  it('persists per-token and global HMS daily quotas across restarts and blocks registrationId rotation bypass', async () => {
    const db = await openInMemoryPushDatabase()
    try {
      let transportCalls = 0
      const transport = async () => {
        transportCalls += 1
        return { status: 200, body: JSON.stringify({ code: '80000000', msg: 'Success' }) }
      }
      const now = () => 1_700_000_000_000

      const clientBeforeRestart = new HmsClient({
        projectId: HMS_CREDENTIALS.projectId,
        accessToken: { getToken: () => 'jwt-token', invalidate: () => undefined },
        transport,
        dailyLimitPerDevice: 2,
        dailyLimitGlobal: 3,
        quotaStore: new DatabaseHmsDailyQuotaStore(db),
        now
      })

      expect(await clientBeforeRestart.send(alertDelivery({ registrationId: 'reg-a' }), { token: HMS_TOKEN })).toEqual({
        status: 'sent'
      })

      // Simulated service restart reusing the same SQLite database + rotated registrationId for the same HMS token
      const clientAfterRestart = new HmsClient({
        projectId: HMS_CREDENTIALS.projectId,
        accessToken: { getToken: () => 'jwt-token', invalidate: () => undefined },
        transport,
        dailyLimitPerDevice: 2,
        dailyLimitGlobal: 3,
        quotaStore: new DatabaseHmsDailyQuotaStore(db),
        now
      })

      expect(await clientAfterRestart.send(alertDelivery({ registrationId: 'reg-b' }), { token: HMS_TOKEN })).toEqual({
        status: 'sent'
      })
      expect(await clientAfterRestart.send(alertDelivery({ registrationId: 'reg-c' }), { token: HMS_TOKEN })).toEqual({
        status: 'error',
        reason: 'hms_daily_limit_exceeded',
        retryable: false
      })

      // A second distinct token succeeds until global daily limit (3) is reached, then trips global circuit breaker
      const secondToken = `${HMS_TOKEN}-second`
      const thirdToken = `${HMS_TOKEN}-third`
      expect(await clientAfterRestart.send(alertDelivery({ registrationId: 'reg-d' }), { token: secondToken })).toEqual({
        status: 'sent'
      })
      expect(await clientAfterRestart.send(alertDelivery({ registrationId: 'reg-e' }), { token: thirdToken })).toEqual({
        status: 'error',
        reason: 'hms_global_daily_limit_exceeded',
        retryable: false
      })
      expect(transportCalls).toBe(3)
    } finally {
      await db.close()
    }
  })

  it('atomically reserves HMS quota under concurrency, releases on failed send, and caps non-alert pushes', async () => {
    const db = await openInMemoryPushDatabase()
    try {
      let sentAttempts = 0
      const client = new HmsClient({
        projectId: HMS_CREDENTIALS.projectId,
        accessToken: { getToken: () => 'jwt-token', invalidate: () => undefined },
        transport: async () => {
          sentAttempts += 1
          await new Promise((resolve) => setTimeout(resolve, 10))
          return { status: 200, body: JSON.stringify({ code: '80000000', msg: 'Success' }) }
        },
        dailyLimitPerDevice: 3,
        dailyLimitGlobal: 10,
        nonAlertDailyLimitPerDevice: 1,
        nonAlertDailyLimitGlobal: 2,
        quotaStore: new DatabaseHmsDailyQuotaStore(db),
        now: () => 1_700_000_000_000
      })

      const outcomes = await Promise.all(
        Array.from({ length: 15 }, (_, idx) =>
          client.send(alertDelivery({ registrationId: `reg-${idx}` }), { token: HMS_TOKEN })
        )
      )
      expect(outcomes.filter((o) => o.status === 'sent')).toHaveLength(3)
      expect(
        outcomes.filter((o) => o.status === 'error' && o.reason === 'hms_daily_limit_exceeded')
      ).toHaveLength(12)
      expect(sentAttempts).toBe(3)

      // Failed non-alert send releases its reservation so a retry succeeds, then the next one is capped.
      let failOnce = true
      const nonAlertClient = new HmsClient({
        projectId: HMS_CREDENTIALS.projectId,
        accessToken: { getToken: () => 'jwt-token', invalidate: () => undefined },
        transport: async () => {
          if (failOnce) {
            failOnce = false
            return { status: 500, body: JSON.stringify({ code: '80100000' }) }
          }
          return { status: 200, body: JSON.stringify({ code: '80000000', msg: 'Success' }) }
        },
        nonAlertDailyLimitPerDevice: 1,
        nonAlertDailyLimitGlobal: 2,
        quotaStore: new DatabaseHmsDailyQuotaStore(db),
        now: () => 1_700_000_000_000
      })

      expect((await nonAlertClient.send(liveViewDelivery(), { token: HMS_TOKEN })).status).toBe(
        'error'
      )
      expect(await nonAlertClient.send(liveViewDelivery(), { token: HMS_TOKEN })).toEqual({
        status: 'sent'
      })
      expect(await nonAlertClient.send(liveViewDelivery(), { token: HMS_TOKEN })).toEqual({
        status: 'error',
        reason: 'hms_daily_limit_exceeded',
        retryable: false
      })
    } finally {
      await db.close()
    }
  })
})
