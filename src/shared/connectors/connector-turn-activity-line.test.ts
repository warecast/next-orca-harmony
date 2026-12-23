import { describe, expect, it } from 'vitest'
import {
  ACTIVITY_STEP_LEFT_OUT,
  connectorTurnActivityLine,
  connectorTurnActivityStepTitle,
  connectorTurnCommand
} from './connector-turn-activity-line'

describe('connectorTurnActivityLine', () => {
  it('never shows shell commands, only safe descriptions or a fallback', () => {
    const command = connectorTurnCommand('Bash', {
      command: 'cat ~/.ssh/id_rsa',
      description: 'Read SSH config'
    })
    expect(command).toEqual({ description: 'Read SSH config' })
    expect(connectorTurnActivityLine('Bash', 'cat ~/.ssh/id_rsa', command)).toBe('Read SSH config')

    const repeated = connectorTurnCommand('Bash', {
      command: 'echo secret-token',
      description: 'echo secret-token'
    })
    expect(repeated).toEqual({})
    expect(connectorTurnActivityLine('Bash', 'echo secret-token', repeated)).toBe(
      'Running a command'
    )
    expect(connectorTurnActivityLine('Bash', 'echo secret-token')).toBe('Running a command')
  })

  it('detects commands disguised inside a non-plain tool title or command-verb input', () => {
    expect(connectorTurnCommand('ls -la private', { command: 'ls -la private' })).toEqual({})
    expect(connectorTurnActivityLine('ls -la private', 'ls -la private')).toBe('Using a tool')
    expect(connectorTurnActivityLine('list', 'ls -la private', { description: undefined })).toBe(
      'Running a command'
    )
    expect(connectorTurnActivityLine('read', '/Users/morgan/repo/src/a.ts')).toBe('Reading a.ts')
  })

  it('keeps search words and helper tasks out of the status line', () => {
    expect(connectorTurnActivityLine('Grep', 'morgan salary')).toBe('Searching')
    expect(connectorTurnActivityLine('Glob', '**/morgan*')).toBe('Searching')
    expect(connectorTurnActivityLine('WebSearch', 'morgan salary')).toBe('Searching')
    expect(connectorTurnActivityLine('search_web', 'morgan')).toBe('Searching')
    expect(connectorTurnActivityLine('Task', 'Find morgan')).toBe('Asking a helper')
    expect(connectorTurnActivityLine('Agent', 'Find morgan')).toBe('Asking a helper')
    expect(connectorTurnActivityLine('invoke_subagent', 'Find morgan')).toBe('Asking a helper')
    expect(connectorTurnActivityLine('delegate_task', 'Find morgan')).toBe('Asking a helper')
  })

  it('drops secret-looking plan step titles and reduces paths', () => {
    expect(connectorTurnActivityStepTitle('token=ghp_123456789012345678901234')).toBe(
      ACTIVITY_STEP_LEFT_OUT
    )
    expect(connectorTurnActivityStepTitle('Edit /Users/morgan/repo/src/app.ts')).toBe('Edit app.ts')
  })
})
