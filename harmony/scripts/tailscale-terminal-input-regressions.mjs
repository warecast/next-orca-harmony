import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import path from 'node:path'
import { MobileTerminalInputSender } from '../../mobile/src/terminal/input-delivery/mobile-terminal-input-sender.ts'
import {
  canMergeTerminalInputBatch,
  epoch
} from '../../mobile/src/terminal/input-delivery/mobile-terminal-input-owner.ts'
import { messageSendDetail } from '../mobile-adapter/session-message-adapter.ts'
import {
  buildQueuedMessageDeleteRequest,
  buildQueuedMessageSendRequest,
  buildQueuedMessagesResumeRequest,
  formatQueueBatchBlockReason
} from '../mobile-adapter/session-transition-requests.ts'

function readEts(relPath) {
  return readFileSync(path.resolve('harmony/entry/src/main/ets', relPath), 'utf8')
}

// 1. Runtime: seamless Relay -> Tailscale cutover (generation 1 -> 2 with unchanged lastConnectedAt)
//    must invalidate the old terminal input session token and open a fresh session on the new socket.
{
  const sender = new MobileTerminalInputSender()
  const openedSessions = []
  const sentInputs = []
  let generation = 1
  const fixedConnectedAt = 1_750_000_000_000

  const client = {
    getState: () => 'connected',
    getGeneration: () => generation,
    getLastConnectedAt: () => fixedConnectedAt,
    getReconnectAttempt: () => 0,
    onStateChange: () => () => {},
    notifyForeground: () => {},
    subscribe: () => () => {},
    close: () => {},
    sendRequest: async (method, params) => {
      if (method === 'terminal.openInputSession') {
        const token = `sess-gen${generation}-${openedSessions.length + 1}`
        openedSessions.push({ generation, terminal: params.terminal, token })
        return { ok: true, id: `open-${openedSessions.length}`, result: { inputSessionId: token } }
      }
      if (method === 'terminal.send') {
        sentInputs.push({
          generation,
          text: params.text,
          sessionId: params.inputSequence?.sessionId,
          seq: params.inputSequence?.seq
        })
        return {
          ok: true,
          id: `send-${sentInputs.length}`,
          result: {
            send: { handle: params.terminal, accepted: true, bytesWritten: params.text.length }
          }
        }
      }
      throw new Error(`unexpected method ${method}`)
    }
  }

  const baseParams = {
    terminal: 'term-ts-1',
    client: { id: 'harmony-device-1', type: 'mobile' },
    enter: false
  }

  assert.equal(epoch(client), `1:${fixedConnectedAt}`)
  const r1 = await sender.request(client, { ...baseParams, text: 'ls\r' }, undefined, true)
  assert.equal(r1.ok, true)
  assert.equal(r1.result.send.accepted, true)

  // Seamless transport cutover keeps state === 'connected' and lastConnectedAt unchanged,
  // only incrementing generation.
  generation = 2
  assert.equal(epoch(client), `2:${fixedConnectedAt}`)
  const r2 = await sender.request(client, { ...baseParams, text: 'pwd\r' }, undefined, true)
  assert.equal(r2.ok, true)
  assert.equal(r2.result.send.accepted, true)

  assert.equal(openedSessions.length, 2, 'cutover must open a fresh input session')
  assert.equal(sentInputs.length, 2)
  assert.equal(sentInputs[0].sessionId, 'sess-gen1-1')
  assert.equal(sentInputs[0].seq, 1)
  assert.equal(sentInputs[1].sessionId, 'sess-gen2-2')
  assert.equal(sentInputs[1].seq, 1)
}

// 2. Runtime: live-input coalescing requires omitting undefined optional keys like inputKind.
{
  const tail = {
    params: {
      terminal: 'term-ts-1',
      text: 'a',
      enter: false,
      client: { id: 'harmony-device-1', type: 'mobile' }
    },
    options: undefined,
    kind: 'text',
    callers: []
  }
  const cleanNext = {
    terminal: 'term-ts-1',
    text: 'b',
    enter: false,
    client: { id: 'harmony-device-1', type: 'mobile' }
  }
  const dirtyNext = {
    ...cleanNext,
    inputKind: undefined
  }
  assert.equal(canMergeTerminalInputBatch(tail, cleanNext, undefined, 'text', 1), true)
  assert.equal(canMergeTerminalInputBatch(tail, dirtyNext, undefined, 'text', 1), false)
}

