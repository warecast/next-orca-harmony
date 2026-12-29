import { strict as assert } from 'node:assert'
import {
  agentListEntryMatches,
  agentListPreview
} from '../../mobile/src/agents/agent-list-row-text.ts'
import { automationListSchema } from '../../mobile/src/automations/automation-reply-schema.ts'
import { loadTerminalQuickCommands } from '../../src/shared/terminal/quick-commands/terminal-quick-commands.ts'
import { getLinkedWorkItemWorkspaceName } from '../../src/shared/workspace/naming/workspace-name.ts'

assert.equal(
  agentListPreview({ prompt: 'Check status', lastAssistantMessage: 'NO_REPLY' }, null, 'Title'),
  'Check status'
)
assert.equal(
  agentListPreview({ prompt: 'Check status', lastAssistantMessage: 'NO_REPLY.md' }, null, 'Title'),
  'NO_REPLY.md'
)
assert.equal(
  agentListPreview(
    { prompt: 'Check status', lastAssistantMessage: 'NO_REPLY=false' },
    null,
    'Title'
  ),
  'NO_REPLY=false'
)

const sampleEntry = {
  agent: {
    agentType: 'claude',
    prompt: 'Fix branch search',
    displayName: 'Branch check',
    lastAssistantMessage: ''
  },
  workspaceName: 'demo-ws',
  branch: 'refs/heads/feat/demo',
  repo: 'next-orca'
}
assert.equal(agentListEntryMatches(sampleEntry, 'refs'), false)
assert.equal(agentListEntryMatches(sampleEntry, 'heads'), false)
assert.equal(agentListEntryMatches(sampleEntry, 'feat/demo'), true)

const zhNamed = getLinkedWorkItemWorkspaceName({
  type: 'issue',
  number: 42,
  title: '[Bug]: 登录失败'
})
assert.ok(zhNamed.seedName.includes('42'))
const colonNamed = getLinkedWorkItemWorkspaceName({
  type: 'issue',
  number: 7,
  title: 'Fix 16:9 layout https://example.com'
})
assert.ok(colonNamed.displayName.includes('16:9'))
assert.ok(colonNamed.displayName.includes('https://example.com'))

const loadedQuick = loadTerminalQuickCommands({
  terminalQuickCommands: [
    {
      id: 'qc-ok',
      label: 'Status',
      action: 'terminal-command',
      command: 'git status',
      appendEnter: true,
      scope: 'global'
    },
    {
      id: 'qc-future',
      label: 'Future Agent',
      action: 'agent-prompt',
      agent: 'future-agent-v99',
      prompt: 'hello',
      scope: 'global'
    }
  ]
})
assert.equal(loadedQuick.terminalQuickCommands.length, 1)
assert.equal(loadedQuick.terminalQuickCommands[0].id, 'qc-ok')
assert.equal(loadedQuick.terminalQuickCommandsUnavailable?.length, 1)
assert.equal(loadedQuick.terminalQuickCommandsUnavailable?.[0].id, 'qc-future')

const parsedAuto = automationListSchema.parse({
  automations: [
    {
      id: 'auto-1',
      name: 'Daily check',
      prompt: 'run checks',
      agentId: 'codex',
      projectId: 'proj-1',
      workspaceMode: 'existing',
      workspaceId: 'ws-1',
      enabled: true,
      timezone: 'Asia/Shanghai',
      rrule: 'FREQ=DAILY',
      dtstart: 1700000000000,
      nextRunAt: 1700086400000,
      baseBranch: null,
      reuseSession: false,
      precheck: null,
      missedRunGraceMinutes: 10,
      bot: { botId: 'bot-9' },
      once: { by: 1700086400000 },
      createdAt: 1700000000000
    }
  ],
  items: [{ automationId: 'auto-1', selector: { kind: 'self' }, usageSummary: null }]
})
assert.equal(parsedAuto.length, 1)
assert.equal(parsedAuto[0].automation.bot?.botId, 'bot-9')
assert.equal(parsedAuto[0].automation.createdAt, 1700000000000)

console.log(
  'Upstream sync (v2026.12.3) NO_REPLY preview, refs/heads search, workspace naming, quick-commands, and automation schema invariants passed'
)
