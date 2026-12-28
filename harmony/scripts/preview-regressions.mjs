import { strict as assert } from 'node:assert'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import {
  classifyFilePreviewKind,
  computePreviewCacheKey,
  extractPreviewExtension,
  formatByteSize,
  formatMediaDurationMs,
  inferPreviewMimeType,
  inferPreviewUtd,
  isAllowedInteractiveHtmlRequestUrl,
  isBinaryPreviewKind,
  MAX_AUDIO_PREVIEW_BYTES,
  MAX_IMAGE_PREVIEW_BYTES,
  MAX_OFFICE_PREVIEW_BYTES,
  MAX_PDF_PREVIEW_BYTES,
  MAX_VIDEO_PREVIEW_BYTES,
  maxPreviewBytesForKind,
  needsDownloadConfirmation,
  officeFormatLabel,
  PREVIEW_CACHE_MAX_BYTES,
  PREVIEW_CACHE_MAX_FILES,
  PREVIEW_CHUNK_BYTES,
  PREVIEW_CONFIRM_THRESHOLD_BYTES,
  selectLruEvictions
} from '../entry/src/main/ets/features/preview/preview-types.ts'

// 1. Extension extraction
assert.equal(extractPreviewExtension('docs/report.PDF'), '.pdf')
assert.equal(extractPreviewExtension('a\\b\\slides.PPTX'), '.pptx')
assert.equal(extractPreviewExtension('.gitignore'), '')
assert.equal(extractPreviewExtension('Makefile'), '')
assert.equal(extractPreviewExtension('archive.tar.gz'), '.gz')

// 2. Kind classification across all Phase 1 formats
for (const p of ['a.png', 'b.JPG', 'c.jpeg', 'd.webp', 'e.gif', 'f.bmp', 'g.ico']) {
  assert.equal(classifyFilePreviewKind(p), 'image', `expected image for ${p}`)
  assert.equal(isBinaryPreviewKind('image'), true)
}
assert.equal(classifyFilePreviewKind('logo.svg'), 'svg')
assert.equal(isBinaryPreviewKind('svg'), false)

for (const p of ['index.html', 'report.HTM']) {
  assert.equal(classifyFilePreviewKind(p), 'html', `expected html for ${p}`)
  assert.equal(isBinaryPreviewKind('html'), false)
}

assert.equal(classifyFilePreviewKind('spec/manual.pdf'), 'pdf')
assert.equal(isBinaryPreviewKind('pdf'), true)

// All 8 Office suffixes
for (const ext of ['.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx', '.csv', '.ofd']) {
  const sample = `dir/sample${ext}`
  assert.equal(classifyFilePreviewKind(sample), 'office', `expected office for ${sample}`)
  assert.equal(classifyFilePreviewKind(sample.toUpperCase()), 'office', `expected office for uppercase ${sample}`)
}
assert.equal(isBinaryPreviewKind('office'), true)

// All 8 Audio suffixes
for (const ext of ['.mp3', '.wav', '.m4a', '.aac', '.ogg', '.oga', '.flac', '.opus']) {
  const sample = `audio/clip${ext}`
  assert.equal(classifyFilePreviewKind(sample), 'audio', `expected audio for ${sample}`)
}
assert.equal(isBinaryPreviewKind('audio'), true)

// All 6 Video suffixes
for (const ext of ['.mp4', '.m4v', '.mov', '.webm', '.mkv', '.ts']) {
  const sample = `video/demo${ext}`
  assert.equal(classifyFilePreviewKind(sample), 'video', `expected video for ${sample}`)
}
assert.equal(isBinaryPreviewKind('video'), true)

// Markdown & plain text/code
for (const p of ['README.md', 'doc.mdx', 'notes.MARKDOWN']) {
  assert.equal(classifyFilePreviewKind(p), 'markdown', `expected markdown for ${p}`)
}
for (const p of ['main.ets', 'index.js', 'config.json', 'notes.txt', 'Makefile']) {
  assert.equal(classifyFilePreviewKind(p), 'text', `expected text for ${p}`)
}

