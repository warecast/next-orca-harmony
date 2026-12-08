import { runtimeRepoListSchema } from '../../mobile/src/session/agent-launch/mobile-agent-detection-reply-schema'
import { LOCAL_EXECUTION_HOST_ID } from '../../src/shared/execution-host/execution-host'

export function repoOptions(result: unknown) {
  return runtimeRepoListSchema
    .parse(result)
    .filter((repo) => repo.kind !== 'folder')
    .map((repo) => ({
      id: repo.id,
      value: typeof repo.displayName === 'string' ? repo.displayName : repo.id
    }))
}

export function repoCatalogOptions(result: unknown) {
  return runtimeRepoListSchema.parse(result).map((repo) => {
    const kind = typeof repo.kind === 'string' ? repo.kind : 'git'
    const isGit = kind !== 'folder'
    const executionHostId =
      typeof repo.executionHostId === 'string' && repo.executionHostId
        ? repo.executionHostId
        : LOCAL_EXECUTION_HOST_ID
    const connectionId = typeof repo.connectionId === 'string' ? repo.connectionId : ''
    const path = typeof repo.path === 'string' ? repo.path : ''
    return {
      id: repo.id,
      value: typeof repo.displayName === 'string' ? repo.displayName : repo.id,
      kind,
      isGit,
      executionHostId,
      connectionId,
      path
    }
  })
}
