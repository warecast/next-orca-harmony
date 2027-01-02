import assert from 'node:assert/strict'
import { existsSync, readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'

const SCAN_ROOTS = [
  path.resolve('harmony/entry/src/main/ets'),
  path.resolve('harmony/libghostty-ohos/src/main/ets'),
  path.resolve('harmony/podpilot-ghostty-vt/src/main/ets')
]

const BUILDER_MODIFIERS = new Set([
  'bindSheet',
  'bindMenu',
  'bindContextMenu',
  'bindContentCover',
  'tabBar'
])

function walkEtsFiles(dir, rootDir, out = {}) {
  for (const ent of readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, ent.name)
    if (ent.isDirectory()) {
      walkEtsFiles(full, rootDir, out)
    } else if (ent.name.endsWith('.ets')) {
      const rel = path.relative(rootDir, full).replace(/\\/g, '/')
      out[rel] = readFileSync(full, 'utf8')
    }
  }
  return out
}

// Replace comments and quoted string/template contents with spaces while preserving line breaks.
function stripCommentsAndStrings(source) {
  let out = ''
  let i = 0
  const n = source.length
  while (i < n) {
    const ch = source[i]
    const next = i + 1 < n ? source[i + 1] : ''
    if (ch === '/' && next === '/') {
      while (i < n && source[i] !== '\n') {
        out += ' '
        i++
      }
      continue
    }
    if (ch === '/' && next === '*') {
      out += '  '
      i += 2
      while (i < n && !(source[i] === '*' && source[i + 1] === '/')) {
        out += source[i] === '\n' ? '\n' : ' '
        i++
      }
      if (i < n) {
        out += '  '
        i += 2
      }
      continue
    }
    if (ch === "'" || ch === '"' || ch === '`') {
      const quote = ch
      out += ' '
      i++
      while (i < n) {
        const sc = source[i]
        if (sc === '\\') {
          out += i + 1 < n && source[i + 1] === '\n' ? ' \n' : '  '
          i += 2
          continue
        }
        if (sc === quote) {
          out += ' '
          i++
          break
        }
        out += sc === '\n' ? '\n' : ' '
        i++
      }
      continue
    }
    out += ch
    i++
  }
  return out
}

function lineNumberAt(text, index) {
  let line = 1
  for (let i = 0; i < index; i++) {
    if (text[i] === '\n') {
      line++
    }
  }
  return line
}

function findMatchingDelim(text, openIdx, openChar, closeChar) {
  let depth = 0
  for (let i = openIdx; i < text.length; i++) {
    if (text[i] === openChar) {
      depth++
    } else if (text[i] === closeChar) {
      depth--
      if (depth === 0) {
        return i
      }
    }
  }
  return -1
}

function splitTopLevelArgs(argsText) {
  const args = []
  let start = 0
  let paren = 0
  let brace = 0
  let bracket = 0
  for (let i = 0; i < argsText.length; i++) {
    const ch = argsText[i]
    if (ch === '(') {
      paren++
    } else if (ch === ')') {
      paren--
    } else if (ch === '{') {
      brace++
    } else if (ch === '}') {
      brace--
    } else if (ch === '[') {
      bracket++
    } else if (ch === ']') {
      bracket--
    } else if (ch === ',' && paren === 0 && brace === 0 && bracket === 0) {
      args.push({ text: argsText.slice(start, i), offset: start })
      start = i + 1
    }
  }
  if (start < argsText.length) {
    args.push({ text: argsText.slice(start), offset: start })
  }
  return args
}

function findDirectComponentCall(body, componentSet, structCallRe) {
  structCallRe.lastIndex = 0
  let match = structCallRe.exec(body)
  while (match !== null) {
    const name = match[1]
    if (componentSet.has(name)) {
      const idx = match.index
      const before = body.slice(0, idx).trimEnd()
      const prevChar = before.length > 0 ? before.at(-1) : ''
      if (prevChar !== '.' && !/\bnew$/.test(before)) {
        return name
      }
    }
    match = structCallRe.exec(body)
  }
  return null
}

