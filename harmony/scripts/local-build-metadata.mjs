import { existsSync, readFileSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'

const HARMONY_DIR = resolve(import.meta.dirname, '..')
const LOCAL_FILING_PATH = resolve(HARMONY_DIR, '.sign/release/local-metadata.txt')
const OUTPUT_PATH = resolve(
  HARMONY_DIR,
  'entry/src/main/ets/protocol/local-build-metadata.generated.ets'
)

function readLocalFilingNumber() {
  if (Object.hasOwn(process.env, 'HARMONY_APP_ICP_FILING')) {
    return (process.env.HARMONY_APP_ICP_FILING ?? '').trim()
  }
  if (!existsSync(LOCAL_FILING_PATH)) {
    return ''
  }
  return readFileSync(LOCAL_FILING_PATH, 'utf8').trim()
}

const filing = readLocalFilingNumber()
const content =
  '// Auto-generated locally from HARMONY_APP_ICP_FILING or harmony/.sign/release/local-metadata.txt (gitignored).\n' +
  `export const APP_ICP_FILING = ${JSON.stringify(filing)};\n`

if (!existsSync(OUTPUT_PATH) || readFileSync(OUTPUT_PATH, 'utf8') !== content) {
  writeFileSync(OUTPUT_PATH, content)
}