// 3. ArkTS: TerminalInputSender omits undefined inputKind/client keys instead of assigning undefined.
{
  const src = readEts('application/terminal-input-sender.ets')
  assert.equal(
    /inputKind\s*:\s*inputKind\.length/.test(src),
    false,
    'TerminalInputSender must omit inputKind when empty instead of assigning undefined'
  )
  assert.ok(src.includes('if (inputKind.length > 0) {'))
  assert.ok(src.includes('if (clientIdentity !== undefined) {'))
}

// 4. ArkTS: DirectTransport / ExecutionHostScopedTransport / RpcClientPortAdapter propagate getGeneration().
{
  const directSrc = readEts('transport/direct-transport.ets')
  const routerSrc = readEts('transport/execution-host-router.ets')
  const adapterSrc = readEts('transport/rpc-client-port-adapter.ets')
  assert.ok(directSrc.includes('getGeneration(): number'))
  assert.ok(routerSrc.includes('getGeneration(): number'))
  assert.ok(routerSrc.includes('return this.base.getGeneration()'))
  assert.ok(adapterSrc.includes('return this.transport.getGeneration()'))
  assert.equal(
    adapterSrc.includes('instanceof LogicalRpcTransport'),
    false,
    'RpcClientPortAdapter.getGeneration must work for both LogicalRpcTransport and ExecutionHostScopedTransport'
  )
}

// 5. ArkTS: Tailscale circuit reset on running & custom Headscale/Tailscale endpoint classification.
{
  const healthSrc = readEts('transport/path-health.ets')
  const bridgeSrc = readEts('transport/tailscale-bridge.ets')
  const dialerSrc = readEts('transport/multipath-dialer.ets')
  const connSrc = readEts('backends/orca/services/host-connection-service.ets')
  const dialSrc = readEts('backends/orca/services/host-dial-service.ets')
  const probeSrc = readEts('backends/orca/services/host-direct-probe-service.ets')

  assert.ok(healthSrc.includes('resetPathCircuit(path: ConnectionPath): void'))
  assert.ok(bridgeSrc.includes('isTailscaleTarget(targetEndpoint: string): boolean'))
  assert.ok(
    bridgeSrc.includes('export function isTailscaleDirectEndpoint(endpoint: string): boolean')
  )
  assert.ok(dialerSrc.includes('isTailscaleDirectEndpoint('))
  assert.ok(
    dialerSrc.includes(
      "list.push({ kind: 'direct', endpoint: host.vpnEndpoint, path: 'tailscale' })"
    ),
    'MultipathDialer must route pref === tailscale vpnEndpoint as tailscale path'
  )
  assert.ok(connSrc.includes("this.pathHealth.resetPathCircuit('tailscale')"))
  assert.ok(
    connSrc.includes(
      'tryScopedClient(hostId: string, executionHostId?: string): DirectTransport | null'
    )
  )
  assert.ok(dialSrc.includes('isTailscaleDirectEndpoint('))
  assert.ok(probeSrc.includes('isTailscaleDirectEndpoint('))
}

