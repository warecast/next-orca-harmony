const BARE_URL_PROSE_BOUNDARY =
  /[\u3001\u3002\uFF0C\uFF0E\uFF01\uFF1F\uFF1A\uFF1B\uFF08\uFF09\u3010\u3011\u300A\u300B\u300C\u300D\u300E\u300F\u201C\u201D\u2018\u2019\u2026\u2014]/
const TRAILING_URL_PUNCTUATION = '.,;:!?\'`"*~'

export type BareUrlSplit = {
  url: string
  trailing: string
}

function hasUnbalancedClosingBracket(url: string, openCh: string, closeCh: string): boolean {
  let depth = 0
  for (let i = 0; i < url.length; i++) {
    const ch = url.charAt(i)
    if (ch === openCh) {
      depth += 1
    } else if (ch === closeCh) {
      depth -= 1
    }
  }
  return depth < 0
}

export function splitBareUrlToken(rawToken: string): BareUrlSplit {
  let cut = rawToken.length
  const proseIdx = rawToken.search(BARE_URL_PROSE_BOUNDARY)
  if (proseIdx !== -1 && proseIdx < cut) {
    cut = proseIdx
  }
  const boldIdx = rawToken.indexOf('**')
  if (boldIdx !== -1 && boldIdx < cut) {
    cut = boldIdx
  }
  const strikeIdx = rawToken.indexOf('~~')
  if (strikeIdx !== -1 && strikeIdx < cut) {
    cut = strikeIdx
  }

  let url = rawToken.slice(0, cut)
  while (url.length > 0) {
    const last = url.slice(-1)
    if (TRAILING_URL_PUNCTUATION.includes(last)) {
      url = url.slice(0, -1)
      continue
    }
    if (last === ')' && hasUnbalancedClosingBracket(url, '(', ')')) {
      url = url.slice(0, -1)
      continue
    }
    if (last === ']' && hasUnbalancedClosingBracket(url, '[', ']')) {
      url = url.slice(0, -1)
      continue
    }
    if (last === '}' && hasUnbalancedClosingBracket(url, '{', '}')) {
      url = url.slice(0, -1)
      continue
    }
    if (last === '_' && url.endsWith('__')) {
      url = url.slice(0, -2)
      continue
    }
    break
  }

  const schemeEnd = url.indexOf('://')
  if (schemeEnd === -1 || url.length <= schemeEnd + 3) {
    return { url: '', trailing: rawToken }
  }
  return { url, trailing: rawToken.slice(url.length) }
}
