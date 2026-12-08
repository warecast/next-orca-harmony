export { createBlankWorkspace } from '../../mobile/src/new-workspace/creation/blank-workspace-create'
export { readNewWorktreeRuntimeCapabilities } from '../../mobile/src/new-workspace/creation/worktree-create-capability'
export { readRepoHooksSetupCommand } from '../../mobile/src/new-workspace/creation/setup-hook-trust'
export {
  launchAgentInExistingWorkspace,
  supportsMobileExistingAgentLaunch
} from '../../mobile/src/session/agent-launch/mobile-existing-agent-launch'
export { markRpcDeliveryUnknown } from '../../mobile/src/transport/rpc/rpc-delivery-ambiguity'
export { LogicalClientCutoverError } from '../../mobile/src/transport/connection/logical-client-cutover-error'
export { hostProjectGroupsRead } from '../../mobile/src/worktree/project-sections/project-sections-operations'
export { isWorktreeActive } from '../../mobile/src/worktree/workspace-list/workspace-row-filtering'
export { botsListRead, phoneBotSchema } from '../../mobile/src/bots/host-bots-operations'
export { relativePathInsideRoot } from '../../src/shared/file-access/cross-platform-path'
export { resolveHydratedTaskViewState } from '../../mobile/src/tasks/task-list/mobile-tasks-hydrated-view-state'
export { scopeGitHubTaskSearch } from '../../src/shared/work-items/task-github-search'
export {
  CROSS_REPO_DISPLAY_LIMIT,
  getTaskPagePerRepoLimit,
  PER_REPO_FETCH_LIMIT
} from '../../src/shared/work-items/work-item-pagination'
export { searchJiraIssuesByInput } from '../../src/shared/jira/jira-issue-input-search'
export {
  githubWorkItemDetailSchema,
  gitlabWorkItemDetailSchema
} from '../../mobile/src/tasks/item-detail/task-item-detail-reply-schema'

import {
  buildTaskWorkspaceCreateParams as buildMobileTaskParams,
  startupAgentCreateFields,
  type WorkspaceCreateTaskItem
} from '../../mobile/src/new-workspace/creation/workspace-create-params'
import { getUsableLinearBranchName } from '../../src/shared/new-workspace/workspace-source'
import type { TaskItemEntry } from './tasks-adapter'
import type { TuiAgent } from '../../src/shared/agent-launch/catalog/tui-agent'

export function buildBlankWorkspaceCreateParams(args: {
  repoId: string
  name: string
  nameWasGenerated: boolean
  agentId?: string
  setupDecision?: 'run' | 'skip' | 'inherit'
  baseBranch?: string
  comment?: string
  clientMutationId?: string
}) {
  const agent =
    args.agentId && args.agentId !== '__blank__' ? (args.agentId as TuiAgent) : undefined
  return {
    repo: `id:${args.repoId}`,
    setupDecision: args.setupDecision ?? 'inherit',
    name: args.name,
    ...(args.nameWasGenerated
      ? { displayNameKind: 'generated' as const, nameWasGenerated: true }
      : { displayName: args.name, displayNameKind: 'user' as const }),
    ...(args.baseBranch?.trim() ? { baseBranch: args.baseBranch.trim() } : {}),
    ...(args.comment?.trim() ? { comment: args.comment.trim() } : {}),
    ...(args.clientMutationId ? { clientMutationId: args.clientMutationId } : {}),
    ...startupAgentCreateFields(agent)
  }
}

export function buildTaskWorkspaceCreateParams(args: {
  item: TaskItemEntry
  targetRepoId: string
  setupDecision?: 'run' | 'skip' | 'inherit'
  agent?: string
  workspaceName?: string
  note?: string
  baseBranch?: string
}) {
  const { item, targetRepoId } = args
  const taskItem: WorkspaceCreateTaskItem =
    item.provider === 'github'
      ? {
          provider: 'github',
          source: {
            type: item.itemType === 'pr' ? 'pr' : 'issue',
            repoId: item.repoId || targetRepoId,
            number: item.number,
            title: item.title,
            url: item.url
          }
        }
      : item.provider === 'gitlab' || item.provider === 'gitlabTodo'
        ? {
            provider: 'gitlab',
            source: {
              type: item.itemType === 'mr' || item.itemType === 'MergeRequest' ? 'mr' : 'issue',
              repoId: item.repoId || targetRepoId,
              number: item.number,
              title: item.title,
              url: item.url
            }
          }
        : item.provider === 'jira'
          ? { provider: 'jira', source: { key: item.identifier, title: item.title, url: item.url } }
          : {
              provider: 'linear',
              source: {
                identifier: item.identifier,
                title: item.title,
                url: item.url,
                ...(item.workspaceId ? { workspaceId: item.workspaceId } : {})
              }
            }
  return buildMobileTaskParams({
    item: taskItem,
    targetRepoId,
    setupDecision: args.setupDecision ?? 'inherit',
    agent: (args.agent as 'blank' | undefined) ?? 'claude',
    workspaceName: args.workspaceName,
    note: args.note,
    baseBranch: args.baseBranch || undefined,
    branchNameOverride:
      item.provider === 'linear' ? getUsableLinearBranchName(item.branchName) : undefined,
    nameIsAutoManaged: !args.workspaceName?.trim()
  })
}
