import { constants, sign } from 'node:crypto'
import { existsSync, readFileSync, statSync, writeFileSync } from 'node:fs'
import { basename, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { ROOT_DIR, loadAgcConfig, parseCliArgs, printDoctorReport } from './deveco-toolchain.mjs'

const AGC_BASE = 'https://connect-api.cloud.huawei.com'
const DEFAULT_TOKEN_URI = 'https://oauth-login.cloud.huawei.com/oauth2/v3/token'
const README_PATH = resolve(ROOT_DIR, 'README.md')

function base64UrlEncode(input) {
  return Buffer.from(input).toString('base64url')
}

function signServiceAccountJwt(sa) {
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

async function agcRequest(url, options = {}) {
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

async function fetchAuthHeaders(cfg) {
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

export function syncInviteLinkInReadme({ taskId, code, expireDate }) {
  const raw = readFileSync(README_PATH, 'utf8')
  const inviteUrl = `https://appgallery.huawei.com/link/invite-test-wap?taskId=${taskId}&invitationCode=${code}`
  const linkPattern = new RegExp(
    `https://appgallery\\.huawei\\.com/link/invite-test-wap\\?taskId=${taskId}(?:&invitationCode=[A-Za-z0-9_-]+)?`,
    'g'
  )
  let next = raw.replace(linkPattern, inviteUrl)
  next = next.replace(/（邀请码 `[^`]+`/g, `（邀请码 \`${code}\``)
  if (expireDate) {
    next = next.replace(/邀请码有效期至 `[^`]+`/g, `邀请码有效期至 \`${expireDate}\``)
  }
  writeFileSync(README_PATH, next)
  return { readmePath: README_PATH, inviteUrl, changed: next !== raw }
}

async function handleUpload(cfg, flags, dryRun) {
  const filePath = typeof flags.file === 'string' ? resolve(flags.file) : ''
  if (!filePath || (!dryRun && !existsSync(filePath))) {
    throw new Error(`Missing --file <.app path>: ${filePath || '(empty)'}`)
  }
  const fileName = basename(filePath)
  const contentLength = existsSync(filePath) ? statSync(filePath).size : 0
  if (dryRun) {
    console.log(
      `[dry-run] GET ${AGC_BASE}/api/publish/v2/upload-url/for-obs?appId=${cfg.appId}&fileName=${fileName}&contentLength=${contentLength}`
    )
    console.log(`[dry-run] PUT <obs uploadUrl> (${fileName})`)
    console.log(
      `[dry-run] PUT ${AGC_BASE}/api/publish/v2/app-file-info?appId=${cfg.appId} (fileType=5)`
    )
    return { dryRun: true, fileName, contentLength }
  }
  const headers = await fetchAuthHeaders(cfg)
  const obsUrl = `${AGC_BASE}/api/publish/v2/upload-url/for-obs?appId=${encodeURIComponent(cfg.appId)}&fileName=${encodeURIComponent(fileName)}&contentLength=${contentLength}`
  const urlInfo = await agcRequest(obsUrl, { method: 'GET', headers })
  const uploadInfo = urlInfo?.urlInfo
  if (!uploadInfo?.url || !uploadInfo?.objectId) {
    throw new Error(`Unexpected OBS upload-url response: ${JSON.stringify(urlInfo)}`)
  }
  const fileBytes = readFileSync(filePath)
  const obsRes = await fetch(uploadInfo.url, {
    method: uploadInfo.method ?? 'PUT',
    headers: uploadInfo.headers ?? {},
    body: fileBytes
  })
  if (!obsRes.ok) {
    throw new Error(`OBS upload failed (${obsRes.status}): ${await obsRes.text()}`)
  }
  const bindRes = await agcRequest(
    `${AGC_BASE}/api/publish/v2/app-file-info?appId=${encodeURIComponent(cfg.appId)}`,
    {
      method: 'PUT',
      headers,
      body: JSON.stringify({
        fileType: 5,
        files: [{ fileName, fileDestUrl: uploadInfo.objectId }]
      })
    }
  )
  return { uploaded: true, fileName, objectId: uploadInfo.objectId, bindRes }
}

export async function runAgcCommand(argv = process.argv.slice(2)) {
  const { flags, positionals } = parseCliArgs(argv)
  const subcommand = positionals[0] ?? 'doctor'
  const dryRun = Boolean(flags['dry-run'])
  const cfg = loadAgcConfig()

  if (subcommand === 'doctor') {
    if (dryRun) {
      printDoctorReport()
      return { dryRun: true }
    }
    const headers = await fetchAuthHeaders(cfg)
    const infoUrl = `${AGC_BASE}/api/publish/v2/app-info?appId=${encodeURIComponent(cfg.appId)}`
    const info = await agcRequest(infoUrl, { method: 'GET', headers })
    console.log(
      JSON.stringify(
        {
          ok: true,
          authMode: cfg.authMode,
          appId: cfg.appId,
          testGroupId: cfg.testGroupId,
          releaseState: info?.appInfo?.releaseState ?? null
        },
        null,
        2
      )
    )
    return { ok: true }
  }

  if (subcommand === 'upload') {
    const out = await handleUpload(cfg, flags, dryRun)
    console.log(JSON.stringify(out, null, 2))
    return out
  }

  if (subcommand === 'submit') {
    const releaseType = flags['release-type'] ? Number(flags['release-type']) : 3
    const url = `${AGC_BASE}/api/publish/v2/app-submit?appId=${encodeURIComponent(cfg.appId)}&releaseType=${releaseType}`
    if (dryRun) {
      console.log(`[dry-run] POST ${url}`)
      return { dryRun: true, url }
    }
    const headers = await fetchAuthHeaders(cfg)
    const out = await agcRequest(url, { method: 'POST', headers })
    console.log(JSON.stringify(out, null, 2))
    return out
  }

  if (subcommand === 'status') {
    const url = `${AGC_BASE}/api/publish/v2/app-info?appId=${encodeURIComponent(cfg.appId)}`
    if (dryRun) {
      console.log(`[dry-run] GET ${url}`)
      return { dryRun: true, url }
    }
    const headers = await fetchAuthHeaders(cfg)
    const out = await agcRequest(url, { method: 'GET', headers })
    console.log(JSON.stringify(out, null, 2))
    return out
  }

  if (subcommand === 'invite-list') {
    const url = `${AGC_BASE}/api/app-test/v1/test-group/invitation-code?groupId=${encodeURIComponent(cfg.testGroupId)}`
    if (dryRun) {
      console.log(`[dry-run] GET ${url} (header appId=${cfg.appId})`)
      return { dryRun: true, url }
    }
    const headers = { ...(await fetchAuthHeaders(cfg)), appId: cfg.appId }
    const out = await agcRequest(url, { method: 'GET', headers })
    console.log(JSON.stringify(out, null, 2))
    return out
  }

  if (subcommand === 'invite-refresh') {
    const invitationCodeInviteLimit = flags.max ? Number(flags.max) : 10000
    const invitationCodeValidDays = flags.days ? Number(flags.days) : 30
    const syncReadme = Boolean(flags['sync-readme'])
    const url = `${AGC_BASE}/api/app-test/v1/invitation-code`
    const payload = {
      groupId: cfg.testGroupId,
      invitationCodeValidDays,
      invitationCodeInviteLimit
    }
    if (dryRun) {
      const sampleUrl = `https://appgallery.huawei.com/link/invite-test-wap?taskId=${cfg.taskId}&invitationCode=<NEW_CODE>`
      console.log(
        `[dry-run] POST ${url} (header appId=${cfg.appId}) body=${JSON.stringify(payload)}`
      )
      console.log(`[dry-run] resulting share URL pattern: ${sampleUrl}`)
      if (syncReadme) {
        console.log(`[dry-run] would update invite URLs in ${README_PATH}`)
      }
      return { dryRun: true, payload, sampleUrl, syncReadme }
    }
    const headers = { ...(await fetchAuthHeaders(cfg)), appId: cfg.appId }
    const out = await agcRequest(url, {
      method: 'POST',
      headers,
      body: JSON.stringify(payload)
    })
    const code = out?.invitationCode ?? out?.code ?? out?.data?.invitationCode
    if (!code) {
      throw new Error(`AGC invitation-code response did not return code: ${JSON.stringify(out)}`)
    }
    const expireDate = out?.endTime
      ? new Date(Number(out.endTime)).toISOString().slice(0, 10)
      : undefined
    const inviteUrl = `https://appgallery.huawei.com/link/invite-test-wap?taskId=${cfg.taskId}&invitationCode=${code}`
    const readmeSync = syncReadme
      ? syncInviteLinkInReadme({ taskId: cfg.taskId, code, expireDate })
      : null
    const summary = { code, inviteUrl, expireDate, readmeSync }
    console.log(JSON.stringify(summary, null, 2))
    return summary
  }

  throw new Error(
    `Unknown agc subcommand "${subcommand}". Expected: doctor | upload | submit | status | invite-list | invite-refresh`
  )
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  await runAgcCommand()
}
