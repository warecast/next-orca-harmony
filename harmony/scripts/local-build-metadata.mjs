import { existsSync, readFileSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { pathToFileURL } from 'node:url'

const HARMONY_DIR = resolve(import.meta.dirname, '..')
const OUTPUT_PATH = resolve(
  HARMONY_DIR,
  'entry/src/main/ets/protocol/local-build-metadata.generated.ets'
)

export function normalizePushGatewayUrl(rawValue) {
  const trimmed = String(rawValue ?? '').trim()
  if (!trimmed) {
    return ''
  }
  let parsed
  try {
    parsed = new URL(trimmed)
  } catch {
    throw new Error('HARMONY_PUSH_GATEWAY_URL must be a valid https:// origin')
  }
  if (
    parsed.protocol !== 'https:' ||
    parsed.origin !== trimmed ||
    parsed.pathname !== '/' ||
    parsed.search.length > 0 ||
    parsed.hash.length > 0 ||
    parsed.username.length > 0 ||
    parsed.password.length > 0
  ) {
    throw new Error(
      'HARMONY_PUSH_GATEWAY_URL must be a canonical https:// origin without trailing slash, path, query, fragment, or userinfo'
    )
  }
  return parsed.origin
}

export function renderLocalBuildMetadata(env = process.env) {
  const filing = String(env.HARMONY_APP_ICP_FILING ?? '').trim()
  const pushGatewayUrl = normalizePushGatewayUrl(env.HARMONY_PUSH_GATEWAY_URL)
  const cloudtestShowcase = env.HARMONY_CLOUDTEST_SHOWCASE === '1'
  return (
    '// Auto-generated at build time from optional HARMONY_* env vars (gitignored).\n' +
    `export const APP_ICP_FILING = ${JSON.stringify(filing)};\n` +
    `export const PUSH_GATEWAY_URL = ${JSON.stringify(pushGatewayUrl)};\n` +
    `export const CLOUDTEST_SHOWCASE_ENABLED: boolean = ${cloudtestShowcase};\n`
  )
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  const content = renderLocalBuildMetadata(process.env)
  if (!existsSync(OUTPUT_PATH) || readFileSync(OUTPUT_PATH, 'utf8') !== content) {
    writeFileSync(OUTPUT_PATH, content)
  }
}
