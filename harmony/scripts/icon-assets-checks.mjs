import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs'
import path from 'node:path'

export const EXPECTED_GLASS_ASSETS = [
  { id: 'agent_working', mediaStem: 'ic_glass_agent', fileName: 'ic_glass_agent.webp' },
  { id: 'bot_ext', mediaStem: 'ic_glass_bot', fileName: 'ic_glass_bot.webp' },
  { id: 'proto_herdr', mediaStem: 'ic_glass_proto_herdr', fileName: 'ic_glass_proto_herdr.webp' },
  { id: 'proto_orca', mediaStem: 'ic_glass_proto_orca', fileName: 'ic_glass_proto_orca.webp' },
  { id: 'proto_rex', mediaStem: 'ic_glass_proto_rex', fileName: 'ic_glass_proto_rex.webp' },
  { id: 'proto_ssh', mediaStem: 'ic_glass_proto_ssh', fileName: 'ic_glass_proto_ssh.webp' },
  {
    id: 'proto_tailscale',
    mediaStem: 'ic_glass_proto_tailscale',
    fileName: 'ic_glass_proto_tailscale.webp'
  },
  { id: 'proto_tmux', mediaStem: 'ic_glass_proto_tmux', fileName: 'ic_glass_proto_tmux.webp' },
  { id: 'terminal', mediaStem: 'ic_glass_terminal', fileName: 'ic_glass_terminal.webp' },
  { id: 'workspace', mediaStem: 'ic_glass_workspace', fileName: 'ic_glass_workspace.webp' }
]

const MAX_GLASS_WEBP_BYTES = 30 * 1024
const MAX_GLASS_TOTAL_BYTES = 300 * 1024

/**
 * Verifies the official Tailscale 3x3 dot-grid mark in `<path>` form:
 * - Full-opacity path (no `fill-opacity`): Row 2 (`y=12`) 3 dots + Row 3 center (`x=12,y=19`)
 * - Dimmed path (`fill-opacity="0.32"`): Row 1 (`y=5`) 3 dots + Row 3 corners (`5,19`, `19,19`)
 */
export function checkTailscaleRow2T(svgSource) {
  const violations = []
  const paths = [...svgSource.matchAll(/<path\b[^>]*>/g)].map((m) => m[0])
  if (paths.length !== 2) {
    return [`ic_pp_proto_tailscale.svg must contain 2 <path> elements, found ${paths.length}`]
  }
  const solidCoords = new Set()
  const dimmedCoords = new Set()
  let hasDimmed032 = false
  let hasSolidPath = false

  for (const tag of paths) {
    const d = tag.match(/\bd="([^"]+)"/)?.[1] ?? ''
    const opacityMatch = tag.match(/\bfill-opacity="([^"]+)"/)
    const isDimmed = Boolean(opacityMatch)
    if (isDimmed) {
      if (opacityMatch[1] === '0.32') {
        hasDimmed032 = true
      } else {
        violations.push(
          `Tailscale dimmed path must use fill-opacity="0.32", found "${opacityMatch[1]}"`
        )
      }
    } else {
      hasSolidPath = true
    }

    const subpaths = [...d.matchAll(/M\s*([0-9.]+)\s+([0-9.]+)\s*a\s*([0-9.]+)\s+([0-9.]+)/g)]
    for (const sp of subpaths) {
      const mx = Number(sp[1])
      const my = Number(sp[2])
      const rx = Number(sp[3])
      const cx = Math.round((mx + rx) * 100) / 100
      const cy = Math.round(my * 100) / 100
      const key = `${cx},${cy}`
      if (isDimmed) {
        dimmedCoords.add(key)
      } else {
        solidCoords.add(key)
      }
    }
  }

  if (!hasSolidPath) {
    violations.push('Tailscale SVG missing full-opacity solid <path> for Row-2 T')
  }
  if (!hasDimmed032) {
    violations.push('Tailscale SVG missing fill-opacity="0.32" <path> for background dots')
  }
  const expectedSolid = ['5,12', '12,12', '19,12', '12,19']
  const expectedDimmed = ['5,5', '12,5', '19,5', '5,19', '19,19']
  for (const coord of expectedSolid) {
    if (!solidCoords.has(coord)) {
      violations.push(`Tailscale Row-2 T dot (${coord}) missing from full-opacity <path>`)
    }
  }
  for (const coord of expectedDimmed) {
    if (!dimmedCoords.has(coord)) {
      violations.push(`Tailscale dimmed dot (${coord}) missing from fill-opacity="0.32" <path>`)
    }
  }
  if (solidCoords.size !== expectedSolid.length) {
    violations.push(
      `Tailscale solid <path> expected ${expectedSolid.length} dots, found ${solidCoords.size}`
    )
  }
  if (dimmedCoords.size !== expectedDimmed.length) {
    violations.push(
      `Tailscale dimmed <path> expected ${expectedDimmed.length} dots, found ${dimmedCoords.size}`
    )
  }
  return violations
}

