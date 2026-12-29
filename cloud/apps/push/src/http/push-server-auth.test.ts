import { afterEach, beforeEach, describe, expect, it } from 'vitest'
import { Hono } from 'hono'
import { createPushHostKeypair, hostPublicKeyB64 } from '../host-auth/host-challenge-answering.test-fixture.js'
import { deriveHostFingerprint } from '../host-auth/host-fingerprint.js'
import { readClientIp } from './client-ip-rate-limit.js'
import { createPushServerHarness } from './push-server-harness.test-fixture.js'

describe('push gateway authentication and device routes', () => {
  let harness: Awaited<ReturnType<typeof createPushServerHarness>>

  beforeEach(async () => {
    harness = await createPushServerHarness()
  })

  afterEach(async () => {
    await harness.close()
  })

  it('lets only the owning host delete a registration', async () => {
    const ownerToken = await harness.signIn(createPushHostKeypair(14))
    const intruderToken = await harness.signIn(createPushHostKeypair(15))
    const registrationId = await harness.registerAndroid(ownerToken)

    const forbidden = await harness.authorized(
      `/v1/devices/${registrationId}`,
      { method: 'DELETE' },
      intruderToken
    )
    expect(forbidden.status).toBe(404)
    expect(await forbidden.json()).toEqual({ error: 'not_found' })
    expect(await harness.server.devices.findById(registrationId)).not.toBeNull()
  })

  it('normalizes android registrations carrying an hms: prefix to harmony HMS devices', async () => {
    const token = await harness.signIn(createPushHostKeypair(16))
    const rawHmsToken = 'IQAAAACy0RealHuaweiToken/With+Base64Chars0123456789'
    const response = await harness.post(
      '/v1/devices',
      {
        v: 1,
        deviceId: 'harmony-device-compat',
        platform: 'android',
        token: `hms:${rawHmsToken}`
      },
      token
    )
    expect(response.status).toBe(200)
    const { registrationId } = (await response.json()) as { registrationId: string }
    const stored = await harness.server.devices.findById(registrationId)
    expect(stored?.platform).toBe('harmony')
    expect(stored?.token).toBe(rawHmsToken)
  })

  it('extracts client IP safely for single-proxy overwrite, spoofed chains, and direct mode', async () => {
    const app = new Hono()
    app.get('/ip', (c) =>
      c.json({
        direct: readClientIp(c, -1),
        hops0: readClientIp(c, 0),
        hops1: readClientIp(c, 1)
      })
    )

    const singleCaddy = await app.request('/ip', {
      headers: { 'x-forwarded-for': '203.0.113.9' }
    })
    expect(await singleCaddy.json()).toEqual({
      direct: 'unknown',
      hops0: '203.0.113.9',
      hops1: 'unknown'
    })

    const spoofedChain = await app.request('/ip', {
      headers: { 'x-forwarded-for': '198.51.100.1, 203.0.113.7' }
    })
    expect(await spoofedChain.json()).toEqual({
      direct: 'unknown',
      hops0: '203.0.113.7',
      hops1: '198.51.100.1'
    })
  })

  it('enforces optional host fingerprint allowlist on challenge issuance', async () => {
    const allowedKey = createPushHostKeypair(21)
    const deniedKey = createPushHostKeypair(22)
    const allowedFp = deriveHostFingerprint(Buffer.from(hostPublicKeyB64(allowedKey), 'base64'))
    const restricted = await createPushServerHarness({
      allowedHostFingerprints: new Set([allowedFp])
    })
    try {
      const denied = await restricted.post('/v1/host/challenge', {
        v: 1,
        hostPublicKeyB64: hostPublicKeyB64(deniedKey)
      })
      expect(denied.status).toBe(403)
      expect(await denied.json()).toEqual({ error: 'host_not_allowed' })

      const ok = await restricted.post('/v1/host/challenge', {
        v: 1,
        hostPublicKeyB64: hostPublicKeyB64(allowedKey)
      })
      expect(ok.status).toBe(200)
    } finally {
      await restricted.close()
    }
  })

  it('enforces global maxTotalDevices cap across distinct hosts', async () => {
    const capped = await createPushServerHarness({ maxTotalDevices: 1 })
    try {
      const tokenA = await capped.signIn(createPushHostKeypair(23))
      const tokenB = await capped.signIn(createPushHostKeypair(24))
      await capped.registerAndroid(tokenA, 'dev-a')
      const overCap = await capped.post(
        '/v1/devices',
        {
          v: 1,
          deviceId: 'dev-b',
          platform: 'android',
          token: 'cQ1abcDEF_gh:APA91bZZ-zz0123456789abcdefghijklmnopqrstuvwxyz'
        },
        tokenB
      )
      expect(overCap.status).toBe(409)
      expect(await overCap.json()).toEqual({ error: 'too_many_devices' })
    } finally {
      await capped.close()
    }
  })
})
