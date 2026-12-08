import { existsSync, readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'
import process from 'node:process'
import { pathToFileURL } from 'node:url'
import {
  flattenCatalog,
  generateHarmonyI18n,
  loadMergedLocaleCatalog,
  readSupportedUiLocales
} from '../../../../harmony/i18n/generate-i18n.mjs'

const PLACEHOLDER_RE = /\{\{\s*([a-zA-Z0-9_.-]+)\s*\}\}/g
const PLURAL_SUFFIX_RE = /^(.*)_(zero|one|two|few|many|other)$/
const CALLSITE_KEY_RE =
  /(?:(?<![a-zA-Z0-9_$.])(?:translate|adapterTranslate|t)|(?<![a-zA-Z0-9_$])(?:this\.store\.label|store\.label|this\.label))\(\s*['"]([A-Za-z][\w-]*(?:\.[\w-]+)+)['"]/g
const MANIFEST_STRING_REF_RE = /\$string:([A-Za-z0-9_]+)/g
const ARKTS_STRING_REF_RE = /\$r\(\s*['"]app\.string\.([A-Za-z0-9_]+)['"]\s*\)/g
const CJK_RE = /[\u4e00-\u9fff]/

function readJson(filePath) {
  return JSON.parse(readFileSync(filePath, 'utf8'))
}

function collectDottedKeys(value, prefix = '') {
  if (typeof value !== 'object' || value === null || Array.isArray(value)) {
    return []
  }
  const dotted = []
  for (const [key, child] of Object.entries(value)) {
    const keyPath = prefix ? `${prefix}.${key}` : key
    if (key.includes('.')) {
      dotted.push(keyPath)
    }
    dotted.push(...collectDottedKeys(child, keyPath))
  }
  return dotted
}

function extractPlaceholders(text) {
  return [...text.matchAll(PLACEHOLDER_RE)]
    .map((match) => match[1])
    .sort()
    .join('|')
}

function walkFiles(dir, extensions, skipSet = new Set()) {
  const results = []
  if (!existsSync(dir)) {
    return results
  }
  const visit = (current) => {
    for (const entry of readdirSync(current, { withFileTypes: true })) {
      const fullPath = path.join(current, entry.name)
      if (entry.isDirectory()) {
        if (entry.name !== 'node_modules' && entry.name !== '.git' && entry.name !== 'build') {
          visit(fullPath)
        }
        continue
      }
      if (!entry.isFile() || entry.name.endsWith('.d.ts')) {
        continue
      }
      if (!extensions.some((ext) => entry.name.endsWith(ext))) {
        continue
      }
      const rel = path.relative(dir, fullPath).split(path.sep).join('/')
      if (!skipSet.has(rel)) {
        results.push(fullPath)
      }
    }
  }
  visit(dir)
  return results
}

function stripComments(sourceText) {
  return sourceText.replace(/\/\*[\s\S]*?\*\//g, '').replace(/(^|[^:\\])\/\/[^\n]*/g, '$1')
}

function verifyDomainCatalogs(root, problems) {
  const harmonyLocalesDir = path.join(root, 'harmony', 'i18n', 'locales')
  const enDir = path.join(harmonyLocalesDir, 'en')
  const zhDir = path.join(harmonyLocalesDir, 'zh')

  if (!existsSync(enDir) || !existsSync(zhDir)) {
    problems.push('Missing harmony/i18n/locales/en or harmony/i18n/locales/zh directory.')
    return
  }

  const enFiles = readdirSync(enDir)
    .filter((f) => f.endsWith('.json'))
    .sort()
  const zhFiles = readdirSync(zhDir)
    .filter((f) => f.endsWith('.json'))
    .sort()
  const enSet = new Set(enFiles)
  const zhSet = new Set(zhFiles)

  for (const file of enFiles) {
    if (!zhSet.has(file)) {
      problems.push(`Missing zh domain catalog for harmony/i18n/locales/en/${file}`)
    }
  }
  for (const file of zhFiles) {
    if (!enSet.has(file)) {
      problems.push(
        `Extra zh domain catalog without en counterpart: harmony/i18n/locales/zh/${file}`
      )
    }
  }

  for (const file of enFiles) {
    if (!zhSet.has(file)) {
      continue
    }
    const enObj = readJson(path.join(enDir, file))
    const zhObj = readJson(path.join(zhDir, file))
    for (const dotted of collectDottedKeys(enObj)) {
      problems.push(
        `harmony/i18n/locales/en/${file} has dotted key "${dotted}"; nest objects instead.`
      )
    }
    for (const dotted of collectDottedKeys(zhObj)) {
      problems.push(
        `harmony/i18n/locales/zh/${file} has dotted key "${dotted}"; nest objects instead.`
      )
    }

    const enMap = flattenCatalog(enObj)
    const zhMap = flattenCatalog(zhObj)

    for (const [key, enVal] of enMap) {
      if (typeof enVal !== 'string' || !enVal.trim()) {
        problems.push(`harmony/i18n/locales/en/${file}: empty value for "${key}"`)
      }
      if (!zhMap.has(key)) {
        problems.push(`harmony/i18n/locales/zh/${file}: missing key "${key}"`)
        continue
      }
      const zhVal = zhMap.get(key)
      if (typeof zhVal !== 'string' || !zhVal.trim()) {
        problems.push(`harmony/i18n/locales/zh/${file}: empty value for "${key}"`)
        continue
      }
      if (extractPlaceholders(enVal) !== extractPlaceholders(zhVal)) {
        problems.push(
          `Placeholder mismatch in ${file} for "${key}": en=[${extractPlaceholders(enVal)}] vs zh=[${extractPlaceholders(zhVal)}]`
        )
      }
    }
    for (const key of zhMap.keys()) {
      if (!enMap.has(key)) {
        problems.push(
          `harmony/i18n/locales/zh/${file}: extra key "${key}" not present in en/${file}`
        )
      }
    }
  }
}

function verifyCallSitesAndLocales(root, locales, problems) {
  const etsDir = path.join(root, 'harmony', 'entry', 'src', 'main', 'ets')
  const adapterDir = path.join(root, 'harmony', 'mobile-adapter')
  const etsFiles = walkFiles(
    etsDir,
    ['.ets', '.ts'],
    new Set(['i18n/i18n-keys.generated.ets', 'i18n/harmony-i18n.ets', 'mobile/orca-mobile.js'])
  )
  const adapterFiles = walkFiles(
    adapterDir,
    ['.ts', '.js', '.mjs'],
    new Set(['generate.mjs', 'harmony-globals.js', 'terminal-document.mjs'])
  )

  const mergedEn = loadMergedLocaleCatalog(root, 'en')
  const mergedZh = loadMergedLocaleCatalog(root, 'zh')

  let callSiteCount = 0
  for (const filePath of [...etsFiles, ...adapterFiles]) {
    const source = stripComments(readFileSync(filePath, 'utf8'))
    const rel = path.relative(root, filePath).split(path.sep).join('/')
    for (const match of source.matchAll(CALLSITE_KEY_RE)) {
      callSiteCount += 1
      const key = match[1]
      if (!mergedEn.has(key)) {
        problems.push(`${rel}: missing key "${key}" in merged en catalog`)
      }
      if (!mergedZh.has(key)) {
        problems.push(`${rel}: missing key "${key}" in merged zh catalog`)
      }
    }
  }

  // Validate rawfile placeholders and CLDR plural completeness across all 11 locales.
  const rawfileDir = path.join(
    root,
    'harmony',
    'entry',
    'src',
    'main',
    'resources',
    'rawfile',
    'i18n'
  )
  const enRawPath = path.join(rawfileDir, 'en.json')
  if (existsSync(enRawPath)) {
    const enRaw = flattenCatalog(readJson(enRawPath))
    const enPluralFamilies = new Set()
    for (const key of enRaw.keys()) {
      const m = PLURAL_SUFFIX_RE.exec(key)
      if (m) {
        enPluralFamilies.add(m[1])
      }
    }

    for (const locale of locales.filter((l) => l !== 'en')) {
      const locPath = path.join(rawfileDir, `${locale}.json`)
      if (!existsSync(locPath)) {
        continue
      }
      const locMap = flattenCatalog(readJson(locPath))
      for (const [key, value] of locMap) {
        const enVal = enRaw.get(key)
        const baseFallback =
          enVal ??
          (() => {
            const plural = PLURAL_SUFFIX_RE.exec(key)
            return plural
              ? (enRaw.get(`${plural[1]}_other`) ?? enRaw.get(`${plural[1]}_one`))
              : undefined
          })()
        if (
          typeof baseFallback === 'string' &&
          extractPlaceholders(value) !== extractPlaceholders(baseFallback)
        ) {
          problems.push(
            `Placeholder mismatch in rawfile/i18n/${locale}.json for "${key}": expected [${extractPlaceholders(baseFallback)}], got [${extractPlaceholders(value)}]`
          )
        }
      }
      const categories = new Intl.PluralRules(locale).resolvedOptions().pluralCategories
      for (const family of enPluralFamilies) {
        const supplied = [...locMap.keys()].some((k) => PLURAL_SUFFIX_RE.exec(k)?.[1] === family)
        if (!supplied) {
          continue
        }
        const missing = categories.filter((cat) => !locMap.has(`${family}_${cat}`))
        if (missing.length > 0) {
          problems.push(
            `rawfile/i18n/${locale}.json plural family "${family}" missing CLDR category: ${missing.map((c) => `_${c}`).join(', ')}`
          )
        }
      }
    }
  }

  return callSiteCount
}

function verifyStringResources(root, strict, problems) {
  const resDir = path.join(root, 'harmony', 'entry', 'src', 'main', 'resources')
  const resourceLocales = ['base', 'zh_CN', 'zh_Hant']
  const maps = new Map()

  for (const dirName of resourceLocales) {
    const filePath = path.join(resDir, dirName, 'element', 'string.json')
    if (!existsSync(filePath)) {
      problems.push(
        `Missing resource string file: harmony/entry/src/main/resources/${dirName}/element/string.json`
      )
      continue
    }
    const parsed = readJson(filePath)
    const entries = new Map()
    for (const item of parsed.string ?? []) {
      if (
        !item ||
        typeof item.name !== 'string' ||
        typeof item.value !== 'string' ||
        !item.value.trim()
      ) {
        problems.push(
          `Invalid or empty entry in ${dirName}/element/string.json: ${JSON.stringify(item)}`
        )
        continue
      }
      if (entries.has(item.name)) {
        problems.push(`Duplicate key "${item.name}" in ${dirName}/element/string.json`)
      }
      entries.set(item.name, item.value)
    }
    maps.set(dirName, entries)
  }

  const baseMap = maps.get('base')
  if (!baseMap) {
    return
  }

  for (const dirName of ['zh_CN', 'zh_Hant']) {
    const other = maps.get(dirName)
    if (!other) {
      continue
    }
    for (const key of baseMap.keys()) {
      if (!other.has(key)) {
        problems.push(`${dirName}/element/string.json is missing key "${key}" present in base`)
      }
    }
    for (const key of other.keys()) {
      if (!baseMap.has(key)) {
        problems.push(`${dirName}/element/string.json has extra key "${key}" not in base`)
      }
    }
  }

  const referenced = new Set()
  const manifestTargets = [
    path.join(root, 'harmony', 'entry', 'src', 'main', 'module.json5'),
    ...walkFiles(path.join(resDir, 'base', 'profile'), ['.json'])
  ]
  for (const filePath of manifestTargets) {
    if (!existsSync(filePath)) {
      continue
    }
    const text = readFileSync(filePath, 'utf8')
    const rel = path.relative(root, filePath).split(path.sep).join('/')
    for (const match of text.matchAll(MANIFEST_STRING_REF_RE)) {
      referenced.add(match[1])
      if (!baseMap.has(match[1])) {
        problems.push(`${rel}: references missing $string:${match[1]}`)
      }
    }
  }

  const etsStringRefs = []
  for (const filePath of walkFiles(path.join(root, 'harmony', 'entry', 'src', 'main', 'ets'), [
    '.ets'
  ])) {
    const text = stripComments(readFileSync(filePath, 'utf8'))
    const rel = path.relative(root, filePath).split(path.sep).join('/')
    for (const match of text.matchAll(ARKTS_STRING_REF_RE)) {
      referenced.add(match[1])
      etsStringRefs.push(`${rel}: $r('app.string.${match[1]}')`)
      if (!baseMap.has(match[1])) {
        problems.push(`${rel}: references missing $r('app.string.${match[1]}')`)
      }
    }
  }

  for (const key of baseMap.keys()) {
    if (!referenced.has(key)) {
      problems.push(
        `Orphan string.json key "${key}" is not referenced by module.json5, profile/*.json, or ets/`
      )
    }
  }

  if (strict && etsStringRefs.length > 0) {
    problems.push(
      `--strict: ArkTS files must use t(...) instead of $r('app.string.*'):\n  ${etsStringRefs.join('\n  ')}`
    )
  }
}

function scanStrictCodeGuards(root, strict, problems) {
  const etsDir = path.join(root, 'harmony', 'entry', 'src', 'main', 'ets')
  const adapterDir = path.join(root, 'harmony', 'mobile-adapter')
  const etsFiles = walkFiles(
    etsDir,
    ['.ets', '.ts'],
    new Set(['i18n/i18n-keys.generated.ets', 'i18n/harmony-i18n.ets', 'mobile/orca-mobile.js'])
  )
  const adapterFiles = walkFiles(
    adapterDir,
    ['.ts', '.js', '.mjs'],
    new Set(['generate.mjs', 'harmony-globals.js', 'terminal-document.mjs'])
  )
  const rawFiles = [
    path.join(root, 'harmony', 'entry', 'src', 'main', 'resources', 'rawfile', 'markdown.html'),
    path.join(
      root,
      'harmony',
      'entry',
      'src',
      'main',
      'resources',
      'base',
      'profile',
      'form_config.json'
    )
  ].filter((p) => existsSync(p))

  let biCount = 0
  let isZhCount = 0
  let labelCount = 0
  let cjkLineCount = 0
  const strictHits = []

  for (const filePath of [...etsFiles, ...adapterFiles, ...rawFiles]) {
    const raw = readFileSync(filePath, 'utf8')
    const stripped = filePath.endsWith('.html')
      ? raw.replace(/<!--[\s\S]*?-->/g, '').replace(/(^|[^:\\])\/\/[^\n]*/g, '$1')
      : stripComments(raw)
    const rel = path.relative(root, filePath).split(path.sep).join('/')
    const lines = stripped.split('\n')
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i]
      const biMatches = line.match(/\bbi\s*\(/g)
      if (biMatches) {
        biCount += biMatches.length
        if (strict) {
          strictHits.push(`${rel}:${i + 1}: deprecated bi(...)`)
        }
      }
      if (
        /\b(?:isZhLocale|this\.isZh|isZh)\b/.test(line) ||
        /language\s*[!=]==?\s*['"]zh/.test(line)
      ) {
        isZhCount += 1
        if (strict) {
          strictHits.push(`${rel}:${i + 1}: isZh / language === 'zh' branch`)
        }
      }
      if (/\b(?:this\.)?(?:store\.)?label\s*\(/.test(line)) {
        labelCount += 1
        if (strict) {
          strictHits.push(`${rel}:${i + 1}: deprecated store.label(...)`)
        }
      }
      if (CJK_RE.test(line)) {
        cjkLineCount += 1
        if (strict) {
          strictHits.push(`${rel}:${i + 1}: hardcoded CJK literal`)
        }
      }
    }
  }

  if (strict) {
    const i18nFile = path.join(etsDir, 'i18n', 'harmony-i18n.ets')
    if (existsSync(i18nFile)) {
      const i18nSource = stripComments(readFileSync(i18nFile, 'utf8'))
      if (/\bfunction\s+(?:bi|isZhLocale)\b/.test(i18nSource)) {
        strictHits.push(
          'harmony/entry/src/main/ets/i18n/harmony-i18n.ets: remove deprecated bi/isZhLocale shims'
        )
      }
    }
    if (strictHits.length > 0) {
      problems.push(
        `--strict violations (${strictHits.length}):\n  ${strictHits.slice(0, 40).join('\n  ')}${strictHits.length > 40 ? `\n  ...and ${strictHits.length - 40} more` : ''}`
      )
    }
  }

  return { biCount, isZhCount, labelCount, cjkLineCount }
}

export async function main(
  root = path.resolve(import.meta.dirname, '../../../..'),
  argv = process.argv.slice(2)
) {
  const strict = argv.includes('--strict')
  const problems = []
  const locales = readSupportedUiLocales(root)

  verifyDomainCatalogs(root, problems)
  const callSiteCount = verifyCallSitesAndLocales(root, locales, problems)
  verifyStringResources(root, strict, problems)

  const freshness = await generateHarmonyI18n({ root, check: true })
  if (!freshness.ok) {
    problems.push(...freshness.issues)
  }

  const guards = scanStrictCodeGuards(root, strict, problems)

  if (problems.length > 0) {
    for (const problem of problems) {
      console.error(`${problem}\n`)
    }
    return 1
  }

  const backlogSuffix = strict
    ? '.'
    : ` [migration backlog: bi=${guards.biCount}, isZh=${guards.isZhCount}, store.label=${guards.labelCount}, cjkLines=${guards.cjkLineCount}].`
  console.log(
    `Harmony localization verified (${strict ? 'strict' : 'baseline'}): ${callSiteCount} call sites, ${freshness.keyCount} generated keys across ${locales.length} locales${backlogSuffix}`
  )
  return 0
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  process.exit(await main())
}
