import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import path from 'node:path'
import {
  extractTerminalEntities,
  formatQuoteForComposer
} from '../entry/src/main/ets/application/terminal-entity-extractor.ts'
import {
  cleanTerminalTranscript,
  joinCleanTranscript,
  stripTerminalControlChars
} from '../entry/src/main/ets/application/terminal-transcript-cleaner.ts'
import {
  resolveTerminalShortcut,
  shouldAppHandleGlobalShortcut
} from '../entry/src/main/ets/application/terminal-shortcut-policy.ts'

// --- 1. terminal-entity-extractor ---
{
  assert.deepEqual(extractTerminalEntities(''), [])

  const sample = [
    '\x1b[36mDocs:\x1b[0m https://example.com/docs/guide.',
    'See (https://en.wikipedia.org/wiki/Foo_(bar)), and http://localhost:3000/api!',
    'Repeat https://example.com/docs/guide',
    'Modified src/foo/bar.ts:42:7 and ./local/file.ets, plus /Volumes/Data/app.cpp:12',
    'Ratios like 12/30 and dates 2027/01/02 are ignored.',
    '$ git status --short',
    'git status --short',
    'pnpm check:changed',
    'npm run build',
    'cargo test --lib',
    'go test ./...',
    'docker ps -a',
    'hdc shell ls',
    'ssh user@host',
    'Please go to the next page for details.',
    '```ts',
    'const x = 1',
    '```',
    'diff --git a/src/foo.ts b/src/foo.ts',
    '--- a/src/foo.ts',
    '+++ b/src/foo.ts',
    '@@ -1,2 +1,2 @@',
    '-const a = 1',
    '+git status',
    'TypeError: Cannot read properties of undefined',
    'Error: ENOENT: no such file',
    'panic: runtime error: index out of range',
    'FAIL harmony/scripts/foo.mjs',
    'Test suite FAILED',
    '    at runTask (src/foo/bar.ts:42:7)',
    '    at runTask (src/foo/bar.ts:42:7)'
  ].join('\n')

  const groups = extractTerminalEntities(sample, [
    'https://osc8.example.org/item;',
    'https://example.com/docs/guide'
  ])
  const byKind = new Map(groups.map((g) => [g.kind, g.items]))

  assert.deepEqual(
    groups.map((g) => g.kind),
    ['url', 'path', 'command', 'code', 'error']
  )

  const urls = byKind.get('url').map((item) => item.value)
  assert.deepEqual(urls, [
    'https://osc8.example.org/item',
    'https://example.com/docs/guide',
    'https://en.wikipedia.org/wiki/Foo_(bar)',
    'http://localhost:3000/api'
  ])

  const paths = byKind.get('path')
  assert.deepEqual(
    paths.map((item) => item.value),
    [
      'src/foo/bar.ts:42:7',
      './local/file.ets',
      '/Volumes/Data/app.cpp:12',
      'src/foo.ts',
      'harmony/scripts/foo.mjs'
    ]
  )
  assert.equal(paths[0].line, 42)
  assert.equal(paths[0].column, 7)
  assert.equal(paths[1].line, undefined)
  assert.equal(paths[2].line, 12)
  assert.equal(paths[2].column, undefined)
  assert.equal(
    paths.some((item) => item.value.includes('wikipedia') || item.value.includes('localhost')),
    false
  )

  const commands = byKind.get('command').map((item) => item.value)
  assert.deepEqual(commands, [
    'git status --short',
    'pnpm check:changed',
    'npm run build',
    'cargo test --lib',
    'go test ./...',
    'docker ps -a',
    'hdc shell ls',
    'ssh user@host'
  ])

  const codeItems = byKind.get('code')
  assert.equal(codeItems.length, 2)
  assert.equal(codeItems[0].value, '```ts\nconst x = 1\n```')
  assert.ok(codeItems[1].value.startsWith('diff --git a/src/foo.ts b/src/foo.ts'))
  assert.ok(codeItems[1].value.includes('+git status'))

  const errors = byKind.get('error').map((item) => item.value)
  assert.deepEqual(errors, [
    'TypeError: Cannot read properties of undefined',
    'Error: ENOENT: no such file',
    'panic: runtime error: index out of range',
    'FAIL harmony/scripts/foo.mjs',
    'Test suite FAILED',
    'at runTask (src/foo/bar.ts:42:7)'
  ])

  // Unclosed fence should still yield a code block
  const unclosed = extractTerminalEntities('```sh\necho hi')
  const unclosedCode = unclosed.find((group) => group.kind === 'code')
  assert.ok(unclosedCode)
  assert.equal(unclosedCode.items[0].value, '```sh\necho hi')

  // formatQuoteForComposer
  assert.equal(formatQuoteForComposer('  \n\n  '), '')
  assert.equal(formatQuoteForComposer('line 1\n\nline 2'), '> line 1\n>\n> line 2')
  assert.equal(formatQuoteForComposer('https://example.com/a', 'url'), '> https://example.com/a')
  assert.equal(formatQuoteForComposer('src/foo.ts:12:3', 'path'), '> `src/foo.ts:12:3`')
  assert.equal(
    formatQuoteForComposer('pnpm check:changed', 'command'),
    '```sh\npnpm check:changed\n```'
  )
  assert.equal(
    formatQuoteForComposer('const a = 1\nconst b = 2', 'code'),
    '```\nconst a = 1\nconst b = 2\n```'
  )
  assert.equal(
    formatQuoteForComposer('@@ -1,1 +1,1 @@\n-a\n+b', 'code'),
    '```diff\n@@ -1,1 +1,1 @@\n-a\n+b\n```'
  )
  assert.equal(formatQuoteForComposer('```ts\nconst a = 1\n```', 'code'), '```ts\nconst a = 1\n```')
  assert.equal(
    formatQuoteForComposer('example ```nested``` block', 'code'),
    '````\nexample ```nested``` block\n````'
  )
  assert.equal(
    formatQuoteForComposer('Error: boom\n    at fn (a.ts:1:2)', 'error'),
    '> Error: boom\n>     at fn (a.ts:1:2)'
  )
}

