import { spawnSync } from 'node:child_process'
import { existsSync, readFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { WARECAST_GH_CONFIG_DIR } from './deveco-toolchain.mjs'

export const EXPECTED_GH_USER = 'warecast'

const STRIPPED_TOKEN_KEYS = new Set([
  'github_token',
  'gh_token',
  'github_enterprise_token',
  'gh_enterprise_token'
])

export function buildIsolatedWarecastGhEnv(baseEnv = process.env) {
  const env = {}
  for (const [key, value] of Object.entries(baseEnv)) {
    if (STRIPPED_TOKEN_KEYS.has(key.toLowerCase())) {
      continue
    }
    env[key] = value
  }
  env.GH_CONFIG_DIR = WARECAST_GH_CONFIG_DIR
  return env
}

export function readActiveGithubUserFromConfigDir(configDir = WARECAST_GH_CONFIG_DIR) {
  const hostsFile = join(configDir, 'hosts.yml')
  if (!existsSync(hostsFile)) {
    return null
  }
  const lines = readFileSync(hostsFile, 'utf8').split(/\r?\n/)
  let inGithubHost = false
  for (const line of lines) {
    if (/^\S/.test(line)) {
      inGithubHost = /^github\.com:\s*$/.test(line)
      continue
    }
    if (!inGithubHost) {
      continue
    }
    // Top-level key under `github.com:` (indented once, before nested `users:` entries)
    const match = /^(\s{2,4})user:\s*(\S+)\s*$/.exec(line)
    if (match) {
      return match[2].replace(/^['"]|['"]$/g, '')
    }
  }
  return null
}

function shouldSkipUserGuard(args) {
  const first = args[0]
  return !first || first === 'auth' || first === '--help' || first === '-h' || first === '--version'
}

export function runHarmonyGh(rawArgs = process.argv.slice(2)) {
  const args = rawArgs[0] === '--' ? rawArgs.slice(1) : rawArgs
  const env = buildIsolatedWarecastGhEnv()

  if (!shouldSkipUserGuard(args)) {
    const activeUser = readActiveGithubUserFromConfigDir(WARECAST_GH_CONFIG_DIR)
    if (activeUser !== EXPECTED_GH_USER) {
      console.error(
        `[harmony:gh] Active github.com user in ${WARECAST_GH_CONFIG_DIR} is "${activeUser ?? 'none'}", expected "${EXPECTED_GH_USER}".`
      )
      console.error(
        `[harmony:gh] Run isolated login first: pnpm harmony:gh -- auth login --hostname github.com`
      )
      return 1
    }
  }

  const result = spawnSync('gh', args, {
    env,
    stdio: 'inherit'
  })
  if (result.error) {
    console.error(`[harmony:gh] Failed to launch gh: ${result.error.message}`)
    return 1
  }
  return result.status ?? 1
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  process.exitCode = runHarmonyGh()
}
