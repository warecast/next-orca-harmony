const AGENT_ICON_SPELLING_ALIASES: Record<string, string> = {
  'agy': 'antigravity',
  'opencode-2': 'opencode2'
};

export const AGENT_LEGACY_ICONS: Record<string, Resource> = {
  'codex': $r('app.media.agent_codex'),
  'claude': $r('app.media.agent_claude'),
  'claude-agent-teams': $r('app.media.agent_claude'),
  'openclaude': $r('app.media.agent_openclaude'),
  'grok': $r('app.media.agent_grok'),
  'copilot': $r('app.media.agent_copilot'),
  'opencode': $r('app.media.agent_opencode'),
  'opencode2': $r('app.media.agent_opencode'),
  'mimo-code': $r('app.media.agent_mimo_code'),
  'ante': $r('app.media.agent_ante'),
  'trae': $r('app.media.agent_trae'),
  'prime-agent': $r('app.media.agent_prime_agent'),
  'codebuddy': $r('app.media.agent_codebuddy'),
  'qoder': $r('app.media.agent_qoder'),
  'qoder-cn': $r('app.media.agent_qoder_cn'),
  'gemini': $r('app.media.agent_gemini'),
  'antigravity': $r('app.media.agent_antigravity'),
  'goose': $r('app.media.agent_goose'),
  'amp': $r('app.media.agent_amp'),
  'kilo': $r('app.media.agent_kilo'),
  'kiro': $r('app.media.agent_kiro'),
  'crush': $r('app.media.agent_crush'),
  'aug': $r('app.media.agent_aug'),
  'autohand': $r('app.media.agent_autohand'),
  'cline': $r('app.media.agent_cline'),
  'codebuff': $r('app.media.agent_codebuff'),
  'freebuff': $r('app.media.agent_freebuff'),
  'command-code': $r('app.media.agent_command_code'),
  'continue': $r('app.media.agent_continue'),
  'cursor': $r('app.media.agent_cursor'),
  'droid': $r('app.media.agent_droid'),
  'kimi': $r('app.media.agent_kimi'),
  'mistral-vibe': $r('app.media.agent_mistral_vibe'),
  'qwen-code': $r('app.media.agent_qwen_code'),
  'rovo': $r('app.media.agent_rovo'),
  'hermes': $r('app.media.agent_hermes'),
  'devin': $r('app.media.agent_devin'),
  'muse': $r('app.media.agent_muse'),
  'dsh': $r('app.media.agent_dsh'),
  'reasonix': $r('app.media.agent_reasonix'),
  'zcode': $r('app.media.agent_zcode'),
  'openclaw': $r('app.media.agent_openclaw'),
  'jcode': $r('app.media.agent_jcode'),
  'dsb': $r('app.media.agent_dsh'),
  'deepseek': $r('app.media.agent_dsh'),
  'opencode-go': $r('app.media.agent_opencode'),
  'minimax': $r('app.media.agent_minimax'),
  'claude-code': $r('app.media.agent_claude'),
  'claudecode': $r('app.media.agent_claude'),
  'codex-cli': $r('app.media.agent_codex'),
  'openai': $r('app.media.agent_codex'),
  'gemini-cli': $r('app.media.agent_gemini'),
  'opencode-cli': $r('app.media.agent_opencode'),
  'github-copilot': $r('app.media.agent_copilot'),
  'cursor-agent': $r('app.media.agent_cursor')
};