export function checkGlassRegistryMapping(registrySource) {
  const violations = []
  if (!registrySource.includes('export function resolvePodPilotGlassMedia(')) {
    violations.push('AppIconRegistry.ets must export resolvePodPilotGlassMedia(id)')
  }
  for (const asset of EXPECTED_GLASS_ASSETS) {
    const mediaToken = `glassMedia: $r('app.media.${asset.mediaStem}')`
    const nameToken = `glassMediaName: '${asset.fileName}'`
    if (!registrySource.includes(mediaToken)) {
      violations.push(`AppIconRegistry.ets missing ${mediaToken} for '${asset.id}'`)
    }
    if (!registrySource.includes(nameToken)) {
      violations.push(`AppIconRegistry.ets missing ${nameToken} for '${asset.id}'`)
    }
  }
  return violations
}

export function checkGlassWebpFiles(mediaRoot, darkMediaRoot) {
  const violations = []
  let totalBytes = 0
  for (const asset of EXPECTED_GLASS_ASSETS) {
    const fullPath = path.join(mediaRoot, asset.fileName)
    if (!existsSync(fullPath)) {
      violations.push(`Missing Glass WebP asset in base/media: ${asset.fileName}`)
      continue
    }
    const size = statSync(fullPath).size
    totalBytes += size
    if (size <= 0) {
      violations.push(`Glass WebP asset is empty: ${asset.fileName}`)
    }
    if (size > MAX_GLASS_WEBP_BYTES) {
      violations.push(
        `Glass WebP asset exceeds 30KB (${size} bytes > ${MAX_GLASS_WEBP_BYTES}): ${asset.fileName}`
      )
    }
    const header = readFileSync(fullPath).subarray(0, 12)
    if (header.toString('ascii', 0, 4) !== 'RIFF' || header.toString('ascii', 8, 12) !== 'WEBP') {
      violations.push(`Glass WebP asset has invalid WebP header: ${asset.fileName}`)
    }
  }
  if (totalBytes > MAX_GLASS_TOTAL_BYTES) {
    violations.push(
      `Total Glass WebP asset size exceeds 300KB (${totalBytes} bytes > ${MAX_GLASS_TOTAL_BYTES})`
    )
  }
  if (darkMediaRoot && existsSync(darkMediaRoot)) {
    const darkGlass = readdirSync(darkMediaRoot).filter((f) => f.startsWith('ic_glass_'))
    if (darkGlass.length > 0) {
      violations.push(`dark/media must not duplicate ic_glass_* assets: ${darkGlass.join(', ')}`)
    }
  }
  for (const [label, dir] of [
    ['base/media', mediaRoot],
    ['dark/media', darkMediaRoot]
  ]) {
    if (dir && existsSync(dir)) {
      const legacyIcons = readdirSync(dir).filter((f) => /^(tab|orca|protocol)_.*\.svg$/.test(f))
      if (legacyIcons.length > 0) {
        violations.push(
          `${label} must not retain orphaned legacy SVG icons: ${legacyIcons.join(', ')}`
        )
      }
    }
  }
  return { violations, totalBytes }
}

