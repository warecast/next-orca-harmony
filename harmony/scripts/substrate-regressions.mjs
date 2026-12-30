import assert from 'node:assert/strict'
import { readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'
import { SingleFlightGenerationGuard } from '../entry/src/main/ets/backends/core/single-flight-guard.ts'
import {
  AttentionEdgeTracker,
  computeSshReconnectDelayMs,
  extractSshHostKeyChallenge
} from '../entry/src/main/ets/backends/core/ssh-session-store-helpers.ts'
import {
  encodeSecretEnvelope,
  parseSecretEnvelope
} from '../entry/src/main/ets/security/secret-envelope.ts'

// 1. Secret envelope backward compatibility: dot (Orca/Herdr) and v1-colon (tmux).
{
  const dot = encodeSecretEnvelope('dot', 'nonceB64==', 'cipherAndTagB64==')
  assert.equal(dot, 'nonceB64==.cipherAndTagB64==')
  assert.deepEqual(parseSecretEnvelope('dot', dot), {
    nonceB64: 'nonceB64==',
    cipherAndTagB64: 'cipherAndTagB64=='
  })
  assert.equal(parseSecretEnvelope('dot', 'v1:a:b'), null)
  assert.equal(parseSecretEnvelope('dot', '.missing'), null)

  const colon = encodeSecretEnvelope('v1-colon', 'nonceB64==', 'cipherAndTagB64==')
  assert.equal(colon, 'v1:nonceB64==:cipherAndTagB64==')
  assert.deepEqual(parseSecretEnvelope('v1-colon', colon), {
    nonceB64: 'nonceB64==',
    cipherAndTagB64: 'cipherAndTagB64=='
  })
  assert.equal(parseSecretEnvelope('v1-colon', 'v2:a:b'), null)
  assert.equal(parseSecretEnvelope('v1-colon', 'nonce.cipher'), null)
}

// 2. Single HUKS vault gate: only security/huks-secret-vault.ets may import @kit.UniversalKeystoreKit.
{
  const huksFiles = []
  const scan = (dir) => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name)
      if (entry.isDirectory()) {
        scan(full)
      } else if (entry.name.endsWith('.ets') || entry.name.endsWith('.ts')) {
        const text = readFileSync(full, 'utf8')
        if (text.includes('@kit.UniversalKeystoreKit')) {
          huksFiles.push(path.relative(path.resolve('harmony/entry/src/main/ets'), full))
        }
      }
    }
  }
  scan(path.resolve('harmony/entry/src/main/ets'))
  assert.deepEqual(huksFiles, ['security/huks-secret-vault.ets'])
}

// 3. Single-track terminal gate: TerminalPane and terminal-surface-controller must not import DirectTransport.
{
  for (const rel of [
    'harmony/entry/src/main/ets/features/terminal/TerminalPane.ets',
    'harmony/entry/src/main/ets/features/terminal/TerminalSurfaceView.ets',
    'harmony/entry/src/main/ets/application/terminal-surface-controller.ets'
  ]) {
    const content = readFileSync(path.resolve(rel), 'utf8')
    assert.equal(
      content.includes('transport/direct-transport'),
      false,
      `${rel} must not import transport/direct-transport`
    )
    assert.equal(
      content.includes('session-command-service'),
      false,
      `${rel} must not import session-command-service`
    )
  }
}

// 4. Legacy HUKS alias and Preferences store name preservation check.
{
  const orcaStore = readFileSync(
    path.resolve('harmony/entry/src/main/ets/persistence/host-store.ets'),
    'utf8'
  )
  assert.ok(orcaStore.includes("'orca.harmony.host-secrets.v1'"))
  assert.ok(orcaStore.includes("'orca-harmony-hosts'"))

  const herdrStore = readFileSync(
    path.resolve('harmony/entry/src/main/ets/backends/herdr/herdr-host-store.ets'),
    'utf8'
  )
  assert.ok(herdrStore.includes("'podpilot.herdr.host-secrets.v1'"))
  assert.ok(herdrStore.includes("'podpilot-herdr-hosts'"))
  assert.ok(herdrStore.includes("envelopeFormat: 'dot'"))

  const tmuxStore = readFileSync(
    path.resolve('harmony/entry/src/main/ets/backends/tmux/tmux-host-store.ets'),
    'utf8'
  )
  assert.ok(tmuxStore.includes("'podpilot.tmux.host-secrets.v1'"))
  assert.ok(tmuxStore.includes("'podpilot_tmux_hosts'"))
  assert.ok(tmuxStore.includes("envelopeFormat: 'v1-colon'"))
}

// 5. Shared SSH reconnect backoff, host-key challenge extraction, and attention edge tracker.
{
  assert.equal(computeSshReconnectDelayMs(1, 2000, 4, 30000), 2000)
  assert.equal(computeSshReconnectDelayMs(2, 2000, 4, 30000), 4000)
  assert.equal(computeSshReconnectDelayMs(5, 2000, 4, 30000), 30000)
  assert.equal(computeSshReconnectDelayMs(9, 1500, 5, 30000), 30000)

  assert.deepEqual(extractSshHostKeyChallenge('host_key_unknown', 'SHA256:abc', 'ssh-ed25519'), {
    errorCode: 'host_key_unknown',
    fingerprint: 'SHA256:abc',
    keyType: 'ssh-ed25519'
  })
  assert.deepEqual(extractSshHostKeyChallenge('host_key_mismatch', 'SHA256:def', 'rsa'), {
    errorCode: 'host_key_mismatch',
    fingerprint: 'SHA256:def',
    keyType: 'rsa'
  })
  assert.equal(extractSshHostKeyChallenge('auth_failed', 'SHA256:abc', 'ssh-ed25519'), null)

  const tracker = new AttentionEdgeTracker()
  assert.equal(tracker.observe('h1:p1', 'working'), false)
  assert.equal(tracker.observe('h1:p1', 'needs_you'), true)
  assert.equal(tracker.observe('h1:p1', 'needs_you'), false)
  assert.equal(tracker.observe('h1:p1', 'done'), false)
  assert.equal(tracker.observe('h1:p1', 'needs_you'), true)
  tracker.deleteHostPrefix('h1')
  assert.equal(tracker.observe('h1:p1', 'needs_you'), true)
}

// 6. Concurrent open() generation guard drops stale callbacks.
{
  const guard = new SingleFlightGenerationGuard()
  const delivered = []
  const gen1 = guard.next()
  const gen2 = guard.next()
  const onCallback = (gen, payload) => {
    if (guard.isCurrent(gen)) {
      delivered.push(payload)
    }
  }
  onCallback(gen1, 'stale-output-1')
  onCallback(gen2, 'live-output-2')
  onCallback(gen1, 'stale-error-1')
  assert.deepEqual(delivered, ['live-output-2'])
}

console.log(
  'Wave 1 substrate invariants (HUKS vault, envelopes, SSH helpers, terminal single-track) passed'
)
