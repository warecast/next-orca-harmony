import { NO_WORKSPACE_ROW_FILTERS } from '../../src/shared/workspace-view/workspace-row-filters'
import { filterWorktrees } from '../../mobile/src/worktree/workspace-list/workspace-row-filtering'
import type { Worktree } from '../../mobile/src/worktree/workspace-list/workspace-list-types'
import { suggestCreatureNameForPaths } from '../../src/shared/worktree/naming/worktree-name-suggestion'
import { EMPTY_RETIRED_NAME_REGISTRY } from '../../src/shared/worktree/naming/retired-name-registry'

export function workspaceIds(rows: Worktree[], query: string) {
  return filterWorktrees(rows, NO_WORKSPACE_ROW_FILTERS, query).map((row) => row.worktreeId)
}

export function suggestCreatureWorkspaceName(
  existingPaths: string[],
  retiredNames: string[] = [],
  exhaustedTiers = 0
) {
  return suggestCreatureNameForPaths(existingPaths, Math.random, {
    ...EMPTY_RETIRED_NAME_REGISTRY,
    names: retiredNames,
    exhaustedTiers
  })
}