// Protocol identities use the same tinted vector in lists, details and pairing.
// Non-protocol illustrations can still use Glass in Quick Start and large empty states.
export function checkFourTierIconPlacement(sources) {
  const violations = []
  const feedStart = sources.feedStart ?? ''
  if (
    !feedStart.includes('PodPilotGlassIcon({') ||
    !feedStart.includes('preferGlassArt: true') ||
    feedStart.includes('PodPilotIcon({')
  ) {
    violations.push(
      'FeedStartSheet.ets must render Glass badges via PodPilotGlassIcon(preferGlassArt: true), not bare PodPilotIcon'
    )
  }

  for (const [label, key] of [
    ['ProtocolsSettings.ets', 'protocolsSettings'],
    ['ProtocolDetailSettings.ets', 'protocolDetailSettings'],
    ['PairingScreen.ets', 'pairingScreen']
  ]) {
    const rows = sources[key] ?? ''
    if (
      !rows.includes('leadingIconId: resolveProtocolIconId(') ||
      !rows.includes('leadingSymbolColor: appAccent.accent') ||
      /leadingPreferGlass:\s*true|ic_glass_proto_/.test(rows)
    ) {
      violations.push(`${label} protocol rows must use the themed settings glyph`)
    }
  }
  if (!(sources.pairingScreen ?? '').includes("leadingIconId: 'proto_tailscale'")) {
    violations.push('PairingScreen.ets must keep the Tailscale mark')
  }

  const tailscale = (sources.tailscaleSettings ?? '').match(
    /PodPilotGlassIcon\(\{\s*iconId:\s*'proto_tailscale',([^}]+)\}/
  )?.[1]
  if (
    !tailscale?.includes('badgeSize: 30,') ||
    !tailscale.includes('glyphSize: AppIconSize.MD') ||
    !tailscale.includes("variant: 'tinted'") ||
    !tailscale.includes('preferGlassArt: false')
  ) {
    violations.push('TailscaleSettings.ets must match the 30vp tinted settings row')
  }

  const botAvatar = sources.botAvatar ?? ''
  if (
    !botAvatar.includes('app.media.ic_glass_bot') ||
    !botAvatar.includes('ImageRenderMode.Original') ||
    !botAvatar.includes('this.avatarSize >= 28') ||
    !botAvatar.includes("iconId: 'bot_ext'")
  ) {
    violations.push(
      'BotAvatarView.ets must render ic_glass_bot (Original) for fallback >= 28vp and keep mono bot_ext for < 28vp'
    )
  }

  const statusViews = sources.statusViews ?? ''
  const heroSizeMatch = statusViews.match(
    /resolvePodPilotGlassMedia\(this\.iconId\)[\s\S]{0,160}badgeSize:\s*(\d+)/
  )
  if (
    !statusViews.includes('resolvePodPilotGlassMedia(this.iconId)') ||
    !heroSizeMatch ||
    Number(heroSizeMatch[1]) < 56 ||
    Number(heroSizeMatch[1]) > 72 ||
    !statusViews.includes('preferGlassArt: true')
  ) {
    violations.push(
      'StatusViews.ets EmptyStateView must render 56-72vp Glass hero badge when iconId has Glass media'
    )
  }

  const glassIcon = sources.podPilotGlassIcon ?? ''
  if (
    !glassIcon.includes('glassBackdrop') ||
    !glassIcon.includes('ImageFit.Contain') ||
    !glassIcon.includes('ImageRenderMode.Original') ||
    /glassArtContent[\s\S]{0,300}\.fillColor\(/.test(glassIcon)
  ) {
    violations.push(
      'PodPilotGlassIcon.ets must support glassBackdrop and render Glass WebPs with Contain + Original and no fillColor'
    )
  }

  for (const [label, key, expectedToken] of [
    ['FeedTabView.ets', 'feedTab', "iconId: 'proto_orca'"],
    ['DevicesTabView.ets', 'devicesTab', "iconId: 'proto_orca'"],
    ['HerdrHostScreen.ets', 'herdrHost', "iconId: 'terminal'"]
  ]) {
    if (!(sources[key] ?? '').includes(expectedToken)) {
      violations.push(
        `${label} EmptyStateView must pass ${expectedToken} for the empty-state badge`
      )
    }
  }

  const homeScreen = sources.homeScreen ?? ''
  const homeTabConfig = sources.homeTabConfig ?? ''
  if (
    !homeScreen.includes("mode: 'vector'") ||
    homeScreen.includes('PodPilotGlassIcon(') ||
    homeScreen.includes('ic_glass_') ||
    homeTabConfig.includes('ic_glass_')
  ) {
    violations.push(
      'HomeScreen.ets / HomeTabConfig.ets bottom navigation must stay strictly mono SVG (mode: vector, no Glass)'
    )
  }

  const settingsMenu = sources.settingsMenu ?? ''
  if (settingsMenu.includes('leadingPreferGlass: true')) {
    violations.push(
      'SettingsMenuSections.ets compact menu rows must keep leadingPreferGlass false (mono)'
    )
  }

  return violations
}

export function loadFourTierSources(etsRoot, homeSrc) {
  const read = (rel) => readFileSync(path.join(etsRoot, rel), 'utf8')
  return {
    feedStart: read('features/home/FeedStartSheet.ets'),
    protocolsSettings: read('features/settings/ProtocolsSettings.ets'),
    protocolDetailSettings: read('features/settings/ProtocolDetailSettings.ets'),
    pairingScreen: read('features/pairing/PairingScreen.ets'),
    tailscaleSettings: read('features/settings/TailscaleSettings.ets'),
    botAvatar: read('features/bots/BotAvatarView.ets'),
    statusViews: read('ui/StatusViews.ets'),
    feedTab: read('features/home/FeedTabView.ets'),
    devicesTab: read('features/hosts/DevicesTabView.ets'),
    herdrHost: read('features/herdr/HerdrHostScreen.ets'),
    homeScreen: homeSrc,
    homeTabConfig: read('features/home/HomeTabConfig.ets'),
    settingsMenu: read('features/settings/SettingsMenuSections.ets'),
    podPilotGlassIcon: read('ui/PodPilotGlassIcon.ets')
  }
}
