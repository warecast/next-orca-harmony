import { translate } from '../../mobile/src/i18n/mobile-i18n'
import {
  getTranslatedHostContextLabel,
  resolveWorktreeHostId
} from '../../mobile/src/worktree/row-presentation/worktree-host-context-labels'
import {
  hostPlatformSchema,
  hostViewSettingsSchema
} from '../../mobile/src/host-screen/host-screen-reply-schema'
import { hostListSettingsRead } from '../../mobile/src/host-screen/view-settings/host-list-settings-operations'
import {
  applyDesktopViewSettings,
  INITIAL_MOBILE_VIEW,
  rowFiltersForView
} from '../../mobile/src/worktree/workspace-list/workspace-view-settings'
import {
  getWorktreeCardDetails,
  WORKTREE_CARD_PROPERTIES
} from '../../src/shared/worktree/row-display/card-properties'
import { buildSections } from '../../mobile/src/worktree/workspace-list/workspace-list-sections'
import { getLogicalRepoOrderRankById } from '../../src/shared/sidebar-list/sections/project-section-order'
import {
  getWorktreeDotStatus,
  hasWorktreeAgentState
} from '../../mobile/src/worktree/workspace-list/workspace-list-ordering'
import {
  agentDisplayLabel,
  agentDotState,
  agentRowTimeAt,
  agentStateLabel,
  formatTimeAgo
} from '../../mobile/src/worktree/agent-lineage/agent-row-display'
import { agentNoUpdateLabel } from '../../src/shared/agent-status/presentation/agent-row-decay-state'
import { flattenAgentRowLineage } from '../../mobile/src/worktree/agent-lineage/agent-row-lineage'
import { withoutNativeChatVisualDirectiveLines } from '../../src/shared/native-chat/visuals/native-chat-visual-directive'
import type { WorkspaceHostScope } from '../../src/shared/ui-chrome/ui-chrome-types'
import type { Worktree } from '../../mobile/src/worktree/workspace-list/workspace-list-types'

function isWorkspaceHostScope(value: string | undefined): value is WorkspaceHostScope {
  return (
    value === 'all' ||
    value === 'local' ||
    Boolean(value?.startsWith('ssh:')) ||
    Boolean(value?.startsWith('runtime:'))
  )
}

function asWorkspaceHostScope(value: string | undefined): WorkspaceHostScope | undefined {
  return isWorkspaceHostScope(value) ? value : undefined
}

export function computerSections(
  rows: Worktree[],
  search: string,
  ui: unknown,
  settings: unknown,
  botHomes: string[],
  platform: unknown,
  repoOrder?: string[]
) {
  const parsed = hostViewSettingsSchema.safeParse(ui)
  const view = parsed.success
    ? applyDesktopViewSettings(INITIAL_MOBILE_VIEW, {
        ...parsed.data,
        workspaceHostScope: asWorkspaceHostScope(parsed.data.workspaceHostScope),
        worktreeCardProperties:
          parsed.data.worktreeCardProperties &&
          WORKTREE_CARD_PROPERTIES.filter((key) =>
            parsed.data.worktreeCardProperties?.includes(key)
          )
      })
    : INITIAL_MOBILE_VIEW
  const prefs = hostListSettingsRead.interpret({ id: 'cards', ok: true, result: settings })
  const style = prefs.accepted ? prefs.value : view
  const details = getWorktreeCardDetails(view.worktreeCardProperties, style)
  const now = Date.now()
  const hostPlatform = hostPlatformSchema.parse(platform)
  const repoHosts = new Map()
  const homes = new Set(botHomes)
  const projectCatalog =
    repoOrder && repoOrder.length > 0
      ? {
          repos: [],
          grouping: null,
          projectGroups: [],
          repoOrder: getLogicalRepoOrderRankById(repoOrder),
          projectOrderBy: 'manual' as const
        }
      : undefined
  const groups = buildSections(
    translate,
    rows.filter((row) => !homes.has(row.worktreeId) && !row.isArchived),
    view.sortBy,
    rowFiltersForView(view),
    search,
    view.groupBy,
    new Set(),
    projectCatalog,
    view.workspaceStatuses,
    undefined,
    prefs.accepted && prefs.value.showPinnedWorktreesInGroups
  )
  return groups
    .map(({ key, title, data }) => ({
      key,
      title,
      cards: data.map(({ row, view: item }) => {
        const folder = row.workspaceKind === 'folder-workspace'
        const agents = !details.inlineAgents
          ? []
          : flattenAgentRowLineage(row.agents ?? []).map(({ row: agent, depth }) => {
              const state = agentDotState(agent, now)
              const reply = agent.lastAssistantMessage
              return {
                pane: agent.paneKey,
                agent: agent.agentType ?? '',
                depth,
                state,
                stateLabel: agentStateLabel(state, translate),
                title: agentDisplayLabel(
                  reply
                    ? {
                        ...agent,
                        lastAssistantMessage: withoutNativeChatVisualDirectiveLines(reply)
                      }
                    : agent,
                  now,
                  translate
                ),
                age:
                  state === 'unverifiable'
                    ? agentNoUpdateLabel(agent, now)
                    : formatTimeAgo(agentRowTimeAt(agent), now, translate)
              }
            })
        const rawAgents = row.agents ?? []
        let activityAt = typeof row.lastOutputAt === 'number' ? row.lastOutputAt : 0
        for (const agent of rawAgents) {
          const at = agentRowTimeAt(agent)
          if (at > activityAt) {
            activityAt = at
          }
        }
        return {
          id: row.worktreeId,
          title: row.displayName,
          active: !!row.isActive,
          unread: !!row.unread,
          state: hasWorktreeAgentState(row) ? getWorktreeDotStatus(row) : '',
          count: row.liveTerminalCount,
          pr: details.pr && row.linkedPR ? `#${row.linkedPR.number}` : '',
          repo: view.groupBy !== 'repo' || item.showProjectName ? row.repo : '',
          meta: details.identity
            ? folder
              ? row.comment?.trim() || row.path
              : (row.branch?.replace(/^refs\/heads\//, '') ?? '')
            : '',
          host: details.host
            ? (item.hostContextLabel ??
              getTranslatedHostContextLabel(
                resolveWorktreeHostId(row, repoHosts),
                { hostPlatform },
                translate
              ))
            : '',
          compactAgents:
            view.agentActivityDisplayMode !== 'full' &&
            agents.filter((agent) => agent.depth === 0).length > 1,
          agents,
          pinned: !!row.isPinned,
          isFolder: folder,
          branch: folder ? '' : (row.branch?.replace(/^refs\/heads\//, '') ?? ''),
          path: row.path,
          activityAt
        }
      })
    }))
    .filter((section) => section.cards.length)
}