// --- 2. terminal-transcript-cleaner ---
{
  assert.equal(stripTerminalControlChars('\x1b[31mred\x1b[0m\x07'), 'red')
  assert.equal(stripTerminalControlChars('\x1b]8;;https://example.com\x07link\x1b]8;;\x07'), 'link')
  assert.equal(stripTerminalControlChars('10%\r50%\r100%'), '100%')

  assert.deepEqual(cleanTerminalTranscript(''), [])
  assert.equal(joinCleanTranscript([]), '')

  const raw = [
    '',
    '╭────────────────────────╮',
    '│ \x1b[1m## Build Report\x1b[0m        │',
    '├────────────────────────┤',
    '⠋ Compiling modules...',
    '⠹',
    '◐ Linking...',
    '━━━━━━━━━━━━━━━━━━━━━━━━━━',
    '',
    '',
    'Done in 2.3s',
    '12%\r64%\r100% complete',
    '',
    '| Col A | Col B |',
    '| 1 | 2 |',
    '',
    '```txt',
    '╭─ kept inside code ─╮',
    '⠋ spinner inside code',
    '```',
    '',
    'diff --git a/a.ts b/a.ts',
    '--- a/a.ts',
    '+++ b/a.ts',
    '@@ -1 +1 @@',
    '-old',
    '+new',
    '╰────────────────────────╯',
    '',
    ''
  ].join('\n')

  const blocks = cleanTerminalTranscript(raw)
  assert.deepEqual(
    blocks.map((b) => b.kind),
    ['heading', 'text', 'text', 'code', 'diff']
  )
  assert.equal(blocks[0].content, '## Build Report')
  assert.equal(blocks[1].content, 'Done in 2.3s\n100% complete')
  assert.equal(blocks[2].content, '| Col A | Col B |\n| 1 | 2 |')
  assert.equal(blocks[3].content, '```txt\n╭─ kept inside code ─╮\n⠋ spinner inside code\n```')
  assert.equal(
    blocks[4].content,
    'diff --git a/a.ts b/a.ts\n--- a/a.ts\n+++ b/a.ts\n@@ -1 +1 @@\n-old\n+new'
  )

  const joined = joinCleanTranscript(blocks)
  assert.equal(joined, blocks.map((b) => b.content).join('\n\n'))
  assert.equal(joined.includes('\x1b'), false)
  assert.equal(joined.includes('Compiling modules'), false)
  assert.equal(joined.includes('━━━━'), false)
}