// 6. ArkTS: Late client binding & non-throwing terminal send while Tailscale is still connecting.
{
  const driverSrc = readEts('backends/orca/orca-terminal-stream-driver.ets')
  const screenSrc = readEts('features/session/SessionScreen.ets')
  const storeSrc = readEts('backends/orca/orca-session-store.ets')

  assert.ok(driverSrc.includes('private resolveClientSafe(): DirectTransport | null'))
  assert.ok(driverSrc.includes('if (!prevConnected && next.isAuthenticated())'))
  assert.ok(driverSrc.includes('return client && commands ? commands.canAdmit(client) : false;'))

  assert.ok(screenSrc.includes('tryScopedClient(hostId, execHost)'))
  assert.ok(screenSrc.includes('trackedHostConnected'))
  assert.ok(screenSrc.includes('this.primaryStreamDriver.syncClientBinding()'))
  assert.ok(screenSrc.includes('this.splitStreamDriver.syncClientBinding()'))

  assert.ok(
    storeSrc.includes(
      'private trySessionClient(hostId: string, executionHost?: string): DirectTransport | null'
    )
  )
  assert.ok(
    storeSrc.includes(
      'effectiveExecutionHostForWorkspace(hostId, this.catalogStore.selectedWorkspace)'
    )
  )
  assert.ok(storeSrc.includes('if (sendQueued) {'))
  assert.ok(storeSrc.includes("const blocks = body['blocks'];"))
  assert.ok(storeSrc.includes('this.prunePendingRowsMatchedByServerQueue();'))
}

// 7. Runtime: messageSendDetail distinguishes queued-on-server receipts from immediate submissions.
{
  const queuedDetail = messageSendDetail({
    ok: true,
    result: {
      ok: true,
      replayed: false,
      fence: 5,
      cursor: { epoch: 'e1', sequence: 10 },
      value: {
        clientMessageId: 'op-1',
        queued: { messageId: 'q-1', position: 1, state: 'waiting' }
      }
    }
  })
  assert.deepEqual(queuedDetail, { outcome: 'accepted', queued: true })

  const immediateDetail = messageSendDetail({
    ok: true,
    result: {
      ok: true,
      replayed: false,
      fence: 5,
      cursor: { epoch: 'e1', sequence: 11 },
      value: {
        clientMessageId: 'op-2',
        submission: {
          clientMessageId: 'op-2',
          status: 'accepted',
          createdAt: 1750000000000,
          itemId: 'item-1'
        }
      }
    }
  })
  assert.deepEqual(immediateDetail, { outcome: 'accepted' })
}

// 8. Runtime: single queued message send/delete/resume requests & localized block copy.
{
  const sendReq = buildQueuedMessageSendRequest(
    'sess-1',
    4,
    'msg-1',
    '12345678-1234-4234-8234-1234567890ab'
  )
  assert.equal(sendReq?.messageId, 'msg-1')
  assert.equal(sendReq?.envelope.sessionId, 'sess-1')
  assert.equal(sendReq?.envelope.expectedRuntimeFence, 4)

  const deleteReq = buildQueuedMessageDeleteRequest(
    'sess-1',
    4,
    'msg-1',
    '12345678-1234-4234-8234-1234567890ab'
  )
  assert.equal(deleteReq?.messageId, 'msg-1')
  assert.notEqual(sendReq?.envelope.payloadFingerprint, deleteReq?.envelope.payloadFingerprint)

  const resumeReq = buildQueuedMessagesResumeRequest(
    'sess-1',
    4,
    '12345678-1234-4234-8234-1234567890ab'
  )
  assert.equal(resumeReq?.envelope.sessionId, 'sess-1')

  const blockText = formatQueueBatchBlockReason('working')
  assert.ok(blockText.length > 'working'.length && blockText !== 'working')
}

// 9. ArkTS: ChatRowLiveState keeps streaming chat rows live inside LazyForEach without stale by-value @Builder state.
{
  const collapseSrc = readEts('features/session/chat-turn-collapse.ets')
  const rowsSrc = readEts('features/session/ChatTimelineRows.ets')
  const screenSrc = readEts('features/session/SessionScreen.ets')
  assert.ok(collapseSrc.includes('export class ChatRowLiveState'))
  assert.ok(collapseSrc.includes('rowState: syncRowLiveState(entryKey, row)'))
  assert.ok(rowsSrc.includes('@Param rowState: ChatRowLiveState | null = null;'))
  assert.ok(rowsSrc.includes('private assistantMessageView() {'))
  assert.ok(screenSrc.includes('rowState: entry.rowState ?? null,'))
}

console.log(
  'Tailscale terminal input cutover, batch coalescing, circuit reset, and late client binding invariants passed'
)
