import { PairingGetDirectEndpointsResultSchema } from '../../src/shared/remote-runtime/pairing/pairing-direct-endpoints-contract'
import { isTailscaleEndpoint } from '../../src/shared/remote-runtime/remote-runtime-tailscale-hint'

export { isTailscaleEndpoint }

export function vpnCandidates(raw: unknown) {
  const result = PairingGetDirectEndpointsResultSchema.safeParse(raw)
  return result.success ? result.data.endpoints.filter(isTailscaleEndpoint) : []
}
