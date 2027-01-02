import { build } from 'esbuild'
import { terminalDocument } from './terminal-document.mjs'
import { generateHarmonyI18n } from '../i18n/generate-i18n.mjs'
import { dirname, resolve, relative } from 'node:path'
import { readFileSync, writeFileSync, readdirSync, existsSync, mkdirSync } from 'node:fs'
import {
  CHANGELOG_PATH,
  findChangelogSection,
  formatPlainTextReleaseNotes,
  parseChangelogSections
} from '../scripts/release-notes.mjs'
import { createElement } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'

const here = import.meta.dirname
const root = resolve(here, '../..')
const main = resolve(here, '../entry/src/main')
function write(path, content) {
  mkdirSync(dirname(path), { recursive: true })
  if (!existsSync(path) || readFileSync(path, 'utf8') !== content) {
    writeFileSync(path, content)
  }
}
const mascotDir = resolve(root, 'mobile/assets/bot-mascots')
const mascotResources = []
for (const file of readdirSync(mascotDir)
  .filter((name) => name.endsWith('.webp'))
  .sort()) {
  const id = file.slice(0, -5)
  const name = `bot_${id.toLowerCase()}`
  const dest = resolve(main, 'resources/base/media', `${name}.webp`)
  const bytes = readFileSync(resolve(mascotDir, file))
  mkdirSync(dirname(dest), { recursive: true })
  if (!existsSync(dest) || !bytes.equals(readFileSync(dest))) {
    writeFileSync(dest, bytes)
  }
  mascotResources.push(`  '${id}': $r('app.media.${name}')`)
}
write(
  resolve(main, 'ets/mobile/bot-mascots.ets'),
  `export const BOT_MASCOTS: Record<string, Resource> = {\n${mascotResources.join(',\n')}\n};\n`
)
const adapter = {
  name: 'harmony-platform',
  setup(b) {
    b.onResolve({ filter: /^lucide-react-native$/ }, () => ({
      path: resolve(root, 'node_modules/lucide-react/dist/esm/lucide-react.js')
    }))
    b.onResolve({ filter: /^expo-crypto$/ }, () => ({ path: 'crypto', namespace: 'harmony' }))
    b.onLoad({ filter: /^crypto$/, namespace: 'harmony' }, () => ({
      contents:
        "import cryptoFramework from '@ohos.security.cryptoFramework';export const getRandomBytes=n=>cryptoFramework.createRandom().generateRandomSync(n).data;export const getRandomValues=arr=>{if(arr&&arr.byteLength>0){const b=cryptoFramework.createRandom().generateRandomSync(arr.byteLength).data;new Uint8Array(arr.buffer,arr.byteOffset,arr.byteLength).set(b)}return arr}"
    }))
    b.onResolve({ filter: /^react-native$/ }, () => ({
      path: 'react-native',
      namespace: 'harmony-stub'
    }))
    b.onResolve({ filter: /^react$/ }, () => ({ path: 'react', namespace: 'harmony-stub' }))
    b.onResolve({ filter: /^expo-secure-store$/ }, () => ({
      path: 'expo-secure-store',
      namespace: 'harmony-stub'
    }))
    b.onResolve({ filter: /^@react-native-async-storage\/async-storage$/ }, () => ({
      path: 'async-storage',
      namespace: 'harmony-stub'
    }))
    b.onLoad({ filter: /.*/, namespace: 'harmony-stub' }, (a) => ({
      contents:
        a.path === 'react'
          ? 'export const useCallback=fn=>fn;export const useEffect=()=>{};export const useMemo=fn=>fn();export const useRef=v=>({current:v});export const useState=v=>[typeof v==="function"?v():v,()=>{}];export const createContext=d=>({Provider:()=>null});export const useContext=()=>({});export const forwardRef=fn=>fn;export const createElement=()=>null;export const Fragment=Symbol("Fragment");export const useId=()=>"";export default {useCallback,useEffect,useMemo,useRef,useState,createContext,useContext,forwardRef,createElement,Fragment,useId};'
          : a.path === 'react-native'
            ? "export const Platform={OS:'harmony',select:o=>o.default??o.android??o.ios};export const AppState={currentState:'active',addEventListener:()=>({remove(){}})};"
            : a.path === 'expo-secure-store'
              ? "export const WHEN_UNLOCKED_THIS_DEVICE_ONLY='WHEN_UNLOCKED_THIS_DEVICE_ONLY';export const getItemAsync=async()=>null;export const setItemAsync=async()=>{};export const deleteItemAsync=async()=>{};"
              : 'const s={getItem:async()=>null,setItem:async()=>{},removeItem:async()=>{}};export default s;'
    }))
    b.onResolve({ filter: /^@ohos\./ }, (a) => ({ path: a.path, external: true }))
    b.onResolve({ filter: /^\.\/locale-catalog-imports$/ }, (a) =>
      a.importer.endsWith('/mobile/src/i18n/mobile-i18n.ts')
        ? { path: resolve(here, 'locale-catalog.ts') }
        : undefined
    )
  }
}
const runtime = await build({
  metafile: true,
  entryPoints: [resolve(here, 'mobile.ts')],
  bundle: true,
  format: 'esm',
  target: 'es2021',
  platform: 'browser',
  legalComments: 'inline',
  write: false,
  plugins: [adapter],
  define: { 'process.env.NODE_ENV': '"production"' },
  inject: [resolve(here, 'harmony-globals.js')]
})
write(resolve(main, 'ets/mobile/orca-mobile.js'), runtime.outputFiles[0].text)

