export type GitChangeEntry = {
  path: string
  status: string
  staged: boolean
}

export type GitStatusSnapshot = {
  branch: string
  ahead: number
  behind: number
  changes: GitChangeEntry[]
  readError?: string
  hasUpstream?: boolean
  upstreamName?: string
  didHitLimit?: boolean
}

export type GitHistoryCommitItem = {
  id: string
  shortId: string
  parentIds: string[]
  subject: string
  message: string
  author: string
  timestamp: number | null
  files: number
  insertions: number
  deletions: number
  pushed: boolean | null
}

export type GitHistoryPage = {
  items: GitHistoryCommitItem[]
  hasMore: boolean
  canPage: boolean
  nextSkip: number
  baseRefName: string
}

export type GitComparedFileEntry = {
  path: string
  status: string
  oldPath: string
  added: number
  removed: number
}

export type GitCommitCompareSnapshot = {
  commitOid: string
  parentOid: string
  status: string
  changedFiles: number
  entries: GitComparedFileEntry[]
  errorMessage: string
}

export type GitBranchCompareSnapshot = {
  baseRef: string
  compareRef: string
  baseOid: string
  headOid: string
  mergeBase: string
  status: string
  changedFiles: number
  commitsAhead: number
  commitsBehind: number
  entries: GitComparedFileEntry[]
  errorMessage: string
}

export type SourceControlCapabilities = {
  canStage: boolean
  canCommit: boolean
  canSync: boolean
  canCompare: boolean
  canHistory: boolean
}

export const READ_ONLY_SOURCE_CONTROL_CAPABILITIES: SourceControlCapabilities = {
  canStage: false,
  canCommit: false,
  canSync: false,
  canCompare: true,
  canHistory: true
}

export const FULL_SOURCE_CONTROL_CAPABILITIES: SourceControlCapabilities = {
  canStage: true,
  canCommit: true,
  canSync: true,
  canCompare: true,
  canHistory: true
}
