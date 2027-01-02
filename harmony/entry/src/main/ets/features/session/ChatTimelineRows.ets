import { LengthMetrics } from '@kit.ArkUI';
import { formatReadableToolDetail } from '../../backends/orca/services/activity-ranking';
import { parseAcpPlanChecklist, PlanChecklistStep } from '../../application/chat-output-format';
import {
  ChatAgentSenderInfo,
  ChatBackgroundTaskItem,
  ChatBotItemNoteInfo,
  ChatBotItemRef,
  ChatMessageCategory,
  ChatRow,
  ChatSubagentEntry,
  ChatToolCategory,
  ChatToolItem
} from '../../backends/orca/services/chat-transcript';
import { formatClock } from '../../i18n/harmony-date-format';
import { I18nParams, t } from '../../i18n/harmony-i18n';
import { resolveAgentIcon } from '../../mobile/agent-icons';
import { AgentBrandIcon } from '../shared/AgentBrandIcon';
import {
  resolveAgentMailIconKind,
  resolveAssistantSenderIconKind
} from './chat-sender-identity';
import {
  ChatAgent,
  chatAgents,
  HarmonyVisualReadResult,
  HarmonyVisualReadyResult,
  HomeRow,
  NormalizedChatTask,
  NormalizedChatTaskList,
  stripPendingVisualDirectiveTail,
  stripVisualDirectiveLines
} from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { AppIcons } from '../../ui/AppIcons';
import { AppMotion } from '../../ui/AppMotion';
import { AppSkeletonCard } from '../../ui/AppPrimitives';
import { PodPilotIcon } from '../../ui/icons/PodPilotIcon';
import { AppActivityGlyph, defaultLiveStateLabel, normalizeAppLiveState } from '../../ui/AppStatusIndicator';
import {
  contentMaxWidth,
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography
} from '../../ui/AppTheme';
import { BotAvatarView } from '../bots/BotAvatarView';
import { ComposerQuote } from '../composer/quote-state';
import { MarkdownMessageView } from '../markdown/MarkdownMessageView';
import { markdownNeedsFullBubbleWidth } from '../markdown/markdown-parser';
import {
  ChatRowLiveState,
  isToolRunExpanded,
  setToolRunExpanded,
  ToolRunLiveState
} from './chat-turn-collapse';
import { HarnessSwitchDivider } from './HarnessSwitchSheet';
import { appAccent } from '../../ui/AppAccentTheme';

const TRANSCRIPT_CHEVRON_SIZE: number = 14;

function rowSpeaksAsAssistantReply(row: ChatRow): boolean {
  if (row.role !== 'assistant' || row.isQuietNothingToReport) {
    return false;
  }
  if (row.agentSender && (row.messageCategory === 'agent-mail' || row.messageCategory === 'handoff')) {
    return false;
  }
  return row.text.trim().length > 0;
}

/** Copy/actions wait for a turn to settle, then appear only under its last speaking assistant reply. */
export function computeReplyActionRowIds(rows: readonly ChatRow[], isLiveWorking: boolean): Set<string> {
  const allowed = new Set<string>();
  let lastUserIndex = -1;
  for (let i = rows.length - 1; i >= 0; i--) {
    if (rows[i].role === 'user') {
      lastUserIndex = i;
      break;
    }
  }
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    if (!rowSpeaksAsAssistantReply(row)) {
      continue;
    }
    if (isLiveWorking && i > lastUserIndex) {
      continue;
    }
    let hasLaterReplyInTurn = false;
    for (let next = i + 1; next < rows.length; next++) {
      if (rows[next].role === 'user') {
        break;
      }
      if (rowSpeaksAsAssistantReply(rows[next])) {
        hasLaterReplyInTurn = true;
        break;
      }
    }
    if (!hasLaterReplyInTurn && row.id) {
      allowed.add(row.id);
    }
  }
  return allowed;
}

function agentDisplayLabel(agentId: string): string {
  const found = chatAgents.find((a: ChatAgent) => a.id === agentId);
  return found ? found.label : agentId;
}

function formatHarnessSwitchTime(row: ChatRow): string {
  const ts = row.harnessSwitch?.at ?? row.harnessSwitch?.createdAt ?? row.timestampMs ?? 0;
  if (ts > 0) {
    return formatClock(ts);
  }
  return row.timestamp ?? '';
}

function formatDurationMs(ms: number): string {
  if (ms <= 0) {
    return '';
  }
  if (ms < 1000) {
    return `${ms}ms`;
  }
  return `${(ms / 1000).toFixed(1)}s`;
}

function formatTurnDuration(ms: number): string {
  if (!Number.isFinite(ms) || ms <= 0) {
    return '';
  }
  const totalSec = Math.max(1, Math.round(ms / 1000));
  const mins = Math.floor(totalSec / 60);
  const secs = totalSec % 60;
  if (mins > 0) {
    const p: I18nParams = {};
    p['mins'] = mins;
    if (secs > 0) {
      p['secs'] = secs;
      return t('session.screen.durationMinSec', p);
    }
    return t('session.screen.durationMin', p);
  }
  const p: I18nParams = {};
  p['secs'] = secs;
  return t('session.screen.durationSec', p);
}

function formatTurnSummaryLabel(durationMs: number, toolCount: number, intermediateStepCount: number): string {
  const durationText = formatTurnDuration(durationMs);
  if (toolCount > 0) {
    const p: I18nParams = {};
    p['count'] = toolCount;
    if (durationText) {
      p['duration'] = durationText;
      return t('session.screen.turnSummaryWorkedTools_one', p);
    }
    return t('session.screen.turnSummaryTools_one', p);
  }
  const stepCount = Math.max(1, intermediateStepCount);
  const p: I18nParams = {};
  p['count'] = stepCount;
  if (durationText) {
    p['duration'] = durationText;
    return t('session.screen.turnSummaryWorkedSteps_one', p);
  }
  return t('session.screen.turnSummarySteps_one', p);
}

@Builder
function chatUnreadBadgeDivider(breakpoint: BreakpointType) {
  Row({ space: AppSpacing.SM }) {
    Divider()
      .layoutWeight(1)
      .color(appAccent.accent)
      .opacity(0.45)
    Text(t('common.newBadge'))
      .fontSize($r('app.float.orca_badge_size'))
      .fontWeight(FontWeight.Bold)
      .fontColor($r('app.color.orca_button_primary_fg'))
      .backgroundColor(appAccent.accent)
      .borderRadius(AppRadius.PILL)
      .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: AppSpacing.XXS, bottom: AppSpacing.XXS })
      .maxFontScale(AppTypography.MAX_CHROME_SCALE)
    Divider()
      .layoutWeight(1)
      .color(appAccent.accent)
      .opacity(0.45)
  }
  .width('100%')
  .constraintSize({ maxWidth: contentMaxWidth(breakpoint) })
  .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.XS, bottom: AppSpacing.SM })
  .alignItems(VerticalAlign.Center)
}

function hasAssistantSenderHeader(
  activeBot: HomeRow | null,
  sessionAgent: string,
  agentFromName: string,
  messageCategory: ChatMessageCategory | undefined,
  subagentOwner: string
): boolean {
  return Boolean(
    activeBot ||
    agentFromName ||
    (sessionAgent && resolveAgentIcon(sessionAgent) !== undefined) ||
    messageCategory === 'handoff' ||
    subagentOwner
  );
}

