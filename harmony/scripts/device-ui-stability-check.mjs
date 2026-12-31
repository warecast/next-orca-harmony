// Read-only live-device UI stability probe (samples uitest dumpLayout without persisting content).
import { execFileSync } from 'node:child_process'
import { existsSync, readFileSync, unlinkSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const DEFAULT_HDC =
  '/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc'
const hdcBin = process.env.HDC || (existsSync(DEFAULT_HDC) ? DEFAULT_HDC : 'hdc')
const args = process.argv.slice(2)

function readFlag(name, fallback) {
  const idx = args.indexOf(name)
  return idx !== -1 && idx + 1 < args.length ? args[idx + 1] : fallback
}

const target = readFlag('--target', '')
const samples = Math.max(2, Number(readFlag('--samples', '3')))
const intervalMs = Math.max(200, Number(readFlag('--interval', '500')))
const titles = new Set([
  '动态',
  'Feed',
  'Agent',
  'Bot',
  '工作区',
  'Workspaces',
  '我的',
  'Me',
  '用量',
  'Usage'
])

function hdc(cmdArgs) {
  const full = target ? ['-t', target, ...cmdArgs] : cmdArgs
  return execFileSync(hdcBin, full, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] })
}

function sleep(ms) {
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms)
}

function captureLayout(index) {
  const remotePath = `/data/local/tmp/podpilot_stability_${process.pid}_${index}.json`
  const localPath = join(tmpdir(), `podpilot_stability_${process.pid}_${index}.json`)
  try {
    hdc(['shell', `uitest dumpLayout -p ${remotePath}`])
    hdc(['file', 'recv', remotePath, localPath])
    return JSON.parse(readFileSync(localPath, 'utf8'))
  } finally {
    try {
      hdc(['shell', `rm -f ${remotePath}`])
    } catch {
      // Ignore remote cleanup error
    }
    try {
      if (existsSync(localPath)) {
        unlinkSync(localPath)
      }
    } catch {
      // Ignore local cleanup error
    }
  }
}

function parseBounds(raw) {
  const m = String(raw || '').match(/\[(\d+),(\d+)\]\[(\d+),(\d+)\]/)
  if (!m) {
    return null
  }
  return { x1: +m[1], y1: +m[2], x2: +m[3], y2: +m[4] }
}

function collectMetrics(root) {
  const headerTitles = new Map()
  const coloredRows = new Map()
  const progressRings = []
  const walk = (node) => {
    const a = node.attributes || {}
    const b = parseBounds(a.bounds)
    if (b) {
      if (a.type === 'Text' && titles.has(a.text) && b.y1 >= 90 && b.y2 <= 260) {
        headerTitles.set(`${a.text}@${b.x1 < 1000 ? 'left' : 'right'}`, a.bounds)
      }
      if (
        (a.type === 'Column' || a.type === 'Row') &&
        a.backgroundColor &&
        a.backgroundColor.toLowerCase() === '#266e8bff'
      ) {
        coloredRows.set(a.bounds, a.backgroundColor)
      }
      if (a.type === 'Progress') {
        progressRings.push(a.bounds)
      }
    }
    for (const child of node.children || []) {
      walk(child)
    }
  }
  walk(root)
  progressRings.sort()
  return { headerTitles, coloredRows, progressRings }
}

const snapshots = []
for (let i = 0; i < samples; i++) {
  snapshots.push(collectMetrics(captureLayout(i)))
  if (i < samples - 1) {
    sleep(intervalMs)
  }
}

const failures = []
const base = snapshots[0]

for (let i = 1; i < snapshots.length; i++) {
  const cur = snapshots[i]
  for (const [key, bounds] of base.headerTitles.entries()) {
    const next = cur.headerTitles.get(key)
    if (next !== bounds) {
      failures.push(`Header "${key}" shifted: ${bounds} -> ${next ?? '(missing)'} at sample ${i}`)
    }
  }
  for (const [bounds, bg] of base.coloredRows.entries()) {
    const nextBg = cur.coloredRows.get(bounds)
    if (nextBg !== bg) {
      failures.push(
        `Selected row at ${bounds} changed bg: ${bg} -> ${nextBg ?? '(missing)'} at sample ${i}`
      )
    }
  }
  if (base.progressRings.length > 0 && cur.progressRings.length !== base.progressRings.length) {
    failures.push(
      `Progress ring count changed: ${base.progressRings.length} -> ${cur.progressRings.length} at sample ${i}`
    )
  } else {
    for (let r = 0; r < base.progressRings.length; r++) {
      if (base.progressRings[r] !== cur.progressRings[r]) {
        failures.push(
          `Progress ring[${r}] moved: ${base.progressRings[r]} -> ${cur.progressRings[r]} at sample ${i}`
        )
      }
    }
  }
}

const summary = {
  samples,
  headers: base.headerTitles.size,
  selectedRows: base.coloredRows.size,
  progressRings: base.progressRings.length,
  failures
}
console.log(JSON.stringify(summary, null, 2))
if (failures.length > 0) {
  process.exit(1)
}
