import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { existsSync, readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'

const stripComments = (source) => source.replace(/\/\*[\s\S]*?\*\/|\/\/.*$/gm, '')

function extractPublicMethods(classSource) {
  const clean = stripComments(classSource)
  const methods = new Set()
  const re =
    /^\s{2}(?!private\b|constructor\b|if\b|for\b|while\b|switch\b|return\b)([a-zA-Z_][a-zA-Z0-9_]*)\s*\(/gm
  let match = re.exec(clean)
  while (match !== null) {
    methods.add(match[1])
    match = re.exec(clean)
  }
  return methods
}

const IGNORED_DIRS = new Set(['prebuilt', 'build', '.cxx', 'oh_modules'])

function walkFiles(dir, out = []) {
  for (const ent of readdirSync(dir, { withFileTypes: true })) {
    if (ent.isDirectory() && IGNORED_DIRS.has(ent.name)) {
      continue
    }
    const full = path.join(dir, ent.name)
    if (ent.isDirectory()) {
      walkFiles(full, out)
    } else {
      out.push(full)
    }
  }
  return out
}

// 1. Verify pinned upstream vt-1.1.0 build script dry-run.
const dryRunOut = execFileSync(
  'node',
  [path.resolve('harmony/scripts/build-libghostty-vt.mjs'), '--dry-run'],
  { encoding: 'utf8' }
)
const dryRun = JSON.parse(dryRunOut)
assert.equal(dryRun.dryRun, true)
assert.equal(dryRun.tag, 'vt-1.1.0')
assert.equal(dryRun.commit, '58deb5fb92503433c9da25047f9e7932b0ef1a2c')
assert.equal(dryRun.target, 'aarch64-linux-musl')

// 2. Verify drop-in API parity against Route B TerminalController.
const routeBControllerPath = path.resolve(
  'harmony/libghostty-ohos/src/main/ets/TerminalController.ets'
)
const routeCControllerPath = path.resolve(
  'harmony/podpilot-ghostty-vt/src/main/ets/TerminalController.ets'
)
assert.equal(existsSync(routeBControllerPath), true, 'Route B TerminalController missing')
assert.equal(existsSync(routeCControllerPath), true, 'Route C TerminalController missing')

const routeBMethods = extractPublicMethods(readFileSync(routeBControllerPath, 'utf8'))
const routeCMethods = extractPublicMethods(readFileSync(routeCControllerPath, 'utf8'))
assert.ok(routeBMethods.size >= 30, `Unexpected small method set: ${routeBMethods.size}`)
for (const method of routeBMethods) {
  assert.equal(
    routeCMethods.has(method),
    true,
    `Route C TerminalController missing drop-in method from Route B: ${method}`
  )
}
assert.equal(
  routeCMethods.has('getNativeModes'),
  true,
  'Route C TerminalController must expose getNativeModes()'
)

// 3. Privacy, polling, independence, and binary boundary invariants across harmony/podpilot-ghostty-vt/.
const routeCRoot = path.resolve('harmony/podpilot-ghostty-vt')
const allFiles = walkFiles(routeCRoot)
for (const file of allFiles) {
  const rel = path.relative(routeCRoot, file).replace(/\\/g, '/')
  assert.equal(/\.(so|a)$/i.test(rel), false, `Forbidden binary committed in Route C: ${rel}`)
  if (!/\.(ets|ts|cpp|h|json5|txt)$/i.test(rel)) {
    continue
  }
  const raw = readFileSync(file, 'utf8')
  const code = stripComments(raw)
  assert.equal(
    /\bwiedymi\b/i.test(raw),
    false,
    `Route C file ${rel} must not reference wiedymi fork`
  )
  if (rel.endsWith('.ets') || rel.endsWith('.ts')) {
    assert.equal(
      /\b(?:getDataSync|hasDataSync|getData)\s*\(/.test(code),
      false,
      `Route C file ${rel} must not call direct pasteboard reads`
    )
    assert.equal(
      /\bsetInterval\s*\(/.test(code),
      false,
      `Route C file ${rel} must not use setInterval polling`
    )
  }
  if (rel.startsWith('src/main/cpp/renderer/')) {
    assert.equal(
      /\b(?:OH_InputMethod|InputMethod_)\w*/.test(code),
      false,
      `Route C renderer file ${rel} must not call IME APIs on the render thread`
    )
  }
}

// 4. Verify zero tracked native archives/shared libraries under harmony/podpilot-ghostty-vt/.
const trackedBinaries = execFileSync(
  'git',
  ['ls-files', '--', 'harmony/podpilot-ghostty-vt/*.a', 'harmony/podpilot-ghostty-vt/*.so'],
  { encoding: 'utf8' }
).trim()
assert.equal(
  trackedBinaries,
  '',
  `Forbidden tracked binaries under harmony/podpilot-ghostty-vt/: ${trackedBinaries}`
)

// 5. Verify C2/C3 native renderer, GhosttyKeyEncoder, native modes, IME guards, and hardening flags.
const cmakePath = path.join(routeCRoot, 'src/main/cpp/CMakeLists.txt')
const sessionHeaderPath = path.join(routeCRoot, 'src/main/cpp/ghostty_vt_session.h')
const sessionCppPath = path.join(routeCRoot, 'src/main/cpp/ghostty_vt_session.cpp')
const napiCppPath = path.join(routeCRoot, 'src/main/cpp/podpilot_ghostty_napi.cpp')
const rendererSurfaceHeader = path.join(routeCRoot, 'src/main/cpp/renderer/surface_renderer.h')
const rendererHeader = path.join(
  routeCRoot,
  'src/main/cpp/renderer/native_drawing_dirty_renderer.h'
)
const rendererCpp = path.join(routeCRoot, 'src/main/cpp/renderer/native_drawing_dirty_renderer.cpp')

for (const requiredFile of [
  cmakePath,
  sessionHeaderPath,
  sessionCppPath,
  napiCppPath,
  rendererSurfaceHeader,
  rendererHeader,
  rendererCpp
]) {
  assert.equal(existsSync(requiredFile), true, `Required Route C file missing: ${requiredFile}`)
}

const cmake = stripComments(readFileSync(cmakePath, 'utf8'))
assert.match(cmake, /renderer\/native_drawing_dirty_renderer\.cpp/)
assert.match(cmake, /-fstack-protector-strong/)
assert.match(cmake, /-D_FORTIFY_SOURCE=2/)
assert.match(cmake, /-Wl,-z,relro,-z,now/)

const sessionCpp = stripComments(readFileSync(sessionCppPath, 'utf8'))
assert.match(sessionCpp, /ghostty_key_encoder_new\s*\(/)
assert.match(sessionCpp, /ghostty_key_encoder_encode\s*\(/)
assert.match(sessionCpp, /ghostty_mouse_encoder_new\s*\(/)
assert.match(sessionCpp, /ghostty_mouse_encoder_encode\s*\(/)
assert.match(sessionCpp, /ghostty_formatter_terminal_new\s*\(/)
assert.match(sessionCpp, /GHOSTTY_FORMATTER_FORMAT_HTML/)
assert.match(sessionCpp, /ghostty_terminal_compress\s*\(/)
assert.match(sessionCpp, /ghostty_search_new\s*\(/)
assert.match(sessionCpp, /ghostty_search_feed\s*\(/)
assert.match(sessionCpp, /GHOSTTY_SEARCH_DATA_VIEWPORT_MATCHES/)
assert.match(sessionCpp, /ghostty_terminal_select_all\s*\(/)
assert.match(sessionCpp, /ghostty_terminal_select_word\s*\(/)
assert.match(sessionCpp, /ghostty_terminal_select_line\s*\(/)
assert.match(sessionCpp, /ghostty_terminal_select_output\s*\(/)
assert.match(sessionCpp, /ghostty_terminal_grid_ref_track\s*\(/)
assert.match(sessionCpp, /GHOSTTY_TERMINAL_OPT_CLIPBOARD_WRITE\b/)
assert.match(sessionCpp, /GHOSTTY_TERMINAL_OPT_CLIPBOARD_WRITE_MAX_BYTES\b/)
assert.equal(
  /GHOSTTY_TERMINAL_OPT_CLIPBOARD_READ\b/.test(sessionCpp),
  false,
  'Route C must NEVER register GHOSTTY_TERMINAL_OPT_CLIPBOARD_READ'
)
assert.match(sessionCpp, /GHOSTTY_TERMINAL_OPT_SEMANTIC_PROMPT\b/)
assert.match(sessionCpp, /GHOSTTY_TERMINAL_SCROLL_VIEWPORT_TOP\b/)
assert.match(sessionCpp, /GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM\b/)
assert.match(sessionCpp, /GHOSTTY_TERMINAL_SCROLL_VIEWPORT_ROW\b/)
assert.match(sessionCpp, /GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA_PROMPT\b/)
assert.match(sessionCpp, /GHOSTTY_TERMINAL_DATA_MODE/)
assert.match(sessionCpp, /ghostty_grid_ref_hyperlink_uri\s*\(/)

const napiCpp = stripComments(readFileSync(napiCppPath, 'utf8'))
assert.match(napiCpp, /NativeDrawingDirtyRenderer/)
assert.match(napiCpp, /encodeKeyEvent\s*\(/)
assert.match(napiCpp, /encodeMouseEvent\s*\(/)
assert.match(napiCpp, /napi_tsfn_nonblocking/)
assert.match(napiCpp, /setScrollStateCallback/)
assert.match(napiCpp, /setSelectionCallback/)
assert.match(napiCpp, /setClipboardWriteCallback/)
assert.match(napiCpp, /setReplayActive/)
assert.match(napiCpp, /setTouchMode/)
assert.match(napiCpp, /OH_InputMethodController_Attach\s*\(/)
assert.match(napiCpp, /!isMainThread\(\)\s*\|\|\s*!wantsIme_\.load\(\)/)
assert.match(napiCpp, /OH_TextEditorProxy_SetCallbackInMainThread\s*\([^,]+,\s*true\s*\)/)
for (const searchFn of [
  'startSearch',
  'searchSelection',
  'updateSearch',
  'navigateSearch',
  'endSearch'
]) {
  const re = new RegExp(`\\{"${searchFn}",\\s*nullptr,\\s*NoOp\\b`)
  assert.equal(re.test(napiCpp), false, `Search method ${searchFn} must not be wired to NoOp`)
}
assert.equal(
  /GHOSTTY_TERMINAL_OPT_CLIPBOARD_READ\b/.test(napiCpp),
  false,
  'Route C NAPI must NEVER reference GHOSTTY_TERMINAL_OPT_CLIPBOARD_READ'
)
const rendererSource = stripComments(readFileSync(rendererCpp, 'utf8'))
assert.match(rendererSource, /memmove\s*\(/)
assert.match(rendererSource, /setSearchMatches\s*\(/)
assert.equal(
  /GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR,\s*rowIterator_\.get\(\)/.test(rendererSource),
  false,
  'GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR must pass pointer-to-handle (&it), not rowIterator_.get()'
)
assert.equal(
  /GHOSTTY_RENDER_STATE_ROW_DATA_CELLS,\s*cellsHandle\s*\)/.test(rendererSource),
  false,
  'GHOSTTY_RENDER_STATE_ROW_DATA_CELLS must pass pointer-to-handle (&cells), not cellsHandle'
)
const onVsyncBody = napiCpp.split('void onVsyncTick()')[1]?.split('updateGridFromSurface')[0] ?? ''
assert.ok(
  onVsyncBody.length > 0,
  'Could not locate onVsyncTick() body in podpilot_ghostty_napi.cpp'
)
assert.equal(
  /\b(?:OH_InputMethod|InputMethod_)\w*/.test(onVsyncBody),
  false,
  'onVsyncTick must not call IME APIs'
)

// 6. Verify entry wiring for Route C drop-in replacement.
const buildProfile = readFileSync(path.resolve('harmony/build-profile.json5'), 'utf8')
const entryOhPkg = readFileSync(path.resolve('harmony/entry/oh-package.json5'), 'utf8')
const surfaceView = readFileSync(
  path.resolve('harmony/entry/src/main/ets/features/terminal/GhosttyTerminalSurfaceView.ets'),
  'utf8'
)
assert.match(buildProfile, /podpilot_ghostty_vt/)
assert.match(entryOhPkg, /'podpilot-ghostty-vt':\s*'file:\.\.\/podpilot-ghostty-vt'/)
assert.match(surfaceView, /from\s+'podpilot-ghostty-vt'/)
assert.match(surfaceView, /libraryname:\s*'podpilot_ghostty_vt'/)
assert.match(surfaceView, /getNativeModes\s*\(/)
assert.match(surfaceView, /setImeEnabled\s*\(/)

// 7. Verify CI and Release workflows build Route C libghostty-vt and check packaged .so.
const ciWorkflow = readFileSync(path.resolve('.github/workflows/harmony-ci.yml'), 'utf8')
assert.doesNotMatch(ciWorkflow, /prepare-ghostty-vt\.mjs/)
assert.match(ciWorkflow, /node harmony\/scripts\/build-libghostty-vt\.mjs\b/)
assert.match(ciWorkflow, /node harmony\/scripts\/build-libghostty-vt\.mjs --check/)
assert.doesNotMatch(ciWorkflow, /mlugg\/setup-zig/)
assert.match(
  ciWorkflow,
  /https:\/\/ziglang\.org\/download\/0\.17\.0\/zig-x86_64-linux-0\.17\.0\.tar\.xz/
)
assert.match(ciWorkflow, /1cbe9df9f27e6b78d14ccbca43b6703a404ef79ef1c463de901d7f088d4e2026/)
assert.match(ciWorkflow, /sha256sum -c -/)
assert.match(ciWorkflow, /actions\/cache@[0-9a-f]{40}\s+#\s*v/)
assert.match(ciWorkflow, /harmony\/podpilot-ghostty-vt\/prebuilt\/arm64-v8a/)
assert.match(ciWorkflow, /libs\/arm64-v8a\/libpodpilot_ghostty_vt\.so/)

const releaseWorkflow = readFileSync(path.resolve('.github/workflows/harmony-release.yml'), 'utf8')
assert.doesNotMatch(releaseWorkflow, /prepare-ghostty-vt\.mjs/)
assert.match(releaseWorkflow, /node harmony\/scripts\/build-libghostty-vt\.mjs\b/)
assert.match(releaseWorkflow, /node harmony\/scripts\/build-libghostty-vt\.mjs --check/)
assert.doesNotMatch(releaseWorkflow, /mlugg\/setup-zig/)
assert.match(
  releaseWorkflow,
  /https:\/\/ziglang\.org\/download\/0\.17\.0\/zig-x86_64-linux-0\.17\.0\.tar\.xz/
)
assert.match(releaseWorkflow, /1cbe9df9f27e6b78d14ccbca43b6703a404ef79ef1c463de901d7f088d4e2026/)
assert.match(releaseWorkflow, /sha256sum -c -/)
assert.doesNotMatch(releaseWorkflow, /actions\/cache@/)
assert.match(releaseWorkflow, /libs\/arm64-v8a\/libpodpilot_ghostty_vt\.so/)

console.log(
  `Route C native libghostty-vt invariants passed (${routeBMethods.size}/${routeBMethods.size} drop-in methods, ${allFiles.length} source files, C2/C3 + hardening + wiring + CI/release verified)`
)
