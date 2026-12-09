import { constants, sign } from 'node:crypto'

export const AGC_BASE = 'https://connect-api.cloud.huawei.com'
const DEFAULT_TOKEN_URI = 'https://oauth-login.cloud.huawei.com/oauth2/v3/token'

function base64UrlEncode(input) {
  return Buffer.from(input).toString('base64url')
}

export function signServiceAccountJwt(sa) {
  const now = Math.floor(Date.now() / 1000)
  const header = base64UrlEncode(JSON.stringify({ kid: sa.key_id, typ: 'JWT', alg: 'PS256' }))
  const payload = base64UrlEncode(
    JSON.stringify({
      aud: sa.token_uri || DEFAULT_TOKEN_URI,
      iss: sa.sub_account,
      iat: now,
      exp: now + 3600
    })
  )
  const signingInput = `${header}.${payload}`
  const signature = sign('sha256', Buffer.from(signingInput), {
    key: sa.private_key,
    padding: constants.RSA_PKCS1_PSS_PADDING,
    saltLength: 32
  }).toString('base64url')
  return `${signingInput}.${signature}`
}

export async function agcRequest(url, options = {}) {
  const res = await fetch(url, options)
  const text = await res.text()
  let data = text
  try {
    data = JSON.parse(text)
  } catch {
    // preserve raw text when non-JSON
  }
  if (!res.ok) {
    throw new Error(
      `AGC HTTP ${res.status} (${url}): ${typeof data === 'string' ? data : JSON.stringify(data)}`
    )
  }
  if (data && typeof data === 'object' && data.ret && data.ret.code !== 0) {
    throw new Error(`AGC API error (${url}): ${JSON.stringify(data.ret)}`)
  }
  if (data && typeof data === 'object' && data.rtnCode !== undefined && data.rtnCode !== 0) {
    throw new Error(`AGC AppTest API error (${url}): ${JSON.stringify(data)}`)
  }
  return data
}

async function exchangeJwtForAccessToken(sa, jwt) {
  const body = new URLSearchParams({
    grant_type: 'client_credentials',
    client_assertion_type: 'urn:ietf:params:oauth:client-assertion-type:jwt-bearer',
    client_assertion: jwt
  })
  const res = await fetch(sa.token_uri || DEFAULT_TOKEN_URI, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: body.toString()
  })
  const data = await res.json().catch(() => ({}))
  if (!res.ok || !data?.access_token) {
    throw new Error(`AGC OAuth token exchange failed (${res.status})`)
  }
  return data.access_token
}

export async function fetchAuthHeaders(cfg) {
  if (cfg.authMode === 'service-account' && cfg.serviceAccount) {
    const jwt = signServiceAccountJwt(cfg.serviceAccount)
    const directHeaders = {
      Authorization: `Bearer ${jwt}`,
      'Content-Type': 'application/json'
    }
    const probeUrl = `${AGC_BASE}/api/publish/v2/app-info?appId=${encodeURIComponent(cfg.appId)}`
    const probeRes = await fetch(probeUrl, { method: 'GET', headers: directHeaders })
    if (probeRes.status !== 401) {
      return directHeaders
    }
    const accessToken = await exchangeJwtForAccessToken(cfg.serviceAccount, jwt)
    return {
      Authorization: `Bearer ${accessToken}`,
      'Content-Type': 'application/json'
    }
  }
  if (cfg.authMode === 'api-client') {
    const payload = await agcRequest(`${AGC_BASE}/api/oauth2/v1/token`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        grant_type: 'client_credentials',
        client_id: cfg.clientId,
        client_secret: cfg.clientSecret
      })
    })
    if (!payload?.access_token) {
      throw new Error('AGC API client token response missing access_token')
    }
    return {
      Authorization: `Bearer ${payload.access_token}`,
      client_id: cfg.clientId,
      'Content-Type': 'application/json'
    }
  }
  throw new Error(
    'Missing AGC credentials. Save ~/.config/podpilot/agc-service-account.json or set AGC_CLIENT_ID & AGC_CLIENT_SECRET.'
  )
}
