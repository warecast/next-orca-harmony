/* oxlint-disable typescript/no-explicit-any, typescript/consistent-type-definitions */

declare module 'markdown-it' {
  export type MarkdownToken = {
    type: string
    tag: string
    info: string
    content: string
    children: MarkdownToken[] | null
    meta?: Record<string, any>
    [key: string]: any
  }
  export type MarkdownLinkMatch = {
    index: number
    lastIndex: number
    url: string
    text: string
    schema: string
    [key: string]: any
  }
  export default class MarkdownIt {
    constructor(options?: Record<string, any>)
    use(plugin: any, ...args: any[]): this
    parse(src: string, env?: any): MarkdownToken[]
    parseInline(src: string, env?: any): MarkdownToken[]
    render(src: string, env?: any): string
    validateLink(url: string): boolean
    linkify: {
      match: (text: string) => MarkdownLinkMatch[] | null
      matchAtStart: (text: string) => MarkdownLinkMatch | null
      [key: string]: any
    }
    inline: Record<string, any>
    block: Record<string, any>
    core: Record<string, any>
  }
}

declare module 'markdown-it-cjk-friendly' {
  const plugin: any
  export default plugin
}

declare module 'markdown-it-footnote' {
  const plugin: any
  export default plugin
}

declare module 'markdown-it/lib/rules_block/state_block.mjs' {
  type StateBlock = Record<string, any>
  const StateBlock: any
  export default StateBlock
}

declare module 'markdown-it/lib/rules_inline/state_inline.mjs' {
  type StateInline = Record<string, any>
  const StateInline: any
  export default StateInline
}
