export type FilePreviewKind =
  | 'image'
  | 'svg'
  | 'html'
  | 'pdf'
  | 'office'
  | 'audio'
  | 'video'
  | 'markdown'
  | 'text'

export type PreviewSourceKind = 'worktree' | 'terminal-artifact' | 'attachment' | 'local-uri'

export function extractPreviewExtension(filePath: string): string {
  const trimmed = filePath.trim()
  const slash = Math.max(trimmed.lastIndexOf('/'), trimmed.lastIndexOf('\\'))
  const base = slash !== -1 ? trimmed.slice(slash + 1) : trimmed
  const dot = base.lastIndexOf('.')
  if (dot <= 0 || dot === base.length - 1) {
    return ''
  }
  const ext = base
    .slice(dot)
    .toLowerCase()
    .replace(/[^.a-z0-9]/g, '')
  return ext.length <= 12 ? ext : ''
}

export function classifyFilePreviewKind(filePath: string): FilePreviewKind {
  const ext = extractPreviewExtension(filePath)
  switch (ext) {
    case '.png':
    case '.jpg':
    case '.jpeg':
    case '.webp':
    case '.gif':
    case '.bmp':
    case '.ico':
      return 'image'
    case '.svg':
      return 'svg'
    case '.html':
    case '.htm':
      return 'html'
    case '.pdf':
      return 'pdf'
    case '.doc':
    case '.docx':
    case '.xls':
    case '.xlsx':
    case '.ppt':
    case '.pptx':
    case '.csv':
    case '.ofd':
      return 'office'
    case '.mp3':
    case '.wav':
    case '.m4a':
    case '.aac':
    case '.ogg':
    case '.oga':
    case '.flac':
    case '.opus':
      return 'audio'
    case '.mp4':
    case '.m4v':
    case '.mov':
    case '.webm':
    case '.mkv':
    case '.ts':
      return 'video'
    case '.md':
    case '.mdx':
    case '.markdown':
      return 'markdown'
    default:
      return 'text'
  }
}

export function inferPreviewMimeType(filePath: string): string {
  const ext = extractPreviewExtension(filePath)
  switch (ext) {
    case '.png':
      return 'image/png'
    case '.jpg':
    case '.jpeg':
      return 'image/jpeg'
    case '.webp':
      return 'image/webp'
    case '.gif':
      return 'image/gif'
    case '.bmp':
      return 'image/bmp'
    case '.ico':
      return 'image/x-icon'
    case '.svg':
      return 'image/svg+xml'
    case '.html':
    case '.htm':
      return 'text/html'
    case '.pdf':
      return 'application/pdf'
    case '.doc':
      return 'application/msword'
    case '.docx':
      return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
    case '.xls':
      return 'application/vnd.ms-excel'
    case '.xlsx':
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
    case '.ppt':
      return 'application/vnd.ms-powerpoint'
    case '.pptx':
      return 'application/vnd.openxmlformats-officedocument.presentationml.presentation'
    case '.csv':
      return 'text/csv'
    case '.ofd':
      return 'application/ofd'
    case '.mp3':
      return 'audio/mpeg'
    case '.wav':
      return 'audio/wav'
    case '.m4a':
      return 'audio/mp4'
    case '.aac':
      return 'audio/aac'
    case '.ogg':
    case '.oga':
    case '.opus':
      return 'audio/ogg'
    case '.flac':
      return 'audio/flac'
    case '.mp4':
    case '.m4v':
      return 'video/mp4'
    case '.mov':
      return 'video/quicktime'
    case '.webm':
      return 'video/webm'
    case '.mkv':
      return 'video/x-matroska'
    case '.ts':
      return 'video/mp2ts'
    case '.md':
    case '.markdown':
    case '.mdx':
      return 'text/markdown'
    case '.json':
      return 'application/json'
    default:
      return 'text/plain'
  }
}

export function inferPreviewUtd(filePath: string): string {
  const ext = extractPreviewExtension(filePath)
  switch (ext) {
    case '.pdf':
      return 'com.adobe.pdf'
    case '.doc':
      return 'com.microsoft.word.doc'
    case '.docx':
      return 'org.openxmlformats.wordprocessingml.document'
    case '.xls':
      return 'com.microsoft.excel.xls'
    case '.xlsx':
      return 'org.openxmlformats.spreadsheetml.sheet'
    case '.ppt':
      return 'com.microsoft.powerpoint.ppt'
    case '.pptx':
      return 'org.openxmlformats.presentationml.presentation'
    case '.csv':
      return 'general.comma-separated-values-text'
    case '.ofd':
      return 'general.ofd'
    case '.mp3':
      return 'general.mp3'
    case '.wav':
      return 'com.microsoft.waveform-audio'
    case '.m4a':
      return 'general.mpeg-4-audio'
    case '.aac':
      return 'general.aac'
    case '.ogg':
    case '.oga':
    case '.opus':
      return 'general.ogg'
    case '.flac':
      return 'general.flac'
    case '.mp4':
    case '.m4v':
      return 'general.mpeg-4'
    case '.mov':
      return 'com.apple.quicktime-movie'
    case '.webm':
      return 'general.webm'
    case '.mkv':
      return 'general.mkv'
    case '.ts':
      return 'general.mpeg-2-transport-stream'
    case '.html':
    case '.htm':
      return 'general.html'
    case '.svg':
      return 'general.svg'
    case '.png':
      return 'general.png'
    case '.jpg':
    case '.jpeg':
      return 'general.jpeg'
    case '.webp':
      return 'general.webp'
    case '.gif':
      return 'general.gif'
    default:
      return 'general.plain-text'
  }
}

export function officeFormatLabel(filePath: string): string {
  const ext = extractPreviewExtension(filePath)
  switch (ext) {
    case '.doc':
    case '.docx':
      return 'Word'
    case '.xls':
    case '.xlsx':
      return 'Excel'
    case '.ppt':
    case '.pptx':
      return 'PowerPoint'
    case '.csv':
      return 'CSV'
    case '.ofd':
      return 'OFD'
    default:
      return 'Office'
  }
}
