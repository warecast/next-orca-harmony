function clipText(text: string, maxChars: number): string {
  if (maxChars <= 0) {
    return '';
  }
  if (text.length <= maxChars) {
    return text;
  }
  return `${text.slice(0, Math.max(1, maxChars - 1)).trimEnd()}…`;
}

function summarizeCodeBlock(codeBody: string): string {
  const lines = codeBody.split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    const trimmed = lines[i].trim();
    if (trimmed.length > 0) {
      return `[${clipText(trimmed, 36)}]`;
    }
  }
  return '[Code]';
}

export function stripMarkdownForNotification(raw: string): string {
  if (!raw) {
    return '';
  }
  let text = raw.replace(/\r\n?/g, '\n');

  // Summarize fenced code blocks before inline transforms
  text = text.replace(/```[^\n`]*\n?([\s\S]*?)```/g, (_match: string, body: string): string => {
    return ` ${summarizeCodeBlock(body)} `;
  });

  // Images and links
  text = text.replace(/!\[([^\]]*)\]\([^)]*\)/g, (_m: string, alt: string): string => alt.trim());
  text = text.replace(/\[([^\]]+)\]\([^)]*\)/g, '$1');

  // Inline code backticks
  text = text.replace(/`([^`\n]+)`/g, '$1');

  // Simple inline HTML tags (e.g. <br>, <b>, <code>)
  text = text.replace(/<\/?[a-zA-Z][^>\n]{0,40}>/g, ' ');

  // Bold, italic, strikethrough (strip punctuation-ending italics like *Done.* while preserving 5 * 3, cache/*, and snake_case)
  text = text.replace(/\*\*([^*\n]+)\*\*/g, '$1');
  text = text.replace(/__([^_\n]+)__/g, '$1');
  text = text.replace(/~~([^~\n]+)~~/g, '$1');
  text = text.replace(/(^|[^\w*\\])\*(?=[\p{L}\p{N}])([^*\n]*?[^\s*/\\\p{Ps}])\*(?![\w*])/gu, '$1$2');
  text = text.replace(/(^|[^\p{L}\p{N}_\\])_(?=[\p{L}\p{N}])([^_\n]*?[^\s_/\\\p{Ps}])_(?![\p{L}\p{N}_])/gu, '$1$2');

  const lines = text.split('\n');
  const cleaned: string[] = [];
  for (let i = 0; i < lines.length; i++) {
    let line = lines[i].trim();
    if (line.length === 0) {
      continue;
    }
    // Drop horizontal rules and markdown table separator rows
    if (/^([-*_]){3,}$/.test(line) || /^\|?(\s*:?-+:?\s*\|)+\s*:?-+:?\s*\|?$/.test(line)) {
      continue;
    }
    // Strip heading hashes and blockquote markers
    line = line.replace(/^#{1,6}\s+/, '');
    line = line.replace(/^(>\s*)+/, '');
    // Normalize unordered lists to bullet dot
    line = line.replace(/^[-*+]\s+/, '• ');
    // Normalize markdown table pipes to middle dots
    if (line.startsWith('|') && line.endsWith('|')) {
      line = line
        .slice(1, -1)
        .split('|')
        .map((cell: string) => cell.trim())
        .filter((cell: string) => cell.length > 0)
        .join(' · ');
    }
    line = line.replace(/[ \t]{2,}/g, ' ').trim();
    if (line.length > 0) {
      cleaned.push(line);
    }
  }
  return cleaned.join('\n').trim();
}

export function formatNotificationTitle(
  raw: string,
  fallback: string = 'PodPilot',
  maxChars: number = 40
): string {
  const plain = stripMarkdownForNotification(raw).replace(/\s+/g, ' ').trim();
  const value = plain.length > 0 ? plain : fallback;
  return clipText(value, maxChars);
}

export function formatNotificationPreview(raw: string, maxChars: number = 48): string {
  const plain = stripMarkdownForNotification(raw).replace(/\s+/g, ' ').trim();
  if (!plain) {
    return ' ';
  }
  return clipText(plain, maxChars);
}

export function formatNotificationExpandedBody(
  raw: string,
  maxLines: number = 4,
  maxChars: number = 160
): string {
  const plain = stripMarkdownForNotification(raw);
  if (!plain) {
    return ' ';
  }
  const lines = plain.split('\n').filter((line: string) => line.trim().length > 0);
  const slicedLines = lines.slice(0, Math.max(1, maxLines));
  let joined = slicedLines.join('\n');
  if (lines.length > maxLines && joined.length < maxChars) {
    return clipText(`${joined}…`, maxChars);
  }
  return clipText(joined, maxChars);
}
