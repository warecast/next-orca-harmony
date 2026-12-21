const FRONT_MATTER_RE = /^\uFEFF?(---|\+\+\+)[ \t]*\r?\n(?:[\s\S]*?\r?\n)??\1[ \t]*(?:\r?\n|$)/

export type FrontMatter = {
  /** Raw front matter including delimiters and any trailing newline. */
  raw: string
  body: string
}

/** A leading --- (YAML) or +++ (TOML) block, split from the body after it. */
export function extractFrontMatter(content: string): FrontMatter | null {
  const match = content.match(FRONT_MATTER_RE)
  if (!match) {
    return null
  }
  const raw = match[0]
  const body = content.slice(raw.length)
  return { raw, body }
}

/** Front matter as a code block: read as Markdown, its closing `---` turns the fields into a heading. */
export function withFrontMatterAsCode(content: string): string {
  const frontMatter = extractFrontMatter(content)
  if (!frontMatter) {
    return content
  }
  const raw = frontMatter.raw
  const body = frontMatter.body
  // Fields sit between the opening delimiter line and the closing one.
  const fields = raw.slice(raw.indexOf('\n') + 1, raw.trimEnd().lastIndexOf('\n') + 1)
  if (!fields.trim()) {
    return body
  }
  // A fence longer than any `~` run in the fields, so a field line can't close it.
  const tildeRuns = fields.match(/~+/g)
  let longest = 3
  if (tildeRuns !== null) {
    for (let i = 0; i < tildeRuns.length; i++) {
      if (tildeRuns[i].length > longest) {
        longest = tildeRuns[i].length
      }
    }
  }
  const codeFence = '~'.repeat(longest + 1)
  const language = /^\uFEFF?\+/.test(raw) ? 'toml' : 'yaml'
  return `${codeFence}${language}\n${fields}${codeFence}\n\n${body}`
}
