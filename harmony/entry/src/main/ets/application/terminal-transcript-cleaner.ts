export type CleanTranscriptBlockKind = 'heading' | 'code' | 'diff' | 'text'

export type CleanTranscriptBlock = {
  kind: CleanTranscriptBlockKind
  content: string
}

const BOX_ONLY_LINE_RE = /^[\s\u2500-\u257f]+$/
const BOX_BORDER_LEFT_RE = /^\s*[\u2502\u2503\u2551] ?/
const BOX_BORDER_RIGHT_RE = / ?[\u2502\u2503\u2551]\s*$/
const SPINNER_ONLY_LINE_RE = /^[\s\u2800-\u28ff\u25d0-\u25d3]+$/
const SPINNER_PREFIX_LINE_RE = /^\s*[\u2801-\u28ff\u25d0-\u25d3](?:\s|$)/

const FENCE_OPEN_RE = /^ {0,3}(`{3,}|~{3,})(.*)$/
const ATX_HEADING_RE = /^#{1,6}\s+\S/

function skipStringTerminatedSequence(input: string, start: number): number {
  let i = start
  while (i < input.length) {
    const code = input.charCodeAt(i)
    if (code === 0x07) {
      return i + 1
    }
    if (code === 0x1b && i + 1 < input.length && input.charCodeAt(i + 1) === 0x5c) {
      return i + 2
    }
    i += 1
  }
  return i
}

export function stripTerminalControlChars(input: string): string {
  let out = ''
  let i = 0
  while (i < input.length) {
    const code = input.charCodeAt(i)
    if (code === 0x1b) {
      if (i + 1 >= input.length) {
        break
      }
      const next = input.charCodeAt(i + 1)
      if (next === 0x5b) {
        // CSI sequence: ESC [ <params/intermediates> <final>
        let j = i + 2
        while (j < input.length) {
          const c = input.charCodeAt(j)
          if (c < 0x20 || c > 0x3f) {
            break
          }
          j += 1
        }
        if (j < input.length && input.charCodeAt(j) >= 0x40 && input.charCodeAt(j) <= 0x7e) {
          j += 1
        }
        i = j
        continue
      }
      if (next === 0x5d || next === 0x50 || next === 0x5f || next === 0x5e || next === 0x58) {
        // OSC / DCS / APC / PM / SOS terminated by BEL or ST (ESC \)
        i = skipStringTerminatedSequence(input, i + 2)
        continue
      }
      if (next >= 0x40 && next <= 0x5f) {
        i += 2
        continue
      }
      i += 1
      continue
    }
    if ((code < 0x20 && code !== 0x09 && code !== 0x0a && code !== 0x0d) || code === 0x7f) {
      i += 1
      continue
    }
    out += input[i]
    i += 1
  }

  const rawLines = out.replace(/\r\n/g, '\n').split('\n')
  const resolvedLines: string[] = []
  for (let idx = 0; idx < rawLines.length; idx += 1) {
    const line = rawLines[idx]
    if (!line.includes('\r')) {
      resolvedLines.push(line)
      continue
    }
    // Simulate terminal CR overwrite: keep the last non-empty segment on the line.
    const segments = line.split('\r')
    let chosen = ''
    for (let j = segments.length - 1; j >= 0; j -= 1) {
      if (segments[j].length > 0) {
        chosen = segments[j]
        break
      }
    }
    resolvedLines.push(chosen)
  }
  return resolvedLines.join('\n')
}

export function isDiffStartLine(lines: string[], index: number): boolean {
  const line = lines[index]
  if (line.startsWith('diff --git ') || line.startsWith('@@ ')) {
    return true
  }
  if (line.startsWith('--- ')) {
    return index + 1 < lines.length && lines[index + 1].startsWith('+++ ')
  }
  if (line.startsWith('+++ ')) {
    return (
      index + 1 < lines.length &&
      (lines[index + 1].startsWith('@@ ') ||
        lines[index + 1].startsWith('+') ||
        lines[index + 1].startsWith('-'))
    )
  }
  return false
}

export function isDiffContinuationLine(line: string): boolean {
  if (line.length === 0) {
    return false
  }
  return (
    line.startsWith('diff --git ') ||
    line.startsWith('index ') ||
    line.startsWith('new file mode ') ||
    line.startsWith('deleted file mode ') ||
    line.startsWith('similarity index ') ||
    line.startsWith('dissimilarity index ') ||
    line.startsWith('rename from ') ||
    line.startsWith('rename to ') ||
    line.startsWith('copy from ') ||
    line.startsWith('copy to ') ||
    line.startsWith('--- ') ||
    line.startsWith('+++ ') ||
    line.startsWith('@@ ') ||
    line.startsWith('+') ||
    line.startsWith('-') ||
    line.startsWith(' ') ||
    line.startsWith('\\ No newline')
  )
}

function isChromeOrSpinnerLine(line: string): boolean {
  if (line.length === 0) {
    return false
  }
  return (
    BOX_ONLY_LINE_RE.test(line) ||
    SPINNER_ONLY_LINE_RE.test(line) ||
    SPINNER_PREFIX_LINE_RE.test(line)
  )
}

function unwrapBoxBorders(line: string): string {
  if (!BOX_BORDER_LEFT_RE.test(line)) {
    return line
  }
  let stripped = line.replace(BOX_BORDER_LEFT_RE, '')
  if (BOX_BORDER_RIGHT_RE.test(stripped)) {
    stripped = stripped.replace(BOX_BORDER_RIGHT_RE, '')
  }
  return stripped.trimEnd()
}

function flushTextBuffer(buffer: string[], blocks: CleanTranscriptBlock[]): void {
  const content = buffer.join('\n').trim()
  buffer.length = 0
  if (content.length > 0) {
    blocks.push({ kind: 'text', content })
  }
}

export function cleanTerminalTranscript(rawText: string): CleanTranscriptBlock[] {
  if (rawText.length === 0) {
    return []
  }

  const sanitizedLines = stripTerminalControlChars(rawText).split('\n')
  const cleanedLines: string[] = []
  let inFence = false
  let fenceChar = ''
  let fenceLen = 0
  let prevBlank = true

  for (let i = 0; i < sanitizedLines.length; i += 1) {
    const rawLine = sanitizedLines[i]
    const fenceMatch = FENCE_OPEN_RE.exec(rawLine)

    if (inFence) {
      cleanedLines.push(rawLine.trimEnd())
      if (
        fenceMatch &&
        fenceMatch[1][0] === fenceChar &&
        fenceMatch[1].length >= fenceLen &&
        fenceMatch[2].trim().length === 0
      ) {
        inFence = false
        prevBlank = false
      }
      continue
    }

    if (fenceMatch) {
      inFence = true
      fenceChar = fenceMatch[1][0]
      fenceLen = fenceMatch[1].length
      cleanedLines.push(rawLine.trimEnd())
      prevBlank = false
      continue
    }

    if (isChromeOrSpinnerLine(rawLine)) {
      continue
    }

    const line = unwrapBoxBorders(rawLine).trimEnd()
    if (line.trim().length === 0) {
      if (!prevBlank) {
        cleanedLines.push('')
        prevBlank = true
      }
      continue
    }

    cleanedLines.push(line)
    prevBlank = false
  }

  let end = cleanedLines.length
  while (end > 0 && cleanedLines[end - 1].length === 0) {
    end -= 1
  }
  cleanedLines.length = end

  const blocks: CleanTranscriptBlock[] = []
  const textBuffer: string[] = []
  let i = 0

  while (i < cleanedLines.length) {
    const line = cleanedLines[i]
    if (line.length === 0) {
      flushTextBuffer(textBuffer, blocks)
      i += 1
      continue
    }

    const fenceMatch = FENCE_OPEN_RE.exec(line)
    if (fenceMatch) {
      flushTextBuffer(textBuffer, blocks)
      const markerChar = fenceMatch[1][0]
      const markerLen = fenceMatch[1].length
      const start = i
      i += 1
      while (i < cleanedLines.length) {
        const closeMatch = FENCE_OPEN_RE.exec(cleanedLines[i])
        i += 1
        if (
          closeMatch &&
          closeMatch[1][0] === markerChar &&
          closeMatch[1].length >= markerLen &&
          closeMatch[2].trim().length === 0
        ) {
          break
        }
      }
      const codeContent = cleanedLines.slice(start, i).join('\n').trimEnd()
      if (codeContent.length > 0) {
        blocks.push({ kind: 'code', content: codeContent })
      }
      continue
    }

    if (isDiffStartLine(cleanedLines, i)) {
      flushTextBuffer(textBuffer, blocks)
      const start = i
      i += 1
      while (i < cleanedLines.length && isDiffContinuationLine(cleanedLines[i])) {
        i += 1
      }
      const diffContent = cleanedLines.slice(start, i).join('\n').trimEnd()
      if (diffContent.length > 0) {
        blocks.push({ kind: 'diff', content: diffContent })
      }
      continue
    }

    if (ATX_HEADING_RE.test(line.trim())) {
      flushTextBuffer(textBuffer, blocks)
      blocks.push({ kind: 'heading', content: line.trim() })
      i += 1
      continue
    }

    textBuffer.push(line)
    i += 1
  }

  flushTextBuffer(textBuffer, blocks)
  return blocks
}

export function joinCleanTranscript(blocks: CleanTranscriptBlock[]): string {
  const parts: string[] = []
  for (let i = 0; i < blocks.length; i += 1) {
    const content = blocks[i].content.trim()
    if (content.length > 0) {
      parts.push(content)
    }
  }
  return parts.join('\n\n')
}
