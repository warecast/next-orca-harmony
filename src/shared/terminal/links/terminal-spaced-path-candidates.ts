import {
  ROOTED_PATH_START_PATTERN,
  hasPathSeparator,
  trimTerminalPathBoundaryPunctuation,
  type DetectedTerminalFileLinkRange
} from './terminal-file-link-detection-ranges'

// Spaced readings are guesses the host's existence check settles, so no rule predicts where a path ends.
const MAX_SPACED_PATH_WORDS = 10
// Why: the path regex stops at `#&=!`, which spaced folder names (`C# Projects`) may contain.
const PATH_WORD_CONTINUATION_REGEX = /[^\s()[\]{}'",;<>|`]*/y
// One single-spaced word; quotes and brackets end a spaced path.
const SPACED_PATH_WORD_REGEX = / ([^\s()[\]{}'",;<>|`]+)/y
const PATH_WORD_CHAR_PATTERN = /[^\s()[\]{}'",;<>|`]/
// Common file systems cap a name at 255, so a longer word is no folder and is not worth walking.
const MAX_PATH_NAME_LENGTH = 255
const FILENAME_PATTERN = /\.[\p{L}\p{N}][\p{L}\p{N}\p{M}_+-]*(?::\d+)?(?::\d+)?[.,;:!?]*$/u

// Tested on the two characters before a word: line start, a column gap, or a `label: `.
const PRINTED_PATH_START_PATTERN = /^(?:\s*|[^]?[^\S ]|:\s)$/

// Why: a tool prints `My Docs/a.txt` unquoted, so the path regex starts at its second word.
// Every guess costs a host file check, so only the reading from the printed start is offered.
function growLeftSpacedPathRange(
  lineText: string,
  range: DetectedTerminalFileLinkRange
): DetectedTerminalFileLinkRange | null {
  let startIndex = range.startIndex
  for (let words = 0; words <= MAX_SPACED_PATH_WORDS; words += 1) {
    if (PRINTED_PATH_START_PATTERN.test(lineText.slice(Math.max(0, startIndex - 2), startIndex))) {
      return startIndex < range.startIndex
        ? { text: lineText.slice(startIndex, range.endIndex), startIndex, endIndex: range.endIndex }
        : null
    }
    const wordEnd = startIndex - 1
    if (lineText[wordEnd] !== ' ') {
      return null
    }
    const earliestStart = Math.max(0, wordEnd - MAX_PATH_NAME_LENGTH)
    let wordStart = wordEnd
    while (wordStart > earliestStart && PATH_WORD_CHAR_PATTERN.test(lineText[wordStart - 1])) {
      wordStart -= 1
    }
    const word = lineText.slice(wordStart, wordEnd)
    // A sibling file (`a.ts`, `src/a.ts`) or a flag is never part of this path.
    if (
      word === '' ||
      hasPathSeparator(word) ||
      FILENAME_PATTERN.test(word) ||
      word.startsWith('-')
    ) {
      return null
    }
    startIndex = wordStart
  }
  return null
}

/** Rooted: one reading per following word, up to ten; relative: its first filename, and one reading from the printed start on its left. `wordEndIndex` ends the path's own word. */
export function growSpacedPathRanges(
  lineText: string,
  path: DetectedTerminalFileLinkRange,
  rawEndIndex: number
): { ranges: DetectedTerminalFileLinkRange[]; wordEndIndex: number } {
  PATH_WORD_CONTINUATION_REGEX.lastIndex = rawEndIndex
  const continuation = PATH_WORD_CONTINUATION_REGEX.exec(lineText)?.[0] ?? ''
  const wordEndIndex = rawEndIndex + continuation.length
  const ranges: DetectedTerminalFileLinkRange[] = []
  // Why: a trimmed closer (`(src/a.ts) now`) ends the path, a URL is a different link, and
  // a word that continues the path past unsupported punctuation (`/tmp/$draft/a.md`) is never one link.
  if (
    /[^.]/.test(lineText.slice(path.endIndex, rawEndIndex)) ||
    continuation.includes('://') ||
    hasPathSeparator(continuation)
  ) {
    return { ranges, wordEndIndex }
  }
  const relative = !ROOTED_PATH_START_PATTERN.test(path.text)
  const leftRange = relative ? growLeftSpacedPathRange(lineText, path) : null
  if (leftRange) {
    ranges.push(leftRange)
  }
  // Why: relative paths come in dense lists (`src/a.ts src/b.ts`), so they grow only to their first filename.
  if (relative && FILENAME_PATTERN.test(path.text + continuation)) {
    return { ranges, wordEndIndex }
  }
  SPACED_PATH_WORD_REGEX.lastIndex = wordEndIndex
  let match: RegExpExecArray | null
  for (
    let words = 0;
    words < MAX_SPACED_PATH_WORDS &&
    (match = SPACED_PATH_WORD_REGEX.exec(lineText)) !== null &&
    // Why: `./a.ts ./b.ts` names two paths, and a `scheme://` word starts a URL.
    !ROOTED_PATH_START_PATTERN.test(match[1]) &&
    !match[1].includes('://');
    words += 1
  ) {
    const filename = FILENAME_PATTERN.test(match[1])
    if (relative && !filename) {
      continue
    }
    const range = trimTerminalPathBoundaryPunctuation(
      lineText.slice(path.startIndex, SPACED_PATH_WORD_REGEX.lastIndex),
      path.startIndex
    )
    if (range) {
      ranges.push(range)
      if (leftRange) {
        ranges.push({
          text: lineText.slice(leftRange.startIndex, range.endIndex),
          startIndex: leftRange.startIndex,
          endIndex: range.endIndex
        })
      }
    }
    if (relative) {
      break
    }
  }
  return { ranges, wordEndIndex }
}