// Evaluate the shipped icon components and theme at build time. Only their static resources enter the HAP.
const assets = await build({
  metafile: true,
  stdin: {
    contents:
      "export {ClaudeIcon, MiniMaxIcon, OpenAIIcon} from './mobile/src/components/icons/AgentIcons'; export {paletteForScheme,type as typography,layout} from './mobile/src/theme/mobile-theme';",
    resolveDir: root
  },
  tsconfigRaw: { compilerOptions: { jsx: 'react' } },
  jsx: 'transform',
  jsxFactory: 'createElement',
  bundle: true,
  write: false,
  format: 'esm',
  plugins: [
    {
      name: 'build-time-elements',
      setup(b) {
        b.onResolve({ filter: /use-mobile-color-scheme$/ }, () => ({
          path: 'palette',
          namespace: 'static'
        }))
        b.onResolve({ filter: /^(react|react-native-svg|react-native-reanimated)$/ }, (a) => ({
          path: a.path,
          namespace: 'static'
        }))
        b.onLoad({ filter: /.*/, namespace: 'static' }, (a) => ({
          contents:
            a.path === 'react'
              ? "export const useId=()=>'static';"
              : a.path === 'react-native-svg'
                ? "export default 'svg';export const Path='path',Ellipse='ellipse',Defs='defs',LinearGradient='linearGradient',Stop='stop';"
                : a.path === 'palette'
                  ? 'export const useMobileColors=()=>globalThis.__orcaIconColors;'
                  : 'export const Easing={bezier(){}};'
        }))
      }
    }
  ]
})
const source = assets.outputFiles[0].text
globalThis.__orcaCreateElement = createElement
const reactBinding =
  'const createElement=globalThis.__orcaCreateElement, React={createElement,Fragment:Symbol.for("react.fragment")};'
