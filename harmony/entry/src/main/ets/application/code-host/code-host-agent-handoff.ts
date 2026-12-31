export type CodeHostHandoffTarget = {
  kind: 'pr' | 'issue'
  repoFullName: string
  number: number
  title: string
  url: string
  body: string
  headRef?: string
  baseRef?: string
}

export function buildCodeHostAgentPrompt(
  target: CodeHostHandoffTarget,
  maxBodyChars: number = 1200
): string {
  const tag = target.kind === 'pr' ? 'PR' : 'Issue'
  const lines: string[] = [
    `[${tag}] ${target.repoFullName}#${target.number}: ${target.title.trim()}`
  ]
  if (target.headRef && target.baseRef) {
    lines.push(`Branch: ${target.headRef} -> ${target.baseRef}`)
  }
  if (target.url.trim()) {
    lines.push(`URL: ${target.url.trim()}`)
  }
  const cleanBody = target.body.trim()
  if (cleanBody) {
    const limit = Math.max(100, maxBodyChars)
    const snippet = cleanBody.length > limit ? `${cleanBody.slice(0, limit)}…` : cleanBody
    lines.push('', snippet)
  }
  lines.push(
    '',
    target.kind === 'pr'
      ? 'Please review this PR, check for regressions, and propose focused improvements or fixes.'
      : 'Please investigate this issue, identify the root cause, and propose or implement a minimal fix with tests.'
  )
  return lines.join('\n')
}
