import { existsSync, readFileSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'

const HARMONY_DIR = resolve(import.meta.dirname, '..')
const OUTPUT_PATH = resolve(
  HARMONY_DIR,
  'entry/src/main/ets/protocol/local-build-metadata.generated.ets'
)

const filing = (process.env.HARMONY_APP_ICP_FILING ?? '').trim()
const content =
  '// Auto-generated at build time from optional HARMONY_APP_ICP_FILING env var (gitignored).\n' +
  `export const APP_ICP_FILING = ${JSON.stringify(filing)};\n`

if (!existsSync(OUTPUT_PATH) || readFileSync(OUTPUT_PATH, 'utf8') !== content) {
  writeFileSync(OUTPUT_PATH, content)
}
