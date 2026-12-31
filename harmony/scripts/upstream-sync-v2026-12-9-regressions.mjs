import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { cleanPastedPairingCode } from '../entry/src/main/ets/security/pasted-pairing-code.ts'
import { stripMarkdownPreview } from '../entry/src/main/ets/application/markdown-preview.ts'

const repoRoot = path.resolve(import.meta.dirname, '../..')

function read(rel) {
  return fs.readFileSync(path.join(repoRoot, rel), 'utf8')
}

function walkEts(dir, acc = []) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name)
    if (entry.isDirectory()) {
      walkEts(full, acc)
    } else if (full.endsWith('.ets')) {
      acc.push(full)
    }
  }
  return acc
}

function findOverflowingButtonRows(source, relPath) {
  const hits = []
  const lines = source.split('\n')
  for (let i = 0; i < lines.length; i++) {
    if (!/^\s*Row\s*\(/.test(lines[i])) {
      continue
    }
    const indent = lines[i].match(/^(\s*)/)[1].length
    const body = []
    for (let j = i + 1; j < lines.length; j++) {
      const li = lines[j]
      if (li.trim().startsWith('}') && li.match(/^(\s*)/)[1].length === indent) {
        break
      }
      body.push({ ln: j + 1, text: li })
    }
    const directBtnRe = new RegExp(`^ {${indent + 2}}App(?:Primary|Secondary)Button\\s*\\(`)
    const directBtns = body.filter((b) => directBtnRe.test(b.text))
    if (directBtns.length < 2) {
      continue
    }
    // Each direct full-width AppPrimaryButton / AppSecondaryButton in a Row pushes siblings off-screen.
    const bstr = body.map((b) => b.text).join('\n')
    const hasFullWidthFalse = /fullWidth\s*:\s*false/.test(bstr)
    const hasLayoutWeight = /\.layoutWeight\s*\(/.test(bstr)
    if (!hasFullWidthFalse && !hasLayoutWeight) {
      hits.push(`${relPath}:${i + 1}`)
    }
  }
  return hits
}

// Negative self-test: proves the Row button overflow gate catches the exact v2026.12.8 bug shape.
{
  const badSample = [
    '        Row({ space: 8 }) {',
    '          AppSecondaryButton({',
    "            label: 'Cancel'",
    '          })',
    '          AppPrimaryButton({',
    "            label: 'Trust'",
    '          })',
    '        }'
  ].join('\n')
  assert.equal(findOverflowingButtonRows(badSample, 'sample.ets').length, 1)

  const goodSample = [
    '        Row({ space: 8 }) {',
    '          Column() {',
    '            AppSecondaryButton({',
    "              label: 'Cancel'",
    '            })',
    '          }',
    '          .layoutWeight(1)',
    '          Column() {',
    '            AppPrimaryButton({',
    "              label: 'Trust'",
    '            })',
    '          }',
    '          .layoutWeight(1)',
    '        }'
  ].join('\n')
  assert.equal(findOverflowingButtonRows(goodSample, 'sample.ets').length, 0)
}

// 1. Shift-Left static gate across all .ets files: no sibling full-width primary/secondary buttons inside Row.
{
  const etsFiles = walkEts(path.join(repoRoot, 'harmony/entry/src/main/ets'))
  const violations = []
  for (const full of etsFiles) {
    const rel = path.relative(repoRoot, full)
    const src = fs.readFileSync(full, 'utf8')
    violations.push(...findOverflowingButtonRows(src, rel))
  }
  assert.deepEqual(
    violations,
    [],
    `Found Row with multiple full-width AppPrimaryButton/AppSecondaryButton siblings: ${violations.join(', ')}`
  )
}

// 2. SshPairScreen host-key trust buttons, scroll-to-top, and Tailscale peer selector gating.
{
  const sshPairSrc = read('harmony/entry/src/main/ets/features/ssh/SshPairScreen.ets')
  assert.equal(sshPairSrc.includes('Scroll(this.scrollController)'), true)
  assert.equal(sshPairSrc.includes('scrollEdge(Edge.Top)'), true)
  assert.equal(sshPairSrc.includes("this.dialVia === 'tailscale' && this.peers.length > 0"), true)
  assert.equal(sshPairSrc.includes("t('ssh.pair.tailscalePeersHint')"), true)
  const challengeIdx = sshPairSrc.indexOf('if (this.pendingChallenge !== null)')
  assert.ok(challengeIdx > 0)
  const challengeCardStart = sshPairSrc.indexOf('AppGroupedCard()', challengeIdx)
  assert.ok(challengeCardStart > challengeIdx)
  const nextCardIdx = sshPairSrc.indexOf('AppGroupedCard()', challengeCardStart + 1)
  assert.ok(nextCardIdx > challengeCardStart)
  const challengeBlock = sshPairSrc.slice(challengeCardStart, nextCardIdx)
  assert.equal((challengeBlock.match(/\.layoutWeight\(1\)/g) ?? []).length >= 2, true)
}

// 3. HarmonyOS top search UX (no floating bottom thumbBar) + active tab second-tap scroll-to-top.
{
  const homeScreenSrc = read('harmony/entry/src/main/ets/features/home/HomeScreen.ets')
  assert.equal(homeScreenSrc.includes('shouldShowThumbBar'), false)
  assert.equal(homeScreenSrc.includes('thumbSearchOpen'), false)
  assert.equal(homeScreenSrc.includes('.onTabBarClick('), true)
  assert.equal((homeScreenSrc.match(/scrollToTopTrigger:/g) ?? []).length, 6)

  const homeTopBarSrc = read('harmony/entry/src/main/ets/features/home/HomeTopBar.ets')
  assert.equal(homeTopBarSrc.includes('compactThumbBarActive'), false)

  for (const rel of [
    'harmony/entry/src/main/ets/features/home/FeedTabView.ets',
    'harmony/entry/src/main/ets/features/home/BotsTabView.ets',
    'harmony/entry/src/main/ets/features/home/AgentsTabView.ets',
    'harmony/entry/src/main/ets/features/home/WorkspacesTabView.ets',
    'harmony/entry/src/main/ets/features/home/UsageTabView.ets',
    'harmony/entry/src/main/ets/features/hosts/MeTabView.ets'
  ]) {
    const src = read(rel)
    assert.equal(
      src.includes('@Param scrollToTopTrigger: number = 0;'),
      true,
      `${rel} missing scrollToTopTrigger`
    )
    assert.equal(
      src.includes("@Monitor('scrollToTopTrigger')"),
      true,
      `${rel} missing scrollToTopTrigger monitor`
    )
  }
}

// 4. Upstream #94768: pasted pairing code tolerance.
{
  const sample = 'orca://pair?code=eyJhIjoxfQ=='
  assert.equal(cleanPastedPairingCode(`"${sample}"`), sample)
  assert.equal(cleanPastedPairingCode(`\`${sample}\``), sample)
  assert.equal(cleanPastedPairingCode(`<${sample}>`), sample)
  assert.equal(cleanPastedPairingCode('orca://pair?code=\n  eyJh\n  IjoxfQ=='), sample)
  assert.equal(cleanPastedPairingCode('"orca://pair#eyJh IjoxfQ=="'), 'orca://pair#eyJhIjoxfQ==')
  assert.equal(cleanPastedPairingCode('  eyJh\nIjoxfQ==  '), 'eyJhIjoxfQ==')
  const embedded = `Here is my link: ${sample}`
  assert.equal(cleanPastedPairingCode(embedded), embedded)
}

// 5. Upstream #96925: strip standalone GitHub Alert markers from plain-text previews.
{
  for (const kind of ['NOTE', 'TIP', 'IMPORTANT', 'WARNING', 'CAUTION']) {
    assert.equal(stripMarkdownPreview(`> [!${kind}]\n> Body line`), 'Body line')
    assert.equal(
      stripMarkdownPreview(`> [!${kind.toLowerCase()}]\n>\n> After blank`),
      'After blank'
    )
  }
  assert.equal(stripMarkdownPreview('> Regular quote\n> Second line'), 'Regular quote Second line')
  assert.equal(stripMarkdownPreview('> [!NOTE]\n> ---'), '[!NOTE] ---')
  assert.equal(stripMarkdownPreview('> [!CUSTOM]\n> Body'), '[!CUSTOM] Body')
}

// 6. Upstream #96903: PairingScreen inline error banner for invalid QR or pasted code.
{
  const pairingSrc = read('harmony/entry/src/main/ets/features/pairing/PairingScreen.ets')
  assert.equal(pairingSrc.includes('AppInlineBanner'), true)
  assert.equal(pairingSrc.includes("t('platform.state.invalidPairingCode')"), true)
}

console.log(
  'v2026.12.9 SSH pair buttons/scroll/Tailscale gate, HarmonyOS top search, tab scroll-to-top, pairing paste tolerance, markdown alert stripping, and inline scan error invariants passed'
)
