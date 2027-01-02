export type AssistantSenderIconKind =
  | 'bot_avatar'
  | 'bot_fallback'
  | 'agent_brand'
  | 'subagent'
  | 'agent_working'

export type AgentMailIconKind =
  | 'bot_avatar'
  | 'handoff'
  | 'agent_brand'
  | 'bot_fallback'
  | 'agent_working'

export function resolveAssistantSenderIconKind(
  hasActiveBot: boolean,
  isPeerBot: boolean,
  hasAgentBrand: boolean,
  hasSubagentOwner: boolean
): AssistantSenderIconKind {
  if (hasActiveBot) {
    return 'bot_avatar'
  }
  if (isPeerBot) {
    return 'bot_fallback'
  }
  if (hasAgentBrand) {
    return 'agent_brand'
  }
  if (hasSubagentOwner) {
    return 'subagent'
  }
  return 'agent_working'
}

export function resolveAgentMailIconKind(
  hasPeerBotAvatar: boolean,
  isHandoff: boolean,
  isBotSender: boolean,
  hasAgentBrand: boolean
): AgentMailIconKind {
  if (hasPeerBotAvatar) {
    return 'bot_avatar'
  }
  if (isHandoff) {
    return 'handoff'
  }
  if (hasAgentBrand) {
    return 'agent_brand'
  }
  if (isBotSender) {
    return 'bot_fallback'
  }
  return 'agent_working'
}
