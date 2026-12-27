import { strict as assert } from 'node:assert'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { HARMONY_DIR, readAppManifest } from './deveco-toolchain.mjs'
import { resolveReleaseNotes } from './release-notes.mjs'

const MAX_RELEASE_NOTES_LEN = 500

function assertReleaseNotesFormat(resolved) {
  const issues = []
  for (const [label, raw] of [
    ['zh', resolved.zhText],
    ['en', resolved.enText]
  ]) {
    const text = String(raw ?? '').trim()
    if (!text) {
      issues.push(`${label}: empty release notes`)
      continue
    }
    if (Array.from(text).length > MAX_RELEASE_NOTES_LEN) {
      issues.push(`${label}: exceeds ${MAX_RELEASE_NOTES_LEN} chars (${Array.from(text).length})`)
    }
    if (text.includes('`')) {
      issues.push(`${label}: contains backticks`)
    }
    if (text.includes('**')) {
      issues.push(`${label}: contains bold markdown (**)`)
    }
    if (/#\d+/.test(text)) {
      issues.push(`${label}: contains PR/Issue reference (#<num>)`)
    }
  }
  if (issues.length > 0) {
    throw new Error(`Changelog format check failed: ${issues.join('; ')}`)
  }
}

function assertGeneratedMetadataSync(versionName, versionCode) {
  const buildVersionSrc = readFileSync(
    join(HARMONY_DIR, 'entry/src/main/ets/protocol/build-version.generated.ets'),
    'utf8'
  )
  const releaseNotesSrc = readFileSync(
    join(HARMONY_DIR, 'entry/src/main/ets/protocol/release-notes.generated.ets'),
    'utf8'
  )
  const nameMatch = buildVersionSrc.match(/BUILD_VERSION_NAME\s*=\s*['"]([^'"]+)['"]/)
  const codeMatch = buildVersionSrc.match(/BUILD_VERSION_CODE\s*=\s*(\d+)/)
  const notesMatch = releaseNotesSrc.match(/RELEASE_NOTES_VERSION\s*=\s*['"]([^'"]+)['"]/)
  assert.equal(nameMatch?.[1], versionName, 'BUILD_VERSION_NAME out of sync with app.json5')
  assert.equal(
    Number(codeMatch?.[1]),
    Number(versionCode),
    'BUILD_VERSION_CODE out of sync with app.json5'
  )
  assert.equal(notesMatch?.[1], versionName, 'RELEASE_NOTES_VERSION out of sync with app.json5')
}

const manifest = readAppManifest()
const resolved = resolveReleaseNotes({ versionName: manifest.versionName })
assertReleaseNotesFormat(resolved)
assertGeneratedMetadataSync(manifest.versionName, manifest.versionCode)
console.log(
  `Harmony changelog and generated metadata verified for v${manifest.versionName} (${manifest.versionCode}).`
)