// 3. MIME & UTD mapping + Office labels
assert.equal(inferPreviewMimeType('a.docx'), 'application/vnd.openxmlformats-officedocument.wordprocessingml.document')
assert.equal(inferPreviewMimeType('a.xlsx'), 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
assert.equal(inferPreviewMimeType('a.pptx'), 'application/vnd.openxmlformats-officedocument.presentationml.presentation')
assert.equal(inferPreviewMimeType('a.csv'), 'text/csv')
assert.equal(inferPreviewMimeType('a.ofd'), 'application/ofd')
assert.equal(inferPreviewMimeType('a.mp3'), 'audio/mpeg')
assert.equal(inferPreviewMimeType('a.flac'), 'audio/flac')
assert.equal(inferPreviewMimeType('a.mp4'), 'video/mp4')
assert.equal(inferPreviewMimeType('a.mkv'), 'video/x-matroska')

assert.equal(inferPreviewUtd('a.pdf'), 'com.adobe.pdf')
assert.equal(inferPreviewUtd('a.docx'), 'org.openxmlformats.wordprocessingml.document')
assert.equal(inferPreviewUtd('a.ofd'), 'general.ofd')
assert.equal(inferPreviewUtd('a.mp3'), 'general.mp3')
assert.equal(inferPreviewUtd('a.mp4'), 'general.mpeg-4')

assert.equal(officeFormatLabel('a.docx'), 'Word')
assert.equal(officeFormatLabel('a.xlsx'), 'Excel')
assert.equal(officeFormatLabel('a.pptx'), 'PowerPoint')
assert.equal(officeFormatLabel('a.csv'), 'CSV')
assert.equal(officeFormatLabel('a.ofd'), 'OFD')

// 4. Size limits, chunk size, LRU limits & confirmation threshold
assert.equal(PREVIEW_CHUNK_BYTES, 384 * 1024)
assert.equal(PREVIEW_CACHE_MAX_BYTES, 256 * 1024 * 1024)
assert.equal(PREVIEW_CACHE_MAX_FILES, 48)
assert.equal(PREVIEW_CONFIRM_THRESHOLD_BYTES, 20 * 1024 * 1024)
assert.equal(maxPreviewBytesForKind('image'), MAX_IMAGE_PREVIEW_BYTES)
assert.equal(maxPreviewBytesForKind('pdf'), MAX_PDF_PREVIEW_BYTES)
assert.equal(maxPreviewBytesForKind('office'), MAX_OFFICE_PREVIEW_BYTES)
assert.equal(maxPreviewBytesForKind('audio'), MAX_AUDIO_PREVIEW_BYTES)
assert.equal(maxPreviewBytesForKind('video'), MAX_VIDEO_PREVIEW_BYTES)

assert.equal(needsDownloadConfirmation('video', 20 * 1024 * 1024), false)
assert.equal(needsDownloadConfirmation('video', 20 * 1024 * 1024 + 1), true)
assert.equal(needsDownloadConfirmation('pdf', 50 * 1024 * 1024), true)
assert.equal(needsDownloadConfirmation('office', 5 * 1024 * 1024), false)
assert.equal(needsDownloadConfirmation('markdown', 50 * 1024 * 1024), false)

// 5. Cache key & LRU eviction
const k1 = computePreviewCacheKey('id:wt1', 'docs/a.pdf', 1024, 1700000000)
const k2 = computePreviewCacheKey('id:wt1', 'docs/a.pdf', 1024, 1700000000)
const k3 = computePreviewCacheKey('id:wt1', 'docs/a.pdf', 1024, 1700000001)
const k4 = computePreviewCacheKey('id:wt2', 'docs/a.pdf', 1024, 1700000000)
assert.equal(k1, k2)
assert.notEqual(k1, k3)
assert.notEqual(k1, k4)

assert.deepEqual(
  selectLruEvictions(
    [
      { path: '/c/a', size: 100, mtime: 10 },
      { path: '/c/b', size: 100, mtime: 20 }
    ],
    4,
    500
  ),
  []
)
assert.deepEqual(
  selectLruEvictions(
    [
      { path: '/c/new', size: 200, mtime: 300 },
      { path: '/c/old', size: 150, mtime: 100 },
      { path: '/c/mid', size: 150, mtime: 200 }
    ],
    2,
    1000
  ),
  ['/c/old']
)
assert.deepEqual(
  selectLruEvictions(
    [
      { path: '/c/new', size: 200, mtime: 300 },
      { path: '/c/old', size: 150, mtime: 100 },
      { path: '/c/mid', size: 150, mtime: 200 }
    ],
    10,
    250
  ),
  ['/c/old', '/c/mid']
)

// 6. Formatting & HTML offline interactive URL guard
assert.equal(formatByteSize(512), '512 B')
assert.equal(formatByteSize(2048), '2 KB')
assert.equal(formatByteSize(5 * 1024 * 1024), '5.0 MB')
assert.equal(formatMediaDurationMs(0), '00:00')
assert.equal(formatMediaDurationMs(65_000), '01:05')
assert.equal(formatMediaDurationMs(3_723_000), '1:02:03')

assert.equal(isAllowedInteractiveHtmlRequestUrl('about:blank'), true)
assert.equal(isAllowedInteractiveHtmlRequestUrl('data:text/html,<h1>ok</h1>'), true)
assert.equal(isAllowedInteractiveHtmlRequestUrl('blob:null/1234'), true)
assert.equal(isAllowedInteractiveHtmlRequestUrl('https://evil.example.com/steal'), false)
assert.equal(isAllowedInteractiveHtmlRequestUrl('http://127.0.0.1:8080/'), false)
assert.equal(isAllowedInteractiveHtmlRequestUrl('file:///etc/passwd'), false)
assert.equal(isAllowedInteractiveHtmlRequestUrl('javascript:alert(1)'), false)

// 7. Structural wiring guards (low-intrusion mount points)
const root = resolve(import.meta.dirname, '..')
const filePreviewSheetSrc = readFileSync(
  resolve(root, 'entry/src/main/ets/features/files/FilePreviewSheet.ets'),
  'utf8'
)
assert.equal(filePreviewSheetSrc.includes('UniversalFilePreviewSheet'), true)

const sessionScreenSrc = readFileSync(
  resolve(root, 'entry/src/main/ets/features/session/SessionScreen.ets'),
  'utf8'
)
assert.equal(sessionScreenSrc.includes('UniversalFilePreviewSheet'), true)
assert.equal(sessionScreenSrc.includes('filePreviewAsSource'), false)

const pdfViewerSrc = readFileSync(
  resolve(root, 'entry/src/main/ets/features/preview/PdfNativeViewer.ets'),
  'utf8'
)
assert.equal(pdfViewerSrc.includes('@kit.PDFKit'), true)
assert.equal(pdfViewerSrc.includes('PdfView('), true)
assert.equal(pdfViewerSrc.includes('releaseDocument()'), true)

const mediaPlayerSrc = readFileSync(
  resolve(root, 'entry/src/main/ets/features/preview/MediaPlayerView.ets'),
  'utf8'
)
assert.equal(mediaPlayerSrc.includes('@kit.MediaKit'), true)
assert.equal(mediaPlayerSrc.includes('player.release()'), true)

console.log('preview-regressions: all checks passed')