const moduleUrl = Buffer.from([reactBinding, source].join('\n')).toString('base64')
const { ClaudeIcon, MiniMaxIcon, OpenAIIcon, paletteForScheme, typography, layout } = await import(
  `data:text/javascript;base64,${moduleUrl}`
)
const agentAssets = await build({
  metafile: true,
  entryPoints: [resolve(root, 'mobile/src/components/icons/mobile-agent-icon-assets.ts')],
  bundle: true,
  format: 'esm',
  write: false,
  outdir: 'icons',
  assetNames: '[name]',
  loader: { '.png': 'file' }
})
const assetSource = agentAssets.outputFiles.find((file) => file.path.endsWith('.js')).text
const { MOBILE_AGENT_ICON_ASSETS } = await import(
  `data:text/javascript;base64,${Buffer.from(assetSource).toString('base64')}`
)
const agentMap = {
  codex: 'agent_codex',
  claude: 'agent_claude',
  'claude-agent-teams': 'agent_claude'
}
// These upstream tiles include their own opaque plates. Ship only the marks on HarmonyOS.
const agentMarks = {
  agent_opencode: (ink) =>
    `<path fill="${ink}" fill-rule="evenodd" d="M4 2H20V22H4ZM8 6V18H16V6Z"/><path fill="${ink}" fill-opacity="0.38" d="M8 10H16V18H8Z"/>`,
  agent_zcode: (ink) =>
    `<path fill="${ink}" d="M2 3H12.4L10 6H2ZM14.7 3H22L9.3 21H2ZM14 18H22V21H11.6Z"/>`
}
for (const [id, file] of Object.entries(MOBILE_AGENT_ICON_ASSETS)) {
  const name = `agent_${file.split('/').pop().slice(0, -4).replaceAll('-', '_')}`
  agentMap[id] = name
  if (Object.hasOwn(agentMarks, name)) {
    continue
  }
  const dest = resolve(main, 'resources/base/media', `${name}.png`)
  const bytes = readFileSync(resolve(root, 'src/shared/agent-icons', file))
  if (!existsSync(dest) || !bytes.equals(readFileSync(dest))) {
    writeFileSync(dest, bytes)
  }
}
agentMap.deepseek = agentMap.dsb = agentMap.dsh
agentMap['opencode-go'] = agentMap.opencode
agentMap.minimax = 'agent_minimax'
agentMap['claude-code'] = agentMap.claude
agentMap.claudecode = agentMap.claude
agentMap['codex-cli'] = agentMap.codex
agentMap.openai = agentMap.codex
agentMap['gemini-cli'] = agentMap.gemini
agentMap['opencode-cli'] = agentMap.opencode
agentMap['github-copilot'] = agentMap.copilot
agentMap['cursor-agent'] = agentMap.cursor
// PodPilot Tablet Icons R1: static role maps for compact marks vs. avatar portraits.
const AGENT_ICON_SPELLING_ALIASES = {
  agy: 'antigravity',
  'opencode-2': 'opencode2'
}
const TRIAL_COMPACT_MAP = {
  amp: 'agent_mark_amp',
  antigravity: 'agent_mark_antigravity',
  claude: 'agent_mark_claude',
  'claude-agent-teams': 'agent_mark_claude',
  'claude-code': 'agent_mark_claude_code',
  claudecode: 'agent_mark_claude_code',
  cline: 'agent_mark_cline',
  codebuddy: 'agent_mark_codebuddy',
  codex: 'agent_mark_codex',
  'codex-cli': 'agent_mark_codex',
  'command-code': 'agent_mark_command_code',
  copilot: 'agent_mark_github_copilot',
  'github-copilot': 'agent_mark_github_copilot',
  cursor: 'agent_mark_cursor',
  'cursor-agent': 'agent_mark_cursor',
  deepseek: 'agent_mark_deepseek',
  devin: 'agent_mark_devin',
  gemini: 'agent_mark_gemini',
  'gemini-cli': 'agent_mark_gemini_cli',
  goose: 'agent_mark_goose',
  grok: 'agent_mark_grok',
  hermes: 'agent_mark_hermes',
  kilo: 'agent_mark_kilo',
  kimi: 'agent_mark_kimi',
  kiro: 'agent_mark_kiro',
  minimax: 'agent_mark_minimax',
  muse: 'agent_mark_muse',
  openai: 'agent_mark_openai',
  openclaw: 'agent_mark_openclaw',
  opencode: 'agent_mark_opencode',
  'opencode-cli': 'agent_mark_opencode',
  'opencode-go': 'agent_mark_opencode',
  opencode2: 'agent_mark_opencode',
  pi: 'agent_mark_pi',
  qoder: 'agent_mark_qoder',
  'qoder-cn': 'agent_mark_qoder',
  trae: 'agent_mark_trae',
  windsurf: 'agent_mark_windsurf',
  zcode: 'agent_mark_zcode'
}
const TRIAL_AVATAR_MAP = {
  ...TRIAL_COMPACT_MAP,
  amp: 'agent_avatar_amp',
  antigravity: 'agent_avatar_antigravity',
  claude: 'agent_avatar_claude',
  'claude-agent-teams': 'agent_avatar_claude',
  'claude-code': 'agent_avatar_claude_code',
  claudecode: 'agent_avatar_claude_code',
  codebuddy: 'agent_avatar_codebuddy',
  codex: 'agent_avatar_codex',
  'codex-cli': 'agent_avatar_codex',
  deepseek: 'agent_avatar_deepseek',
  devin: 'agent_avatar_devin',
  gemini: 'agent_avatar_gemini',
  kimi: 'agent_avatar_kimi',
  minimax: 'agent_avatar_minimax',
  muse: 'agent_avatar_muse',
  openclaw: 'agent_avatar_openclaw'
}
const compactAgentMap = { ...agentMap, ...TRIAL_COMPACT_MAP }
const avatarAgentMap = { ...agentMap, ...TRIAL_AVATAR_MAP }
const formatResourceMap = (entries) =>
  Object.entries(entries)
    .map(([id, name]) => `  '${id}': $r('app.media.${name}')`)
    .join(',\n')