function extractArrowBody(code, arrowEndIdx) {
  let i = arrowEndIdx
  while (i < code.length && /\s/.test(code[i])) {
    i++
  }
  if (i >= code.length) {
    return ''
  }
  if (code[i] === '{') {
    const closeIdx = findMatchingDelim(code, i, '{', '}')
    return closeIdx === -1 ? code.slice(i) : code.slice(i, closeIdx + 1)
  }
  // Single-expression arrow body: stop at top-level comma, semicolon, or closing delimiter.
  let paren = 0
  let brace = 0
  let bracket = 0
  let j = i
  while (j < code.length) {
    const ch = code[j]
    if (ch === '(') {
      paren++
    } else if (ch === ')') {
      if (paren === 0) {
        break
      }
      paren--
    } else if (ch === '{') {
      brace++
    } else if (ch === '}') {
      if (brace === 0) {
        break
      }
      brace--
    } else if (ch === '[') {
      bracket++
    } else if (ch === ']') {
      if (bracket === 0) {
        break
      }
      bracket--
    } else if (paren === 0 && brace === 0 && bracket === 0 && (ch === ',' || ch === ';')) {
      break
    }
    j++
  }
  return code.slice(i, j)
}

function collectComponentNames(files) {
  const names = new Set()
  const re = /@Component(?:V2)?\s+(?:export\s+)?struct\s+(\w+)/g
  for (const source of Object.values(files)) {
    const clean = stripCommentsAndStrings(source)
    re.lastIndex = 0
    let match = re.exec(clean)
    while (match !== null) {
      names.add(match[1])
      match = re.exec(clean)
    }
  }
  return names
}

/**
 * Pure evaluator over `{ [relPath]: source }` checking for un-annotated arrow functions
 * that directly invoke an ArkUI @Component/@ComponentV2 struct without forwarding to a
 * @Builder method (which crashes at runtime with "class constructor cannot called without 'new'").
 */
export function checkUnannotatedBuilderArrows(files, componentNames) {
  const violations = []
  if (componentNames.size === 0) {
    return violations
  }

  const escapedNames = [...componentNames].sort((a, b) => b.length - a.length)
  const structCallRe = new RegExp(`\\b(${escapedNames.join('|')})\\s*\\(`, 'g')
  const propArrowRe = /([a-zA-Z_$][\w$]*)\s*:\s*\([^)]*\)\s*=>/g
  const modifierRe = /\.([a-zA-Z_$][\w$]*)\s*\(/g

  for (const [relPath, source] of Object.entries(files)) {
    const clean = stripCommentsAndStrings(source)

    // Pattern 1: Named property arrow function (e.g., trailing: () => { AppIconButton({}) }).
    propArrowRe.lastIndex = 0
    let pm = propArrowRe.exec(clean)
    while (pm !== null) {
      const propName = pm[1]
      const arrowEnd = pm.index + pm[0].length
      const body = extractArrowBody(clean, arrowEnd)
      const hit = findDirectComponentCall(body, componentNames, structCallRe)
      if (hit) {
        violations.push(
          `${relPath}:${lineNumberAt(clean, pm.index)}: un-annotated arrow "${propName}: () => ..." directly calls @Component "${hit}" (wrap in @Builder method)`
        )
      }
      pm = propArrowRe.exec(clean)
    }

    // Pattern 2: Direct arrow argument passed to builder-expecting ArkUI modifiers.
    modifierRe.lastIndex = 0
    let mm = modifierRe.exec(clean)
    while (mm !== null) {
      const modName = mm[1]
      if (BUILDER_MODIFIERS.has(modName)) {
        const openIdx = clean.indexOf('(', mm.index)
        const closeIdx = findMatchingDelim(clean, openIdx, '(', ')')
        if (closeIdx !== -1) {
          const argsText = clean.slice(openIdx + 1, closeIdx)
          for (const arg of splitTopLevelArgs(argsText)) {
            const trimmed = arg.text.trimStart()
            const leadingArrow = /^(?:async\s+)?\([^)]*\)\s*=>/.exec(trimmed)
            if (leadingArrow) {
              const leadWs = arg.text.length - trimmed.length
              const arrowEndInClean = openIdx + 1 + arg.offset + leadWs + leadingArrow[0].length
              const body = extractArrowBody(clean, arrowEndInClean)
              const hit = findDirectComponentCall(body, componentNames, structCallRe)
              if (hit) {
                violations.push(
                  `${relPath}:${lineNumberAt(clean, openIdx + 1 + arg.offset + leadWs)}: direct arrow argument in .${modName}() calls @Component "${hit}" (pass a @Builder method)`
                )
              }
            }
          }
        }
      }
      mm = modifierRe.exec(clean)
    }
  }

  return violations
}