export const AGENT_COMPACT_ICONS: Record<string, Resource> = {
  'codex': $r('app.media.agent_mark_codex'),
  'claude': $r('app.media.agent_mark_claude'),
  'claude-agent-teams': $r('app.media.agent_mark_claude'),
  'openclaude': $r('app.media.agent_openclaude'),
  'grok': $r('app.media.agent_mark_grok'),
  'copilot': $r('app.media.agent_mark_github_copilot'),
  'opencode': $r('app.media.agent_mark_opencode'),
  'opencode2': $r('app.media.agent_mark_opencode'),
  'mimo-code': $r('app.media.agent_mimo_code'),
  'ante': $r('app.media.agent_ante'),
  'trae': $r('app.media.agent_mark_trae'),
  'prime-agent': $r('app.media.agent_prime_agent'),
  'codebuddy': $r('app.media.agent_mark_codebuddy'),
  'qoder': $r('app.media.agent_mark_qoder'),
  'qoder-cn': $r('app.media.agent_mark_qoder'),
  'gemini': $r('app.media.agent_mark_gemini'),
  'antigravity': $r('app.media.agent_mark_antigravity'),
  'goose': $r('app.media.agent_mark_goose'),
  'amp': $r('app.media.agent_mark_amp'),
  'kilo': $r('app.media.agent_mark_kilo'),
  'kiro': $r('app.media.agent_mark_kiro'),
  'crush': $r('app.media.agent_crush'),
  'aug': $r('app.media.agent_aug'),
  'autohand': $r('app.media.agent_autohand'),
  'cline': $r('app.media.agent_mark_cline'),
  'codebuff': $r('app.media.agent_codebuff'),
  'freebuff': $r('app.media.agent_freebuff'),
  'command-code': $r('app.media.agent_mark_command_code'),
  'continue': $r('app.media.agent_continue'),
  'cursor': $r('app.media.agent_mark_cursor'),
  'droid': $r('app.media.agent_droid'),
  'kimi': $r('app.media.agent_mark_kimi'),
  'mistral-vibe': $r('app.media.agent_mistral_vibe'),
  'qwen-code': $r('app.media.agent_qwen_code'),
  'rovo': $r('app.media.agent_rovo'),
  'hermes': $r('app.media.agent_mark_hermes'),
  'devin': $r('app.media.agent_mark_devin'),
  'muse': $r('app.media.agent_mark_muse'),
  'dsh': $r('app.media.agent_dsh'),
  'reasonix': $r('app.media.agent_reasonix'),
  'zcode': $r('app.media.agent_mark_zcode'),
  'openclaw': $r('app.media.agent_mark_openclaw'),
  'jcode': $r('app.media.agent_jcode'),
  'dsb': $r('app.media.agent_dsh'),
  'deepseek': $r('app.media.agent_mark_deepseek'),
  'opencode-go': $r('app.media.agent_mark_opencode'),
  'minimax': $r('app.media.agent_mark_minimax'),
  'claude-code': $r('app.media.agent_mark_claude_code'),
  'claudecode': $r('app.media.agent_mark_claude_code'),
  'codex-cli': $r('app.media.agent_mark_codex'),
  'openai': $r('app.media.agent_mark_openai'),
  'gemini-cli': $r('app.media.agent_mark_gemini_cli'),
  'opencode-cli': $r('app.media.agent_mark_opencode'),
  'github-copilot': $r('app.media.agent_mark_github_copilot'),
  'cursor-agent': $r('app.media.agent_mark_cursor'),
  'pi': $r('app.media.agent_mark_pi'),
  'windsurf': $r('app.media.agent_mark_windsurf')
};