const formatAliasMap = (entries) =>
  Object.entries(entries)
    .map(([id, target]) => `  '${id}': '${target}'`)
    .join(',\n')
write(
  resolve(main, 'ets/mobile/agent-icons.ets'),
  `const AGENT_ICON_SPELLING_ALIASES: Record<string, string> = {\n${formatAliasMap(AGENT_ICON_SPELLING_ALIASES)}\n};\n\nexport const AGENT_LEGACY_ICONS: Record<string, Resource> = {\n${formatResourceMap(agentMap)}\n};\n\nexport const AGENT_COMPACT_ICONS: Record<string, Resource> = {\n${formatResourceMap(compactAgentMap)}\n};\n\nexport const AGENT_AVATAR_ICONS: Record<string, Resource> = {\n${formatResourceMap(avatarAgentMap)}\n};\n\nexport const AGENT_ICONS: Record<string, Resource> = AGENT_COMPACT_ICONS;\n\nfunction lookupAgentIconInMap(map: Record<string, Resource>, agentOrProvider: string): Resource | undefined {\n  const normalized = agentOrProvider.trim().toLowerCase().replace(/[\\s_]+/g, '-');\n  if (!normalized) {\n    return undefined;\n  }\n  const direct = map[normalized];\n  if (direct) {\n    return direct;\n  }\n  const aliased = AGENT_ICON_SPELLING_ALIASES[normalized];\n  if (aliased && map[aliased]) {\n    return map[aliased];\n  }\n  const strippedDigits = normalized.replace(/\\d+$/, '');\n  if (map[strippedDigits]) {\n    return map[strippedDigits];\n  }\n  const strippedSuffix = strippedDigits.replace(/-(cli|code|agent)$/, '');\n  return map[strippedSuffix];\n}\n\nexport function resolveAgentCompactIcon(agentOrProvider: string): Resource | undefined {\n  return lookupAgentIconInMap(AGENT_COMPACT_ICONS, agentOrProvider);\n}\n\nexport function resolveAgentAvatarIcon(agentOrProvider: string): Resource | undefined {\n  return lookupAgentIconInMap(AGENT_AVATAR_ICONS, agentOrProvider);\n}\n\nexport function resolveAgentNotificationIcon(agentOrProvider: string): Resource | undefined {\n  return lookupAgentIconInMap(AGENT_LEGACY_ICONS, agentOrProvider);\n}\n\nexport function resolveAgentIcon(agentOrProvider: string): Resource | undefined {\n  return resolveAgentCompactIcon(agentOrProvider);\n}\n`
)
for (const [dir, scheme] of [
  ['base', 'light'],
  ['dark', 'dark']
]) {
  const palette = paletteForScheme(scheme)
  globalThis.__orcaIconColors = palette
  for (const [name, mark] of Object.entries(agentMarks)) {
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 24 24">${mark(palette.textPrimary)}</svg>`
    write(resolve(main, `resources/${dir}/media/${name}.svg`), `${svg}\n`)
  }
  for (const [name, component] of [
    ['codex', OpenAIIcon],
    ['claude', ClaudeIcon],
    ['minimax', MiniMaxIcon]
  ]) {
    const svg = renderToStaticMarkup(createElement(component, { size: 16 })).replace(
      '<svg ',
      '<svg xmlns="http://www.w3.org/2000/svg" '
    )
    write(resolve(main, `resources/${dir}/media/agent_${name}.svg`), `${svg}\n`)
  }
}
const dimensions = Object.entries(typography).flatMap(([key, style]) =>
  style.fontSize
    ? [
        { name: `orca_${key.toLowerCase()}_size`, value: `${style.fontSize}fp` },
        { name: `orca_${key.toLowerCase()}_line`, value: `${style.lineHeight}fp` }
      ]
    : []
)
dimensions.push({ name: 'orca_screen_inset', value: `${layout.screenInset}vp` })
write(
  resolve(main, 'resources/base/element/orca_dimensions.json'),
  `${JSON.stringify({ float: dimensions }, null, 2)}\n`
)
delete globalThis.__orcaCreateElement
const HARMONY_SCHEME_COLORS = {
  light: {
    start_window_background: '#05091A',
    orca_grouped: '#F4F6FB',
    orca_foreground: '#0B0F1E',
    orca_blue: '#3B52E6',
    orca_panel: '#F7F8FC',
    orca_primary: '#12172A',
    orca_muted: '#525B75',
    orca_accent: '#EAEFF9',
    orca_border: '#E2E7F2',
    orca_working: '#8A5305',
    orca_destructive: '#CF0012',
    orca_question_text: '#B53A08',
    orca_merge_green: '#15803D',
    orca_terminal: '#0D1120',
    orca_terminal_foreground: '#E6ECFF',
    orca_surface_raised: '#F2F4FA',
    orca_sheet_surface: '#F4F6FB',
    orca_separator: '#D4DBE8',
    orca_chat_panel: '#F7F8FC',
    orca_chat_user_surface: '#F0F3FA',
    orca_composer_control: '#F2F4FA',
    orca_text_tertiary: '#5A637D',
    orca_status_purple: '#7C3AED',
    orca_skill_token: '#3146CC',
    orca_skill_token_bg: '#1F3B52E6',
    orca_pressed: '#14000000',
    orca_selected: '#1A3B52E6',
    orca_scrim: '#47000000',
    orca_button_primary_bg: '#3B52E6',
    orca_button_primary_fg: '#FFFFFF',
    orca_button_secondary_bg: '#EAEFF9',
    orca_button_secondary_fg: '#0B0F1E',
    orca_button_disabled_bg: '#E2E7F2',
    orca_button_disabled_fg: '#4A536D',
    orca_dpad_surface: '#E8F4F6FA',
    orca_dpad_key_bg: '#1A0A0A0A',
    orca_shadow_floating: '#26000000',
    orca_shadow_fab: '#38000000',
    orca_answer_card_surface: '#FFFFFF',
    orca_answer_card_border: '#380A0A0A',
    orca_answer_card_inset: '#F4F6FB',
    orca_answer_card_row: '#EAEFF9',
    orca_answer_card_text_secondary: '#404040',
    orca_answer_card_destructive_text: '#C10012'
  },
  dark: {
    start_window_background: '#05091A',
    orca_grouped: '#090C18',
    orca_background: '#090C18',
    orca_foreground: '#F5F7FF',
    orca_card: '#181F36',
    orca_blue: '#5B73FF',
    orca_panel: '#111629',
    orca_primary: '#E6ECFF',
    orca_primary_foreground: '#090C18',
    orca_muted: '#9CA6C4',
    orca_accent: '#242D4A',
    orca_border: '#18FFFFFF',
    orca_terminal: '#0D1120',
    orca_terminal_foreground: '#E6ECFF',
    orca_surface_raised: '#181F36',
    orca_sheet_surface: '#111629',
    orca_sheet_group: '#181F36',
    orca_separator: '#18FFFFFF',
    orca_pressed: '#1FFFFFFF',
    orca_selected: '#2E5B73FF',
    orca_scrim: '#66000000',
    orca_input_border: '#445075',
    orca_chat_canvas: '#0F1426',
    orca_chat_panel: '#181F36',
    orca_chat_user_surface: '#1C2440',
    orca_composer_surface: '#151B30',
    orca_composer_control: '#1D2540',
    orca_text_tertiary: '#8D97B5',
    orca_status_purple: '#B594FF',
    orca_skill_token: '#9AA8FF',
    orca_skill_token_bg: '#335B73FF',
    orca_merge_green: '#15803D',
    orca_button_primary_bg: '#445CE8',
    orca_button_primary_fg: '#FFFFFF',
    orca_button_secondary_bg: '#222B45',
    orca_button_secondary_fg: '#F5F7FF',
    orca_button_disabled_bg: '#252E47',
    orca_button_disabled_fg: '#9BA6C4',
    orca_dpad_surface: '#E0141B30',
    orca_dpad_key_bg: '#33FFFFFF',
    orca_shadow_floating: '#52000000',
    orca_shadow_fab: '#66000000',
    orca_answer_card_surface: '#1D2540',
    orca_answer_card_border: '#36426B',
    orca_answer_card_inset: '#13182B',
    orca_answer_card_row: '#263052',
    orca_answer_card_text_secondary: '#C4CCE3',
    orca_answer_card_destructive_text: '#FF8080'
  }
}
for (const [dir, scheme] of [
  ['base', 'light'],
  ['dark', 'dark']
]) {
  const palette = paletteForScheme(scheme)
  const overrides = HARMONY_SCHEME_COLORS[scheme]
  const mapping = {
    start_window_background: 'bgBase',
    orca_grouped: 'groupedPage',
    orca_background: 'bgBase',
    orca_foreground: 'textPrimary',
    orca_card: 'sheetGroup',
    orca_blue: 'accentBlue',
    orca_green: 'statusGreen',
    orca_working: 'agentWorking',
    orca_done: 'agentDone',
    orca_question: 'agentQuestion',
    orca_panel: 'bgPanel',
    orca_primary: 'surfaceBright',
    orca_primary_foreground: 'bgBase',
    orca_muted: 'textSecondary',
    orca_accent: 'bgRaised',
    orca_border: 'borderSubtle',
    orca_destructive: 'statusRed',
    orca_terminal: 'terminalBg',
    orca_terminal_foreground: null,
    orca_surface_raised: 'bgRaised',
    orca_sheet_surface: 'sheetSurface',
    orca_sheet_group: 'sheetGroup',
    orca_separator: 'separator',
    orca_translucent_fill: 'translucentFill',
    orca_input_border: 'inputBorder',
    orca_floating_border: 'floatingCardBorder',
    orca_chat_canvas: 'chatCanvas',
    orca_chat_panel: 'chatPanel',
    orca_chat_user_surface: 'chatUserSurface',
    orca_chat_user_border: 'chatUserBorder',
    orca_composer_surface: 'composerSurface',
    orca_composer_border: 'composerBorder',
    orca_composer_control: 'composerControl',
    orca_text_tertiary: 'textMuted',
    orca_question_text: 'agentQuestionText',
    orca_question_tint: 'agentQuestionTint',
    orca_on_question: 'onAgentQuestion',
    orca_on_destructive: 'onStatusRed',
    orca_merge_green: 'mergeGreen',
    orca_status_purple: 'statusPurple',
    orca_skill_token: 'skillToken',
    orca_skill_token_bg: 'skillTokenSurface',
    orca_git_added: 'gitDecorationAdded',
    orca_git_deleted: 'gitDecorationDeleted',
    orca_git_modified: 'gitDecorationModified',
    orca_diff_added_bg: 'diffAddedBg',
    orca_diff_deleted_bg: 'diffDeletedBg',
    orca_diff_added_sign: 'diffAddedSign',
    orca_diff_deleted_sign: 'diffDeletedSign',
    orca_diff_fold_bg: 'diffFoldBg',
    orca_diff_fold_text: 'diffFoldText'
  }
  const color = Object.entries(mapping).map(([name, key]) => {
    let value = overrides[name] ?? (key ? palette[key] : '#F0F0F0')
    const rgba = /^rgba\((\d+), (\d+), (\d+), ([\d.]+)\)$/.exec(value)
    if (rgba) {
      const channels = [Math.round(Number(rgba[4]) * 255), ...rgba.slice(1, 4).map(Number)]
      value = `#${channels.map((n) => n.toString(16).padStart(2, '0')).join('')}`
    }
    return { name, value }
  })
  for (const [name, value] of Object.entries(overrides)) {
    if (!(name in mapping)) {
      color.push({ name, value })
    }
  }
  write(
    resolve(main, 'resources', dir, 'element/color.json'),
    `${JSON.stringify({ color }, null, 2)}\n`
  )
}