// --- 3. terminal-shortcut-policy ---
{
  // Pass-through on 'session' route
  assert.equal(shouldAppHandleGlobalShortcut('b', true, false, false, 'session'), false)
  assert.equal(shouldAppHandleGlobalShortcut('B', true, false, false, 'session'), false)
  assert.equal(shouldAppHandleGlobalShortcut('r', true, false, false, 'session'), false)
  assert.equal(shouldAppHandleGlobalShortcut('R', true, false, false, 'session'), false)

  // App still handles on non-session routes or with other modifiers/keys
  assert.equal(shouldAppHandleGlobalShortcut('b', true, false, false, 'home'), true)
  assert.equal(shouldAppHandleGlobalShortcut('r', true, false, false, 'settings'), true)
  assert.equal(shouldAppHandleGlobalShortcut('b', true, true, false, 'session'), true)
  assert.equal(shouldAppHandleGlobalShortcut('r', true, false, true, 'session'), true)
  assert.equal(shouldAppHandleGlobalShortcut('k', true, false, false, 'session'), true)
  assert.equal(shouldAppHandleGlobalShortcut('b', false, false, false, 'session'), true)

  // In-terminal shortcut resolution
  assert.equal(resolveTerminalShortcut('F', true, true, false), 'find')
  assert.equal(resolveTerminalShortcut('c', true, true, false), 'copy')
  assert.equal(resolveTerminalShortcut('v', true, true, false), 'paste')
  assert.equal(resolveTerminalShortcut('Home', true, true, false), 'scroll_top')
  assert.equal(resolveTerminalShortcut('End', true, true, false), 'scroll_bottom')
  assert.equal(resolveTerminalShortcut('ArrowUp', true, true, false), 'prev_prompt')
  assert.equal(resolveTerminalShortcut('ArrowDown', true, true, false), 'next_prompt')
  assert.equal(resolveTerminalShortcut('a', true, true, false), 'select_all')
  assert.equal(resolveTerminalShortcut('s', true, true, false), 'snapshot_reader')
  assert.equal(resolveTerminalShortcut('=', true, false, false), 'zoom_in')
  assert.equal(resolveTerminalShortcut('+', true, false, false), 'zoom_in')
  assert.equal(resolveTerminalShortcut('+', true, true, false), 'zoom_in')
  assert.equal(resolveTerminalShortcut('-', true, false, false), 'zoom_out')
  assert.equal(resolveTerminalShortcut('0', true, false, false), 'zoom_reset')

  // Negative cases
  assert.equal(resolveTerminalShortcut('f', false, true, false), null)
  assert.equal(resolveTerminalShortcut('f', true, true, true), null)
  assert.equal(resolveTerminalShortcut('f', true, false, false), null)
  assert.equal(resolveTerminalShortcut('z', true, true, false), null)
  assert.equal(resolveTerminalShortcut('-', true, true, false), null)
  assert.equal(resolveTerminalShortcut('0', true, true, false), null)
}

// --- 4. i18n keys parity ---
{
  const root = path.resolve(import.meta.dirname, '..')
  const en = JSON.parse(readFileSync(path.join(root, 'i18n/locales/en/terminal.json'), 'utf8'))
  const zh = JSON.parse(readFileSync(path.join(root, 'i18n/locales/zh/terminal.json'), 'utf8'))
  const sections = {
    nav: ['scrollTop', 'scrollBottom', 'prevTurn', 'nextTurn'],
    selection: ['copy', 'copyHtml', 'line', 'output', 'selectAll', 'search', 'quote'],
    snapshot: ['title', 'rawSelectable', 'structuredView', 'entities', 'copyAll', 'empty'],
    entities: ['urls', 'files', 'commands', 'codeDiffs', 'errors'],
    find: ['placeholder', 'noMatches', 'matchCount'],
    touchMode: ['scroll', 'select'],
    clipboard: ['copiedFromTerminal'],
    liveTail: ['label', 'unpin']
  }
  for (const [section, keys] of Object.entries(sections)) {
    for (const key of keys) {
      assert.equal(
        typeof en.terminal?.[section]?.[key],
        'string',
        `Missing en key terminal.${section}.${key}`
      )
      assert.equal(
        typeof zh.terminal?.[section]?.[key],
        'string',
        `Missing zh key terminal.${section}.${key}`
      )
    }
  }
  assert.equal(zh.terminal.clipboard.copiedFromTerminal, '已从终端复制')
  assert.equal(en.terminal.clipboard.copiedFromTerminal, 'Copied from terminal')
}

console.log('Terminal UX domain helpers, shortcut policy, and i18n regressions passed')
