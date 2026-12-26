import { afterEach, beforeEach, describe, expect, it } from 'vitest'
import { createPushHostKeypair } from '../host-auth/host-challenge-answering.test-fixture.js'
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
})