const terminalInputs = []
write(
  resolve(main, 'resources/rawfile/terminal.html'),
  await terminalDocument(root, terminalInputs)
)

const appJson5Path = resolve(here, '../AppScope/app.json5')
const appJson5Raw = readFileSync(appJson5Path, 'utf8')
const versionNameMatch = /\bversionName\s*:\s*['"]([^'"]+)['"]/.exec(appJson5Raw)
const versionCodeMatch = /\bversionCode\s*:\s*(\d+)/.exec(appJson5Raw)
if (!versionNameMatch || !versionCodeMatch) {
  throw new Error(`Missing versionName or versionCode in ${appJson5Path}`)
}
write(
  resolve(main, 'ets/protocol/build-version.generated.ets'),
  `// Auto-generated from harmony/AppScope/app.json5 by harmony/mobile-adapter/generate.mjs\n` +
    `export const BUILD_VERSION_NAME = '${versionNameMatch[1]}';\n` +
    `export const BUILD_VERSION_CODE = ${Number(versionCodeMatch[1])};\n`
)

let releaseNotesVersion = versionNameMatch[1]
let releaseNotesZh = ''
let releaseNotesEn = ''
if (existsSync(CHANGELOG_PATH)) {
  const changelogRaw = readFileSync(CHANGELOG_PATH, 'utf8')
  const matchedSection =
    findChangelogSection(changelogRaw, versionNameMatch[1]) ??
    parseChangelogSections(changelogRaw).find((s) => s.version.toLowerCase() !== 'unreleased')
  if (matchedSection) {
    releaseNotesVersion = matchedSection.version
    releaseNotesZh = formatPlainTextReleaseNotes(matchedSection.zhText || matchedSection.rawBody)
    releaseNotesEn = formatPlainTextReleaseNotes(matchedSection.enText || matchedSection.rawBody)
  }
}
write(
  resolve(main, 'ets/protocol/release-notes.generated.ets'),
  `// Auto-generated from harmony/CHANGELOG.md by harmony/mobile-adapter/generate.mjs\n` +
    `export const RELEASE_NOTES_VERSION = ${JSON.stringify(releaseNotesVersion)};\n` +
    `export const RELEASE_NOTES_ZH = ${JSON.stringify(releaseNotesZh)};\n` +
    `export const RELEASE_NOTES_EN = ${JSON.stringify(releaseNotesEn)};\n`
)

const catalog = await generateHarmonyI18n({ root })
console.log(
  `Generated Harmony i18n artifacts (${catalog.keyCount} keys, ${catalog.locales.length} locales, ${catalog.updated} file(s) updated).`
)
export const adapterInputs = [
  ...[runtime, assets, agentAssets].flatMap((result) =>
    Object.keys(result.metafile.inputs).map((file) => resolve(file))
  ),
  ...catalog.dependencies,
  ...terminalInputs
]
  .map((file) => relative(root, file).replaceAll('\\', '/'))
  .filter((file) => file.startsWith('mobile/src/') || file.startsWith('src/shared/'))
