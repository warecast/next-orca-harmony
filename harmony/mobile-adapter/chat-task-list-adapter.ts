// Normalized task list projection for TodoWrite, update_plan, Antigravity update_steps, and ACP plan updates.

export type ChatTaskStatus = 'pending' | 'in_progress' | 'completed' | 'skipped' | 'failed'

export type NormalizedChatTask = {
  content: string
  label: string
  status: ChatTaskStatus
  activeForm?: string
}

export type NormalizedChatTaskList = {
  tasks: NormalizedChatTask[]
  completedCount: number
  explanation?: string
  planId?: string
}

type TaskListFormat = {
  tool: 'todowrite' | 'update_plan' | 'update_steps' | 'acp_plan'
  entries: 'todos' | 'plan' | 'steps'
  label: 'content' | 'step' | 'title'
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

function asRecord(value: unknown): Record<string, unknown> | null {
  return isRecord(value) ? value : null
}

function nonemptyString(value: unknown): string | undefined {
  if (typeof value !== 'string') {
    return undefined
  }
  const trimmed = value.trim()
  return trimmed.length > 0 ? trimmed : undefined
}

function taskListFormat(name: string): TaskListFormat | null {
  const normalized = name.trim().toLowerCase()
  if (normalized === 'todowrite' || normalized === 'todo_write') {
    return { tool: 'todowrite', entries: 'todos', label: 'content' }
  }
  if (normalized === 'update_plan' || normalized === 'updateplan') {
    return { tool: 'update_plan', entries: 'plan', label: 'step' }
  }
  if (normalized === 'update_steps' || normalized === 'updatesteps') {
    return { tool: 'update_steps', entries: 'steps', label: 'title' }
  }
  if (normalized === 'acp_plan' || normalized === 'acpplan' || normalized === 'plan_update') {
    return { tool: 'acp_plan', entries: 'steps', label: 'title' }
  }
  return null
}

function parseTaskStatus(status: unknown, format: TaskListFormat): ChatTaskStatus {
  if (
    status === 'in_progress' ||
    (format.tool === 'update_plan' && status === 'inProgress') ||
    (format.entries === 'steps' && (status === 'inProgress' || status === 'running'))
  ) {
    return 'in_progress'
  }
  if (status === 'completed' || (format.entries === 'steps' && status === 'done')) {
    return 'completed'
  }
  if (format.entries === 'steps' && (status === 'skipped' || status === 'failed')) {
    return status
  }
  return 'pending'
}

export function normalizeChatTaskList(
  name: string,
  input: object | string | undefined
): NormalizedChatTaskList | null {
  const format = taskListFormat(name)
  if (!format) {
    return null
  }
  let parsedInput: unknown = input
  if (typeof parsedInput === 'string') {
    try {
      parsedInput = JSON.parse(parsedInput)
    } catch {
      return null
    }
  }
  const value = asRecord(parsedInput)
  if (!value) {
    return null
  }
  let entries: unknown = value[format.entries]
  // Antigravity transcripts can store `steps` as JSON-encoded text.
  if (format.entries === 'steps' && typeof entries === 'string') {
    try {
      entries = JSON.parse(entries)
    } catch {
      return null
    }
  }
  // ACP plan updates may also arrive under `entries` instead of `steps`.
  if (format.tool === 'acp_plan' && !Array.isArray(entries) && Array.isArray(value.entries)) {
    entries = value.entries
  }
  if (!Array.isArray(entries)) {
    return null
  }
  const tasks: NormalizedChatTask[] = []
  let completedCount = 0
  for (const entry of entries) {
    const item = asRecord(entry)
    if (!item) {
      continue
    }
    const content =
      nonemptyString(item[format.label]) ??
      nonemptyString(item.content) ??
      nonemptyString(item.title) ??
      nonemptyString(item.step)
    if (!content) {
      continue
    }
    const status = parseTaskStatus(item.status, format)
    if (status === 'completed') {
      completedCount += 1
    }
    const activeForm = format.tool === 'todowrite' ? nonemptyString(item.activeForm) : undefined
    const label = status === 'in_progress' && activeForm ? activeForm : content
    tasks.push({
      content,
      label,
      status,
      ...(activeForm ? { activeForm } : {})
    })
  }
  if (entries.length > 0 && tasks.length === 0) {
    return null
  }
  const explanation = format.tool === 'update_plan' ? nonemptyString(value.explanation) : undefined
  const planId = format.entries === 'steps' ? nonemptyString(value.planId) : undefined
  return {
    tasks,
    completedCount,
    ...(explanation ? { explanation } : {}),
    ...(planId ? { planId } : {})
  }
}

// Control frames (such as Antigravity plan_removed / empty-plan clears) update state without drawing a chat row.
export function isChatTaskListControlFrame(message: object): boolean {
  const rec = asRecord(message)
  if (!rec) {
    return false
  }
  if (rec.planRemoved === true || rec.type === 'plan_removed') {
    return true
  }
  const blocks = rec.blocks
  if (!Array.isArray(blocks) || blocks.length === 0) {
    return false
  }
  let sawTaskListClear = false
  for (const rawBlock of blocks) {
    const block = asRecord(rawBlock)
    if (!block) {
      return false
    }
    if (block.type === 'plan-removed' || block.type === 'plan_removed') {
      sawTaskListClear = true
      continue
    }
    if (block.type === 'tool-call') {
      const name = typeof block.name === 'string' ? block.name : ''
      const format = taskListFormat(name)
      if (!format || format.entries !== 'steps') {
        return false
      }
      const rawInput = block.input
      const taskInput =
        typeof rawInput === 'string' || (typeof rawInput === 'object' && rawInput !== null)
          ? rawInput
          : undefined
      const normalized = normalizeChatTaskList(name, taskInput)
      if (normalized && normalized.tasks.length === 0) {
        sawTaskListClear = true
        continue
      }
      return false
    }
    if (block.type === 'tool-result') {
      continue
    }
    return false
  }
  return sawTaskListClear
}