// Negative & positive self-tests (Prove It Fails)
{
  const fixtureComponents = new Set(['AppIconButton', 'CodeHostDetailSheet', 'PageHeaderBar'])

  const negBlockProp = checkUnannotatedBuilderArrows(
    { 'a.ets': 'PageHeaderBar({ trailing: () => { AppIconButton({ iconSize: 16 }) } })' },
    fixtureComponents
  )
  assert.equal(negBlockProp.length, 1, 'must reject block arrow prop calling @Component')

  const negExprProp = checkUnannotatedBuilderArrows(
    { 'b.ets': 'PageHeaderBar({ trailing: () => AppIconButton({ iconSize: 16 }) })' },
    fixtureComponents
  )
  assert.equal(negExprProp.length, 1, 'must reject expression arrow prop calling @Component')

  const negBindSheet = checkUnannotatedBuilderArrows(
    {
      'c.ets':
        'Column() {}.bindSheet(this.open!!, () => { CodeHostDetailSheet({}) }, appSheetOptions())'
    },
    fixtureComponents
  )
  assert.equal(negBindSheet.length, 1, 'must reject direct arrow in .bindSheet()')

  const negBindMenu = checkUnannotatedBuilderArrows(
    { 'd.ets': 'Column() {}.bindMenu(() => { AppIconButton({}) })' },
    fixtureComponents
  )
  assert.equal(negBindMenu.length, 1, 'must reject direct arrow in .bindMenu()')

  const positive = checkUnannotatedBuilderArrows(
    {
      'ok.ets': [
        'PageHeaderBar({ trailing: () => { this.headerTrailing(); } })',
        'Column() {}.bindSheet(this.open!!, this.detailSheetBuilder(), appSheetOptions(bp, size, () => { this.open = false; }))',
        '// trailing: () => { AppIconButton({}) }'
      ].join('\n')
    },
    fixtureComponents
  )
  assert.deepEqual(positive, [], 'must allow @Builder forwarding, option callbacks, and comments')
}

// Scan real ArkTS source trees
const files = {}
for (const root of SCAN_ROOTS) {
  if (!existsSync(root)) {
    continue
  }
  const label = path.relative(path.resolve('harmony'), root).replace(/\\/g, '/')
  const walked = walkEtsFiles(root, root)
  for (const [rel, src] of Object.entries(walked)) {
    files[`${label}/${rel}`] = src
  }
}

const componentNames = collectComponentNames(files)
assert.ok(componentNames.size > 0, 'Expected to discover @Component/@ComponentV2 structs')

const violations = checkUnannotatedBuilderArrows(files, componentNames)
assert.deepEqual(
  violations,
  [],
  `ArkUI un-annotated builder-arrow violations:\n${violations.join('\n')}`
)

// Explicit regression check for APMS crash f302e9b1 (CodeHostScreen trailing slot).
const codeHostSrc = files['entry/src/main/ets/features/code-host/CodeHostScreen.ets']
assert.ok(codeHostSrc, 'CodeHostScreen.ets must exist')
assert.match(
  codeHostSrc,
  /@Builder\s+private\s+headerTrailing\s*\(\s*\)\s*\{/,
  'CodeHostScreen.ets must declare @Builder private headerTrailing()'
)
assert.match(
  codeHostSrc,
  /trailing:\s*\(\)\s*=>\s*\{\s*this\.headerTrailing\(\);\s*\}/,
  'CodeHostScreen.ets must forward PageHeaderBar trailing to this.headerTrailing()'
)

// CodeHost / gh workbench stays hidden in SettingsMenuSections until implemented.
const settingsMenuSrc = files['entry/src/main/ets/features/settings/SettingsMenuSections.ets']
assert.ok(settingsMenuSrc, 'SettingsMenuSections.ets must exist')
assert.equal(
  settingsMenuSrc.includes('ROUTE_CODE_HOST') ||
    settingsMenuSrc.includes('ROUTE_SETTINGS_CODE_HOST'),
  false,
  'SettingsMenuSections.ets must not expose CodeHost / gh routes while hidden'
)

console.log(
  `ArkUI @BuilderParam / builder-arrow safety regressions passed (${componentNames.size} structs, ${Object.keys(files).length} files checked)`
)
