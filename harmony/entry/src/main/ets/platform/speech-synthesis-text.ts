export const SPEECH_SYNTHESIS_MAX_CHARS = 4000;

export function prepareSpeechSynthesisText(raw: string, maxChars: number = SPEECH_SYNTHESIS_MAX_CHARS): string {
  if (!raw || maxChars <= 0) {
    return '';
  }
  let text = raw.replace(/```[\s\S]*?```/g, ' ');
  text = text.replace(/~~~[\s\S]*?~~~/g, ' ');
  text = text.replace(/`([^`]*)`/g, '$1');
  text = text.replace(/!\[([^\]]*)\]\([^)]*\)/g, '$1');
  text = text.replace(/\[([^\]]+)\]\([^)]*\)/g, '$1');
  text = text.replace(/^#{1,6}\s+/gm, '');
  text = text.replace(/^>\s?/gm, '');
  text = text.replace(/[*_~]+/g, '');
  text = text.replace(/\s+/g, ' ').trim();
  if (text.length > maxChars) {
    return text.slice(0, maxChars).trimEnd();
  }
  return text;
}

export function detectSpeechSynthesisLanguage(text: string): 'zh-CN' | 'en-US' {
  return /[\u4e00-\u9fff]/.test(text) ? 'zh-CN' : 'en-US';
}