export const AGENT_AVATAR_ICONS: Record<string, Resource> = {
  'codex': $r('app.media.agent_avatar_codex'),
  'claude': $r('app.media.agent_avatar_claude'),
  'claude-agent-teams': $r('app.media.agent_avatar_claude'),
  'openclaude': $r('app.media.agent_openclaude'),
  'grok': $r('app.media.agent_mark_grok'),
  'copilot': $r('app.media.agent_mark_github_copilot'),
  'opencode': $r('app.media.agent_mark_opencode'),
  'opencode2': $r('app.media.agent_mark_opencode'),
  'mimo-code': $r('app.media.agent_mimo_code'),
  'ante': $r('app.media.agent_ante'),
  'trae': $r('app.media.agent_mark_trae'),
  'prime-agent': $r('app.media.agent_prime_agent'),
  'codebuddy': $r('app.media.agent_avatar_codebuddy'),
  'qoder': $r('app.media.agent_mark_qoder'),
  'qoder-cn': $r('app.media.agent_mark_qoder'),
  'gemini': $r('app.media.agent_avatar_gemini'),
  'antigravity': $r('app.media.agent_avatar_antigravity'),
  'goose': $r('app.media.agent_mark_goose'),
  'amp': $r('app.media.agent_avatar_amp'),
  'kilo': $r('app.media.agent_mark_kilo'),
  'kiro': $r('app.media.agent_mark_kiro'),
  'crush': $r('app.media.agent_crush'),
  'aug': $r('app.media.agent_aug'),
  'autohand': $r('app.media.agent_autohand'),
  'cline': $r('app.media.agent_mark_cline'),
  'codebuff': $r('app.media.agent_codebuff'),
  'freebuff': $r('app.media.agent_freebuff'),
  'command-code': $r('app.media.agent_mark_command_code'),
  'continue': $r('app.media.agent_continue'),
  'cursor': $r('app.media.agent_mark_cursor'),
  'droid': $r('app.media.agent_droid'),
  'kimi': $r('app.media.agent_avatar_kimi'),
  'mistral-vibe': $r('app.media.agent_mistral_vibe'),
  'qwen-code': $r('app.media.agent_qwen_code'),
  'rovo': $r('app.media.agent_rovo'),
  'hermes': $r('app.media.agent_mark_hermes'),
  'devin': $r('app.media.agent_avatar_devin'),
  'muse': $r('app.media.agent_avatar_muse'),
  'dsh': $r('app.media.agent_dsh'),
  'reasonix': $r('app.media.agent_reasonix'),
  'zcode': $r('app.media.agent_mark_zcode'),
  'openclaw': $r('app.media.agent_avatar_openclaw'),
  'jcode': $r('app.media.agent_jcode'),
  'dsb': $r('app.media.agent_dsh'),
  'deepseek': $r('app.media.agent_avatar_deepseek'),
  'opencode-go': $r('app.media.agent_mark_opencode'),
  'minimax': $r('app.media.agent_avatar_minimax'),
  'claude-code': $r('app.media.agent_avatar_claude_code'),
  'claudecode': $r('app.media.agent_avatar_claude_code'),
  'codex-cli': $r('app.media.agent_avatar_codex'),
  'openai': $r('app.media.agent_mark_openai'),
  'gemini-cli': $r('app.media.agent_mark_gemini_cli'),
  'opencode-cli': $r('app.media.agent_mark_opencode'),
  'github-copilot': $r('app.media.agent_mark_github_copilot'),
  'cursor-agent': $r('app.media.agent_mark_cursor'),
  'pi': $r('app.media.agent_mark_pi'),
  'windsurf': $r('app.media.agent_mark_windsurf')
};

export const AGENT_ICONS: Record<string, Resource> = AGENT_COMPACT_ICONS;

function lookupAgentIconInMap(map: Record<string, Resource>, agentOrProvider: string): Resource | undefined {
  const normalized = agentOrProvider.trim().toLowerCase().replace(/[\s_]+/g, '-');
  if (!normalized) {
    return undefined;
  }
  const direct = map[normalized];
  if (direct) {
    return direct;
  }
  const aliased = AGENT_ICON_SPELLING_ALIASES[normalized];
  if (aliased && map[aliased]) {
    return map[aliased];
  }
  const strippedDigits = normalized.replace(/\d+$/, '');
  if (map[strippedDigits]) {
    return map[strippedDigits];
  }
  const strippedSuffix = strippedDigits.replace(/-(cli|code|agent)$/, '');
  return map[strippedSuffix];
}

export function resolveAgentCompactIcon(agentOrProvider: string): Resource | undefined {
  return lookupAgentIconInMap(AGENT_COMPACT_ICONS, agentOrProvider);
}

export function resolveAgentAvatarIcon(agentOrProvider: string): Resource | undefined {
  return lookupAgentIconInMap(AGENT_AVATAR_ICONS, agentOrProvider);
}

export function resolveAgentNotificationIcon(agentOrProvider: string): Resource | undefined {
  return lookupAgentIconInMap(AGENT_LEGACY_ICONS, agentOrProvider);
}

export function resolveAgentIcon(agentOrProvider: string): Resource | undefined {
  return resolveAgentCompactIcon(agentOrProvider);
}