@Builder
function chatAssistantSenderHeader(
  activeBot: HomeRow | null,
  sessionAgent: string,
  agentFromName: string,
  messageCategory: ChatMessageCategory | undefined,
  subagentOwner: string,
  isPeerBot: boolean = false
) {
  Row({ space: AppSpacing.SM }) {
    if (messageCategory === 'handoff') {
      SymbolGlyph($r('sys.symbol.arrow_up_right'))
        .fontSize(AppIconSize.MD)
        .fontColor([appAccent.accent])
    } else if (
      resolveAssistantSenderIconKind(
        activeBot !== null,
        isPeerBot,
        Boolean(sessionAgent && resolveAgentIcon(sessionAgent) !== undefined),
        subagentOwner.length > 0
      ) === 'bot_avatar'
    ) {
      BotAvatarView({
        avatarUri: activeBot?.avatarUri ?? '',
        mascot: activeBot?.mascot ?? '',
        avatarColor: activeBot?.avatarColor ?? '',
        avatarText: activeBot?.avatarText ?? '',
        avatarSize: 24
      })
    } else if (
      resolveAssistantSenderIconKind(
        activeBot !== null,
        isPeerBot,
        Boolean(sessionAgent && resolveAgentIcon(sessionAgent) !== undefined),
        subagentOwner.length > 0
      ) === 'bot_fallback'
    ) {
      PodPilotIcon({
        iconId: 'bot_ext',
        iconSize: AppIconSize.MD,
        iconColor: appAccent.accent
      })
    } else if (
      resolveAssistantSenderIconKind(
        activeBot !== null,
        isPeerBot,
        Boolean(sessionAgent && resolveAgentIcon(sessionAgent) !== undefined),
        subagentOwner.length > 0
      ) === 'agent_brand'
    ) {
      AgentBrandIcon({
        agentId: sessionAgent,
        iconSize: AppIconSize.LG,
        iconRadius: 5
      })
    } else if (
      resolveAssistantSenderIconKind(
        activeBot !== null,
        isPeerBot,
        Boolean(sessionAgent && resolveAgentIcon(sessionAgent) !== undefined),
        subagentOwner.length > 0
      ) === 'subagent'
    ) {
      SymbolGlyph($r('sys.symbol.person_2'))
        .fontSize(AppIconSize.MD)
        .fontColor([appAccent.accent])
    } else {
      PodPilotIcon({
        iconId: 'agent_working',
        iconSize: AppIconSize.MD,
        iconColor: appAccent.accent
      })
    }

    if (activeBot) {
      Text(agentFromName || activeBot.title || 'Bot')
        .fontSize($r('app.float.orca_chatauthor_size'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.orca_muted'))
    } else if (sessionAgent && resolveAgentIcon(sessionAgent) !== undefined) {
      Text(agentFromName || agentDisplayLabel(sessionAgent))
        .fontSize($r('app.float.orca_chatauthor_size'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.orca_muted'))
    } else if (agentFromName) {
      Text(agentFromName)
        .fontSize($r('app.float.orca_chatauthor_size'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.orca_muted'))
    }

    if (subagentOwner) {
      Text(t('session.screen.subagentBadge'))
        .fontSize($r('app.float.orca_badge_size'))
        .fontWeight(FontWeight.Medium)
        .fontColor(appAccent.accent)
        .backgroundColor($r('app.color.orca_panel'))
        .borderRadius(AppRadius.PILL)
        .padding({ left: 7, right: 7, top: 2, bottom: 2 })
    }

    if (messageCategory === 'handoff') {
      Text(t('session.screen.handoffBadge'))
        .fontSize($r('app.float.orca_badge_size'))
        .fontWeight(FontWeight.Medium)
        .fontColor(appAccent.accent)
        .backgroundColor($r('app.color.orca_panel'))
        .borderRadius(AppRadius.PILL)
        .padding({ left: 7, right: 7, top: 2, bottom: 2 })
    }
    Blank()
  }
  .width('100%')
  .alignItems(VerticalAlign.Center)
}

function toolCategorySymbol(category: ChatToolCategory): Resource {
  if (category === 'read') {
    return $r('sys.symbol.eye');
  }
  if (category === 'search') {
    return $r('sys.symbol.magnifyingglass');
  }
  if (category === 'listFiles') {
    return AppIcons.FILES;
  }
  if (category === 'terminal') {
    return $r('sys.symbol.chevron_right_circle');
  }
  if (category === 'fileChange') {
    return $r('sys.symbol.square_and_pencil');
  }
  if (category === 'webSearch' || category === 'browser') {
    return $r('sys.symbol.discover');
  }
  if (category === 'mcpToolCall') {
    return $r('sys.symbol.puzzle');
  }
  if (category === 'todoList') {
    return $r('sys.symbol.list_checkmask');
  }
  return $r('sys.symbol.wrench_and_screwdriver');
}

function toolCategoryColor(tool: ChatToolItem): ResourceColor {
  if (tool.isError || tool.state === 'failed') {
    return $r('app.color.orca_destructive');
  }
  if (tool.state === 'running') {
    return $r('app.color.orca_working');
  }
  if (tool.category === 'fileChange' || tool.category === 'todoList') {
    return $r('app.color.orca_green');
  }
  if (tool.category === 'mcpToolCall') {
    return $r('app.color.orca_working');
  }
  if (tool.category === 'terminal') {
    return $r('app.color.orca_foreground');
  }
  if (tool.category === 'other') {
    return $r('app.color.orca_muted');
  }
  return appAccent.accent;
}

function systemCategorySymbol(row: ChatRow): Resource {
  const cat: ChatMessageCategory = row.messageCategory ?? 'status';
  if (cat === 'approval') {
    if (row.categoryDetail === 'allowed') {
      return $r('sys.symbol.checkmark_shield');
    }
    if (row.categoryDetail === 'denied') {
      return $r('sys.symbol.xmark_circle_fill');
    }
    return $r('sys.symbol.exclamationmark_shield_fill');
  }
  if (cat === 'question') {
    return AppIcons.CHAT;
  }
  if (cat === 'error') {
    return $r('sys.symbol.exclamationmark_circle');
  }
  if (cat === 'warning') {
    return $r('sys.symbol.exclamationmark_triangle');
  }
  if (cat === 'item') {
    return $r('sys.symbol.list_bullet_square');
  }
  if (cat === 'handoff') {
    return $r('sys.symbol.arrow_up_right');
  }
  if (cat === 'heartbeat') {
    return $r('sys.symbol.heart');
  }
  if (cat === 'automation') {
    return AppIcons.HISTORY;
  }
  if (cat === 'browser') {
    return AppIcons.BROWSER;
  }
  if (cat === 'plan') {
    return AppIcons.MD_NOTE;
  }
  return $r('sys.symbol.info_circle');
}

function systemCategoryColor(row: ChatRow): ResourceColor {
  const cat: ChatMessageCategory = row.messageCategory ?? 'status';
  if (cat === 'error') {
    return $r('app.color.orca_destructive');
  }
  if (cat === 'warning') {
    return $r('app.color.orca_question');
  }
  if (cat === 'approval') {
    if (row.categoryDetail === 'allowed') {
      return $r('app.color.orca_green');
    }
    if (row.categoryDetail === 'denied') {
      return $r('app.color.orca_destructive');
    }
    return $r('app.color.orca_muted');
  }
  if (
    cat === 'question' ||
    cat === 'item' ||
    cat === 'handoff' ||
    cat === 'automation' ||
    cat === 'browser' ||
    cat === 'plan'
  ) {
    return appAccent.accent;
  }
  return $r('app.color.orca_muted');
}

@ComponentV2
export struct ChatEmptyStateView {
  @Param activeBot: HomeRow | null = null;
  @Param sessionTitle: string = '';
  @Param sessionAgent: string = '';
  @Param sessionOpening: boolean = false;
  @Param chatFence: number = -1;
  @Param breakpoint: BreakpointType = 'sm';

  build() {
    Column({ space: AppSpacing.MD }) {
      if (this.activeBot) {
        BotAvatarView({
          avatarUri: this.activeBot.avatarUri ?? '',
          mascot: this.activeBot.mascot ?? '',
          avatarColor: this.activeBot.avatarColor ?? '',
          avatarText: this.activeBot.avatarText ?? '',
          avatarSize: 52
        })
        Text(this.activeBot.title || this.sessionTitle || 'Bot')
          .fontSize($r('app.float.orca_detailtitle_size'))
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.orca_foreground'))
      } else if (this.sessionAgent && resolveAgentIcon(this.sessionAgent) !== undefined) {
        AgentBrandIcon({
          agentId: this.sessionAgent,
          iconSize: 42,
          iconRadius: AppRadius.CONTROL,
          role: 'avatar'
        })
        Text(this.sessionTitle || agentDisplayLabel(this.sessionAgent))
          .fontSize($r('app.float.orca_detailtitle_size'))
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.orca_foreground'))
      }
      if (this.sessionOpening || this.chatFence < 0) {
        Column({ space: 10 }) {
          AppSkeletonCard({ rowCount: 3, showAvatar: true })
        }
        .width('100%')
        .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
        .padding({ top: AppSpacing.MD })
      } else {
        Text(t('session.screen.sendMessageToStart'))
          .fontSize($r('app.float.orca_footnote_size'))
          .fontColor($r('app.color.orca_muted'))
      }
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding(AppSpacing.XL)
  }
}

@ReusableV2
@ComponentV2
export struct ChatTurnSummaryRowView {
  @Param expanded: boolean = false;
  @Param durationMs: number = 0;
  @Param toolCount: number = 0;
  @Param intermediateStepCount: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Param isFirstUnread: boolean = false;
  @Param activeBot: HomeRow | null = null;
  @Param sessionAgent: string = '';
  @Param showSenderHeader: boolean = false;
  @Param isContinuation: boolean = false;
  @Event onToggle: () => void = () => {};

  private summaryText(): string {
    return formatTurnSummaryLabel(this.durationMs, this.toolCount, this.intermediateStepCount);
  }

  build() {
    Column() {
      if (this.isFirstUnread) {
        chatUnreadBadgeDivider(this.breakpoint)
      }

      Column({ space: AppSpacing.SM }) {
        if (
          this.showSenderHeader &&
          hasAssistantSenderHeader(this.activeBot, this.sessionAgent, '', undefined, '')
        ) {
          chatAssistantSenderHeader(this.activeBot, this.sessionAgent, '', undefined, '')
        }

        Row() {
          Row({ space: AppSpacing.XSM }) {
            SymbolGlyph(this.durationMs > 0 ? AppIcons.CLOCK : $r('sys.symbol.wrench_and_screwdriver'))
              .fontSize(AppIconSize.SM)
              .fontColor([this.expanded ? appAccent.accent : $r('app.color.orca_muted')])
            Text(this.summaryText())
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.expanded ? $r('app.color.orca_foreground') : $r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              .constraintSize({ maxWidth: '82%' })
            SymbolGlyph(this.expanded ? AppIcons.CHEVRON_DOWN : AppIcons.CHEVRON_RIGHT)
              .fontSize(AppIconSize.XS)
              .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
              .fontColor([this.expanded ? appAccent.accent : $r('app.color.orca_muted')])
          }
          .constraintSize({ minHeight: 34 })
          .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: 6, bottom: 6 })
          .backgroundColor(this.expanded ? $r('app.color.orca_accent') : $r('app.color.orca_panel'))
          .borderRadius(AppRadius.PILL)
          .border({
            width: 0.5,
            color: this.expanded ? appAccent.accent : $r('app.color.orca_border')
          })
          .alignItems(VerticalAlign.Center)
          .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
          .stateStyles({
            normal: { .opacity(1) },
            pressed: { .opacity(0.76) }
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .hoverEffect(HoverEffect.Highlight)
          .accessibilityGroup(true)
          .accessibilityText(this.summaryText())
          .onClick(() => {
            systemKits.haptics.impact('selection');
            this.onToggle();
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.Start)
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
      .padding({
        left: AppSpacing.LG,
        right: AppSpacing.LG,
        top: this.isContinuation ? 0 : AppSpacing.SM
      })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }
}

function compactToolSummaryText(tool: ChatToolItem): string {
  const raw = (tool.summary || '').trim();
  if (!raw) {
    return '';
  }
  const readable = formatReadableToolDetail(raw);
  const nameLower = (tool.name || '').trim().toLowerCase();
  if (nameLower) {
    const lower = readable.toLowerCase();
    if (lower.startsWith(`${nameLower}: `)) {
      return readable.slice(nameLower.length + 2).trim();
    }
    if (lower.startsWith(`${nameLower} · `)) {
      return readable.slice(nameLower.length + 3).trim();
    }
  }
  return readable;
}

function toolRunClause(category: ChatToolCategory, count: number, live: boolean, isZh: boolean): string {
  if (isZh) {
    if (live) {
      switch (category) {
        case 'read': return `正在读取 ${count} 个文件`;
        case 'search': return `正在搜索 ${count} 次`;
        case 'listFiles': return `正在浏览 ${count} 个目录`;
        case 'terminal': return `正在执行 ${count} 条命令`;
        case 'fileChange': return `正在编辑 ${count} 个文件`;
        case 'webSearch': return `正在联网搜索 ${count} 次`;
        case 'browser': return count === 1 ? '正在使用浏览器' : `正在使用浏览器 ${count} 次`;
        case 'mcpToolCall': return `正在调用 ${count} 项集成`;
        case 'subAgentActivity': return `正在运行 ${count} 个智能体`;
        case 'todoList': return count === 1 ? '正在更新计划' : `正在更新计划 ${count} 次`;
        default: return `正在使用 ${count} 个工具`;
      }
    }
    switch (category) {
      case 'read': return `读取了 ${count} 个文件`;
      case 'search': return `搜索了 ${count} 次`;
      case 'listFiles': return `浏览了 ${count} 个目录`;
      case 'terminal': return `执行了 ${count} 条命令`;
      case 'fileChange': return `编辑了 ${count} 个文件`;
      case 'webSearch': return `联网搜索了 ${count} 次`;
      case 'browser': return count === 1 ? '使用了浏览器' : `使用了浏览器 ${count} 次`;
      case 'mcpToolCall': return `调用了 ${count} 项集成`;
      case 'subAgentActivity': return `运行了 ${count} 个智能体`;
      case 'todoList': return count === 1 ? '更新了计划' : `更新了计划 ${count} 次`;
      default: return `使用了 ${count} 个工具`;
    }
  }
  if (live) {
    switch (category) {
      case 'read': return count === 1 ? 'Reading 1 file' : `Reading ${count} files`;
      case 'search': return count === 1 ? 'Searching 1 time' : `Searching ${count} times`;
      case 'listFiles': return count === 1 ? 'Listing 1 directory' : `Listing ${count} directories`;
      case 'terminal': return count === 1 ? 'Running 1 command' : `Running ${count} commands`;
      case 'fileChange': return count === 1 ? 'Editing 1 file' : `Editing ${count} files`;
      case 'webSearch': return count === 1 ? 'Searching web 1 time' : `Searching web ${count} times`;
      case 'browser': return count === 1 ? 'Using browser' : `Using browser ${count} times`;
      case 'mcpToolCall': return count === 1 ? 'Using 1 integration' : `Using ${count} integrations`;
      case 'subAgentActivity': return count === 1 ? 'Running 1 agent' : `Running ${count} agents`;
      case 'todoList': return count === 1 ? 'Updating plan' : `Updating plan ${count} times`;
      default: return count === 1 ? 'Using 1 tool' : `Using ${count} tools`;
    }
  }
  switch (category) {
    case 'read': return count === 1 ? 'Read 1 file' : `Read ${count} files`;
    case 'search': return count === 1 ? 'Searched 1 time' : `Searched ${count} times`;
    case 'listFiles': return count === 1 ? 'Listed 1 directory' : `Listed ${count} directories`;
    case 'terminal': return count === 1 ? 'Ran 1 command' : `Ran ${count} commands`;
    case 'fileChange': return count === 1 ? 'Edited 1 file' : `Edited ${count} files`;
    case 'webSearch': return count === 1 ? 'Searched web 1 time' : `Searched web ${count} times`;
    case 'browser': return count === 1 ? 'Used browser' : `Used browser ${count} times`;
    case 'mcpToolCall': return count === 1 ? 'Used 1 integration' : `Used ${count} integrations`;
    case 'subAgentActivity': return count === 1 ? 'Ran 1 agent' : `Ran ${count} agents`;
    case 'todoList': return count === 1 ? 'Updated plan' : `Updated plan ${count} times`;
    default: return count === 1 ? 'Used 1 tool' : `Used ${count} tools`;
  }
}

function formatToolRunSentence(tools: readonly ChatToolItem[], live: boolean, isZh: boolean): string {
  const order: ChatToolCategory[] = [
    'terminal',
    'fileChange',
    'read',
    'search',
    'listFiles',
    'webSearch',
    'browser',
    'mcpToolCall',
    'subAgentActivity',
    'todoList',
    'other'
  ];
  const counts: Map<ChatToolCategory, number> = new Map();
  for (let i = 0; i < tools.length; i++) {
    const cat = tools[i].category;
    counts.set(cat, (counts.get(cat) ?? 0) + 1);
  }
  const clauses: string[] = [];
  for (let i = 0; i < order.length; i++) {
    const cat = order[i];
    const count = counts.get(cat) ?? 0;
    if (count > 0) {
      clauses.push(toolRunClause(cat, count, live && clauses.length === 0, isZh));
      if (clauses.length >= 2) {
        break;
      }
    }
  }
  if (clauses.length === 0) {
    return toolRunClause('other', Math.max(1, tools.length), live, isZh);
  }
  if (clauses.length === 1) {
    return clauses[0];
  }
  return isZh ? `${clauses[0]}，${clauses[1]}` : `${clauses[0]} and ${clauses[1]}`;
}

function primaryToolRunCategory(tools: readonly ChatToolItem[]): ChatToolCategory {
  for (let i = tools.length - 1; i >= 0; i--) {
    if (tools[i].state === 'running') {
      return tools[i].category;
    }
  }
  if (tools.length > 0) {
    return tools[tools.length - 1].category;
  }
  return 'other';
}

function countFailedTools(tools: readonly ChatToolItem[]): number {
  let failed = 0;
  for (let i = 0; i < tools.length; i++) {
    if (tools[i].isError || tools[i].state === 'failed') {
      failed++;
    }
  }
  return failed;
}

function latestToolPreview(tools: readonly ChatToolItem[]): string {
  if (tools.length === 0) {
    return '';
  }
  let target: ChatToolItem = tools[tools.length - 1];
  for (let i = tools.length - 1; i >= 0; i--) {
    if (tools[i].state === 'running') {
      target = tools[i];
      break;
    }
  }
  const detail = compactToolSummaryText(target);
  if (detail.length > 0) {
    return detail;
  }
  return target.name || '';
}

@ComponentV2
export struct ChatToolRunCardView {
  @Param runKey: string = '';
  @Param runState: ToolRunLiveState | null = null;
  @Param tools: ChatToolItem[] = [];
  @Param live: boolean = false;
  @Param isZh: boolean = false;
  @Param maskText: (text: string) => string = (text: string) => text;
  @Event onQuoteReply: (quote: ComposerQuote) => void = () => {};
  @Event onInspectStep: (tool: ChatToolItem, sourceLabel: string) => void = () => {};

  @Local private expanded: boolean = false;

  aboutToAppear(): void {
    this.expanded = isToolRunExpanded(this.runKey);
  }

  @Monitor('runKey')
  onRunKeyChanged(): void {
    this.expanded = isToolRunExpanded(this.runKey);
  }

  private currentTools(): ChatToolItem[] {
    if (this.runState !== null) {
      const _rev = this.runState.revision;
      return _rev >= 0 ? this.runState.tools : this.runState.tools;
    }
    return this.tools;
  }

  private isRunLive(): boolean {
    if (this.runState !== null ? this.runState.live : this.live) {
      return true;
    }
    const items = this.currentTools();
    for (let i = 0; i < items.length; i++) {
      if (items[i].state === 'running') {
        return true;
      }
    }
    return false;
  }

  private headerSentence(): string {
    return formatToolRunSentence(this.currentTools(), this.isRunLive(), this.isZh);
  }

  private failedCount(): number {
    return countFailedTools(this.currentTools());
  }

  private latestPreview(): string {
    return this.maskText(latestToolPreview(this.currentTools()));
  }

  @Builder
  private memberToolLine(tool: ChatToolItem, idx: number) {
    Column({ space: AppSpacing.XSM }) {
      Row({ space: AppSpacing.SM }) {
        if (tool.state === 'running') {
          AppActivityGlyph({ state: 'working', glyphSize: AppIconSize.SM })
        } else if (tool.category === 'subAgentActivity') {
          PodPilotIcon({
            iconId: 'bot_ext',
            iconSize: AppIconSize.SM,
            iconColor: toolCategoryColor(tool)
          })
        } else {
          SymbolGlyph(toolCategorySymbol(tool.category))
            .fontSize(AppIconSize.SM)
            .fontColor([toolCategoryColor(tool)])
        }

        Text(tool.name)
          .fontSize($r('app.float.orca_meta_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor(
            tool.isError || tool.state === 'failed'
              ? $r('app.color.orca_destructive')
              : $r('app.color.orca_foreground')
          )
          .flexShrink(0)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (compactToolSummaryText(tool).length > 0) {
          Text(this.maskText(compactToolSummaryText(tool)))
            .layoutWeight(1)
            .fontFamily(AppTypography.MONO_FAMILY)
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        } else {
          Blank()
        }

        if (tool.isError || tool.state === 'failed') {
          SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
            .fontSize(AppIconSize.SM)
            .fontColor([$r('app.color.orca_destructive')])
        }

        if (tool.durationMs > 0) {
          Text(formatDurationMs(tool.durationMs))
            .fontSize($r('app.float.orca_badge_size'))
            .fontColor($r('app.color.orca_muted'))
        }

        if (tool.inputDetail || tool.output) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(AppIconSize.SM)
            .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
            .fontColor([$r('app.color.orca_muted')])
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 30 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: 5, bottom: 5 })
    .backgroundColor($r('app.color.orca_panel'))
    .borderRadius(AppRadius.SURFACE)
    .border({
      width: 0.5,
      color: tool.isError ? $r('app.color.orca_destructive') : $r('app.color.orca_border')
    })
    .stateStyles({
      normal: { .backgroundColor($r('app.color.orca_panel')) },
      pressed: { .backgroundColor($r('app.color.orca_pressed')) }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
    .onClick(() => {
      if (tool.inputDetail || tool.output || tool.summary) {
        systemKits.haptics.impact('selection');
        this.onInspectStep(tool, tool.summary || tool.name);
      }
    })
  }

  build() {
    Column({ space: AppSpacing.XSM }) {
      Row({ space: AppSpacing.SM }) {
        if (this.isRunLive()) {
          AppActivityGlyph({ state: 'working', glyphSize: AppIconSize.SM })
        } else if (primaryToolRunCategory(this.currentTools()) === 'subAgentActivity') {
          PodPilotIcon({
            iconId: 'bot_ext',
            iconSize: AppIconSize.SM,
            iconColor: this.failedCount() > 0 ? $r('app.color.orca_destructive') : $r('app.color.orca_muted')
          })
        } else {
          SymbolGlyph(toolCategorySymbol(primaryToolRunCategory(this.currentTools())))
            .fontSize(AppIconSize.SM)
            .fontColor([this.failedCount() > 0 ? $r('app.color.orca_destructive') : $r('app.color.orca_muted')])
        }

        Text(this.headerSentence())
          .fontSize($r('app.float.orca_footnote_size'))
          .lineHeight($r('app.float.orca_footnote_line'))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.isRunLive() ? $r('app.color.orca_foreground') : $r('app.color.orca_muted'))
          .flexShrink(0)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.failedCount() > 0) {
          Text(this.isZh ? `· ${this.failedCount()} 项失败` : `· ${this.failedCount()} failed`)
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_destructive'))
            .flexShrink(0)
            .maxLines(1)
        }

        if (!this.expanded && this.latestPreview().length > 0) {
          Text(this.latestPreview())
            .layoutWeight(1)
            .constraintSize({ minWidth: 0 })
            .fontFamily(AppTypography.MONO_FAMILY)
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_text_tertiary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        } else {
          Blank()
        }

        SymbolGlyph(this.expanded ? AppIcons.CHEVRON_DOWN : AppIcons.CHEVRON_RIGHT)
          .fontSize(TRANSCRIPT_CHEVRON_SIZE)
          .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
          .fontColor([$r('app.color.orca_muted')])
      }
      .width('100%')
      .constraintSize({ minHeight: 34 })
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: 6, bottom: 6 })
      .backgroundColor($r('app.color.orca_panel'))
      .borderRadius(AppRadius.SURFACE)
      .border({
        width: 0.5,
        color: this.failedCount() > 0
          ? $r('app.color.orca_destructive')
          : (this.expanded ? appAccent.accent : $r('app.color.orca_border'))
      })
      .alignItems(VerticalAlign.Center)
      .stateStyles({
        normal: { .backgroundColor($r('app.color.orca_panel')) },
        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
      .hoverEffect(HoverEffect.Highlight)
      .accessibilityGroup(true)
      .accessibilityText(this.headerSentence())
      .onClick(() => {
        systemKits.haptics.impact('selection');
        const nextExpanded = !this.expanded;
        setToolRunExpanded(this.runKey, nextExpanded);
        this.getUIContext().animateTo({ curve: AppMotion.SPRING_SMOOTH }, () => {
          this.expanded = nextExpanded;
        });
      })

      if (this.expanded) {
        Scroll() {
          Column({ space: AppSpacing.XSM }) {
            ForEach(this.currentTools(), (tool: ChatToolItem, idx: number) => {
              this.memberToolLine(tool, idx)
            }, (tool: ChatToolItem, idx: number) => `${this.runKey}:${tool.callId || idx}:${tool.state}:${tool.isError ? 1 : 0}:${tool.durationMs}:${tool.summary.length}:${tool.inputDetail.length}:${tool.output.length}`)
          }
          .width('100%')
          .padding({ left: 10, top: 2, bottom: 2 })
          .border({ width: { left: 1.5 }, color: $r('app.color.orca_separator') })
        }
        .align(Alignment.TopStart)
        .width('100%')
        .constraintSize({ maxHeight: 288 })
        .scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct ChatToolRunRowView {
  @Param runKey: string = '';
  @Param runState: ToolRunLiveState | null = null;
  @Param tools: ChatToolItem[] = [];
  @Param live: boolean = false;
  @Param breakpoint: BreakpointType = 'sm';
  @Param compactWidth: boolean = false;
  @Param isFirstUnread: boolean = false;
  @Param activeBot: HomeRow | null = null;
  @Param sessionAgent: string = '';
  @Param agentFromName: string = '';
  @Param subagentOwner: string = '';
  @Param messageCategory: ChatMessageCategory | undefined = undefined;
  @Param showSenderHeader: boolean = true;
  @Param isContinuation: boolean = false;
  @Param chatFontSize: number = 15;
  @Param chatFontFamily: 'system' | 'serif' | 'mono' = 'system';
  @Param chatLineSpacing: 'compact' | 'default' | 'relaxed' = 'default';
  @Param isZh: boolean = false;
  @Param maskText: (text: string) => string = (text: string) => text;
  @Event onQuoteReply: (quote: ComposerQuote) => void = () => {};
  @Event onInspectStep: (tool: ChatToolItem, sourceLabel: string) => void = () => {};

  build() {
    Column() {
      if (this.isFirstUnread) {
        chatUnreadBadgeDivider(this.breakpoint)
      }
      Column({ space: AppSpacing.SM }) {
        if (
          this.showSenderHeader &&
          hasAssistantSenderHeader(
            this.activeBot,
            this.sessionAgent,
            this.agentFromName,
            this.messageCategory,
            this.subagentOwner
          )
        ) {
          chatAssistantSenderHeader(
            this.activeBot,
            this.sessionAgent,
            this.agentFromName,
            this.messageCategory,
            this.subagentOwner
          )
        }
        ChatToolRunCardView({
          runKey: this.runKey,
          runState: this.runState,
          tools: this.tools,
          live: this.live,
          isZh: this.isZh,
          maskText: this.maskText,
          onQuoteReply: (quote: ComposerQuote) => this.onQuoteReply(quote),
          onInspectStep: (tool: ChatToolItem, sourceLabel: string) => this.onInspectStep(tool, sourceLabel)
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
      .padding({
        left: this.compactWidth ? AppSpacing.MD : AppSpacing.LG,
        right: this.compactWidth ? AppSpacing.MD : AppSpacing.LG,
        top: this.isContinuation ? AppSpacing.XS : AppSpacing.SM
      })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }
}

@ComponentV2
export struct ChatTimelineRowView {
  @Require @Param row: ChatRow;
  @Param rowState: ChatRowLiveState | null = null;
  @Param isDark: boolean = false;
  @Param activeBot: HomeRow | null = null;
  @Param sessionAgent: string = '';
  @Param breakpoint: BreakpointType = 'sm';
  @Param isFirstUnread: boolean = false;
  @Param demoMode: boolean = false;
  @Param hideInlineWorkParts: boolean = false;
  @Param suppressInlineWorkSummary: boolean = false;
  @Param showReplyActions: boolean = true;
  @Param compactWidth: boolean = false;
  @Param showSenderHeader: boolean = true;
  @Param isContinuation: boolean = false;
  @Param chatFontSize: number = 15;
  @Param chatFontFamily: 'system' | 'serif' | 'mono' = 'system';
  @Param chatLineSpacing: 'compact' | 'default' | 'relaxed' = 'default';

  @Param maskText: (text: string) => string = (text: string) => text;
  @Param visualScopeKey: string = '';
  @Param loadVisual: ((file: string, forceRefresh?: boolean) => Promise<HarmonyVisualReadResult>) | null = null;
  @Param peekVisual: ((file: string) => HarmonyVisualReadyResult | null) | null = null;
  @Event onOpenLink: (url: string) => void = () => {};
  @Event onCopyText: (text: string, bannerMsg: string) => void = () => {};
  @Event onShareCode: (code: string, lang: string) => void = () => {};
  @Event onOpenBotItems: () => void = () => {};
  @Event onQuoteReply: (quote: ComposerQuote) => void = () => {};
  @Event onInspectStep: (tool: ChatToolItem, sourceLabel: string) => void = () => {};

  @Local private expandedReasoning: boolean = false;
  @Local private expandedEvent: boolean = false;
  @Local private expandedWorkTools: boolean = false;
  @Local private expandedSubagentKeys: string[] = [];
  @Local private speakingRowId: string = '';
  private lastRowId: string = '';
  private unregisterSpeech: (() => void) | null = null;

  @Computed
  private get liveRow(): ChatRow {
    return this.rowState ? this.rowState.row : this.row;
  }

  aboutToAppear(): void {
    this.lastRowId = this.liveRow.id;
    this.speakingRowId = systemKits.speech.getActiveItemId();
    this.unregisterSpeech = systemKits.speech.subscribe((activeId: string) => {
      this.speakingRowId = activeId;
    });
  }

  aboutToDisappear(): void {
    if (this.unregisterSpeech) {
      this.unregisterSpeech();
      this.unregisterSpeech = null;
    }
  }

  @Monitor('row', 'rowState')
  onRowChanged(): void {
    if (this.liveRow.id !== this.lastRowId) {
      this.lastRowId = this.liveRow.id;
      this.expandedReasoning = false;
      this.expandedEvent = false;
      this.expandedWorkTools = false;
      this.expandedSubagentKeys = [];
    }
  }

  private assistantMarkdownText(row: ChatRow): string {
    const raw = this.masked(row.text);
    return row.turnIsRunning === true ? stripPendingVisualDirectiveTail(raw) : raw;
  }

  private assistantPlainText(row: ChatRow): string {
    const stripped = stripVisualDirectiveLines(row.text);
    return stripped.length > 0 ? stripped : row.text;
  }

  private masked(text: string): string {
    return this.demoMode ? this.maskText(text) : text;
  }

  private quoteSourceLabel(row: ChatRow): string {
    if (row.role === 'user') {
      return row.askerLabel || 'You';
    }
    if (row.role === 'system') {
      return row.messageCategory === 'plan' ? t('session.screen.plan') : 'System';
    }
    return this.activeBot?.title || agentDisplayLabel(this.sessionAgent) || 'Assistant';
  }

  private hasRunningTool(tools: ChatToolItem[]): boolean {
    for (const tool of tools) {
      if (tool.state === 'running') {
        return true;
      }
    }
    return false;
  }

  private toolRenderKey(rowId: string, tool: ChatToolItem, idx: number): string {
    let taskSig = '';
    if (tool.taskList) {
      const statuses: string[] = [];
      for (let i = 0; i < tool.taskList.tasks.length; i++) {
        statuses.push(`${tool.taskList.tasks[i].status}:${tool.taskList.tasks[i].label.length}`);
      }
      taskSig = `:${tool.taskList.completedCount}/${tool.taskList.tasks.length}:${statuses.join(',')}`;
    }
    return `${rowId}:tool:${tool.callId || idx}:${tool.category}:${tool.state}:${tool.output.length}${taskSig}`;
  }

  private planChecklistSteps(row: ChatRow): PlanChecklistStep[] {
    return parseAcpPlanChecklist(this.masked(row.text)) ?? [];
  }

  @Builder
  private acpPlanChecklistView(rowId: string, steps: PlanChecklistStep[]) {
    Column({ space: 6 }) {
      ForEach(
        steps,
        (step: PlanChecklistStep, idx: number) => {
          Row({ space: AppSpacing.SM }) {
            Row() {
              if (step.status === 'done') {
                SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                  .fontSize(AppIconSize.SM)
                  .fontColor([$r('app.color.orca_green')])
              } else if (step.status === 'running') {
                AppActivityGlyph({ state: 'working', glyphSize: AppIconSize.SM })
              } else {
                SymbolGlyph($r('sys.symbol.circle'))
                  .fontSize(AppIconSize.SM)
                  .fontColor([$r('app.color.orca_muted')])
              }
            }
            .width(24)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)

            Text(step.label)
              .layoutWeight(1)
              .fontSize(15)
              .lineHeight(22)
              .fontWeight(step.status === 'running' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(step.status === 'done' ? $r('app.color.orca_muted') : $r('app.color.orca_foreground'))
              .decoration(
                step.status === 'done'
                  ? { type: TextDecorationType.LineThrough, color: $r('app.color.orca_muted') }
                  : { type: TextDecorationType.None }
              )
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        },
        (step: PlanChecklistStep, idx: number) => `${rowId}:plan:${idx}:${step.status}:${step.label}`
      )
    }
    .width('100%')
  }

  private isSubagentExpanded(key: string): boolean {
    return this.expandedSubagentKeys.includes(key);
  }

  private toggleSubagentExpanded(key: string): void {
    systemKits.haptics.impact('selection');
    this.getUIContext().animateTo({ curve: AppMotion.SPRING_SMOOTH }, () => {
      if (this.expandedSubagentKeys.includes(key)) {
        this.expandedSubagentKeys = this.expandedSubagentKeys.filter((item: string) => item !== key);
      } else {
        this.expandedSubagentKeys = this.expandedSubagentKeys.concat(key);
      }
    });
  }

  private mergedUpdatesLabel(count: number): string {
    const p: I18nParams = {};
    p['count'] = count;
    return t('session.screen.mergedUpdates_one', p);
  }

  private notSentToLabel(name: string): string {
    const p: I18nParams = {};
    p['name'] = name;
    return t('session.screen.notSentTo', p);
  }

  private workedForLabel(durationMs: number): string {
    const p: I18nParams = {};
    p['duration'] = formatTurnDuration(durationMs);
    return t('session.screen.workedFor', p);
  }

  private ranToolsLabel(count: number): string {
    const p: I18nParams = {};
    p['count'] = count;
    return t('session.screen.ranTools_one', p);
  }

  @Builder
  private thinkingRowView() {
    Column({ space: AppSpacing.XSM }) {
      Row({ space: AppSpacing.SM }) {
        SymbolGlyph($r('sys.symbol.lightbulb_1'))
          .fontSize(AppIconSize.MD)
          .fontColor([
            this.expandedReasoning ? appAccent.accent : $r('app.color.orca_muted')
          ])
        Text(t('session.screen.thinkingProcess'))
          .fontSize($r('app.float.orca_footnote_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_muted'))
        if (!this.expandedReasoning && this.liveRow.text.trim().length > 0) {
          Text(this.masked(this.liveRow.text).replace(/\s+/g, ' ').trim())
            .layoutWeight(1)
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
            .opacity(0.75)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        } else {
          Blank()
        }
        SymbolGlyph($r(this.expandedReasoning ? 'sys.symbol.chevron_down' : 'sys.symbol.chevron_right'))
          .fontSize(AppIconSize.SM)
          .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
          .fontColor([$r('app.color.orca_muted')])
      }
      .width('100%')
      .constraintSize({ minHeight: 36 })
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.XSM, bottom: AppSpacing.XSM })
      .backgroundColor($r('app.color.orca_panel'))
      .borderRadius(AppRadius.SURFACE)
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .stateStyles({
        normal: { .backgroundColor($r('app.color.orca_panel')) },
        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
      .onClick(() => {
        systemKits.haptics.impact('selection');
        this.getUIContext().animateTo({ curve: AppMotion.SPRING_SMOOTH }, () => {
          this.expandedReasoning = !this.expandedReasoning;
        });
      })

      if (this.expandedReasoning) {
        Scroll() {
          MarkdownMessageView({
            content: this.masked(this.liveRow.text),
            isDark: this.isDark,
            fontSize: 13,
            role: 'reasoning',
            showBubble: false,
            quoteEnabled: true,
            onOpenLink: (url: string) => this.onOpenLink(url),
            onQuoteText: (selected: string) =>
              this.onQuoteReply({ text: selected, sourceLabel: this.quoteSourceLabel(this.liveRow), rowId: this.liveRow.id })
          })
        }
        .align(Alignment.TopStart)
        .constraintSize({ maxHeight: 260 })
        .width('100%')
        .padding({ left: 14, right: AppSpacing.MD, top: 10, bottom: 10 })
        .backgroundColor($r('app.color.orca_panel'))
        .borderRadius(AppRadius.SURFACE)
        .border({ width: 0.5, color: $r('app.color.orca_border') })
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private taskProgressLabel(taskList: NormalizedChatTaskList): string {
    if (taskList.tasks.length === 0) {
      return t('session.screen.taskListEmpty');
    }
    const p: I18nParams = {
      'completed': taskList.completedCount,
      'total': taskList.tasks.length
    };
    return t('session.screen.taskListProgress', p);
  }

  @Builder
  private taskListCardView(tool: ChatToolItem, taskList: NormalizedChatTaskList) {
    Column({ space: AppSpacing.SM }) {
      Row({ space: AppSpacing.SM }) {
        if (tool.state === 'running') {
          AppActivityGlyph({ state: 'working', glyphSize: AppIconSize.SM })
        } else {
          SymbolGlyph($r('sys.symbol.list_checkmask'))
            .fontSize(AppIconSize.MD)
            .fontColor([
              taskList.tasks.length > 0 && taskList.completedCount === taskList.tasks.length
                ? $r('app.color.orca_green')
                : appAccent.accent
            ])
        }
        Text(this.taskProgressLabel(taskList))
          .layoutWeight(1)
          .fontSize($r('app.float.orca_footnote_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (tool.durationMs > 0) {
          Text(formatDurationMs(tool.durationMs))
            .fontSize($r('app.float.orca_badge_size'))
            .fontColor($r('app.color.orca_muted'))
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (taskList.explanation) {
        Text(this.masked(taskList.explanation))
          .width('100%')
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight($r('app.float.orca_meta_line'))
          .fontColor($r('app.color.orca_muted'))
      }

      if (taskList.tasks.length > 0) {
        Column({ space: AppSpacing.XSM }) {
          ForEach(taskList.tasks, (task: NormalizedChatTask, taskIdx: number) => {
            Row({ space: AppSpacing.SM }) {
              if (task.status === 'in_progress') {
                AppActivityGlyph({ state: 'working', glyphSize: AppIconSize.SM })
              } else if (task.status === 'completed') {
                SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                  .fontSize(AppIconSize.SM)
                  .fontColor([$r('app.color.orca_green')])
              } else if (task.status === 'failed') {
                SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                  .fontSize(AppIconSize.SM)
                  .fontColor([$r('app.color.orca_destructive')])
              } else if (task.status === 'skipped') {
                SymbolGlyph($r('sys.symbol.minus_circle'))
                  .fontSize(AppIconSize.SM)
                  .fontColor([$r('app.color.orca_muted')])
              } else {
                SymbolGlyph($r('sys.symbol.circle'))
                  .fontSize(AppIconSize.SM)
                  .fontColor([$r('app.color.orca_muted')])
              }

              Text(this.masked(task.label))
                .layoutWeight(1)
                .fontSize($r('app.float.orca_footnote_size'))
                .lineHeight($r('app.float.orca_footnote_line'))
                .fontWeight(task.status === 'in_progress' ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(
                  task.status === 'failed'
                    ? $r('app.color.orca_destructive')
                    : (task.status === 'completed' || task.status === 'skipped'
                      ? $r('app.color.orca_muted')
                      : $r('app.color.orca_foreground'))
                )
                .decoration(
                  task.status === 'completed'
                    ? { type: TextDecorationType.LineThrough, color: $r('app.color.orca_muted') }
                    : { type: TextDecorationType.None }
                )

              if (task.status === 'skipped') {
                Text(t('session.screen.skipped'))
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor($r('app.color.orca_muted'))
              } else if (task.status === 'failed') {
                Text(t('session.screen.taskFailed'))
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor($r('app.color.orca_destructive'))
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }, (task: NormalizedChatTask, taskIdx: number) => `${tool.callId || 'plan'}:${taskIdx}:${task.status}:${task.label}`)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
    .backgroundColor($r('app.color.orca_panel'))
    .borderRadius(AppRadius.SURFACE)
    .border({
      width: 0.5,
      color: tool.isError ? $r('app.color.orca_destructive') : $r('app.color.orca_border')
    })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private toolCallCardView(rowId: string, tool: ChatToolItem, idx: number) {
    if (tool.taskList !== undefined) {
      this.taskListCardView(tool, tool.taskList)
    } else {
      Column({ space: AppSpacing.XSM }) {
      Row({ space: AppSpacing.SM }) {
        if (tool.state === 'running') {
          AppActivityGlyph({ state: 'working', glyphSize: AppIconSize.SM })
        } else if (tool.category === 'subAgentActivity') {
          PodPilotIcon({
            iconId: 'bot_ext',
            iconSize: AppIconSize.MD,
            iconColor: toolCategoryColor(tool)
          })
        } else {
          SymbolGlyph(toolCategorySymbol(tool.category))
            .fontSize(AppIconSize.MD)
            .fontColor([toolCategoryColor(tool)])
        }

        Text(tool.name)
          .fontSize($r('app.float.orca_footnote_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor(tool.isError || tool.state === 'failed' ? $r('app.color.orca_destructive') : $r('app.color.orca_foreground'))
          .flexShrink(1)
          .constraintSize({ minWidth: 0 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (tool.summary && !this.compactWidth) {
          Text(this.masked(tool.summary))
            .layoutWeight(1)
            .fontFamily(AppTypography.MONO_FAMILY)
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        } else {
          Blank()
        }

        if (tool.isError || tool.state === 'failed') {
          SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
            .fontSize(AppIconSize.SM)
            .fontColor([$r('app.color.orca_destructive')])
        }

        if (tool.durationMs > 0) {
          Text(formatDurationMs(tool.durationMs))
            .fontSize($r('app.float.orca_badge_size'))
            .fontColor($r('app.color.orca_muted'))
        }

        if (tool.inputDetail || tool.output) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(AppIconSize.SM)
            .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
            .fontColor([$r('app.color.orca_muted')])
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 36 })
      .alignItems(VerticalAlign.Center)

      if (tool.summary && this.compactWidth) {
        Text(this.masked(tool.summary))
          .width('100%')
          .fontFamily(AppTypography.MONO_FAMILY)
          .fontSize($r('app.float.orca_meta_size'))
          .fontColor($r('app.color.orca_muted'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .width('100%')
    .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
    .backgroundColor($r('app.color.orca_panel'))
    .borderRadius(AppRadius.SURFACE)
    .border({
      width: 0.5,
      color: tool.isError ? $r('app.color.orca_destructive') : $r('app.color.orca_border')
    })
    .stateStyles({
      normal: { .backgroundColor($r('app.color.orca_panel')) },
      pressed: { .backgroundColor($r('app.color.orca_pressed')) }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
    .onClick(() => {
      if (tool.inputDetail || tool.output || tool.summary) {
        systemKits.haptics.impact('selection');
        this.onInspectStep(tool, tool.summary || tool.name);
      }
    })
    }
  }

  @Builder
  private botItemNoteCardView(note: ChatBotItemNoteInfo) {
    Column({ space: AppSpacing.XSM }) {
      Row({ space: AppSpacing.SM }) {
        SymbolGlyph($r('sys.symbol.list_bullet_square'))
          .fontSize(AppIconSize.MD)
          .fontColor([appAccent.accent])
        Text(note.summaryLine)
          .layoutWeight(1)
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight(18)
          .fontColor($r('app.color.orca_muted'))
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      if (note.items.length > 0) {
        Flex({
          wrap: FlexWrap.Wrap,
          space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) }
        }) {
          ForEach(note.items, (itemRef: ChatBotItemRef) => {
            Button({ type: ButtonType.Capsule }) {
              Row({ space: 5 }) {
                SymbolGlyph($r('sys.symbol.list_bullet_square'))
                  .fontSize(AppIconSize.XS)
                  .fontColor([appAccent.accent])
                Text(itemRef.number > 0 ? `#${itemRef.number} ${itemRef.title}` : (itemRef.title || itemRef.uid))
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_foreground'))
                  .flexShrink(1)
                  .constraintSize({ minWidth: 0 })
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(VerticalAlign.Center)
            }
            .height(28)
            .constraintSize({ maxWidth: '100%' })
            .padding({ left: 10, right: 10 })
            .backgroundColor($r('app.color.orca_button_secondary_bg'))
            .border({ width: 0.5, color: $r('app.color.orca_border') })
            .stateEffect(false)
            .stateStyles({
              normal: { .backgroundColor($r('app.color.orca_button_secondary_bg')) },
              pressed: { .backgroundColor($r('app.color.orca_pressed')) }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .onClick(() => this.onOpenBotItems())
          }, (itemRef: ChatBotItemRef) => `${note.noteId}:${itemRef.uid}:${itemRef.status}`)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
    .backgroundColor($r('app.color.orca_panel'))
    .borderRadius(AppRadius.SURFACE)
    .border({ width: 0.5, color: $r('app.color.orca_border') })
    .alignItems(HorizontalAlign.Start)
  }

  private subagentRowAccessibilityText(agent: ChatSubagentEntry): string {
    const parts: string[] = [t('session.screen.subagentBadge')];
    if (agent.label) {
      parts.push(agent.label);
    }
    if (agent.state) {
      parts.push(agent.state);
    }
    if (agent.operation) {
      parts.push(agent.operation);
    }
    return parts.join(', ');
  }

  @Builder
  private subagentGroupView(subagents: ChatSubagentEntry[], rowId: string) {
    Column({ space: AppSpacing.XSM }) {
      ForEach(subagents, (agent: ChatSubagentEntry, idx: number) => {
        Column({ space: AppSpacing.XSM }) {
          Row({ space: AppSpacing.SM }) {
            if (agent.state === 'working') {
              AppActivityGlyph({ state: 'working', glyphSize: AppIconSize.SM })
            } else if (agent.state === 'failed') {
              SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                .fontSize(AppIconSize.SM)
                .fontColor([$r('app.color.orca_destructive')])
            } else if (agent.state === 'completed') {
              SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                .fontSize(AppIconSize.SM)
                .fontColor([$r('app.color.orca_green')])
            } else {
              // Show "Subagent" text badge instead of a robot icon (#79818).
              Text(t('session.screen.subagentBadge'))
                .fontSize($r('app.float.orca_badge_size'))
                .fontColor(appAccent.accent)
                .backgroundColor($r('app.color.orca_accent'))
                .borderRadius(AppRadius.PILL)
                .padding({ left: AppSpacing.XSM, right: AppSpacing.XSM, top: 1, bottom: 1 })
                .flexShrink(0)
            }

            Text(agent.label)
              .fontSize($r('app.float.orca_footnote_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .flexShrink(1)
              .constraintSize({ minWidth: 0 })
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            if (agent.agentType || agent.model) {
              Text(agent.agentType || agent.model)
                .fontSize($r('app.float.orca_badge_size'))
                .fontColor(appAccent.accent)
                .backgroundColor($r('app.color.orca_accent'))
                .borderRadius(AppRadius.PILL)
                .padding({ left: AppSpacing.XSM, right: AppSpacing.XSM, top: 1, bottom: 1 })
                .flexShrink(1)
                .constraintSize({ minWidth: 0, maxWidth: 110 })
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }

            if (agent.operation) {
              Text(agent.operation)
                .layoutWeight(1)
                .fontFamily(AppTypography.MONO_FAMILY)
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            } else {
              Blank()
            }

            if (agent.lastMessage) {
              SymbolGlyph(
                $r(
                  this.isSubagentExpanded(`${rowId}:sub:${agent.id || idx}`)
                    ? 'sys.symbol.chevron_down'
                    : 'sys.symbol.chevron_right'
                )
              )
                .fontSize(AppIconSize.SM)
                .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                .fontColor([$r('app.color.orca_muted')])
            }
          }
          .width('100%')
          .constraintSize({ minHeight: 34 })
          .alignItems(VerticalAlign.Center)

          if (agent.lastMessage && this.isSubagentExpanded(`${rowId}:sub:${agent.id || idx}`)) {
            MarkdownMessageView({
              content: this.masked(agent.lastMessage),
              isDark: this.isDark,
              fontSize: 13,
              role: 'assistant',
              showBubble: false,
              quoteEnabled: true,
              onOpenLink: (url: string) => this.onOpenLink(url),
              onQuoteText: (selected: string) =>
                this.onQuoteReply({ text: selected, sourceLabel: this.quoteSourceLabel(this.liveRow), rowId: rowId })
            })
          }
        }
        .width('100%')
        .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
        .backgroundColor($r('app.color.orca_panel'))
        .borderRadius(AppRadius.SURFACE)
        .border({
          width: 0.5,
          color: agent.state === 'failed' ? $r('app.color.orca_destructive') : $r('app.color.orca_border')
        })
        .stateStyles({
          normal: { .backgroundColor($r('app.color.orca_panel')) },
          pressed: { .backgroundColor($r('app.color.orca_pressed')) }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
        .accessibilityText(this.subagentRowAccessibilityText(agent))
        .onClick(() => {
          if (agent.lastMessage) {
            this.toggleSubagentExpanded(`${rowId}:sub:${agent.id || idx}`);
          }
        })
      }, (agent: ChatSubagentEntry, idx: number) => `${rowId}:sub:${agent.id || idx}:${agent.state}:${agent.lastMessage.length}`)
    }
    .width('100%')
  }

  @Builder
  private backgroundTaskListView(tasks: ChatBackgroundTaskItem[]) {
    Column({ space: AppSpacing.XSM }) {
      ForEach(tasks, (task: ChatBackgroundTaskItem, idx: number) => {
        Column({ space: AppSpacing.XS }) {
          Row({ space: AppSpacing.SM }) {
            AppActivityGlyph({
              state: normalizeAppLiveState(task.state),
              glyphSize: AppIconSize.SM
            })
            Text(task.label)
              .layoutWeight(1)
              .fontSize($r('app.float.orca_footnote_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(defaultLiveStateLabel(normalizeAppLiveState(task.state)))
              .fontSize($r('app.float.orca_badge_size'))
              .fontColor(task.state === 'failed' ? $r('app.color.orca_destructive') : $r('app.color.orca_muted'))
              .backgroundColor($r('app.color.orca_accent'))
              .borderRadius(AppRadius.PILL)
              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (task.error || task.summary) {
            Text(this.masked(task.error || task.summary))
              .width('100%')
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor(task.error ? $r('app.color.orca_destructive') : $r('app.color.orca_muted'))
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .width('100%')
        .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
        .backgroundColor($r('app.color.orca_panel'))
        .borderRadius(AppRadius.SURFACE)
        .border({
          width: 0.5,
          color: task.state === 'failed' ? $r('app.color.orca_destructive') : $r('app.color.orca_border')
        })
      }, (task: ChatBackgroundTaskItem, idx: number) => `${task.taskId || idx}:${task.state}:${task.summary.length}`)
    }
    .width('100%')
  }

  @Builder
  private scheduledRunRowView(row: ChatRow) {
    Column({ space: AppSpacing.XSM }) {
      Column({ space: AppSpacing.XS }) {
        Row({ space: AppSpacing.SM }) {
          SymbolGlyph((row.mergedUpdateCount ?? 0) > 1 ? AppIcons.QUICK_COMMANDS : AppIcons.AUTOMATIONS)
            .fontSize(AppIconSize.MD)
            .fontColor([row.automationError ? $r('app.color.orca_destructive') : appAccent.accent])
          Text(
            (row.mergedUpdateCount ?? 0) > 1
              ? this.mergedUpdatesLabel(row.mergedUpdateCount ?? 0)
              : t('session.screen.scheduledBadge')
          )
            .fontSize($r('app.float.orca_badge_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor(appAccent.token)
            .backgroundColor(appAccent.tokenBg)
            .borderRadius(AppRadius.PILL)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          Text(row.automationName || t('session.screen.scheduledRun'))
            .layoutWeight(1)
            .fontSize($r('app.float.orca_footnote_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (row.timestampLabel) {
            Text(row.timestampLabel)
              .fontSize($r('app.float.orca_badge_size'))
              .fontColor($r('app.color.orca_text_tertiary'))
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          }
          SymbolGlyph(this.expandedEvent ? AppIcons.CHEVRON_DOWN : AppIcons.CHEVRON_RIGHT)
            .fontSize(AppIconSize.SM)
            .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
            .fontColor([$r('app.color.orca_muted')])
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (row.automationError) {
          Text(this.masked(row.automationError))
            .width('100%')
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_destructive'))
            .maxLines(this.expandedEvent ? 6 : 2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding({ left: 23 })
        } else if (!this.expandedEvent && row.text.trim().length > 0) {
          Text(this.masked(row.text).replace(/\s+/g, ' ').trim())
            .width('100%')
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding({ left: 23 })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 40 })
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
      .backgroundColor(row.automationError ? $r('app.color.orca_diff_deleted_bg') : $r('app.color.orca_panel'))
      .borderRadius(AppRadius.SURFACE)
      .border({
        width: 0.5,
        color: row.automationError ? $r('app.color.orca_destructive') : $r('app.color.orca_border')
      })
      .stateStyles({
        normal: { .backgroundColor(row.automationError ? $r('app.color.orca_diff_deleted_bg') : $r('app.color.orca_panel')) },
        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
      .hoverEffect(HoverEffect.Highlight)
      .accessibilityGroup(true)
      .onClick(() => {
        systemKits.haptics.impact('selection');
        this.expandedEvent = !this.expandedEvent;
      })

      if (this.expandedEvent) {
        Column({ space: 10 }) {
          if (row.automationInstructions || row.text.trim().length > 0) {
            Column({ space: AppSpacing.XSM }) {
              Row() {
                Text(t('session.screen.instructions'))
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_text_tertiary'))
                  .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                Blank()
                Button({ type: ButtonType.Capsule }) {
                  Row({ space: AppSpacing.XS }) {
                    SymbolGlyph($r('sys.symbol.doc_text_on_doc_text'))
                      .fontSize(AppIconSize.XS)
                      .fontColor([$r('app.color.orca_muted')])
                    Text(t('session.screen.copy'))
                      .fontSize($r('app.float.orca_badge_size'))
                      .fontColor($r('app.color.orca_muted'))
                      .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                  }
                  .alignItems(VerticalAlign.Center)
                }
                .height(26)
                .padding({ left: AppSpacing.SM, right: AppSpacing.SM })
                .backgroundColor($r('app.color.orca_composer_control'))
                .responseRegion({ x: -4, y: -9, width: '115%', height: AppTouch.ICON_BUTTON })
                .stateEffect(false)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  systemKits.haptics.impact('selection');
                  const body = row.automationInstructions || row.text;
                  this.onCopyText(body, t('session.screen.instructionsCopied'));
                })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              MarkdownMessageView({
                content: this.masked(row.automationInstructions || row.text),
                isDark: this.isDark,
                fontSize: 13,
                role: 'assistant',
                showBubble: false,
                isBot: this.activeBot !== null,
                quoteEnabled: true,
                onCopyCode: (code: string) => this.onCopyText(code, t('session.screen.codeCopied')),
                onShareCode: (code: string, lang: string) => this.onShareCode(code, lang),
                onOpenLink: (url: string) => this.onOpenLink(url),
                onQuoteText: (selected: string) =>
                  this.onQuoteReply({ text: selected, sourceLabel: this.quoteSourceLabel(row), rowId: row.id })
              })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          if (row.automationEventText) {
            Column({ space: AppSpacing.XS }) {
              Text(t('session.screen.triggerAndEvent'))
                .fontSize($r('app.float.orca_badge_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_text_tertiary'))
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              Text(this.masked(row.automationEventText))
                .fontSize($r('app.float.orca_meta_size'))
                .lineHeight(18)
                .fontColor($r('app.color.orca_muted'))
                .copyOption(CopyOptions.LocalDevice)
                .width('100%')
            }
            .width('100%')
            .padding(10)
            .borderRadius(AppRadius.CONTROL)
            .backgroundColor($r('app.color.orca_composer_control'))
            .alignItems(HorizontalAlign.Start)
          }

          if (
            row.automationInstructions &&
            row.text.trim().length > 0 &&
            row.text.trim() !== row.automationInstructions.trim()
          ) {
            MarkdownMessageView({
              content: this.masked(row.text),
              isDark: this.isDark,
              fontSize: 13,
              role: 'assistant',
              showBubble: false,
              isBot: this.activeBot !== null,
              quoteEnabled: true,
              onCopyCode: (code: string) => this.onCopyText(code, t('session.screen.codeCopied')),
              onShareCode: (code: string, lang: string) => this.onShareCode(code, lang),
              onOpenLink: (url: string) => this.onOpenLink(url),
              onQuoteText: (selected: string) =>
                this.onQuoteReply({ text: selected, sourceLabel: this.quoteSourceLabel(row), rowId: row.id })
            })
          }
        }
        .width('100%')
        .padding(AppSpacing.MD)
        .backgroundColor($r('app.color.orca_chat_panel'))
        .borderRadius(AppRadius.SURFACE)
        .border({ width: 0.5, color: $r('app.color.orca_border') })
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private agentMailMessageView(row: ChatRow, sender: ChatAgentSenderInfo) {
    Column({ space: AppSpacing.XSM }) {
      Column({ space: AppSpacing.XS }) {
        Row({ space: AppSpacing.SM }) {
          if (row.deliveryFailed) {
            SymbolGlyph($r('sys.symbol.exclamationmark_triangle_fill'))
              .fontSize(AppIconSize.MD)
              .fontColor([$r('app.color.orca_destructive')])
          } else if (row.taskHeading) {
            SymbolGlyph(AppIcons.ITEMS)
              .fontSize(AppIconSize.MD)
              .fontColor([appAccent.accent])
          } else if (
            resolveAgentMailIconKind(
              Boolean(row.peerBotAvatar),
              row.messageCategory === 'handoff',
              Boolean(sender.isBot || row.peerBotId),
              Boolean(sender.agent && resolveAgentIcon(sender.agent) !== undefined)
            ) === 'bot_avatar'
          ) {
            BotAvatarView({
              avatarUri: row.peerBotAvatar,
              avatarSize: AppIconSize.XL
            })
          } else if (
            resolveAgentMailIconKind(
              Boolean(row.peerBotAvatar),
              row.messageCategory === 'handoff',
              Boolean(sender.isBot || row.peerBotId),
              Boolean(sender.agent && resolveAgentIcon(sender.agent) !== undefined)
            ) === 'handoff'
          ) {
            SymbolGlyph($r('sys.symbol.arrow_up_right'))
              .fontSize(AppIconSize.MD)
              .fontColor([appAccent.accent])
          } else if (
            resolveAgentMailIconKind(
              Boolean(row.peerBotAvatar),
              row.messageCategory === 'handoff',
              Boolean(sender.isBot || row.peerBotId),
              Boolean(sender.agent && resolveAgentIcon(sender.agent) !== undefined)
            ) === 'agent_brand'
          ) {
            AgentBrandIcon({
              agentId: sender.agent,
              iconSize: AppIconSize.LG,
              iconRadius: 5
            })
          } else if (
            resolveAgentMailIconKind(
              Boolean(row.peerBotAvatar),
              row.messageCategory === 'handoff',
              Boolean(sender.isBot || row.peerBotId),
              Boolean(sender.agent && resolveAgentIcon(sender.agent) !== undefined)
            ) === 'bot_fallback'
          ) {
            PodPilotIcon({
              iconId: 'bot_ext',
              iconSize: AppIconSize.MD,
              iconColor: appAccent.accent
            })
          } else {
            PodPilotIcon({
              iconId: 'agent_working',
              iconSize: AppIconSize.MD,
              iconColor: appAccent.accent
            })
          }

          Flex({
            wrap: FlexWrap.Wrap,
            alignItems: ItemAlign.Center,
            space: { main: LengthMetrics.vp(AppSpacing.XSM), cross: LengthMetrics.vp(AppSpacing.XS) }
          }) {
            if (row.deliveryFailed) {
              Text(this.notSentToLabel(row.peerBotName || sender.name || row.agentFromName || 'Bot'))
                .fontSize($r('app.float.orca_footnote_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_destructive'))
                .constraintSize({ minWidth: 0, maxWidth: '100%' })
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            } else if (row.taskHeading) {
              Text(row.taskHeading)
                .fontSize($r('app.float.orca_badge_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor(appAccent.token)
                .backgroundColor(appAccent.tokenBg)
                .borderRadius(AppRadius.PILL)
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              Text(row.peerBotName || sender.name || row.agentFromName || 'Task')
                .fontSize($r('app.float.orca_footnote_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_foreground'))
                .constraintSize({ minWidth: 0, maxWidth: '100%' })
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            } else {
              Text(row.peerBotName || sender.name || row.agentFromName || 'Agent')
                .fontSize($r('app.float.orca_footnote_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_foreground'))
                .constraintSize({ minWidth: 0, maxWidth: '100%' })
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }

            if (row.peerHostLabel || sender.host) {
              Text(row.peerHostLabel || sender.host)
                .fontSize($r('app.float.orca_badge_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .backgroundColor($r('app.color.orca_composer_control'))
                .borderRadius(AppRadius.MARK)
                .padding({ left: AppSpacing.XSM, right: AppSpacing.XSM, top: 2, bottom: 2 })
                .maxLines(1)
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }

            if (row.deliveryFailed && row.deliveryFailureReason) {
              Text(row.deliveryFailureReason)
                .fontSize($r('app.float.orca_badge_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_destructive'))
                .backgroundColor($r('app.color.orca_diff_deleted_bg'))
                .borderRadius(AppRadius.PILL)
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .maxLines(1)
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            } else if (sender.relation) {
              Text(sender.relation)
                .fontSize($r('app.float.orca_badge_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor(appAccent.accent)
                .backgroundColor($r('app.color.orca_accent'))
                .borderRadius(AppRadius.PILL)
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)
            }
          }
          .layoutWeight(1)
          .constraintSize({ minWidth: 0 })

          if (row.timestampLabel) {
            Text(row.timestampLabel)
              .fontSize($r('app.float.orca_badge_size'))
              .fontColor($r('app.color.orca_text_tertiary'))
              .maxFontScale(AppTypography.MAX_CHROME_SCALE)
          }

          SymbolGlyph(this.expandedEvent ? AppIcons.CHEVRON_DOWN : AppIcons.CHEVRON_RIGHT)
            .fontSize(AppIconSize.SM)
            .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
            .fontColor([$r('app.color.orca_muted')])
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (!this.expandedEvent && row.text.trim().length > 0) {
          Text(this.masked(row.text).replace(/\s+/g, ' ').trim())
            .width('100%')
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding({ left: 26 })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 40 })
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
      .backgroundColor(row.deliveryFailed ? $r('app.color.orca_diff_deleted_bg') : $r('app.color.orca_chat_panel'))
      .borderRadius(AppRadius.SURFACE)
      .border({
        width: 0.5,
        color: row.deliveryFailed ? $r('app.color.orca_destructive') : $r('app.color.orca_border')
      })
      .stateStyles({
        normal: { .backgroundColor(row.deliveryFailed ? $r('app.color.orca_diff_deleted_bg') : $r('app.color.orca_chat_panel')) },
        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
      .hoverEffect(HoverEffect.Highlight)
      .accessibilityGroup(true)
      .onClick(() => {
        systemKits.haptics.impact('selection');
        this.expandedEvent = !this.expandedEvent;
      })

      if (this.expandedEvent && row.text.trim().length > 0) {
        MarkdownMessageView({
          content: this.assistantMarkdownText(row),
          isDark: this.isDark,
          fontSize: 14,
          role: 'assistant',
          showBubble: true,
          isBot: sender.isBot,
          quoteEnabled: true,
          enableVisuals: this.loadVisual !== null,
          visualScopeKey: this.visualScopeKey,
          loadVisual: this.loadVisual,
          peekVisual: this.peekVisual,
          onCopyCode: (code: string) => this.onCopyText(code, t('session.screen.codeCopied')),
          onShareCode: (code: string, lang: string) => this.onShareCode(code, lang),
          onOpenLink: (url: string) => this.onOpenLink(url),
          onQuoteText: (selected: string) =>
            this.onQuoteReply({ text: selected, sourceLabel: sender.name || this.quoteSourceLabel(row), rowId: row.id })
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private systemMessageView() {
    if (this.liveRow.botItemNote && !this.liveRow.botItemNote.isOwnerComment) {
      this.botItemNoteCardView(this.liveRow.botItemNote)
    } else if (this.liveRow.messageCategory === 'automation') {
      this.scheduledRunRowView(this.liveRow)
    } else if (this.liveRow.messageCategory === 'compaction') {
      Row({ space: AppSpacing.SM }) {
        Divider()
          .layoutWeight(1)
          .color($r('app.color.orca_border'))
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.info_circle'))
            .fontSize(AppIconSize.XS)
            .fontColor([$r('app.color.orca_muted')])
          Text(this.masked(this.liveRow.text))
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
            .flexShrink(1)
            .constraintSize({ minWidth: 0 })
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .constraintSize({ maxWidth: '78%' })
        .padding({ left: 10, right: 10, top: AppSpacing.XS, bottom: AppSpacing.XS })
        .backgroundColor($r('app.color.orca_panel'))
        .borderRadius(AppRadius.PILL)
        .border({ width: 0.5, color: $r('app.color.orca_border') })
        Divider()
          .layoutWeight(1)
          .color($r('app.color.orca_border'))
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    } else if (this.liveRow.messageCategory === 'heartbeat') {
      Row({ space: AppSpacing.XSM }) {
        SymbolGlyph($r('sys.symbol.heart'))
          .fontSize(AppIconSize.SM)
          .fontColor([$r('app.color.orca_muted')])
        Text(this.masked(this.liveRow.text) || t('session.screen.nothingToReport'))
          .fontSize($r('app.float.orca_meta_size'))
          .fontColor($r('app.color.orca_muted'))
          .flexShrink(1)
          .constraintSize({ minWidth: 0 })
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .constraintSize({ maxWidth: '100%' })
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: 5, bottom: 5 })
      .backgroundColor($r('app.color.orca_panel'))
      .borderRadius(AppRadius.PILL)
      .border({ width: 0.5, color: $r('app.color.orca_border') })
      .alignItems(VerticalAlign.Center)
    } else if (this.liveRow.messageCategory === 'plan') {
      Column({ space: AppSpacing.SM }) {
        Row({ space: AppSpacing.XSM }) {
          SymbolGlyph($r('sys.symbol.doc_text'))
            .fontSize(AppIconSize.MD)
            .fontColor([appAccent.accent])
          Text(t('session.screen.plan'))
            .fontSize($r('app.float.orca_footnote_size'))
            .fontWeight(FontWeight.Bold)
            .fontColor(appAccent.accent)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.planChecklistSteps(this.liveRow).length > 0) {
          this.acpPlanChecklistView(this.liveRow.id, this.planChecklistSteps(this.liveRow))
        } else {
          MarkdownMessageView({
            content: this.masked(this.liveRow.text),
            isDark: this.isDark,
            fontSize: 14,
            role: 'plan',
            showBubble: false,
            quoteEnabled: true,
            onOpenLink: (url: string) => this.onOpenLink(url),
            onQuoteText: (selected: string) =>
              this.onQuoteReply({ text: selected, sourceLabel: this.quoteSourceLabel(this.liveRow), rowId: this.liveRow.id })
          })
        }
      }
      .width('100%')
      .padding(14)
      .backgroundColor($r('app.color.orca_card'))
      .borderRadius(AppRadius.CARD)
      .border({ width: 0.5, color: appAccent.accent })
      .alignItems(HorizontalAlign.Start)
    } else {
      Row({ space: AppSpacing.SM }) {
        SymbolGlyph(systemCategorySymbol(this.liveRow))
          .fontSize(AppIconSize.MD)
          .fontColor([systemCategoryColor(this.liveRow)])
          .margin({ top: AppSpacing.XXS })
        Text(this.masked(this.liveRow.text))
          .layoutWeight(1)
          .fontSize($r('app.float.orca_meta_size'))
          .lineHeight(18)
          .fontColor(
            this.liveRow.messageCategory === 'error'
              ? $r('app.color.orca_destructive')
              : (this.liveRow.messageCategory === 'warning' ? $r('app.color.orca_foreground') : $r('app.color.orca_muted'))
          )
          .copyOption(CopyOptions.LocalDevice)
      }
      .width('100%')
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
      .backgroundColor($r('app.color.orca_panel'))
      .borderRadius(AppRadius.SURFACE)
      .border({
        width: 0.5,
        color: this.liveRow.messageCategory === 'error'
          ? $r('app.color.orca_destructive')
          : (this.liveRow.messageCategory === 'warning' ? $r('app.color.orca_question') : $r('app.color.orca_border'))
      })
      .alignItems(VerticalAlign.Top)
    }
  }

  @Builder
  private assistantMessageView() {
    if (this.liveRow.agentSender && (this.liveRow.messageCategory === 'agent-mail' || this.liveRow.messageCategory === 'handoff')) {
      this.agentMailMessageView(this.liveRow, this.liveRow.agentSender)
    } else {
      Column({ space: AppSpacing.SM }) {
        if (
          this.showSenderHeader &&
          hasAssistantSenderHeader(
            this.activeBot,
            this.sessionAgent,
            this.liveRow.agentFromName ?? '',
            this.liveRow.messageCategory,
            this.liveRow.subagentOwner ?? ''
          )
        ) {
          chatAssistantSenderHeader(
            this.activeBot,
            this.sessionAgent,
            this.liveRow.agentFromName ?? '',
            this.liveRow.messageCategory,
            this.liveRow.subagentOwner ?? '',
            Boolean(this.liveRow.peerBotId) || (this.liveRow.agentSender?.isBot === true)
          )
        }

        if (this.liveRow.botItemNote && !this.liveRow.botItemNote.isOwnerComment) {
          this.botItemNoteCardView(this.liveRow.botItemNote)
        }

        if (!this.hideInlineWorkParts && this.liveRow.tools && this.liveRow.tools.length > 0) {
          if (!this.suppressInlineWorkSummary && !this.hasRunningTool(this.liveRow.tools) && (this.activeBot !== null || this.liveRow.tools.length > 1 || (this.liveRow.turnDurationMs ?? 0) > 0)) {
            Column({ space: 0 }) {
              Row({ space: AppSpacing.XSM }) {
                Text(
                  (this.liveRow.turnDurationMs ?? 0) > 0
                    ? this.workedForLabel(this.liveRow.turnDurationMs ?? 0)
                    : this.ranToolsLabel(this.liveRow.tools.length)
                )
                  .fontSize($r('app.float.orca_footnote_size'))
                  .lineHeight($r('app.float.orca_footnote_line'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_muted'))
                SymbolGlyph(this.expandedWorkTools ? AppIcons.CHEVRON_DOWN : AppIcons.CHEVRON_RIGHT)
                  .fontSize(TRANSCRIPT_CHEVRON_SIZE)
                  .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                  .fontColor([$r('app.color.orca_muted')])
              }
              .constraintSize({ minHeight: 32 })
              .padding({ left: AppSpacing.XS, right: AppSpacing.SM })
              .borderRadius(AppRadius.TILE)
              .alignItems(VerticalAlign.Center)
              .hoverEffect(HoverEffect.Highlight)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .onClick(() => {
                systemKits.haptics.impact('selection');
                this.expandedWorkTools = !this.expandedWorkTools;
              })

              if (this.expandedWorkTools) {
                Divider()
                  .color($r('app.color.orca_separator'))
                  .strokeWidth(0.5)
                  .margin({ top: 10, bottom: 10 })
              }

              if (this.expandedWorkTools) {
                Column({ space: AppSpacing.XSM }) {
                  ForEach(this.liveRow.tools, (tool: ChatToolItem, toolIdx: number) => {
                    this.toolCallCardView(this.liveRow.id, tool, toolIdx)
                  }, (tool: ChatToolItem, toolIdx: number) => this.toolRenderKey(this.liveRow.id, tool, toolIdx))
                }
                .width('100%')
              }
            }
            .width('100%')
            .margin({ top: AppSpacing.SM })
            .alignItems(HorizontalAlign.Start)
          } else {
            Column({ space: AppSpacing.XSM }) {
              ForEach(this.liveRow.tools, (tool: ChatToolItem, toolIdx: number) => {
                this.toolCallCardView(this.liveRow.id, tool, toolIdx)
              }, (tool: ChatToolItem, toolIdx: number) => this.toolRenderKey(this.liveRow.id, tool, toolIdx))
            }
            .width('100%')
            .margin({ top: this.hasRunningTool(this.liveRow.tools) ? AppSpacing.SM : 0 })
          }
        }

        if (!this.hideInlineWorkParts && this.liveRow.subagents && this.liveRow.subagents.length > 0) {
          this.subagentGroupView(this.liveRow.subagents, this.liveRow.id)
        }

        if (!this.hideInlineWorkParts && this.liveRow.backgroundTasks && this.liveRow.backgroundTasks.length > 0) {
          this.backgroundTaskListView(this.liveRow.backgroundTasks)
        }

        if (this.liveRow.isQuietNothingToReport) {
          Row({ space: AppSpacing.XSM }) {
            SymbolGlyph($r('sys.symbol.heart'))
              .fontSize(AppIconSize.SM)
              .fontColor([$r('app.color.orca_muted')])
            Text(t('session.screen.nothingToReport'))
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_muted'))
          }
          .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: 5, bottom: 5 })
          .backgroundColor($r('app.color.orca_panel'))
          .borderRadius(AppRadius.PILL)
          .border({ width: 0.5, color: $r('app.color.orca_border') })
          .alignItems(VerticalAlign.Center)
        } else if (this.liveRow.text.trim().length > 0) {
          MarkdownMessageView({
            content: this.assistantMarkdownText(this.liveRow),
            isDark: this.isDark,
            fontSize: this.chatFontSize,
            fontFamilyKind: this.chatFontFamily,
            lineSpacing: this.chatLineSpacing,
            role: this.liveRow.role,
            showBubble: true,
            isBot: this.activeBot !== null,
            quoteEnabled: true,
            enableVisuals: this.loadVisual !== null,
            visualScopeKey: this.visualScopeKey,
            loadVisual: this.loadVisual,
            peekVisual: this.peekVisual,
            onCopyCode: (code: string) => this.onCopyText(code, t('session.screen.codeCopied')),
            onShareCode: (code: string, lang: string) => this.onShareCode(code, lang),
            onOpenLink: (url: string) => this.onOpenLink(url),
            onQuoteText: (selected: string) =>
              this.onQuoteReply({ text: selected, sourceLabel: this.quoteSourceLabel(this.liveRow), rowId: this.liveRow.id })
          })

          if (this.showReplyActions) {
            Row({ space: 10 }) {
              Button({ type: ButtonType.Capsule }) {
                Row({ space: AppSpacing.XS }) {
                  SymbolGlyph($r('sys.symbol.doc_text_on_doc_text'))
                    .fontSize(AppIconSize.XS)
                    .fontColor([$r('app.color.orca_muted')])
                  Text(t('session.screen.copy'))
                    .fontSize($r('app.float.orca_badge_size'))
                    .fontColor($r('app.color.orca_muted'))
                }
                .alignItems(VerticalAlign.Center)
              }
              .height(26)
              .padding({ left: 10, right: 10 })
              .backgroundColor(Color.Transparent)
              .stateEffect(false)
              .stateStyles({
                normal: { .backgroundColor(Color.Transparent) },
                pressed: { .backgroundColor($r('app.color.orca_pressed')) }
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .onClick(() => {
                systemKits.haptics.impact('selection');
                this.onCopyText(this.assistantPlainText(this.liveRow), t('session.screen.replyCopied'));
              })
              Button({ type: ButtonType.Capsule }) {
                Row({ space: AppSpacing.XS }) {
                  SymbolGlyph($r('sys.symbol.arrowshape_turn_up_left'))
                    .fontSize(AppIconSize.XS)
                    .fontColor([$r('app.color.orca_muted')])
                  Text(t('session.markdown.quoteReply'))
                    .fontSize($r('app.float.orca_badge_size'))
                    .fontColor($r('app.color.orca_muted'))
                }
                .alignItems(VerticalAlign.Center)
              }
              .height(26)
              .padding({ left: 10, right: 10 })
              .backgroundColor(Color.Transparent)
              .stateEffect(false)
              .stateStyles({
                normal: { .backgroundColor(Color.Transparent) },
                pressed: { .backgroundColor($r('app.color.orca_pressed')) }
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .onClick(() => {
                systemKits.haptics.impact('selection');
                this.onQuoteReply({
                  text: this.assistantPlainText(this.liveRow),
                  sourceLabel: this.quoteSourceLabel(this.liveRow),
                  rowId: this.liveRow.id
                });
              })
              if (systemKits.speech.isAvailable() && this.assistantPlainText(this.liveRow).trim().length > 0) {
                Button({ type: ButtonType.Capsule }) {
                  Row({ space: AppSpacing.XS }) {
                    SymbolGlyph(this.speakingRowId === this.liveRow.id
                      ? $r('sys.symbol.stop_circle')
                      : $r('sys.symbol.speaker_wave_2'))
                      .fontSize(AppIconSize.XS)
                      .fontColor([this.speakingRowId === this.liveRow.id
                        ? appAccent.accent
                        : $r('app.color.orca_muted')])
                    Text(this.speakingRowId === this.liveRow.id
                      ? t('session.markdown.stopReading')
                      : t('session.markdown.readAloud'))
                      .fontSize($r('app.float.orca_badge_size'))
                      .fontColor(this.speakingRowId === this.liveRow.id
                        ? appAccent.accent
                        : $r('app.color.orca_muted'))
                  }
                  .alignItems(VerticalAlign.Center)
                }
                .height(26)
                .padding({ left: 10, right: 10 })
                .backgroundColor(Color.Transparent)
                .stateEffect(false)
                .stateStyles({
                  normal: { .backgroundColor(Color.Transparent) },
                  pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  systemKits.haptics.impact('selection');
                  void systemKits.speech.speak(this.liveRow.id, this.assistantPlainText(this.liveRow));
                })
              }
            }
            .padding({ left: AppSpacing.XS })
          }
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  build() {
    Column() {
      if (this.isFirstUnread) {
        chatUnreadBadgeDivider(this.breakpoint)
      }

      Column() {
        if (this.liveRow.harnessSwitch) {
          HarnessSwitchDivider({
            fromAgentId: this.liveRow.harnessSwitch.fromAgent,
            fromLabel: agentDisplayLabel(this.liveRow.harnessSwitch.fromAgent),
            toAgentId: this.liveRow.harnessSwitch.toAgent,
            toLabel: agentDisplayLabel(this.liveRow.harnessSwitch.toAgent),
            origin: this.liveRow.harnessSwitch.origin ?? '',
            timeLabel: formatHarnessSwitchTime(this.liveRow)
          })
        } else if (this.liveRow.role === 'user') {
          Column({ space: AppSpacing.XS }) {
            if (this.liveRow.askerLabel) {
              Row({ space: 5 }) {
                SymbolGlyph($r('sys.symbol.person_crop_circle_fill'))
                  .fontSize(AppIconSize.XS)
                  .fontColor([appAccent.accent])
                Text(this.liveRow.askerLabel)
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor($r('app.color.orca_muted'))
              }
              .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: AppSpacing.XXS, bottom: AppSpacing.XXS })
              .backgroundColor($r('app.color.orca_chat_panel'))
              .borderRadius(AppRadius.PILL)
            } else if (this.liveRow.botItemNote && this.liveRow.botItemNote.items.length > 0) {
              Row({ space: 5 }) {
                SymbolGlyph($r('sys.symbol.list_bullet_square'))
                  .fontSize(AppIconSize.XS)
                  .fontColor([appAccent.token])
                Text(
                  this.liveRow.botItemNote.items[0].number > 0
                    ? `#${this.liveRow.botItemNote.items[0].number} ${this.liveRow.botItemNote.items[0].title}`
                    : (this.liveRow.botItemNote.items[0].title || t('session.screen.itemFallback'))
                )
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor(appAccent.token)
                  .flexShrink(1)
                  .constraintSize({ minWidth: 0 })
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .constraintSize({ maxWidth: '100%' })
              .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: AppSpacing.XXS, bottom: AppSpacing.XXS })
              .backgroundColor(appAccent.tokenBg)
              .borderRadius(AppRadius.PILL)
              .onClick(() => this.onOpenBotItems())
            }
            MarkdownMessageView({
              content: this.masked(this.liveRow.text),
              isDark: this.isDark,
              fontSize: this.chatFontSize,
              fontFamilyKind: this.chatFontFamily,
              lineSpacing: this.chatLineSpacing,
              role: this.liveRow.role,
              showBubble: true,
              isBot: false,
              quoteEnabled: true,
              onCopyCode: (code: string) => this.onCopyText(code, t('session.screen.codeCopied')),
              onShareCode: (code: string, lang: string) => this.onShareCode(code, lang),
              onOpenLink: (url: string) => this.onOpenLink(url),
              onQuoteText: (selected: string) =>
                this.onQuoteReply({
                  text: selected,
                  sourceLabel: this.quoteSourceLabel(this.liveRow),
                  rowId: this.liveRow.id
                })
            })
            if (this.liveRow.pending) {
              Row({ space: 5 }) {
                AppActivityGlyph({ state: 'working', glyphSize: AppIconSize.XS })
                Text(t('session.screen.sending'))
                  .fontSize($r('app.float.orca_badge_size'))
                  .fontColor($r('app.color.orca_text_tertiary'))
                  .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              }
              .padding({ right: AppSpacing.XS })
              .alignItems(VerticalAlign.Center)
            }
          }
          .opacity(this.liveRow.pending ? 0.78 : 1)
          .width(
            markdownNeedsFullBubbleWidth(this.masked(this.liveRow.text))
              ? (this.compactWidth ? '94%' : '88%')
              : undefined
          )
          .constraintSize({ maxWidth: this.compactWidth ? '94%' : '88%' })
          .alignItems(HorizontalAlign.End)
        } else if (this.liveRow.role === 'reasoning') {
          if (!this.activeBot) {
            Column({ space: AppSpacing.SM }) {
              if (
                this.showSenderHeader &&
                hasAssistantSenderHeader(
                  this.activeBot,
                  this.sessionAgent,
                  this.liveRow.agentFromName ?? '',
                  this.liveRow.messageCategory,
                  this.liveRow.subagentOwner ?? ''
                )
              ) {
                chatAssistantSenderHeader(
                  this.activeBot,
                  this.sessionAgent,
                  this.liveRow.agentFromName ?? '',
                  this.liveRow.messageCategory,
                  this.liveRow.subagentOwner ?? '',
                  Boolean(this.liveRow.peerBotId) || (this.liveRow.agentSender?.isBot === true)
                )
              }
              this.thinkingRowView()
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
        } else if (this.liveRow.role === 'system') {
          this.systemMessageView()
        } else {
          this.assistantMessageView()
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
      .padding({
        left: this.compactWidth ? AppSpacing.MD : AppSpacing.LG,
        right: this.compactWidth ? AppSpacing.MD : AppSpacing.LG,
        top: this.liveRow.role === 'user' ? AppSpacing.SM : (this.isContinuation ? 0 : AppSpacing.SM),
        bottom: this.liveRow.role === 'user' ? AppSpacing.SM : 0
      })
      .alignItems(this.liveRow.role === 'user' ? HorizontalAlign.End : HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }
}
