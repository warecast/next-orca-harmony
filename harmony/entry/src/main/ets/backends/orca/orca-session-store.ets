import { DirectTransport } from '../../transport/direct-transport';
import {
  fillsLiveModelsFromCatalog,
  mergeCatalogIntoSessionModels,
  mergeEffortLists,
  needsCatalogEnrichment,
  resolveActiveModelEfforts,
  scoreCatalogRichness,
  SessionModelOptionPatch
} from '../../application/model-effort-options';
import { extractSessionIdFromPaneKey } from '../../application/relayed-route-extract';
import { util } from '@kit.ArkTS';
import { appLog } from '../../platform/diagnostic-log-service';
import { loadSessions, SessionTab, Workspace } from './services/agent-catalog-service';
import { BotGroupRoomMatch, isBotGroupMemberSession } from './services/bot-group-service';
import { readSessionPromptSnapshot } from './services/feed-action-service';
import {
  cancelChatTurn,
  ChatMessageCategory,
  ChatProjectionCache,
  ChatRow,
  ChatUsageLimitInfo,
  formatSessionFileReference,
  projectChatPageFromEntries,
  readChat,
  sendChat,
  UploadedSessionAttachment,
  uploadSessionAttachment
} from './services/chat-transcript';
import {
  filterOpenBotChats,
  loadBotChats,
  openBotHomeChat,
  resetBotHomeChat as resetBotHomeChatOnHost,
  startBotHomeChat,
  startBotSession
} from './services/home-catalog';
import { HostConnectionService } from './services/host-connection-service';
import {
  resolveWorkspaceConnectionId,
  uploadTerminalClipboardAttachment
} from './services/terminal-attachment-service';
import {
  buildTerminalAttachmentPasteWrites,
  TERMINAL_CLIPBOARD_UPLOAD_MAX_BYTES
} from '../../features/terminal/terminal-attachment-paste';
import { SendOutcome, SessionCommandService } from './services/session-command-service';
import {
  formatClientOperationId,
  OfflineSendItem,
  OfflineSendReplayOutcome,
  SessionOfflineSendQueue
} from '../../application/session-offline-send-queue';
import { conversationKey, livePrompt, SessionTurnStops } from '../../application/session-turn-handoff';
import { AgentSessionCreateOutcome, createAgentSessionOnHost } from './services/workspace-create-service';
import { t, tDynamic } from '../../i18n/harmony-i18n';
import {
  activeSessionTabOf,
  AGENT_SESSION_ATTACHMENT_MAX_BYTES,
  AGENT_SESSION_CONVERSATION_STOP_RUNTIME_CAPABILITY,
  AGENT_SESSION_QUEUE_BATCH_LIVE_V1_CAPABILITY,
  AGENT_SESSION_QUEUE_BATCH_METHOD,
  AGENT_SESSION_QUEUED_MESSAGE_DELETE_METHOD,
  AGENT_SESSION_QUEUED_MESSAGE_SEND_METHOD,
  AGENT_SESSION_QUEUED_MESSAGES_RESUME_METHOD,
  AGENT_SESSION_QUEUED_MESSAGES_RUNTIME_CAPABILITY,
  AGENT_SESSION_SET_TARGET_SELECTION_METHOD,
  AGENT_SESSION_STAGED_TARGET_SELECTION_V1_CAPABILITY,
  AGENT_SESSION_SWITCH_PROVIDER_V2_CAPABILITY,
  AGENT_SESSION_USAGE_LIMIT_PHONE_RESUME_V1_CAPABILITY,
  ApprovalCard,
  ApprovalChoice,
  approvalRequest,
  buildQueueBatchSendRequest,
  buildQueuedMessageDeleteRequest,
  buildQueuedMessageSendRequest,
  buildQueuedMessagesResumeRequest,
  buildTargetSelection,
  buildTargetSelectionSendRequest,
  canSendQueueBatchLive,
  ChatAgent,
  evaluateQueueBatchEligibility,
  formatQueueBatchBlockReason,
  HarmonyVisualImageLabels,
  HarmonyVisualReadResult,
  HarmonyVisualReadyResult,
  HarmonyVisualRpcResponse,
  HarmonyVisualRpcSource,
  MessageSendDetail,
  messageOutcome,
  messageRequest,
  messageSendDetail,
  ParsedUsageLimitContinue,
  parseUsageLimitContinueStatus,
  peekCachedVisual,
  QueueBatchEligibility,
  readHarmonyVisual,
  setTargetSelectionRequest,
  TargetSelectionPayload,
  usageLimitContinueMethod,
  usageLimitContinueRequest,
  BotChatEntry,
  chatAgents,
  conversationCommandRequest,
  createChatParams,
  createMobileNativeChatController,
  createMobileStructuredChatController,
  HomeRow,
  MessageAttachmentRef,
  MobileChatSubscriptionController,
  MobileNativeChatSnapshot,
  MobileStructuredChatSnapshot,
  MobileStructuredRejectedSubmission,
  QuestionAnswer,
  QuestionCard,
  questionRequest,
  setOptionRequest,
  workerCapability,
  workerFrame,
  workerParty
} from '../../mobile/orca-mobile';
import { DraftStore } from '../../persistence/draft-store';
import {
  buildTranscriptCacheKey,
  SessionTranscriptCache
} from '../../persistence/session-transcript-cache';
import {
  CachedTranscriptRow,
  compactTranscriptRowsForCache
} from '../../persistence/session-transcript-snapshot';
import { findNotificationPaneTab } from '../../notifications/notification-route';
import { PairedHost } from '../../persistence/host-store';
import { executeWithReconnectRetry } from '../../transport/logical-transport';
import { appLifecycleBus } from '../../transport/network-monitor';
import { AgentSessionCreateRequest, PickedAttachment, SystemKitsFacade } from '../../platform/contracts';
import { BotSettingsPatch } from './services/home-catalog';
import { readResult, RpcRefusal } from '../../protocol/reply-readers';
import { toRpcClientPort } from '../../transport/rpc-client-port-adapter';
import { BotDetailStore } from './orca-bot-detail-store';
import { CatalogStore } from './orca-catalog-store';
import {
  HarnessSwitchAgentOption,
  HarnessSwitchModelOption,
  HarnessSwitchTarget,
  HarnessSwitchUnavailableReason
} from '../../features/session/HarnessSwitchSheet';
import {
  QueuedMessageItem,
  QueuedMessageState
} from '../../features/session/QueuedMessagesCard';
import { isDemoModeEffective, isDemoShowcaseHostId } from '../../state/demo-mode-mask';
import {
  getDemoShowcaseChatPage,
  getDemoShowcaseSessionOptions,
  getDemoShowcaseSessions
} from '../../state/demo-showcase-data';
import { FeedStore } from './orca-feed-store';
import { SettingsState, StoreBridge } from '../../state/SettingsState';

const AGENT_SESSION_MODEL_EFFORT_DISCOVERY_CAPABILITY = 'agent-session.model-catalog.model-efforts.v1';

export interface SessionOptionItem {
  id: string;
  label: string;
  efforts?: string[];
  effortsKnown?: boolean;
  defaultEffort?: string;
}

export interface SessionContextUsage {
  usedTokens: number;
  maxTokens: number;
  percent: number;
}

export interface SessionOptionsState {
  models: SessionOptionItem[];
  efforts: string[];
  permissionModes: SessionOptionItem[];
  currentModel: string;
  currentEffort: string;
  currentPermissionMode: string;
  planFirst: boolean;
  contextUsage: SessionContextUsage | null;
  commands: string[];
}

interface OpenedCardPaneTarget {
  workspaceId: string;
  pane: string;
}

interface TranscriptSnapshotRowInput {
  id: string;
  role: string;
  category: string;
  text: string;
  timestamp: string;
  at: number;
  senderName?: string;
  status?: string;
  rich?: boolean;
}

interface CatalogQueryScope {
  label: string;
  params: Record<string, Object>;
}

@ObservedV2
export class SessionStore {
  readonly commands: SessionCommandService = new SessionCommandService();

  @Trace sessionOpening: boolean = false;
  @Trace sessions: SessionTab[] = [];
  @Trace creatingChat: boolean = false;
  @Trace creatingAgentSession: boolean = false;
  @Trace currentSession: SessionTab | null = null;
  @Trace chatMode: boolean = false;
  @Trace chat: ChatRow[] = [];
  @Trace chatFence: number = -1;
  @Trace chatHasOlder: boolean = false;
  @Trace chatLoadingEarlier: boolean = false;
  @Trace chatReadOnlyOffline: boolean = false;
  @Trace chatReadOnlyReason: string = '';
  @Trace chatReadOnlySavedAt: number = 0;
  @Trace approvals: ApprovalCard[] = [];
  @Trace questions: QuestionCard[] = [];
  @Trace workerCards: ApprovalCard[] = [];
  @Trace draft: string = '';
  @Trace sending: boolean = false;
  @Trace attachingTerminal: boolean = false;
  @Trace runningTurnId: string = '';
  @Trace stoppingTurn: boolean = false;
  @Trace terminalEpoch: number = 0;

  @Trace stagedTargetSelection: HarnessSwitchTarget | null = null;
  @Trace harnessSwitchBusy: boolean = false;
  @Trace harnessAgents: HarnessSwitchAgentOption[] = [];
  @Trace harnessInventoryFailed: boolean = false;

  @Trace queuedMessages: QueuedMessageItem[] = [];
  @Trace queueBatchRevision: string = '';
  @Trace queueBatchBlock: string = '';
  @Trace queuePaused: boolean = false;
  @Trace queueSendsNext: boolean = true;
  @Trace queueSendAllBusy: boolean = false;
  @Trace queueBusyItemId: string = '';
  @Trace queueBusyAction: string = '';
  @Trace queueEditingItemId: string = '';
  @Trace queueClearAllBusy: boolean = false;

  @Trace activeUsageLimit: ChatUsageLimitInfo | null = null;
  @Trace parsedUsageLimitContinue: ParsedUsageLimitContinue | null = null;
  @Trace usageLimitPending: boolean = false;
  @Trace usageLimitError: string = '';

  private lastQueueProbeAt: number = 0;
  private queueProbeInFlight: boolean = false;
  private explicitUsageLimitStatus: boolean = false;

  private readonly offlineSendQueue: SessionOfflineSendQueue = new SessionOfflineSendQueue();
  @Trace private serverQueuedMessages: QueuedMessageItem[] = [];
  @Trace private serverQueuePaused: boolean = false;
  @Trace private serverQueueSendsNext: boolean = true;
  private offlineEditingKey: string = '';

  private chatRevision: number = 0;
  private readonly turnStops: SessionTurnStops = new SessionTurnStops();

  private chatScope(): string {
    return conversationKey(this.catalogStore.currentHost?.id ?? '', this.currentSession?.providerId ?? '');
  }
  private chatTimer: number = -1;
  private chatController: MobileChatSubscriptionController | null = null;
  private chatConnectionUnsub: (() => void) | null = null;
  private chatPollingFallback: boolean = false;
  private chatPollPermanentFailure: boolean = false;
  private lastChatError: string = '';
  private chatPollFailures: number = 0;
  private workerStream: string = '';
  private workerHost: string = '';
  private sessionOpenToken: number = 0;
  private pendingUserMessages: Map<string, ChatRow[]> = new Map();

  private service: HostConnectionService | null = null;
  private drafts: DraftStore | null = null;
  private transcriptCache: SessionTranscriptCache | null = null;
  private lastOpenedCatalogRow: HomeRow | null = null;
  private lastOpenedCatalogRowPreserveBotSession: boolean = false;
  private lastOpenedCardPane: OpenedCardPaneTarget | null = null;
  private kits: SystemKitsFacade | null = null;
  private readonly settingsState: SettingsState;
  private readonly catalogStore: CatalogStore;
  private readonly feedStore: FeedStore;
  private readonly botDetailStore: BotDetailStore;
  private readonly bridge: StoreBridge;
  private openHostFn: (host: PairedHost) => Promise<void> = async () => {};

  constructor(
    settingsState: SettingsState,
    catalogStore: CatalogStore,
    feedStore: FeedStore,
    botDetailStore: BotDetailStore,
    bridge: StoreBridge
  ) {
    this.settingsState = settingsState;
    this.catalogStore = catalogStore;
    this.feedStore = feedStore;
    this.botDetailStore = botDetailStore;
    botDetailStore.onChatsLoaded = (hostId: string) => this.syncBotChatTitle(hostId);
    this.bridge = bridge;
    this.offlineSendQueue.setOnChange(() => this.syncQueuedMessagesView());
  }

  attachRuntime(
    service: HostConnectionService | null,
    drafts: DraftStore | null,
    kits: SystemKitsFacade | null,
    openHostFn: (host: PairedHost) => Promise<void>
  ): void {
    this.service = service;
    this.drafts = drafts;
    this.kits = kits;
    this.openHostFn = openHostFn;
  }

  attachTranscriptCache(cache: SessionTranscriptCache | null): void {
    this.transcriptCache = cache;
  }

  removeHostTranscriptCache(hostId: string): void {
    this.transcriptCache?.removeHost(hostId);
  }

  private resolveBotGroupRoomFn: ((hostId: string, sessionId: string) => Promise<BotGroupRoomMatch | null>) | null = null;

  attachBotGroupRoomResolver(
    resolver: (hostId: string, sessionId: string) => Promise<BotGroupRoomMatch | null>
  ): void {
    this.resolveBotGroupRoomFn = resolver;
  }

  async openGroupMemberRoom(hostId: string, sessionId: string): Promise<boolean> {
    if (!hostId || !sessionId || !this.resolveBotGroupRoomFn) {
      return false;
    }
    const room = await this.resolveBotGroupRoomFn(hostId, sessionId);
    if (room) {
      this.bridge.openRoute({
        kind: 'bot-group',
        hostId: room.group.hostId || hostId,
        groupId: room.group.id,
        executionHostId: room.group.executionHostId || undefined,
        threadId: room.threadId || undefined
      });
      return true;
    }
    this.bridge.setBanner(t('platform.state.sessionMissing'), true);
    return false;
  }

  private saveLiveTranscriptSnapshot(session: SessionTab | null, rows: ChatRow[]): void {
    if (!this.transcriptCache || !session || !session.providerId || this.chatReadOnlyOffline || rows.length === 0) {
      return;
    }
    const host = this.catalogStore.currentHost;
    if (!host || (isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(host.id))) {
      return;
    }
    const workspaceId = this.catalogStore.selectedWorkspace ?? '';
    const executionHostId = this.catalogStore.selectedExecutionHost ||
      this.catalogStore.resolveExecutionHostForWorkspace(host.id, workspaceId);
    const compactRows = compactTranscriptRowsForCache(
      rows.map(
        (r: ChatRow): TranscriptSnapshotRowInput => ({
          id: r.id,
          role: r.role,
          category: r.messageCategory ?? r.role,
          text: r.text,
          timestamp: r.timestamp ?? '',
          at: r.timestampMs ?? 0,
          senderName: r.agentFromName,
          status: r.categoryDetail,
          rich: r.hasRichContent
        })
      )
    );
    if (compactRows.length === 0) {
      return;
    }
    this.transcriptCache.scheduleSave({
      key: buildTranscriptCacheKey(host.id, executionHostId, session.providerId),
      savedAt: Date.now(),
      title: session.title || 'Chat',
      workspaceId,
      hostId: host.id,
      executionHostId,
      sessionId: session.providerId,
      rows: compactRows
    });
  }

  private tryOpenReadOnlySnapshot(
    host: PairedHost,
    executionHostId: string,
    workspaceId: string,
    sessionId: string,
    title: string,
    reasonMessage: string,
    paneKey: string,
    agent: string
  ): boolean {
    const snap = sessionId && this.transcriptCache
      ? this.transcriptCache.loadSnapshot(host.id, executionHostId, sessionId)
      : null;
    this.stopChat();
    this.catalogStore.currentHost = host;
    this.catalogStore.selectedWorkspace = workspaceId || snap?.workspaceId || '';
    this.catalogStore.selectedExecutionHost = executionHostId || snap?.executionHostId || '';
    const effectiveSessionId = sessionId || snap?.sessionId || '';
    const resolvedPane = paneKey || (effectiveSessionId ? ('chat:' + effectiveSessionId) : ('offline:' + workspaceId));
    const offlineTab = new SessionTab(
      resolvedPane,
      title || snap?.title || 'Chat',
      '',
      'offline',
      agent,
      effectiveSessionId,
      '',
      resolvedPane
    );
    this.sessions = [offlineTab];
    this.currentSession = offlineTab;
    this.chatMode = true;
    this.syncQueuedMessagesView();
    this.chatFence = -1;
    this.chatHasOlder = false;
    this.chatLoadingEarlier = false;
    this.sessionOpening = false;
    this.chatReadOnlyOffline = true;
    this.chatReadOnlyReason = reasonMessage;
    this.chatReadOnlySavedAt = snap?.savedAt ?? 0;
    this.chat = (snap?.rows ?? []).map((item: CachedTranscriptRow): ChatRow => ({
      id: item.id,
      role: item.role,
      text: item.text,
      timestamp: item.timestamp,
      timestampMs: item.at > 0 ? item.at : undefined,
      hasRichContent: item.rich,
      agentFromName: item.senderName,
      messageCategory: item.category as ChatMessageCategory,
      categoryDetail: item.status
    }));
    this.bridge.clearBanner();
    this.bridge.notifyChatStream();
    this.bridge.notifyImmediate('all');
    return true;
  }

  async retryReadOnlySession(): Promise<boolean> {
    const host = this.catalogStore.currentHost;
    if (!host || !this.service) {
      return false;
    }
    this.sessionOpening = true;
    this.bridge.notify();
    try {
      if (!this.catalogStore.connectedIds.includes(host.id)) {
        await this.openHostFn(host);
      }
      if (this.catalogStore.connectedIds.includes(host.id)) {
        await this.service.refresh(host.id).catch(() => {});
      }
    } catch {
      // Fall through to open attempt, which will keep or update read-only state.
    }
    if (this.lastOpenedCatalogRow) {
      return await this.openCatalogRow(
        this.lastOpenedCatalogRow,
        this.lastOpenedCatalogRowPreserveBotSession
      );
    }
    if (this.lastOpenedCardPane) {
      return await this.openCardPane(this.lastOpenedCardPane.workspaceId, this.lastOpenedCardPane.pane);
    }
    this.sessionOpening = false;
    this.bridge.notify();
    return false;
  }

  getWorkerHost(): string {
    return this.workerHost;
  }

  openSessionTabs(): SessionTab[] {
    return this.sessions.filter(
      (tab: SessionTab) => tab.raw['closed'] !== true && tab.raw['isClosed'] !== true && tab.raw['archived'] !== true
    );
  }

  openTabCount(): number {
    const open = this.openSessionTabs();
    return Math.max(open.length, this.currentSession ? 1 : 0);
  }

  activeBotTabCount(fallbackSessionId?: string): number {
    const openIds: string[] = [];
    for (const tab of this.openSessionTabs()) {
      const sid = tab.providerId || tab.id;
      if (sid && !openIds.includes(sid)) {
        openIds.push(sid);
      }
    }
    if (fallbackSessionId && openIds.length === 0) {
      openIds.push(fallbackSessionId);
    }
    return Math.max(openIds.length, this.currentSession ? 1 : 0);
  }

  private extractSessionIdFromPane(pane: string): string {
    return extractSessionIdFromPaneKey(pane);
  }

  private sessionClient(hostId: string, executionHost?: string): DirectTransport {
    const resolved = executionHost !== undefined
      ? executionHost
      : this.catalogStore.effectiveExecutionHostForWorkspace(hostId, this.catalogStore.selectedWorkspace);
    return this.service!.scopedClient(hostId, resolved);
  }

  private trySessionClient(hostId: string, executionHost?: string): DirectTransport | null {
    if (!this.service) {
      return null;
    }
    const resolved = executionHost !== undefined
      ? executionHost
      : this.catalogStore.effectiveExecutionHostForWorkspace(hostId, this.catalogStore.selectedWorkspace);
    return this.service.tryScopedClient(hostId, resolved);
  }

  private resolveBotExecutionHost(hostId: string, botId: string): string {
    const hostBots = this.catalogStore.hostBotsByHost.get(hostId) ?? [];
    const match = hostBots.find((row: HomeRow) => row.botId === botId);
    if (match?.executionHostId) {
      return match.executionHostId;
    }
    if (this.botDetailStore.activeBotHostId === hostId && this.botDetailStore.activeBotId === botId) {
      return this.botDetailStore.activeBotExecutionHost;
    }
    return '';
  }

  private findBotMatchForSession(hostId: string, workspaceId: string, pane: string): HomeRow | undefined {
    const hostBots = this.catalogStore.hostBotsByHost.get(hostId) ?? this.feedStore.feedBots;
    return hostBots.find((b: HomeRow) =>
      (b.hostId === hostId || !b.hostId) &&
      (
        (workspaceId && (b.workspace === workspaceId || b.botId === workspaceId)) ||
        (pane && (b.pane === pane || b.botSession === pane || ('chat:' + (b.botSession ?? '')) === pane))
      )
    );
  }

  async openCardPane(workspaceId: string, pane: string, onEmpty?: (workspace: Workspace) => void): Promise<boolean> {
    const hostId = this.catalogStore.currentHost?.id;
    if (hostId && isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(hostId)) {
      const tabs = getDemoShowcaseSessions(workspaceId, this.settingsState.language);
      const tab = pane
        ? (findNotificationPaneTab(tabs, pane) ?? activeSessionTabOf(tabs))
        : activeSessionTabOf(tabs);
      if (tab) {
        this.botDetailStore.clearActiveBotState();
        this.sessions = tabs;
        this.catalogStore.selectedWorkspace = workspaceId;
        this.catalogStore.selectedExecutionHost = '';
        this.prepareSession(tab);
        return true;
      }
      return false;
    }
    if (!hostId || !this.service) {
      return false;
    }
    const workspace = this.catalogStore.workspaces.find((item: Workspace) => item.id === workspaceId);
    const botMatch = this.findBotMatchForSession(hostId, workspaceId, pane);
    const extractedId = this.extractSessionIdFromPane(pane);
    if (hostId && isBotGroupMemberSession(extractedId)) {
      await this.openGroupMemberRoom(hostId, extractedId);
      return false;
    }
    if (!workspace && !botMatch && !extractedId) {
      return false;
    }
    const resolvedExecutionHost =
      this.catalogStore.resolveExecutionHostForWorkspace(hostId, workspaceId) ||
      this.catalogStore.workspaceExecutionHost(workspace) ||
      botMatch?.executionHostId ||
      '';
    this.catalogStore.selectedExecutionHost = resolvedExecutionHost;
    const matchedBotId = botMatch?.botId ?? '';
    this.lastOpenedCardPane = { workspaceId, pane };
    if (!botMatch || !matchedBotId) {
      this.botDetailStore.clearActiveBotState();
    } else if (this.botDetailStore.activeBotId !== matchedBotId || this.botDetailStore.activeBotHostId !== hostId) {
      this.botDetailStore.activeBotHostId = hostId;
      this.botDetailStore.activeBotExecutionHost = resolvedExecutionHost;
      this.botDetailStore.activeBotId = matchedBotId;
      this.botDetailStore.activeBotRow = botMatch;
      void this.botDetailStore.loadBotDetail(hostId, matchedBotId);
    }
    const unavailableMsg = resolvedExecutionHost
      ? this.catalogStore.unavailableMessageForExecutionHost(hostId, resolvedExecutionHost)
      : '';
    if (unavailableMsg) {
      const host = this.catalogStore.hosts.find((item: PairedHost) => item.id === hostId);
      const firstAgent = workspace?.agents[0];
      const offlineSessionId = extractedId || botMatch?.botSession ||
        (firstAgent ? (firstAgent.botSession || this.extractSessionIdFromPane(firstAgent.pane)) : '');
      if (host) {
        return this.tryOpenReadOnlySnapshot(
          host,
          resolvedExecutionHost,
          workspaceId,
          offlineSessionId,
          botMatch?.title || firstAgent?.title || workspace?.name || 'Chat',
          unavailableMsg,
          pane || firstAgent?.pane || '',
          botMatch?.botAgent || firstAgent?.agentType || ''
        );
      }
    }
    this.bridge.clearBanner();
    try {
      let tabs: SessionTab[] = [];
      try {
        tabs = await loadSessions(this.sessionClient(hostId, resolvedExecutionHost), workspaceId, resolvedExecutionHost);
      } catch (error) {
        if (!extractedId && !botMatch?.botSession) {
          if (this.catalogStore.currentHost?.id === hostId) {
            this.bridge.setBanner((error as Error).message, true);
          }
          return false;
        }
      }
      if (this.catalogStore.currentHost?.id !== hostId) {
        return false;
      }
      const tab = pane
        ? findNotificationPaneTab(tabs, pane)
        : activeSessionTabOf(tabs);
      if (tab) {
        this.sessions = tabs;
        this.catalogStore.selectedWorkspace = workspaceId;
        this.prepareSession(tab);
        return true;
      }

      const fallbackSessionId = extractedId || botMatch?.botSession || '';
      if (fallbackSessionId && (botMatch || extractedId)) {
        const paneKey = pane || ('chat:' + fallbackSessionId);
        const title = botMatch?.title || workspace?.name || 'Chat';
        const agent = botMatch?.botAgent || '';
        const botTab = new SessionTab(paneKey, title, '', '', agent, fallbackSessionId, '', paneKey);
        this.catalogStore.selectedWorkspace = workspaceId || botMatch?.workspace || '';
        this.sessions = [botTab];
        this.prepareSession(botTab);
        return true;
      }

      if (!pane && workspace && onEmpty && !botMatch && workspace.raw['isArchived'] !== true) {
        onEmpty(workspace);
        return false;
      }
      this.bridge.setBanner(
        pane ? t('platform.state.sessionMissing') : t('platform.state.workspaceNoTabs'),
        true
      );
      return false;
    } catch (error) {
      this.bridge.setBanner((error as Error).message, true);
      return false;
    }
  }

  private bindBotRow(hostId: string, row: HomeRow): void {
    const bot = this.botDetailStore;
    const sameBot = bot.activeBotHostId === hostId && bot.activeBotId === row.botId;
    bot.activeBotHostId = hostId;
    bot.activeBotExecutionHost = row.executionHostId ?? '';
    bot.activeBotId = row.botId ?? '';
    bot.activeBotRow = row;
    if (row.botId && (!sameBot || !bot.botDetailLoading)) {
      void bot.loadBotDetail(hostId, row.botId);
    }
  }

  async openCatalogRow(row: HomeRow, preserveBotSession: boolean = false): Promise<boolean> {
    const hostId = row.hostId || this.catalogStore.catalogHost || this.catalogStore.currentHost?.id || '';
    const host = this.catalogStore.hosts.find((item: PairedHost) => item.id === hostId);
    if (!host) {
      return false;
    }
    this.lastOpenedCatalogRow = row;
    this.lastOpenedCatalogRowPreserveBotSession = preserveBotSession;
    this.lastOpenedCardPane = null;
    let resolvedBotSession = row.botSession || this.extractSessionIdFromPane(row.pane);
    if (isBotGroupMemberSession(resolvedBotSession)) {
      await this.openGroupMemberRoom(host.id, resolvedBotSession);
      return false;
    }
    if (!row.workspace && !resolvedBotSession && !row.botId) {
      return false;
    }

    const resolvedExecutionHost = row.executionHostId ||
      this.catalogStore.resolveExecutionHostForWorkspace(host.id, row.workspace || '');
    if (!isDemoModeEffective(this.settingsState.demoModeEnabled) && resolvedExecutionHost) {
      const unavailableMsg = this.catalogStore.unavailableMessageForExecutionHost(host.id, resolvedExecutionHost);
      if (unavailableMsg) {
        return this.tryOpenReadOnlySnapshot(
          host,
          resolvedExecutionHost,
          row.workspace || '',
          resolvedBotSession,
          row.title || 'Chat',
          unavailableMsg,
          row.pane || '',
          row.botAgent || row.agentType || ''
        );
      }
    }
    const token = ++this.sessionOpenToken;
    const prevHostId = this.catalogStore.currentHost?.id ?? '';
    this.catalogStore.currentHost = host;
    this.catalogStore.selectedWorkspace = row.workspace || '';
    this.catalogStore.selectedExecutionHost = resolvedExecutionHost;
    if (!row.botId) {
      this.botDetailStore.clearActiveBotState();
    }

    const optimisticPaneKey = row.pane || (resolvedBotSession ? ('chat:' + resolvedBotSession) : ('bot:' + (row.botId || row.title || 'session')));
    const optimisticTab = new SessionTab(
      optimisticPaneKey,
      row.title || 'Chat',
      '',
      row.state || '',
      row.botAgent || row.agentType || '',
      resolvedBotSession,
      '',
      optimisticPaneKey
    );
    const isDirectChatTarget = Boolean(resolvedBotSession && (row.botSession || row.botId || this.extractSessionIdFromPane(row.pane)));
    const hostAlreadyReady = prevHostId === host.id && this.catalogStore.connectedIds.includes(host.id);

    if (isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(host.id)) {
      if (prevHostId !== host.id || !this.catalogStore.connectedIds.includes(host.id)) {
        await this.openHostFn(host);
      }
      if (row.botId) {
        this.bindBotRow(host.id, row);
        const sid = resolvedBotSession || ('demo-sess-bot-' + row.botId);
        const paneKey = 'chat:' + sid;
        const botTab = new SessionTab(
          paneKey,
          row.title || 'Bot',
          '',
          row.state || '',
          row.botAgent || row.agentType || '',
          sid,
          '',
          paneKey
        );
        this.catalogStore.selectedWorkspace = row.workspace || '';
        this.sessionOpening = false;
        this.sessions = [botTab];
        this.prepareSession(botTab);
        return true;
      }
      this.sessionOpening = false;
      return await this.openCardPane(row.workspace, row.pane);
    }

    if (isDirectChatTarget && hostAlreadyReady && (!row.botId || preserveBotSession)) {
      if (row.botId) {
        this.bindBotRow(host.id, row);
      }
      this.sessionOpening = false;
      this.sessions = [optimisticTab];
      this.prepareSession(optimisticTab);
      return true;
    }

    this.stopChat();
    this.sessions = [optimisticTab];
    this.currentSession = optimisticTab;
    this.chatMode = Boolean(row.botId || isDirectChatTarget);
    this.sessionOpening = true;
    this.bridge.notifyImmediate('all');

    try {
      if (prevHostId !== host.id || !this.catalogStore.connectedIds.includes(host.id)) {
        await this.openHostFn(host);
        if (token !== this.sessionOpenToken) {
          return false;
        }
        this.catalogStore.currentHost = host;
        this.catalogStore.selectedWorkspace = row.workspace || '';
        this.catalogStore.selectedExecutionHost = resolvedExecutionHost ||
          this.catalogStore.resolveExecutionHostForWorkspace(host.id, row.workspace || '');
      }
      const effectiveExecutionHost = this.catalogStore.selectedExecutionHost || resolvedExecutionHost ||
        this.catalogStore.resolveExecutionHostForWorkspace(host.id, row.workspace || '');
      if (row.botId && this.service && this.catalogStore.currentHost?.id === host.id) {
        this.bindBotRow(host.id, row);
        if (!preserveBotSession || !resolvedBotSession) {
          const client = this.sessionClient(host.id, effectiveExecutionHost);
          const opened = await openBotHomeChat(client, row.botId);
          if (token !== this.sessionOpenToken) {
            return false;
          }
          if (opened.sessionId) {
            resolvedBotSession = opened.sessionId;
          }
          if (!resolvedBotSession) {
            const chats = await loadBotChats(client, row.botId);
            if (token !== this.sessionOpenToken) {
              return false;
            }
            const openChats = filterOpenBotChats(chats);
            const homeChat = openChats.find((c: BotChatEntry) => c.home) ?? openChats[0] ?? chats[0];
            if (homeChat && homeChat.id) {
              resolvedBotSession = homeChat.id;
            } else {
              resolvedBotSession = await startBotHomeChat(client, row.botId);
              if (token !== this.sessionOpenToken) {
                return false;
              }
            }
          }
        }
      }
      if (token !== this.sessionOpenToken) {
        return false;
      }
      if (resolvedBotSession && this.catalogStore.currentHost?.id === host.id && (row.botSession || row.botId || this.extractSessionIdFromPane(row.pane))) {
        this.catalogStore.selectedWorkspace = row.workspace || '';
        this.catalogStore.selectedExecutionHost = effectiveExecutionHost;
        const paneKey = (row.botId && resolvedBotSession !== row.botSession)
          ? ('chat:' + resolvedBotSession)
          : (row.pane || ('chat:' + resolvedBotSession));
        const botTab = new SessionTab(paneKey, row.title || 'Bot', '', '', row.botAgent || row.agentType || '', resolvedBotSession, '', paneKey);
        this.sessionOpening = false;
        this.sessions = [botTab];
        this.prepareSession(botTab);
        return true;
      }
      const opened = await this.openCardPane(row.workspace, row.pane);
      if (token === this.sessionOpenToken) {
        this.sessionOpening = false;
        this.bridge.notifyImmediate('all');
      }
      return opened;
    } catch (error) {
      if (token === this.sessionOpenToken) {
        this.sessionOpening = false;
        const msg = (error as Error).message || '';
        const fallbackExecHost = resolvedExecutionHost || this.catalogStore.resolveExecutionHostForWorkspace(host.id, row.workspace || '');
        const hasOfflineSnap = resolvedBotSession && this.transcriptCache?.loadSnapshot(host.id, fallbackExecHost, resolvedBotSession) !== null;
        if (hasOfflineSnap || row.offline === true) {
          return this.tryOpenReadOnlySnapshot(
            host,
            fallbackExecHost,
            row.workspace || '',
            resolvedBotSession,
            row.title || 'Chat',
            msg || t('home.harmony.offline'),
            row.pane || '',
            row.botAgent || row.agentType || ''
          );
        }
        this.bridge.setBanner(msg, true);
      }
      return false;
    }
  }

  async createAgentSession(req: AgentSessionCreateRequest): Promise<boolean> {
    if (!this.service || !req.hostId || !req.worktreeId || this.creatingAgentSession) {
      return false;
    }
    this.creatingAgentSession = true;
    this.bridge.clearBanner();
    this.bridge.notify();
    try {
      const host = this.catalogStore.hosts.find((h: PairedHost) => h.id === req.hostId);
      if (!host) {
        return false;
      }
      if (!this.catalogStore.connectedIds.includes(req.hostId)) {
        await this.service.openHost(host);
      }
      const resolvedExecutionHost = this.catalogStore.resolveExecutionHostForWorkspace(req.hostId, req.worktreeId);
      const client = this.sessionClient(req.hostId, resolvedExecutionHost);
      const caps = this.service.capabilities.get(req.hostId) ?? [];
      const outcome: AgentSessionCreateOutcome = await createAgentSessionOnHost(
        client,
        req,
        this.settingsState.language,
        caps
      );
      this.catalogStore.currentHost = host;
      this.catalogStore.selectedExecutionHost = resolvedExecutionHost;
      this.catalogStore.setCurrentHostConnectionState(
        this.catalogStore.connectedIds.includes(host.id) ? 'connected' : this.catalogStore.connectionState
      );
      this.catalogStore.workspaces = this.catalogStore.hostCatalogs.get(host.id) ?? [];
      this.catalogStore.selectedWorkspace = outcome.worktreeId;
      if (!this.findBotMatchForSession(host.id, outcome.worktreeId, outcome.sessionTab.paneKey)) {
        this.botDetailStore.clearActiveBotState();
      }
      this.sessions = await loadSessions(client, outcome.worktreeId).catch(() => [outcome.sessionTab]);
      if (outcome.promptDelivered) {
        this.feedStore.beginUserLiveView(host, outcome.worktreeId, outcome.sessionTab);
      }
      this.prepareSession(outcome.sessionTab);
      this.kits?.haptics.notify('success');
      void this.service.refresh(host.id).catch(() => {});
      return true;
    } catch (error) {
      this.kits?.haptics.notify('error');
      this.bridge.setBanner((error as Error).message, true);
      return false;
    } finally {
      this.creatingAgentSession = false;
      this.bridge.notify();
    }
  }

  async createChat(workspaceId: string, agentIndex: number): Promise<boolean> {
    const agent = chatAgents[agentIndex]?.id ?? this.catalogStore.defaultAgentForHost(this.catalogStore.currentHost?.id ?? '');
    return await this.createChatByAgentId(workspaceId, agent);
  }

  async createChatByAgentId(workspaceId: string, agentId: string): Promise<boolean> {
    const host = this.catalogStore.currentHost;
    if (!host || this.creatingChat || !this.service) {
      return false;
    }
    this.creatingChat = true;
    this.catalogStore.selectedWorkspace = workspaceId;
    this.bridge.clearBanner();
    this.bridge.notify();
    const resolvedExecutionHost = this.catalogStore.effectiveExecutionHostForWorkspace(host.id, workspaceId);
    this.catalogStore.selectedExecutionHost = resolvedExecutionHost;
    const agent = (agentId || '').trim() || this.catalogStore.defaultAgentForHost(host.id);
    const id = util.generateRandomUUID();
    const client = this.sessionClient(host.id, resolvedExecutionHost);
    let submitted = false;
    try {
      const probe: Record<string, Object> = { 'agent': agent, 'worktree': 'id:' + workspaceId };
      const support = readResult(await client.request('agentSession.createSupport', probe));
      if (support['supported'] !== true) {
        throw new Error(t('platform.state.tuiModeOnly'));
      }
      submitted = true;
      const result = readResult(await client.request('agentSession.create', createChatParams(workspaceId, agent, id, util.generateRandomUUID())));
      const value = result['value'] as Record<string, Object>;
      if (result['ok'] !== true || value?.['sessionId'] !== id) {
        throw new Error(t('platform.state.sessionCreateUnconfirmed'));
      }
      const tabs = await loadSessions(client, workspaceId);
      this.sessions = tabs;
      const created = tabs.find((tab: SessionTab) => tab.providerId === id && !tab.terminal);
      if (!created) {
        throw new Error(t('platform.state.sessionListPending'));
      }
      if (!this.findBotMatchForSession(host.id, workspaceId, created.paneKey)) {
        this.botDetailStore.clearActiveBotState();
      }
      this.prepareSession(created);
      return true;
    } catch (error) {
      if (!submitted && error instanceof RpcRefusal && error.code === 'structured_agent_session_unsupported') {
        this.bridge.setBanner(t('platform.state.tuiModeOnly'), true);
        return false;
      }
      const suffix = submitted ? t('platform.state.refreshBeforeRetry') : '';
      this.bridge.setBanner((error as Error).message + suffix, true);
      return false;
    } finally {
      this.creatingChat = false;
      this.bridge.notify();
    }
  }

  async createTerminalTab(workspaceId: string): Promise<boolean> {
    const host = this.catalogStore.currentHost;
    if (!host || !this.service || !workspaceId) {
      return false;
    }
    const execHost = this.catalogStore.effectiveExecutionHostForWorkspace(host.id, workspaceId);
    const client = this.sessionClient(host.id, execHost);
    try {
      const params: Record<string, Object> = { 'worktree': workspaceId };
      try {
        await client.request('terminal.create', params);
      } catch {
        const altParams: Record<string, Object> = { 'worktreeId': workspaceId };
        await client.request('terminal.create', altParams);
      }
      const tabs = await loadSessions(client, workspaceId);
      this.sessions = tabs;
      const latestTerminal = tabs.slice().reverse().find((tab: SessionTab) => Boolean(tab.terminal));
      if (latestTerminal) {
        this.prepareSession(latestTerminal);
      } else {
        this.bridge.notifyImmediate('chat');
      }
      this.kits?.haptics.impact('light');
      return true;
    } catch (error) {
      this.bridge.setBanner((error as Error).message, true);
      return false;
    }
  }

  async createBrowserTab(workspaceId: string, url: string = 'http://localhost:3000'): Promise<boolean> {
    const host = this.catalogStore.currentHost;
    if (!host || !this.service || !workspaceId) {
      return false;
    }
    const execHost = this.catalogStore.effectiveExecutionHostForWorkspace(host.id, workspaceId);
    const client = this.sessionClient(host.id, execHost);
    try {
      const params: Record<string, Object> = {
        'worktree': workspaceId,
        'url': url
      };
      await client.request('browser.tabCreate', params);
      const tabs = await loadSessions(client, workspaceId);
      this.sessions = tabs;
      this.kits?.haptics.impact('light');
      this.bridge.notifyImmediate('chat');
      return true;
    } catch {
      return false;
    }
  }

  async createMarkdownNoteTab(workspaceId: string, title?: string): Promise<boolean> {
    const host = this.catalogStore.currentHost;
    if (!host || !this.service || !workspaceId) {
      return false;
    }
    const execHost = this.catalogStore.effectiveExecutionHostForWorkspace(host.id, workspaceId);
    const client = this.sessionClient(host.id, execHost);
    const cleaned = (title ?? '').trim().replace(/[^a-zA-Z0-9_\u4e00-\u9fa5-]+/g, '-');
    const stamp = Date.now().toString(36);
    const fileName = cleaned ? `${cleaned}.md` : `note-${stamp}.md`;
    const notePath = `notes/${fileName}`;
    const heading = (title ?? '').trim() || t('platform.state.newNoteTitle');
    try {
      const params: Record<string, Object> = {
        'worktree': workspaceId,
        'path': notePath,
        'content': `# ${heading}\n\n`
      };
      await client.request('files.createFile', params);
      const tabs = await loadSessions(client, workspaceId).catch(() => this.sessions);
      this.sessions = tabs;
      this.kits?.haptics.notify('success');
      this.bridge.notifyImmediate('all');
      return true;
    } catch (error) {
      this.bridge.setBanner((error as Error).message, true);
      return false;
    }
  }

  private openCreatedBotSessionTab(host: PairedHost, targetBotId: string, sessionId: string): void {
    const hostBots = this.catalogStore.hostBotsByHost.get(host.id) ?? [];
    const targetBotRow = hostBots.find((r: HomeRow) => r.botId === targetBotId)
      ?? this.botDetailStore.activeBotRow;
    this.botDetailStore.activeBotHostId = host.id;
    this.botDetailStore.activeBotId = targetBotId;
    if (targetBotRow) {
      this.botDetailStore.activeBotRow = targetBotRow;
    }
    const paneKey = 'chat:' + sessionId;
    const title = targetBotRow?.title || 'Bot';
    const agent = targetBotRow?.botAgent || '';
    const botTab = new SessionTab(paneKey, title, '', '', agent, sessionId, '', paneKey);
    const existingOpen = this.openSessionTabs().filter((tItem: SessionTab) => tItem.providerId !== sessionId);
    this.sessions = existingOpen.concat(botTab);
    this.prepareSession(botTab);
    void this.botDetailStore.loadBotDetail(host.id, targetBotId);
    this.kits?.haptics.impact('light');
  }

  async resetBotHomeChat(hostId: string, botId: string): Promise<boolean> {
    if (!this.service || !hostId || !botId) {
      return false;
    }
    const host = this.catalogStore.hosts.find((item: PairedHost) => item.id === hostId);
    if (!host) {
      return false;
    }
    try {
      const botExecHost = this.resolveBotExecutionHost(host.id, botId);
      if (this.catalogStore.currentHost?.id !== host.id || !this.catalogStore.connectedIds.includes(host.id)) {
        await this.openHostFn(host);
      }
      this.catalogStore.selectedExecutionHost = botExecHost;
      const client = this.sessionClient(host.id, botExecHost);
      const sessionId = await resetBotHomeChatOnHost(client, botId);
      if (!sessionId) {
        return false;
      }
      const hostBots = this.catalogStore.hostBotsByHost.get(host.id) ?? [];
      for (let i = 0; i < hostBots.length; i++) {
        if (hostBots[i].botId === botId) {
          hostBots[i].botSession = sessionId;
        }
      }
      if (this.botDetailStore.activeBotRow && this.botDetailStore.activeBotRow.botId === botId) {
        this.botDetailStore.activeBotRow.botSession = sessionId;
      }
      this.openCreatedBotSessionTab(host, botId, sessionId);
      void this.service.refresh(host.id).catch(() => {});
      return true;
    } catch (error) {
      this.bridge.setBanner((error as Error).message, true);
      return false;
    }
  }

  async createBotSideChat(hostId: string, botId: string, peerBotId?: string): Promise<boolean> {
    if (!this.service || !hostId || !botId) {
      return false;
    }
    const host = this.catalogStore.hosts.find((item: PairedHost) => item.id === hostId);
    if (!host) {
      return false;
    }
    try {
      const targetBotId = peerBotId || botId;
      const botExecHost = this.resolveBotExecutionHost(host.id, targetBotId);
      if (this.catalogStore.currentHost?.id !== host.id || !this.catalogStore.connectedIds.includes(host.id)) {
        await this.openHostFn(host);
      }
      this.catalogStore.selectedExecutionHost = botExecHost;
      const client = this.sessionClient(host.id, botExecHost);
      const sessionId = await startBotSession(client, targetBotId);
      if (!sessionId) {
        return false;
      }
      this.openCreatedBotSessionTab(host, targetBotId, sessionId);
      return true;
    } catch (error) {
      this.bridge.setBanner((error as Error).message, true);
      return false;
    }
  }

  async closeWorkspaceTab(hostId: string, worktreeId: string, tab: SessionTab): Promise<boolean> {
    const targetHostId = hostId || this.catalogStore.currentHost?.id || '';
    const targetWorktreeId = worktreeId || this.catalogStore.selectedWorkspace || '';
    if (!targetHostId || !tab) {
      return false;
    }
    const prevSessions = this.sessions.slice();
    const removedIdx = prevSessions.findIndex((item: SessionTab) =>
      item.id === tab.id || (Boolean(tab.providerId) && item.providerId === tab.providerId)
    );
    const nextSessions = prevSessions.filter((item: SessionTab) =>
      item.id !== tab.id && (!tab.providerId || item.providerId !== tab.providerId)
    );
    const wasCurrent = this.currentSession !== null && (
      this.currentSession.id === tab.id ||
      (Boolean(tab.providerId) && this.currentSession.providerId === tab.providerId)
    );

    this.sessions = nextSessions;
    if (wasCurrent) {
      const openNext = this.openSessionTabs();
      if (openNext.length > 0) {
        const pickIdx = Math.min(Math.max(0, removedIdx), openNext.length - 1);
        this.prepareSession(openNext[pickIdx]);
      } else {
        this.stopChat();
        this.currentSession = null;
      }
    }
    this.kits?.haptics.impact('light');
    this.bridge.notifyImmediate('all');

    if (this.service && this.catalogStore.connectedIds.includes(targetHostId)) {
      const execHost = this.catalogStore.effectiveExecutionHostForWorkspace(targetHostId, targetWorktreeId);
      const client = this.sessionClient(targetHostId, execHost);
      let closedRemotely = false;
      try {
        const params: Record<string, Object> = {
          'worktree': targetWorktreeId ? ('id:' + targetWorktreeId) : '',
          'tabId': tab.id
        };
        if (tab.paneKey) {
          params['paneKey'] = tab.paneKey;
        }
        await client.request('session.tabs.close', params);
        closedRemotely = true;
      } catch {
        // Fall back to terminal.close when tab is terminal-backed
      }
      if (!closedRemotely && tab.terminal) {
        try {
          const termParams: Record<string, Object> = { 'handle': tab.terminal };
          await client.request('terminal.close', termParams);
        } catch {
          // Best-effort remote close
        }
      }
      if (targetWorktreeId) {
        try {
          const refreshed = await loadSessions(client, targetWorktreeId);
          this.sessions = refreshed;
          this.bridge.notify('chat');
        } catch {
          // Keep optimistic list
        }
      }
    }
    return true;
  }

  async closeBotChatTab(hostId: string, botId: string, chatId: string): Promise<boolean> {
    const targetHostId = hostId || this.botDetailStore.activeBotHostId || this.catalogStore.currentHost?.id || '';
    const targetBotId = botId || this.botDetailStore.activeBotId || '';
    if (!targetHostId || !chatId) {
      return false;
    }
    const wasCurrent = this.currentSession !== null && (
      this.currentSession.providerId === chatId || this.currentSession.id === chatId
    );
    this.sessions = this.sessions.filter((item: SessionTab) =>
      item.providerId !== chatId && item.id !== chatId
    );
    if (wasCurrent) {
      const homeChat = this.botDetailStore.botDetailChats.find((c: BotChatEntry) => c.home && c.id !== chatId);
      const fallbackId = homeChat?.id || (this.botDetailStore.activeBotRow?.botSession && this.botDetailStore.activeBotRow.botSession !== chatId
        ? this.botDetailStore.activeBotRow.botSession
        : '');
      const remaining = this.openSessionTabs();
      if (remaining.length > 0) {
        this.prepareSession(remaining[0]);
      } else if (fallbackId) {
        const paneKey = 'chat:' + fallbackId;
        const homeTab = new SessionTab(
          paneKey,
          this.botDetailStore.activeBotRow?.title || 'Bot',
          '',
          '',
          this.botDetailStore.activeBotRow?.botAgent || '',
          fallbackId,
          '',
          paneKey
        );
        this.sessions = [homeTab];
        this.prepareSession(homeTab);
      } else {
        this.stopChat();
        this.currentSession = null;
      }
    }
    this.kits?.haptics.impact('light');
    this.bridge.notifyImmediate('all');

    if (this.service && this.catalogStore.connectedIds.includes(targetHostId)) {
      const client = this.sessionClient(targetHostId, this.resolveBotExecutionHost(targetHostId, targetBotId) || this.catalogStore.selectedExecutionHost);
      try {
        const params: Record<string, Object> = { 'sessionId': chatId };
        await client.request('agentSession.close', params);
      } catch {
        const botWorktree = targetBotId ? `bot:${targetBotId}` : '';
        if (botWorktree) {
          try {
            const fallbackParams: Record<string, Object> = {
              'worktree': botWorktree,
              'tabId': chatId
            };
            await client.request('session.tabs.close', fallbackParams);
          } catch {
            // Best-effort close
          }
        }
      }
      if (targetBotId) {
        void this.botDetailStore.loadBotDetail(targetHostId, targetBotId);
      }
    }
    return true;
  }

  private readRawEffortStrings(raw: Object | undefined): string[] {
    const out: string[] = [];
    if (!Array.isArray(raw)) {
      return out;
    }
    const items = raw as Object[];
    for (let i = 0; i < items.length; i++) {
      const ef = items[i];
      if (typeof ef === 'string' && ef.trim()) {
        out.push(ef.trim());
      } else if (ef && typeof ef === 'object') {
        const rec = ef as Record<string, Object>;
        const val = typeof rec['value'] === 'string'
          ? (rec['value'] as string).trim()
          : (typeof rec['id'] === 'string' ? (rec['id'] as string).trim() : '');
        if (val) {
          out.push(val);
        }
      }
    }
    return out;
  }

  private parseModelOptionsFromRaw(rawModels: Object | undefined): SessionOptionItem[] {
    const models: SessionOptionItem[] = [];
    if (!Array.isArray(rawModels)) {
      return models;
    }
    for (let i = 0; i < (rawModels as Object[]).length; i++) {
      const m = (rawModels as Object[])[i] as Record<string, Object>;
      if (!m || typeof m !== 'object') {
        continue;
      }
      const id = typeof m['id'] === 'string' ? (m['id'] as string).trim() : '';
      if (!id) {
        continue;
      }
      const label = typeof m['label'] === 'string' && (m['label'] as string).trim()
        ? (m['label'] as string).trim()
        : (typeof m['name'] === 'string' && (m['name'] as string).trim() ? (m['name'] as string).trim() : id);
      const modelEfforts = mergeEffortLists(
        this.readRawEffortStrings(m['efforts']),
        this.readRawEffortStrings(m['chatEfforts']),
        this.readRawEffortStrings(m['reasoningEfforts'])
      );
      const rawDefaultEffort = typeof m['defaultEffort'] === 'string' && (m['defaultEffort'] as string).trim()
        ? (m['defaultEffort'] as string).trim()
        : (typeof m['declaredDefaultEffort'] === 'string' ? (m['declaredDefaultEffort'] as string).trim() : '');
      const effortsKnown = m['effortsKnown'] !== false;
      models.push({
        id: id,
        label: label,
        efforts: modelEfforts,
        effortsKnown: effortsKnown,
        defaultEffort: rawDefaultEffort || undefined
      });
    }
    return models;
  }

  async loadSessionOptions(hostId: string, sessionId: string): Promise<SessionOptionsState | null> {
    const targetHostId = hostId || this.catalogStore.currentHost?.id || '';
    if (isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(targetHostId)) {
      return getDemoShowcaseSessionOptions();
    }
    const permissionModes: SessionOptionItem[] = [
      { id: 'default', label: t('platform.state.permissionDefault') },
      { id: 'auto', label: t('platform.state.permissionAuto') },
      { id: 'plan', label: t('platform.state.permissionPlan') },
      { id: 'bypass', label: t('platform.state.permissionBypass') }
    ];
    const fallbackModel = this.botDetailStore.botDetailSettings?.model ?? '';
    const fallbackPerm = this.botDetailStore.botDetailSettings?.permissionMode || 'default';

    let models: SessionOptionItem[] = [];
    let modelsKnown = true;
    let listedModelCount = -1;
    let currentModel = fallbackModel;
    let currentEffort = '';
    let currentPermissionMode = fallbackPerm;
    let planFirst = false;
    let contextUsage: SessionContextUsage | null = null;
    const commands: string[] = [];

    if (this.service && targetHostId && sessionId && this.catalogStore.connectedIds.includes(targetHostId)) {
      const client = this.sessionClient(targetHostId);
      try {
        const params: Record<string, Object> = { 'sessionId': sessionId };
        const raw = readResult(await client.request('agentSession.options', params));
        models = this.parseModelOptionsFromRaw(raw['models'] ?? raw['options']);
        modelsKnown = raw['modelsKnown'] !== false;
        listedModelCount = Array.isArray(raw['listedModelIds']) ? (raw['listedModelIds'] as Object[]).length : -1;

        const currentObj = (raw['current'] ?? {}) as Record<string, Object>;
        const reportedModel = typeof currentObj['model'] === 'string' && (currentObj['model'] as string).trim()
          ? (currentObj['model'] as string).trim()
          : (typeof currentObj['reportedModel'] === 'string' ? (currentObj['reportedModel'] as string).trim() : '');
        if (reportedModel) {
          currentModel = reportedModel;
        }
        currentEffort = typeof currentObj['effort'] === 'string' && (currentObj['effort'] as string).trim()
          ? (currentObj['effort'] as string).trim()
          : (typeof currentObj['reportedEffort'] === 'string' ? (currentObj['reportedEffort'] as string).trim() : '');
        const reportedPerm = typeof currentObj['permissionMode'] === 'string' && (currentObj['permissionMode'] as string).trim()
          ? (currentObj['permissionMode'] as string).trim()
          : (typeof currentObj['reportedPermissionMode'] === 'string' ? (currentObj['reportedPermissionMode'] as string).trim() : '');
        if (reportedPerm) {
          currentPermissionMode = reportedPerm;
        }
        planFirst = currentObj['interactionMode'] === 'plan';

        const ctxWrap = raw['contextUsage'] as Record<string, Object> | undefined;
        const ctxCurrent = (ctxWrap?.['current'] ?? ctxWrap) as Record<string, Object> | undefined;
        if (ctxCurrent && typeof ctxCurrent === 'object') {
          const used = typeof ctxCurrent['usedTokens'] === 'number'
            ? (ctxCurrent['usedTokens'] as number)
            : (typeof ctxCurrent['totalTokens'] === 'number'
              ? (ctxCurrent['totalTokens'] as number)
              : (typeof ctxCurrent['inputTokens'] === 'number' ? (ctxCurrent['inputTokens'] as number) : 0));
          const max = typeof ctxCurrent['maxTokens'] === 'number'
            ? (ctxCurrent['maxTokens'] as number)
            : (typeof ctxCurrent['contextWindow'] === 'number' ? (ctxCurrent['contextWindow'] as number) : 0);
          let pct = typeof ctxCurrent['percent'] === 'number' ? (ctxCurrent['percent'] as number) : -1;
          if (pct < 0 && typeof ctxCurrent['ratio'] === 'number') {
            pct = Math.round((ctxCurrent['ratio'] as number) * 100);
          }
          if (pct < 0 && max > 0) {
            pct = Math.min(100, Math.round((used / max) * 100));
          }
          if (used > 0 || max > 0 || pct >= 0) {
            contextUsage = {
              usedTokens: Math.max(0, used),
              maxTokens: Math.max(0, max),
              percent: Math.max(0, Math.min(100, pct >= 0 ? pct : 0))
            };
          }
        }

        const rawCommands = raw['conversationCommands'];
        if (Array.isArray(rawCommands)) {
          for (let i = 0; i < (rawCommands as Object[]).length; i++) {
            const cmd = (rawCommands as Object[])[i];
            if (typeof cmd === 'string' && cmd.trim()) {
              commands.push(cmd.trim());
            } else if (cmd && typeof cmd === 'object') {
              const name = (cmd as Record<string, Object>)['name'];
              if (typeof name === 'string' && name.trim()) {
                commands.push(name.trim());
              }
            }
          }
        }
      } catch {
        // Fall through to modelCatalog / bot fallback
      }

      const hostBotMatch = this.botDetailStore.activeBotId
        ? (this.catalogStore.hostBotsByHost.get(targetHostId) ?? []).find((b: HomeRow) => b.botId === this.botDetailStore.activeBotId)
        : undefined;
      const agentId = (
        this.currentSession?.agent ||
        this.botDetailStore.activeBotRow?.botAgent ||
        hostBotMatch?.botAgent ||
        this.botDetailStore.botDetailSettings?.agent ||
        ''
      ).trim().toLowerCase();
      if (needsCatalogEnrichment(agentId, models, modelsKnown, listedModelCount)) {
        const workspaceId = (
          this.botDetailStore.activeBotRow?.workspace ||
          hostBotMatch?.workspace ||
          this.catalogStore.selectedWorkspace ||
          ''
        ).trim();
        if (agentId) {
          const CATALOG_TIMEOUT_MS = 35000;
          const CATALOG_MAX_WAITS = 3;
          const supportsModelEffortDiscovery = this.hostCapabilities(targetHostId).includes(
            AGENT_SESSION_MODEL_EFFORT_DISCOVERY_CAPABILITY
          );
          const selectedNeedsProbe = (list: SessionOptionItem[]): boolean => {
            if (!currentModel) {
              return false;
            }
            const row = list.find((m: SessionOptionItem) => m.id === currentModel);
            return !row || row.effortsKnown === false;
          };
          const queryCatalogScope = async (
            baseScope: Record<string, Object>,
            scopeLabel: string
          ): Promise<SessionOptionItem[]> => {
            try {
              let catRaw = readResult(
                await client.request('agentSession.modelCatalog', baseScope, undefined, CATALOG_TIMEOUT_MS)
              );
              let catModels = this.parseModelOptionsFromRaw(catRaw['models']);
              for (
                let wait = 0;
                wait < CATALOG_MAX_WAITS &&
                (catRaw['listingInProgress'] === true ||
                  (supportsModelEffortDiscovery && selectedNeedsProbe(catModels)));
                wait++
              ) {
                const prevScore = scoreCatalogRichness(catModels);
                const prevStillListing = catRaw['listingInProgress'] === true;
                const waitScope: Record<string, Object> = {};
                const keys = Object.keys(baseScope);
                for (let k = 0; k < keys.length; k++) {
                  waitScope[keys[k]] = baseScope[keys[k]];
                }
                waitScope['waitForListing'] = true;
                catRaw = readResult(
                  await client.request('agentSession.modelCatalog', waitScope, undefined, CATALOG_TIMEOUT_MS)
                );
                catModels = this.parseModelOptionsFromRaw(catRaw['models']);
                const nextScore = scoreCatalogRichness(catModels);
                const nextStillListing = catRaw['listingInProgress'] === true;
                if (!nextStillListing && !selectedNeedsProbe(catModels)) {
                  break;
                }
                if (!nextStillListing && !prevStillListing && nextScore === prevScore) {
                  break;
                }
              }
              if (catModels.length <= 1) {
                const origin = typeof catRaw['origin'] === 'string' ? (catRaw['origin'] as string) : 'none';
                appLog.warn(
                  'OrcaModelCatalog',
                  `scope=${scopeLabel} agent=${agentId} count=${catModels.length} origin=${origin} listing=${String(catRaw['listingInProgress'] === true)}`
                );
              }
              return catModels;
            } catch (err) {
              appLog.warn(
                'OrcaModelCatalog',
                `scope=${scopeLabel} agent=${agentId} failed: ${(err as Error).message || 'unknown'}`
              );
              return [];
            }
          };

          const scopes: CatalogQueryScope[] = [];
          if (sessionId) {
            const sessParams: Record<string, Object> = { 'agent': agentId, 'sessionId': sessionId };
            if (supportsModelEffortDiscovery && currentModel.length > 0) {
              sessParams['selectedModel'] = currentModel;
            }
            scopes.push({ label: 'session', params: sessParams });
          }
          if (workspaceId) {
            const wtSelector = workspaceId.startsWith('id:') ? workspaceId : ('id:' + workspaceId);
            const wtParams: Record<string, Object> = { 'agent': agentId, 'worktree': wtSelector };
            if (supportsModelEffortDiscovery && currentModel.length > 0) {
              wtParams['selectedModel'] = currentModel;
            }
            scopes.push({ label: 'worktree', params: wtParams });
          }
          const agentOnlyParams: Record<string, Object> = { 'agent': agentId };
          if (supportsModelEffortDiscovery && currentModel.length > 0) {
            agentOnlyParams['selectedModel'] = currentModel;
          }
          scopes.push({ label: 'agent-only', params: agentOnlyParams });

          const needsPerModelEfforts = fillsLiveModelsFromCatalog(agentId);
          let bestCatalog: SessionOptionItem[] = [];
          let bestScore = 0;
          for (let s = 0; s < scopes.length; s++) {
            const candidate = await queryCatalogScope(scopes[s].params, scopes[s].label);
            const candidateScore = scoreCatalogRichness(candidate);
            if (candidateScore > bestScore) {
              bestCatalog = candidate;
              bestScore = candidateScore;
            }
            const hasAnyEfforts = bestCatalog.some(
              (item: SessionOptionItem) => item.efforts !== undefined && item.efforts.length > 0
            );
            if (
              bestCatalog.length > 1 &&
              (!needsPerModelEfforts || (!selectedNeedsProbe(bestCatalog) && hasAnyEfforts))
            ) {
              break;
            }
          }

          if (bestCatalog.length > 0) {
            models = mergeCatalogIntoSessionModels(
              models,
              bestCatalog,
              (base: SessionOptionItem, patch: SessionModelOptionPatch): SessionOptionItem => ({
                id: base.id,
                label: patch.label,
                efforts: patch.efforts,
                effortsKnown: patch.effortsKnown,
                defaultEffort: patch.defaultEffort
              })
            );
          }
        } else {
          appLog.warn('OrcaModelCatalog', `skipping modelCatalog: empty agentId for session=${sessionId}`);
        }
      }
    }

    if (currentModel && !models.some((item: SessionOptionItem) => item.id === currentModel)) {
      models.unshift({ id: currentModel, label: currentModel });
    }
    if (currentPermissionMode && !permissionModes.some((p: SessionOptionItem) => p.id === currentPermissionMode)) {
      permissionModes.push({ id: currentPermissionMode, label: currentPermissionMode });
    }
    const efforts: string[] = resolveActiveModelEfforts(models, currentModel);

    return {
      models: models,
      efforts: efforts,
      permissionModes: permissionModes,
      currentModel: currentModel,
      currentEffort: currentEffort,
      currentPermissionMode: currentPermissionMode,
      planFirst: planFirst,
      contextUsage: contextUsage,
      commands: commands
    };
  }

  async updateSessionOption(
    hostId: string,
    sessionId: string,
    key: string,
    value: string | boolean
  ): Promise<boolean> {
    const targetHostId = hostId || this.catalogStore.currentHost?.id || '';
    if (isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(targetHostId)) {
      this.kits?.haptics.impact('light');
      this.bridge.notifyImmediate('chat');
      return true;
    }
    if (!this.service || !targetHostId || !this.catalogStore.connectedIds.includes(targetHostId)) {
      return false;
    }
    const client = this.sessionClient(targetHostId);
    const wireKey = key === 'planFirst' ? 'interactionMode' : key;
    const wireVal = key === 'planFirst' ? (value === true ? 'plan' : 'default') : String(value);
    if (sessionId) {
      const fetchFreshFence = async (): Promise<number> => {
        try {
          const histParams: Record<string, Object> = {
            'sessionId': sessionId,
            'direction': 'tail',
            'limit': 1
          };
          const hist = readResult(await client.request('agentSession.history', histParams));
          const page = hist['page'] as Record<string, Object> | undefined;
          if (page && typeof page['fence'] === 'number' && (page['fence'] as number) > 0) {
            return page['fence'] as number;
          }
        } catch {
          // Ignore history fence probe failure
        }
        return -1;
      };
      try {
        let fence = this.chatFence;
        if (fence <= 0) {
          fence = await fetchFreshFence();
        }
        if (fence > 0) {
          const req = setOptionRequest(sessionId, fence, wireKey, wireVal, util.generateRandomUUID());
          let resp = await client.request('agentSession.setOption', req);
          if (!resp.ok) {
            const freshFence = await fetchFreshFence();
            if (freshFence > 0 && freshFence !== fence) {
              this.chatFence = freshFence;
              const retryReq = setOptionRequest(sessionId, freshFence, wireKey, wireVal, util.generateRandomUUID());
              resp = await client.request('agentSession.setOption', retryReq);
            }
          }
          if (resp.ok) {
            this.kits?.haptics.impact('light');
            this.bridge.notifyImmediate('chat');
            return true;
          }
        }
      } catch {
        // Fall through to bots.update if this is a bot session
      }
    }
    if (this.botDetailStore.activeBotId && (key === 'model' || key === 'permissionMode') && typeof value === 'string') {
      const patch: BotSettingsPatch = {};
      if (key === 'model') {
        patch.model = value;
      } else {
        patch.permissionMode = value;
      }
      return await this.botDetailStore.updateBotSettings(targetHostId, this.botDetailStore.activeBotId, patch);
    }
    this.bridge.setBanner(t('platform.state.updateOptionFailed'), true);
    return false;
  }

  async compactSession(hostId: string, sessionId: string): Promise<boolean> {
    const targetHostId = hostId || this.catalogStore.currentHost?.id || '';
    if (isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(targetHostId)) {
      this.kits?.haptics.notify('success');
      this.bridge.notifyImmediate('chat');
      return true;
    }
    if (!this.service || !targetHostId || !sessionId || !this.catalogStore.connectedIds.includes(targetHostId)) {
      return false;
    }
    const client = this.sessionClient(targetHostId);
    if (this.chatFence >= 0) {
      try {
        const params = conversationCommandRequest(sessionId, this.chatFence, 'compact', util.generateRandomUUID());
        const res = readResult(await client.request('agentSession.conversationCommand', params));
        if (res['accepted'] !== false && res['state'] !== 'unknown') {
          this.kits?.haptics.notify('success');
          this.bridge.notifyImmediate('chat');
          return true;
        }
      } catch {
        // Fall back to /compact slash message on older hosts
      }
    }
    const outcome = await sendChat(client, sessionId, this.chatFence, '/compact');
    if (outcome === 'accepted') {
      this.kits?.haptics.notify('success');
      return true;
    }
    return false;
  }

  async listWorkspaceFilesAndSkills(hostId: string, worktreeId: string): Promise<string[]> {
    const targetHostId = hostId || this.catalogStore.currentHost?.id || '';
    if (isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(targetHostId)) {
      return [
        '@src/sync/sync_queue_store.ts',
        '@src/limiter/token_bucket.ts',
        '@guides/sdk-v2.md',
        '/compact',
        '/plan',
        '/review'
      ];
    }
    if (!this.service || !targetHostId || !this.catalogStore.connectedIds.includes(targetHostId)) {
      return [];
    }
    const client = this.sessionClient(targetHostId);
    const collected: string[] = [];
    const seen = new Set<string>();
    const addEntry = (entry: string): void => {
      const clean = entry.trim();
      if (clean && !seen.has(clean)) {
        seen.add(clean);
        collected.push(clean);
      }
    };

    if (worktreeId) {
      try {
        const fileParams: Record<string, Object> = { 'worktree': worktreeId, 'limit': 50 };
        const res = readResult(await client.request('files.list', fileParams));
        const list = (res['files'] ?? res['entries'] ?? res['items']) as Object[] | undefined;
        if (Array.isArray(list)) {
          for (let i = 0; i < list.length && collected.length < 50; i++) {
            const item = list[i];
            if (typeof item === 'string') {
              addEntry('@' + item);
            } else if (item && typeof item === 'object') {
              const rec = item as Record<string, Object>;
              const p = typeof rec['path'] === 'string'
                ? (rec['path'] as string)
                : (typeof rec['name'] === 'string' ? (rec['name'] as string) : '');
              if (p) {
                addEntry('@' + p);
              }
            }
          }
        }
      } catch {
        // Optional RPC
      }
    }

    try {
      const skillParams: Record<string, Object> = worktreeId ? { 'worktreeId': worktreeId } : {};
      const res = readResult(await client.request('skills.discover', skillParams));
      const skills = (res['skills'] ?? res['items']) as Object[] | undefined;
      if (Array.isArray(skills)) {
        for (let i = 0; i < skills.length; i++) {
          const item = skills[i];
          if (typeof item === 'string') {
            addEntry('/' + item.replace(/^\//, ''));
          } else if (item && typeof item === 'object') {
            const name = (item as Record<string, Object>)['name'];
            if (typeof name === 'string' && name.trim()) {
              addEntry('/' + name.trim().replace(/^\//, ''));
            }
          }
        }
      }
    } catch {
      // Optional RPC
    }

    return collected;
  }

  updateChatTitle(title: string): void {
    const tab = this.currentSession;
    if (!tab || tab.terminal || !tab.providerId || !title || title === tab.title) {
      return;
    }
    const renamed = new SessionTab(tab.id, title, tab.terminal, tab.status, tab.agent, tab.providerId,
      tab.transcriptPath, tab.paneKey, tab.keys, tab.isActive, tab.terminalTheme, tab.raw);
    this.currentSession = renamed;
    this.sessions = this.sessions.map((item: SessionTab) =>
      item.id === tab.id && item.providerId === tab.providerId ? renamed : item);
  }

  syncWorkspaceChatTitle(workspaces: Workspace[]): void {
    const tab = this.currentSession;
    if (!tab || tab.terminal || !tab.providerId || this.botDetailStore.activeBotId) {
      return;
    }
    const workspace = workspaces.find((item: Workspace) => item.id === this.catalogStore.selectedWorkspace);
    const row = workspace?.agents.find((item: HomeRow) =>
      (!!item.pane && item.pane === tab.paneKey) || this.extractSessionIdFromPane(item.pane) === tab.providerId);
    if (row) {
      this.updateChatTitle(row.title);
    }
  }

  private syncBotChatTitle(hostId: string): void {
    const bot = this.botDetailStore;
    const tab = this.currentSession;
    if (!hostId || this.catalogStore.currentHost?.id !== hostId || bot.activeBotHostId !== hostId ||
      !bot.activeBotId || !tab?.providerId || tab.terminal) {
      return;
    }
    const chat = bot.botDetailChats.find((entry: BotChatEntry) => entry.id === tab.providerId);
    if (chat && chat.title !== chat.id) {
      this.updateChatTitle(chat.title);
    }
  }

  prepareSession(session: SessionTab): void {
    this.currentSession = session;
    this.syncBotChatTitle(this.catalogStore.currentHost?.id ?? '');
    const demoActive = isDemoModeEffective(this.settingsState.demoModeEnabled);
    if (!demoActive && this.catalogStore.currentHost) {
      this.draft = this.drafts?.get(this.catalogStore.currentHost.id, session.terminal || session.providerId) ?? '';
    } else {
      this.draft = '';
    }
    this.bridge.clearBanner();
    if (!session.terminal && session.providerId) {
      this.startChat();
    } else {
      this.stopChat();
    }
    if (!demoActive) {
      this.service?.notifications.setViewingTarget(
        this.catalogStore.currentHost?.id ?? '',
        this.catalogStore.selectedWorkspace,
        session.paneKey || session.id
      );
    }
    this.bridge.notifyImmediate('all');
  }

  updateDraft(value: string): void {
    this.draft = value;
    if (!isDemoModeEffective(this.settingsState.demoModeEnabled) && this.catalogStore.currentHost && this.currentSession) {
      this.drafts?.set(
        this.catalogStore.currentHost.id,
        this.currentSession.terminal || this.currentSession.providerId,
        value
      );
    }
    this.bridge.notifyImmediate('chat');
  }

  private mergeRejectedSubmissionRows(
    sessionId: string,
    rows: ChatRow[],
    rejected: MobileStructuredRejectedSubmission[] | undefined
  ): ChatRow[] {
    if (!rejected || rejected.length === 0) {
      return rows;
    }
    const existingIds = new Set<string>();
    for (let i = 0; i < rows.length; i++) {
      existingIds.add(rows[i].id);
    }
    const pending = this.pendingUserMessages.get(sessionId);
    if (pending && pending.length > 0) {
      const rejectedIds = new Set<string>();
      for (let i = 0; i < rejected.length; i++) {
        rejectedIds.add('pending:' + rejected[i].clientMessageId);
      }
      const kept = pending.filter((row: ChatRow) => !rejectedIds.has(row.id));
      if (kept.length === 0) {
        this.pendingUserMessages.delete(sessionId);
      } else {
        this.pendingUserMessages.set(sessionId, kept);
      }
    }
    const noticesByAnchor = new Map<string, ChatRow[]>();
    const unanchored: ChatRow[] = [];
    for (let i = 0; i < rejected.length; i++) {
      const entry = rejected[i];
      const noticeId = `rejected:${entry.clientMessageId}`;
      if (existingIds.has(noticeId)) {
        continue;
      }
      const noticeText = entry.reason.trim() || t('platform.state.sendRejected');
      const noticeRow: ChatRow = {
        id: noticeId,
        role: 'system',
        text: noticeText,
        timestampMs: entry.resolvedAt > 0 ? entry.resolvedAt : undefined,
        messageCategory: 'error'
      };
      if (entry.itemId && existingIds.has(entry.itemId)) {
        const list = noticesByAnchor.get(entry.itemId) ?? [];
        list.push(noticeRow);
        noticesByAnchor.set(entry.itemId, list);
      } else {
        unanchored.push(noticeRow);
      }
    }
    if (noticesByAnchor.size === 0 && unanchored.length === 0) {
      return rows;
    }
    const merged: ChatRow[] = [];
    for (let i = 0; i < rows.length; i++) {
      const row = rows[i];
      merged.push(row);
      const attached = noticesByAnchor.get(row.id);
      if (attached) {
        const nextRow = i + 1 < rows.length ? rows[i + 1] : undefined;
        const alreadyHasErrorAfter = nextRow !== undefined && nextRow.messageCategory === 'error';
        if (!alreadyHasErrorAfter) {
          for (let j = 0; j < attached.length; j++) {
            merged.push(attached[j]);
          }
        }
      }
    }
    for (let i = 0; i < unanchored.length; i++) {
      merged.push(unanchored[i]);
    }
    return merged;
  }

  private mergePendingUserRows(sessionId: string, serverRows: ChatRow[]): ChatRow[] {
    const pending = this.pendingUserMessages.get(sessionId);
    if (!pending || pending.length === 0) {
      return serverRows;
    }
    const tailStart = Math.max(0, serverRows.length - Math.max(6, pending.length * 2 + 2));
    const recentUserTexts: string[] = [];
    for (let i = tailStart; i < serverRows.length; i++) {
      if (serverRows[i].role === 'user') {
        recentUserTexts.push(serverRows[i].text.trim());
      }
    }
    if (this.chatScope() === sessionId) {
      for (let i = 0; i < this.serverQueuedMessages.length; i++) {
        const queuedText = this.serverQueuedMessages[i].text.trim();
        if (queuedText.length > 0) {
          recentUserTexts.push(queuedText);
        }
      }
    }
    const remaining: ChatRow[] = [];
    for (let i = 0; i < pending.length; i++) {
      const candidate = pending[i];
      const matchIdx = recentUserTexts.indexOf(candidate.text.trim());
      if (matchIdx >= 0) {
        recentUserTexts.splice(matchIdx, 1);
      } else {
        remaining.push(candidate);
      }
    }
    if (remaining.length === 0) {
      this.pendingUserMessages.delete(sessionId);
      return serverRows;
    }
    this.pendingUserMessages.set(sessionId, remaining);
    return serverRows.concat(remaining);
  }

  private removePendingUserRow(sessionId: string, pendingId: string): void {
    const pending = this.pendingUserMessages.get(sessionId);
    if (!pending) {
      return;
    }
    const next = pending.filter((row: ChatRow) => row.id !== pendingId);
    if (next.length === 0) {
      this.pendingUserMessages.delete(sessionId);
    } else {
      this.pendingUserMessages.set(sessionId, next);
    }
    if (this.chatScope() === sessionId) {
      this.chat = this.chat.filter((row: ChatRow) => row.id !== pendingId);
    }
  }

  private async recoverTerminalTranscript(revision: number, session: SessionTab, client: DirectTransport): Promise<void> {
    try {
      const page = await readChat(client, session);
      if (revision !== this.chatRevision || !this.chatMode || this.chat.length || !page.rows.length ||
        this.currentSession?.terminal !== session.terminal || this.currentSession?.providerId !== session.providerId) {
        return;
      }
      this.chat = this.mergePendingUserRows(this.chatScope(), page.rows);
      this.saveLiveTranscriptSnapshot(session, this.chat);
      this.bridge.notifyChatStream();
    } catch {
      // Keep the subscription alive until the initial transcript deadline.
    }
  }

  startChat(): void {
    this.stopChat();
    this.chatMode = true;
    this.syncQueuedMessagesView();
    const host = this.catalogStore.currentHost;
    const session = this.currentSession;
    if (host && session && session.providerId &&
      isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(host.id)) {
      const page = getDemoShowcaseChatPage(session.providerId, this.settingsState.language);
      this.chat = page.rows;
      this.approvals = page.approvals;
      this.questions = page.questions ?? [];
      this.chatFence = page.fence;
      this.runningTurnId = page.runningTurnId ?? '';
      this.chatHasOlder = false;
      this.sessionOpening = false;
      this.bridge.notifyChatStream();
      this.bridge.notify();
      return;
    }
    this.watchWorkerCards();
    const service = this.service;
    if (!host || !session || !service || !session.providerId) {
      this.bridge.notify();
      return;
    }
    const revision = this.chatRevision;
    const scope = conversationKey(host.id, session.providerId);
    this.stoppingTurn = !session.terminal && this.turnStops.waiting(scope);
    const transport = this.sessionClient(host.id);
    const rpcClient = toRpcClientPort(transport);
    const projectionCache = new ChatProjectionCache();
    if (!session.terminal) {
      this.chatController = createMobileStructuredChatController({
        client: rpcClient,
        sessionId: session.providerId,
        capabilities: service.capabilities.get(host.id) ?? [],
        subscribeRetryNow: (retryNow: () => void): (() => void) => {
          const unsubForeground = appLifecycleBus.subscribe((fg: boolean) => {
            if (fg) {
              retryNow();
            }
          });
          const unsubConnected = transport.addConnectionListener((connected: boolean) => {
            if (connected) {
              retryNow();
            }
          });
          return () => {
            unsubForeground();
            unsubConnected();
          };
        },
        onUpdate: (snap: MobileStructuredChatSnapshot) => {
          if (revision !== this.chatRevision || !this.currentSession || this.chatScope() !== scope) {
            return;
          }
          if (snap.status === 'error' && snap.error) {
            if (!snap.items.length && snap.error !== this.lastChatError) {
              this.lastChatError = snap.error;
              appLog.warn(
                'OrcaChat',
                `structured chat error session=${session.providerId} msg=${snap.error}`
              );
              this.bridge.setBanner(snap.error, true);
              this.bridge.notify();
            }
            return;
          }
          this.lastChatError = '';
          const page = projectChatPageFromEntries(
            true,
            snap.items as Object[],
            snap.fence,
            session,
            snap.approvals,
            snap.questions,
            { projectionCache }
          );
          if (this.workerCards.length > 0) {
            const nowMs = Date.now();
            const liveWorkerCards = this.workerCards.filter((c: ApprovalCard) => !c.expires || c.expires > nowMs);
            if (liveWorkerCards.length !== this.workerCards.length) {
              this.workerCards = liveWorkerCards;
            }
          }
          const rowsWithRejections = this.mergeRejectedSubmissionRows(
            scope,
            page.rows,
            snap.rejectedSubmissions
          );
          this.chat = this.mergePendingUserRows(scope, rowsWithRejections);
          this.saveLiveTranscriptSnapshot(session, this.chat);
          if (page.approvals.length > 0 || this.approvals.length > 0) {
            this.approvals = page.approvals;
          }
          const nextQuestions = page.questions ?? [];
          if (nextQuestions.length > 0 || this.questions.length > 0) {
            this.questions = nextQuestions;
          }
          this.chatFence = page.fence;
          this.runningTurnId = snap.runningTurnId ?? '';
          if (snap.status === 'ready') {
            this.stoppingTurn = this.turnStops.observe(scope, this.runningTurnId, this.chatFence);
          }
          this.chatHasOlder = snap.hasOlder;
          this.syncUsageLimitFromRows(this.chat);
          void this.refreshQueuedMessages(false);
          if (this.chatFence >= 0 && this.offlineSendQueue.hasPendingForScope(host.id, session.providerId)) {
            void this.flushOfflineSends(host.id, session.providerId);
          }
          this.syncOpenSessionLiveViewState();
          this.bridge.notifyChatStream();
        },
        onMethodNotFound: () => {
          if (revision !== this.chatRevision) {
            return;
          }
          if (this.chatConnectionUnsub) {
            this.chatConnectionUnsub();
            this.chatConnectionUnsub = null;
          }
          this.chatController = null;
          this.chatPollingFallback = true;
          this.chatPollPermanentFailure = false;
          void this.refreshChat(revision);
        }
      });
      this.chatConnectionUnsub = transport.addConnectionListener((connected: boolean) => {
        if (connected && revision === this.chatRevision) {
          if (this.chatController?.reacquireHold) {
            this.chatController.reacquireHold();
          }
          if (this.offlineSendQueue.hasPendingForScope(host.id, session.providerId)) {
            void this.flushOfflineSends(host.id, session.providerId);
          }
        }
      });
    } else {
      // A pending transcript may never emit another frame until the next CLI turn.
      this.chatTimer = setTimeout(() => {
        if (revision !== this.chatRevision || !this.chatMode || this.chat.length) {
          return;
        }
        void this.recoverTerminalTranscript(revision, session, transport);
        this.chatTimer = setTimeout(() => {
          if (revision === this.chatRevision && this.chatMode && !this.chat.length) {
            this.stopChat();
            this.bridge.setBanner(t('session.screen.transcriptPending'), true);
          }
        }, 8000);
      }, 4000);
      this.chatController = createMobileNativeChatController({
        client: rpcClient,
        agent: session.agent,
        sessionId: session.providerId,
        transcriptPath: session.transcriptPath,
        subscriptionNonce: util.generateRandomUUID(),
        onUpdate: (snap: MobileNativeChatSnapshot) => {
          if (revision !== this.chatRevision || !this.currentSession || this.chatScope() !== scope) {
            return;
          }
          if (snap.status === 'ready' && !snap.messages.length && !this.chat.length && session.terminal) {
            this.stopChat();
            this.bridge.setBanner(t('session.screen.transcriptPending'), true);
            return;
          }
          if (snap.status === 'error' && snap.error) {
            if (snap.error !== this.lastChatError) {
              this.lastChatError = snap.error;
              appLog.warn(
                'OrcaChat',
                `native chat error session=${session.providerId} msg=${snap.error}`
              );
              this.bridge.setBanner(snap.error, true);
              this.bridge.notify();
            }
            return;
          }
          this.lastChatError = '';
          const page = projectChatPageFromEntries(false, snap.messages as Object[], -1, session, [], [], { projectionCache });
          this.chat = this.mergePendingUserRows(this.chatScope(), page.rows);
          this.saveLiveTranscriptSnapshot(session, this.chat);
          if (this.chat.length > 0) {
            clearTimeout(this.chatTimer);
          }
          this.chatFence = -1;
          this.runningTurnId = '';
          this.chatHasOlder = snap.hasMore;
          this.bridge.notifyChatStream();
        },
        onMethodNotFound: () => {
          if (revision !== this.chatRevision) {
            return;
          }
          this.chatController = null;
          this.chatPollingFallback = true;
          void this.refreshChat(revision);
        }
      });
    }
    this.bridge.notify();
  }

  async loadEarlierChat(): Promise<void> {
    if (!this.chatController || this.chatLoadingEarlier || !this.chatHasOlder) {
      return;
    }
    const revision = this.chatRevision;
    this.chatLoadingEarlier = true;
    this.bridge.notify();
    try {
      await this.chatController.loadEarlier();
    } finally {
      if (revision === this.chatRevision) {
        this.chatLoadingEarlier = false;
        this.bridge.notify();
      }
    }
  }

  stopChat(): void {
    this.chatRevision++;
    clearTimeout(this.chatTimer);
    if (this.chatConnectionUnsub) {
      this.chatConnectionUnsub();
      this.chatConnectionUnsub = null;
    }
    if (this.chatController) {
      this.chatController.dispose();
      this.chatController = null;
    }
    this.chatPollingFallback = false;
    this.chatPollPermanentFailure = false;
    this.lastChatError = '';
    this.chatPollFailures = 0;
    this.chatHasOlder = false;
    this.chatLoadingEarlier = false;
    this.chatReadOnlyOffline = false;
    this.chatReadOnlyReason = '';
    this.chatReadOnlySavedAt = 0;
    this.chatFence = -1;
    this.runningTurnId = '';
    this.stoppingTurn = false;
    this.sending = false;
    this.stagedTargetSelection = null;
    this.harnessSwitchBusy = false;
    this.harnessInventoryFailed = false;
    this.queuedMessages = [];
    this.queueBatchRevision = '';
    this.queueBatchBlock = '';
    this.queuePaused = false;
    this.queueSendsNext = true;
    this.queueSendAllBusy = false;
    this.queueBusyItemId = '';
    this.queueBusyAction = '';
    this.queueEditingItemId = '';
    this.queueClearAllBusy = false;
    this.serverQueuedMessages = [];
    this.serverQueuePaused = false;
    this.serverQueueSendsNext = true;
    this.offlineEditingKey = '';
    this.activeUsageLimit = null;
    this.parsedUsageLimitContinue = null;
    this.usageLimitPending = false;
    this.usageLimitError = '';
    this.lastQueueProbeAt = 0;
    this.queueProbeInFlight = false;
    this.explicitUsageLimitStatus = false;
    this.chatMode = false;
    this.stopWorkerCards();
    this.chat = [];
    this.approvals = [];
    this.questions = [];
    this.bridge.notifyImmediate('chat');
  }

  private isPermanentChatPollError(error: Object): boolean {
    if (!(error instanceof RpcRefusal)) {
      return false;
    }
    const code = error.code;
    return code === 'method_not_found' ||
      code === 'method_not_supported' ||
      code === 'structured_agent_session_unsupported' ||
      code === 'agent_session_identity_required' ||
      code === 'agent_session_journal_unreadable' ||
      code === 'invalid_argument' ||
      code === 'unauthorized' ||
      code === 'forbidden';
  }

  private async refreshChat(revision: number): Promise<void> {
    if (this.chatRevision !== revision || !this.catalogStore.currentHost || !this.currentSession || !this.service) {
      return;
    }
    try {
      const scope = this.chatScope();
      const page = await readChat(this.sessionClient(this.catalogStore.currentHost.id), this.currentSession);
      if (revision !== this.chatRevision || scope !== this.chatScope()) {
        return;
      }
      this.chatPollFailures = 0;
      this.lastChatError = '';
      if (!page.rows.length && !this.chat.length && this.currentSession.terminal) {
        this.stopChat();
        return;
      }
      if (!this.workerStream && !this.currentSession.terminal) {
        this.watchWorkerCards();
      }
      if (this.workerCards.length > 0) {
        const nowMs = Date.now();
        const liveWorkerCards = this.workerCards.filter((c: ApprovalCard) => !c.expires || c.expires > nowMs);
        if (liveWorkerCards.length !== this.workerCards.length) {
          this.workerCards = liveWorkerCards;
        }
      }
      this.chat = this.mergePendingUserRows(scope, page.rows);
      this.saveLiveTranscriptSnapshot(this.currentSession, this.chat);
      if (page.approvals.length > 0 || this.approvals.length > 0) {
        this.approvals = page.approvals;
      }
      const nextQuestions = page.questions ?? [];
      if (nextQuestions.length > 0 || this.questions.length > 0) {
        this.questions = nextQuestions;
      }
      this.chatFence = page.fence;
      this.runningTurnId = page.runningTurnId ?? '';
      if (!this.currentSession.terminal) {
        this.stoppingTurn = this.turnStops.observe(scope, this.runningTurnId, this.chatFence);
      }
      this.syncUsageLimitFromRows(this.chat);
      void this.refreshQueuedMessages(false);
      if (this.chatFence >= 0 && this.offlineSendQueue.hasPendingForScope(this.catalogStore.currentHost.id, this.currentSession.providerId)) {
        void this.flushOfflineSends(this.catalogStore.currentHost.id, this.currentSession.providerId);
      }
      this.syncOpenSessionLiveViewState();
      this.bridge.notifyChatStream();
      clearTimeout(this.chatTimer);
      this.chatTimer = setTimeout(() => void this.refreshChat(revision), 4000);
    } catch (error) {
      if (revision === this.chatRevision) {
        if (this.currentSession?.terminal) {
          this.stopChat();
        } else {
          this.chatPollFailures++;
          const errMsg = (error as Error).message || '';
          const permanent = this.isPermanentChatPollError(error as Object);
          if (permanent) {
            this.chatPollPermanentFailure = true;
          }
          appLog.warn(
            'OrcaChat',
            `refreshChat failed session=${this.currentSession?.providerId ?? ''} attempt=${this.chatPollFailures} permanent=${String(permanent)} msg=${errMsg}`
          );
          if (errMsg && errMsg !== this.lastChatError) {
            this.lastChatError = errMsg;
            this.bridge.setBanner(errMsg, true);
          }
          this.chatFence = -1;
          this.runningTurnId = '';
          this.approvals = [];
          this.questions = [];
          this.bridge.notify();
          if (!permanent && this.chatPollFailures < 3) {
            this.chatTimer = setTimeout(() => void this.refreshChat(revision), 5000 * this.chatPollFailures);
          }
        }
      }
    }
  }

  resumeChatPollingIfStopped(hostId?: string): void {
    if (
      !this.chatPollingFallback ||
      this.chatPollPermanentFailure ||
      !this.currentSession ||
      this.currentSession.terminal
    ) {
      return;
    }
    if (hostId && this.catalogStore.currentHost?.id !== hostId) {
      return;
    }
    if (this.chatPollFailures >= 3 || (hostId !== undefined && this.chatPollFailures > 0)) {
      this.chatPollFailures = 0;
      clearTimeout(this.chatTimer);
      void this.refreshChat(this.chatRevision);
    }
  }

  stopWorkerCards(): void {
    if (this.workerStream && this.workerHost && this.service) {
      this.service.tryClient(this.workerHost)?.unsubscribe(this.workerStream).catch(() => {});
    }
    this.workerStream = '';
    this.workerCards = [];
    this.workerHost = '';
  }

  private watchWorkerCards(): void {
    this.stopWorkerCards();
    const host = this.catalogStore.currentHost;
    const session = this.currentSession;
    if (!host || !session || !this.service || session.terminal || !this.chatMode ||
      !this.service.capabilities.get(host.id)?.includes(workerCapability)) {
      return;
    }
    const party = workerParty(session.providerId);
    if (!party) {
      return;
    }
    const params: Record<string, Object> = { 'party': party };
    let pending: ApprovalCard[] | null = null;
    this.workerHost = host.id;
    try {
      this.workerStream = this.sessionClient(host.id).subscribe(
        'orchestration.workerApprovalsSubscribe',
        params,
        (raw: Record<string, Object>) => {
          if (this.workerHost !== host.id || this.currentSession?.providerId !== session.providerId) {
            return;
          }
          const frame = workerFrame(raw);
          if (frame.type === 'begin') {
            pending = [];
          } else if (frame.type === 'approval' && frame.card && pending) {
            pending.push(frame.card);
          } else if (frame.type === 'complete' && pending) {
            this.workerCards = pending.filter((c: ApprovalCard) => !c.expires || c.expires > Date.now());
            pending = null;
            this.bridge.notify();
          } else if (frame.type === 'end' || raw['type'] === 'error') {
            pending = null;
            this.workerCards = [];
            this.workerStream = '';
            this.bridge.notify();
          }
        }
      );
    } catch {
      this.workerCards = [];
    }
  }

  hydrateHostClientIds(hosts: PairedHost[]): void {
    const svc = this.service;
    if (!svc) {
      return;
    }
    for (let i = 0; i < hosts.length; i++) {
      const host = hosts[i];
      void svc.hosts.offerForHost(host).then((offer) => {
        if (offer.deviceToken) {
          this.commands.setClientId(host.id, offer.deviceToken);
        }
      }).catch(() => {});
    }
  }

  async sendText(
    text: string,
    enter: boolean,
    attachments: PickedAttachment[] = []
  ): Promise<SendOutcome | null> {
    if (!this.catalogStore.currentHost || !this.currentSession) {
      return null;
    }
    const host = this.catalogStore.currentHost;
    const session = this.currentSession;
    if (isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(host.id)) {
      const trimmed = text.trim();
      if (!trimmed && attachments.length === 0) {
        return null;
      }
      const userRow: ChatRow = {
        id: 'demo-user-' + util.generateRandomUUID(),
        role: 'user',
        text: trimmed || attachments.map((a: PickedAttachment) => a.name).join(', '),
        messageCategory: 'user'
      };
      const isZh = this.settingsState.language.toLowerCase().startsWith('zh');
      const replyRow: ChatRow = {
        id: 'demo-assistant-' + util.generateRandomUUID(),
        role: 'assistant',
        hasRichContent: false,
        text: isZh
          ? '（演示模式离线响应）已收到指令，当前使用本地展示数据进行预览，不会向真实桌面端发送任何请求。'
          : '(Demo Mode offline reply) Instruction acknowledged locally. No network requests are sent while Demo Mode is active.',
        messageCategory: 'assistant'
      };
      this.draft = '';
      this.chat = this.chat.concat([userRow, replyRow]);
      this.kits?.haptics.impact('light');
      this.bridge.notifyChatStream();
      return 'accepted';
    }
    if (!this.service) {
      return null;
    }
    const workspace = this.catalogStore.selectedWorkspace;
    const key = session.terminal || session.providerId;
    const client = this.trySessionClient(host.id);

    if (session.terminal) {
      if (attachments.length > 0) {
        this.bridge.setBanner(t('session.failure.attachmentUnsupportedType'), true);
        return 'rejected';
      }
      if (!client || !client.isAuthenticated()) {
        this.showSendOutcome('disconnected');
        return 'disconnected';
      }
      try {
        const outcome: SendOutcome = await this.commands.sendCommand(
          client,
          session.terminal,
          text,
          enter,
          this.commands.getClientId(host.id)
        );
        if (outcome === 'accepted' && this.drafts?.get(host.id, key) === text) {
          this.drafts.set(host.id, key, '');
        }
        if (this.catalogStore.currentHost?.id === host.id && this.currentSession?.id === session.id) {
          if (outcome === 'accepted' && this.draft === text) {
            this.draft = '';
          }
          this.showSendOutcome(outcome);
        }
        if (outcome === 'accepted') {
          this.kits?.haptics.impact('light');
        }
        this.bridge.notify();
        return outcome;
      } catch (error) {
        this.bridge.setBanner((error as Error).message, true);
        return null;
      }
    }

    if (this.sending) {
      return null;
    }
    if (attachments.length > 0 && !this.kits?.files) {
      this.bridge.setBanner(t('session.failure.attachmentUnreadable'), true);
      return 'rejected';
    }

    if (this.offlineEditingKey.length > 0 && attachments.length === 0 && text.trim().length > 0) {
      const editingId = this.offlineEditingKey;
      const existing = this.offlineSendQueue.get(host.id, session.providerId, editingId);
      if (existing) {
        const nextId = existing.needsVerification
          ? formatClientOperationId(util.generateRandomUUID())
          : undefined;
        const edited = this.offlineSendQueue.edit(
          host.id,
          session.providerId,
          editingId,
          text,
          Date.now(),
          nextId
        );
        this.offlineEditingKey = '';
        this.queueEditingItemId = '';
        if (this.drafts?.get(host.id, key) === text) {
          this.drafts.set(host.id, key, '');
        }
        if (this.draft === text) {
          this.draft = '';
        }
        this.bridge.clearBanner();
        if (edited && client && client.isAuthenticated() && this.chatFence >= 0) {
          void this.flushOfflineSends(host.id, session.providerId);
        }
        this.bridge.notifyImmediate('chat');
        return 'accepted';
      }
      this.offlineEditingKey = '';
      this.queueEditingItemId = '';
    }

    const canQueueOffline = attachments.length === 0 && this.stagedTargetSelection === null && text.trim().length > 0;
    const hasOfflineBacklog = this.offlineSendQueue.hasPendingForScope(host.id, session.providerId);
    if (canQueueOffline && (!client || !client.isAuthenticated() || hasOfflineBacklog)) {
      const queuedId = formatClientOperationId(util.generateRandomUUID());
      this.offlineSendQueue.enqueue({
        hostId: host.id,
        sessionId: session.providerId,
        clientMessageId: queuedId,
        text
      });
      if (this.drafts?.get(host.id, key) === text) {
        this.drafts.set(host.id, key, '');
      }
      if (this.draft === text) {
        this.draft = '';
      }
      this.kits?.haptics.impact('light');
      this.bridge.setBanner(
        tDynamic('session.queuedMessages.queuedOffline', undefined, 'Queued — will send when reconnected'),
        false
      );
      if (client && client.isAuthenticated() && this.chatFence >= 0) {
        void this.flushOfflineSends(host.id, session.providerId);
      }
      this.bridge.notifyImmediate('chat');
      return 'accepted';
    }
    if (!client || !client.isAuthenticated()) {
      this.showSendOutcome('disconnected');
      return 'disconnected';
    }

    const clientMessageId = formatClientOperationId(util.generateRandomUUID());
    const previousDraft = this.draft;
    const pendingId = 'pending:' + clientMessageId;
    const pendingAttachmentsLabel = attachments.map((item: PickedAttachment) => item.name).join(', ');
    const pendingText = text.trim().length > 0 ? text : pendingAttachmentsLabel;
    const pendingRow: ChatRow = {
      id: pendingId,
      role: 'user',
      text: pendingText,
      pending: true,
      pendingClientId: pendingId,
      messageCategory: 'user'
    };
    const scope = conversationKey(host.id, session.providerId);
    const sendRevision = this.chatRevision;
    const existingPending = this.pendingUserMessages.get(scope) ?? [];
    this.pendingUserMessages.set(scope, existingPending.concat(pendingRow));

    if (this.drafts?.get(host.id, key) === text) {
      this.drafts.set(host.id, key, '');
    }
    if (this.draft === text) {
      this.draft = '';
    }
    this.chat = this.chat.concat(pendingRow);
    this.sending = true;
    this.kits?.haptics.impact('light');
    this.bridge.notifyImmediate('chat');

    try {
      const uploadedAttachments: UploadedSessionAttachment[] = [];
      for (let i = 0; i < attachments.length; i++) {
        const picked = attachments[i];
        if (!this.kits?.files) {
          throw new Error(t('session.failure.attachmentUnreadable'));
        }
        const base64: string = await this.kits.files.readFileAsBase64(picked.uri, AGENT_SESSION_ATTACHMENT_MAX_BYTES);
        if (!base64 || base64.length === 0) {
          throw new Error(t('session.failure.attachmentEmpty'));
        }
        const isImage = picked.kind === 'image' || picked.mimeType.toLowerCase().startsWith('image/');
        const logical = this.service.logicalClient(host.id);
        const uploaded = await executeWithReconnectRetry(
          logical,
          () => uploadSessionAttachment(
            client,
            session.providerId,
            picked.name,
            base64,
            picked.uri,
            isImage
          ),
          2,
          15000
        );
        uploadedAttachments.push(uploaded);
      }

      if (sendRevision !== this.chatRevision || scope !== this.chatScope()) {
        throw new Error(t('application.chatTranscript.conversationMismatch'));
      }
      const stagedTarget = this.stagedTargetSelection;
      let outcome: SendOutcome;
      let sendQueued: boolean = false;
      let sendRefusalMessage: string = '';
      if (this.chatFence < 0 && client.isAuthenticated()) {
        const hydratedFence = await this.fetchFreshChatFence(client, session.providerId);
        if (sendRevision !== this.chatRevision || scope !== this.chatScope()) {
          throw new Error(t('application.chatTranscript.conversationMismatch'));
        }
        if (hydratedFence >= 0) {
          this.chatFence = hydratedFence;
        }
      }
      const queueIfActive: 'queue-if-active' | undefined = this.queuesDuringTurn() ? 'queue-if-active' : undefined;
      if (stagedTarget !== null && stagedTarget.agentId.length > 0) {
        const targetOptions: Record<string, string> = {};
        if (stagedTarget.modelId.length > 0) {
          targetOptions['model'] = stagedTarget.modelId;
        }
        const payload = buildTargetSelection(
          stagedTarget.agentId,
          stagedTarget.modelId.length > 0 ? targetOptions : undefined
        );
        const imageRefs: MessageAttachmentRef[] = [];
        const fileRefs: string[] = [];
        for (let i = 0; i < uploadedAttachments.length; i++) {
          const item = uploadedAttachments[i];
          if (item.isImage) {
            imageRefs.push({ path: item.path, previewUri: item.previewUri });
          } else {
            fileRefs.push(formatSessionFileReference(item.path));
          }
        }
        const effectiveText = fileRefs.length > 0
          ? (text.trim().length > 0 ? `${text.trimEnd()}\n${fileRefs.join(' ')}` : fileRefs.join(' '))
          : text;
        if (this.chatFence < 0 || (!effectiveText.trim() && imageRefs.length === 0)) {
          outcome = 'rejected';
        } else {
          const sendParams = buildTargetSelectionSendRequest(
            session.providerId,
            this.chatFence,
            effectiveText,
            util.generateRandomUUID(),
            payload,
            imageRefs,
            queueIfActive
          );
          try {
            const detail = messageSendDetail(await client.request('agentSession.send', sendParams as Object));
            outcome = detail.outcome;
            sendQueued = detail.queued === true;
            sendRefusalMessage = detail.refusalMessage ?? '';
          } catch {
            outcome = 'unknown';
          }
        }
      } else {
        const imageRefs: MessageAttachmentRef[] = [];
        const fileRefs: string[] = [];
        for (let i = 0; i < uploadedAttachments.length; i++) {
          const item = uploadedAttachments[i];
          if (item.isImage) {
            imageRefs.push({ path: item.path, previewUri: item.previewUri });
          } else {
            fileRefs.push(formatSessionFileReference(item.path));
          }
        }
        const effectiveText = fileRefs.length > 0
          ? (text.trim().length > 0 ? `${text.trimEnd()}\n${fileRefs.join(' ')}` : fileRefs.join(' '))
          : text;
        if (this.chatFence < 0 || (!effectiveText.trim() && imageRefs.length === 0)) {
          outcome = 'rejected';
        } else {
          const detail = await this.sendStructuredWithDetail(
            client,
            session.providerId,
            this.chatFence,
            effectiveText,
            clientMessageId,
            imageRefs,
            queueIfActive
          );
          outcome = detail.outcome;
          sendQueued = detail.queued === true;
          sendRefusalMessage = detail.refusalMessage ?? '';
        }
      }
      if (outcome === 'accepted') {
        if (sendQueued) {
          this.removePendingUserRow(scope, pendingId);
        }
        if (
          stagedTarget !== null &&
          this.stagedTargetSelection === stagedTarget &&
          this.catalogStore.currentHost?.id === host.id &&
          this.currentSession?.id === session.id
        ) {
          this.stagedTargetSelection = null;
        }
        this.feedStore.beginUserLiveView(host, workspace, session);
        void this.refreshQueuedMessages(true);
      }
      if (outcome === 'unknown' && canQueueOffline) {
        this.removePendingUserRow(scope, pendingId);
        this.offlineSendQueue.enqueue({
          hostId: host.id,
          sessionId: session.providerId,
          clientMessageId,
          text,
          needsVerification: true,
          pausedReason: 'ambiguous',
          lastError: t('platform.state.sendUnconfirmed')
        });
        if (this.catalogStore.currentHost?.id === host.id && this.currentSession?.id === session.id) {
          this.showSendOutcome(outcome);
        }
        return outcome;
      }
      if (outcome !== 'accepted') {
        this.removePendingUserRow(scope, pendingId);
        const isCurrent = this.catalogStore.currentHost?.id === host.id && this.currentSession?.id === session.id;
        if (isCurrent) {
          if (!this.draft) {
            this.draft = previousDraft;
            this.drafts?.set(host.id, key, previousDraft);
          }
          this.showSendOutcome(outcome, sendRefusalMessage);
        } else if (previousDraft && !(this.drafts?.get(host.id, key) ?? '')) {
          this.drafts?.set(host.id, key, previousDraft);
        }
      } else if (this.catalogStore.currentHost?.id === host.id && this.currentSession?.id === session.id) {
        this.showSendOutcome(outcome);
      }
      return outcome;
    } catch (error) {
      this.removePendingUserRow(scope, pendingId);
      const isCurrent = this.catalogStore.currentHost?.id === host.id && this.currentSession?.id === session.id;
      if (isCurrent && !this.draft) {
        this.draft = previousDraft;
        this.drafts?.set(host.id, key, previousDraft);
      } else if (!isCurrent && previousDraft && !(this.drafts?.get(host.id, key) ?? '')) {
        this.drafts?.set(host.id, key, previousDraft);
      }
      if (isCurrent) {
        this.bridge.setBanner((error as Error).message || t('session.failure.attachmentUnreadable'), true);
      }
      return attachments.length > 0 ? 'rejected' : null;
    } finally {
      if (sendRevision === this.chatRevision && scope === this.chatScope()) {
        this.sending = false;
        this.bridge.notifyImmediate('chat');
      }
    }
  }

  queuesDuringTurn(): boolean {
    return !this.currentSession?.terminal && this.runningTurnId.length > 0 &&
      this.hostCapabilities().includes(AGENT_SESSION_QUEUED_MESSAGES_RUNTIME_CAPABILITY);
  }

  hostSupportsConversationStop(hostId?: string): boolean {
    const resolvedHostId = hostId ?? this.catalogStore.currentHost?.id ?? '';
    if (!resolvedHostId || !this.service) {
      return false;
    }
    return Boolean(
      this.service.capabilities
        .get(resolvedHostId)
        ?.includes(AGENT_SESSION_CONVERSATION_STOP_RUNTIME_CAPABILITY)
    );
  }

  async cancelActiveTurn(): Promise<boolean> {
    if (this.stoppingTurn) {
      return false;
    }
    const host = this.catalogStore.currentHost;
    const session = this.currentSession;
    if (!host || !session) {
      return false;
    }
    if (isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(host.id)) {
      this.runningTurnId = '';
      this.kits?.haptics.impact('light');
      this.bridge.notifyChatStream();
      return true;
    }
    if (!this.service) {
      return false;
    }
    const revision = this.chatRevision;
    if (session.terminal) {
      const client = this.sessionClient(host.id);
      if (!client.isAuthenticated()) {
        this.showSendOutcome('disconnected');
        return false;
      }
      this.stoppingTurn = true;
      this.bridge.notifyImmediate('chat');
      try {
        await this.sendTerminalBytes('\x1b');
        this.kits?.haptics.impact('light');
        return true;
      } finally {
        if (revision === this.chatRevision) {
          this.stoppingTurn = false;
          this.bridge.notifyImmediate('chat');
        }
      }
    }
    if (!session.providerId || this.chatFence < 0) {
      this.bridge.setBanner(t('session.useNativeChatStop.stopNotSent'), true);
      return false;
    }
    const supportsConversationStop = this.hostSupportsConversationStop(host.id);
    const turnId = this.runningTurnId;
    if (!supportsConversationStop && !turnId) {
      this.bridge.setBanner(t('session.useNativeChatStop.stopNotSent'), true);
      return false;
    }
    const client = this.sessionClient(host.id);
    if (!client.isAuthenticated()) {
      this.showSendOutcome('disconnected');
      return false;
    }
    const targetFence = this.chatFence;
    const scope = conversationKey(host.id, session.providerId);
    const ticket = this.turnStops.begin(scope, turnId, targetFence);
    if (!ticket) {
      return false;
    }
    this.stoppingTurn = true;
    this.bridge.notifyImmediate('chat');
    try {
      const outcome = await cancelChatTurn(
        client,
        session.providerId,
        targetFence,
        turnId || undefined
      );
      this.turnStops.reply(ticket, outcome === 'rejected');
      if (revision !== this.chatRevision || this.chatScope() !== scope) {
        return outcome === 'accepted';
      }
      if (outcome !== 'rejected' && this.turnStops.waiting(scope)) {
        if (this.chatPollingFallback) {
          void this.refreshChat(revision);
        } else {
          this.chatController?.reacquireHold?.();
        }
      }
      if (outcome === 'accepted') {
        this.kits?.haptics.impact('light');
        return true;
      }
      if (outcome === 'unknown') {
        this.bridge.setBanner(t('session.useNativeChatStop.stopUnconfirmed'), true);
      } else {
        this.bridge.setBanner(t('session.useNativeChatStop.stopNotSent'), true);
      }
      return false;
    } finally {
      if (this.chatScope() === scope) {
        this.stoppingTurn = this.turnStops.waiting(scope);
        this.bridge.notifyImmediate('chat');
      }
    }
  }

  async sendTerminalBytes(sequence: string): Promise<void> {
    if (!this.catalogStore.currentHost || !this.currentSession?.terminal || !this.service) {
      return;
    }
    const host = this.catalogStore.currentHost;
    const session = this.currentSession;
    const client = this.trySessionClient(host.id);
    if (!client || !client.isAuthenticated()) {
      this.showSendOutcome('disconnected');
      return;
    }
    try {
      const result = await this.commands.sendApproval(
        client,
        session.terminal,
        sequence,
        this.commands.getClientId(host.id)
      );
      if (
        result !== 'dropped' &&
        result !== 'disconnected' &&
        this.catalogStore.currentHost?.id === host.id &&
        this.currentSession?.id === session.id
      ) {
        this.showSendOutcome(result);
      }
    } catch (error) {
      this.bridge.setBanner((error as Error).message, true);
    }
  }

  async attachToTerminal(source: 'photos' | 'files'): Promise<void> {
    if (
      this.attachingTerminal ||
      !this.catalogStore.currentHost ||
      !this.currentSession?.terminal ||
      !this.service ||
      !this.kits
    ) {
      return;
    }
    const host = this.catalogStore.currentHost;
    const session = this.currentSession;
    const terminalHandle = session.terminal;
    const initialClient = this.trySessionClient(host.id);
    if (!initialClient || !initialClient.isAuthenticated()) {
      this.bridge.setBanner(t('terminal.keyDock.attachDisconnected'), true);
      return;
    }

    const picked = source === 'photos'
      ? await this.kits.photos.pickMedia({ maxSelectNumber: 5, allowVideo: false })
      : await this.kits.files.pickDocuments({ maxSelectNumber: 5 });
    if (picked.length === 0) {
      return;
    }
    if (
      this.catalogStore.currentHost?.id !== host.id ||
      this.currentSession?.terminal !== terminalHandle
    ) {
      return;
    }

    const workspace = this.catalogStore.workspaces.find(
      (item: Workspace) => item.id === this.catalogStore.selectedWorkspace
    );
    const connectionId = resolveWorkspaceConnectionId(workspace);
    const agent = (session.agent || session.keyProfile || '').trim();

    this.attachingTerminal = true;
    this.bridge.notifyImmediate('chat');

    const uploadedPaths: string[] = [];
    let uploadError: Error | null = null;
    try {
      const logical = this.service.logicalClient(host.id);
      for (let i = 0; i < picked.length; i++) {
        if (
          this.catalogStore.currentHost?.id !== host.id ||
          this.currentSession?.terminal !== terminalHandle
        ) {
          return;
        }
        const item = picked[i];
        const base64: string = await this.kits.files.readFileAsBase64(
          item.uri,
          TERMINAL_CLIPBOARD_UPLOAD_MAX_BYTES
        );
        if (!base64 || base64.length === 0) {
          throw new Error(t('session.failure.attachmentEmpty'));
        }
        const path = await executeWithReconnectRetry(
          logical,
          () => uploadTerminalClipboardAttachment(
            this.sessionClient(host.id),
            base64,
            connectionId,
            item.name || undefined
          ),
          2,
          15000
        );
        uploadedPaths.push(path);
      }
    } catch (error) {
      uploadError = error instanceof Error ? error : new Error(String(error));
    }

    try {
      if (
        uploadedPaths.length > 0 &&
        this.catalogStore.currentHost?.id === host.id &&
        this.currentSession?.terminal === terminalHandle
      ) {
        const writes = buildTerminalAttachmentPasteWrites(uploadedPaths, agent);
        const clientId = this.commands.getClientId(host.id);
        for (let i = 0; i < writes.length; i++) {
          const outcome = await this.commands.sendTerminalInput(
            this.sessionClient(host.id),
            terminalHandle,
            writes[i],
            clientId
          );
          if (outcome !== 'accepted') {
            this.showSendOutcome(outcome);
            return;
          }
        }
        this.kits?.haptics.impact('selection');
      }
      if (
        uploadError &&
        this.catalogStore.currentHost?.id === host.id &&
        this.currentSession?.terminal === terminalHandle
      ) {
        this.bridge.setBanner(uploadError.message || t('terminal.keyDock.attachFailed'), true);
      }
    } catch (error) {
      if (
        this.catalogStore.currentHost?.id === host.id &&
        this.currentSession?.terminal === terminalHandle
      ) {
        this.bridge.setBanner((error as Error).message || t('terminal.keyDock.attachFailed'), true);
      }
    } finally {
      this.attachingTerminal = false;
      this.bridge.notifyImmediate('chat');
    }
  }

  async answerApprovalCard(card: ApprovalCard, choice: ApprovalChoice): Promise<void> {
    const session = this.currentSession;
    const host = this.catalogStore.currentHost;
    if (session && host && isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(host.id)) {
      this.approvals = this.approvals.filter((item: ApprovalCard) => item.itemId !== card.itemId);
      const denied = choice.send === 'deny';
      const isZh = this.settingsState.language.toLowerCase().startsWith('zh');
      const statusRow: ChatRow = {
        id: 'demo-approval-status-' + util.generateRandomUUID(),
        role: 'system',
        text: isZh
          ? (denied ? `已拒绝命令：${card.detail}` : `已确认执行：${card.detail}`)
          : (denied ? `Denied: ${card.detail}` : `Approved: ${card.detail}`),
        messageCategory: 'approval',
        categoryDetail: denied ? 'denied' : 'allowed'
      };
      this.chat = this.chat.concat(statusRow);
      this.kits?.haptics.notify('success');
      this.bridge.notifyChatStream();
      return;
    }
    if (!session || !host || !this.service || this.sending || (!card.dispatch && this.chatFence < 0) || !this.chatMode) {
      return;
    }
    const revision = this.chatRevision;
    const scope = conversationKey(host.id, session.providerId);
    if (card.dispatch) {
      if (!livePrompt(this.workerCards, card, card.expires, Date.now()) ||
        !card.options.some((o: ApprovalChoice) => o.send === choice.send)) {
        return;
      }
      this.sending = true;
      this.bridge.notify();
      try {
        const params: Record<string, Object> = {
          'dispatch': card.dispatch,
          'prompt': card.itemId,
          'decision': choice.send
        };
        if (choice.send === 'deny') {
          params['reason'] = 'Denied by the owner.';
        }
        const result = readResult(await this.sessionClient(host.id).request('orchestration.approvalAnswer', params));
        if (result['approvalId'] !== card.itemId) {
          throw new Error(t('platform.state.workerApprovalUnconfirmed'));
        }
        if (revision !== this.chatRevision || scope !== this.chatScope()) {
          return;
        }
        this.workerCards = this.workerCards.filter((c: ApprovalCard) => c !== card);
        this.syncOpenSessionLiveViewState();
        this.kits?.haptics.notify('success');
        void this.service.refresh(host.id).catch(() => {});
      } catch (error) {
        if (revision === this.chatRevision && scope === this.chatScope()) {
          this.bridge.setBanner((error as Error).message, true);
        }
      } finally {
        if (revision === this.chatRevision && scope === this.chatScope()) {
          this.sending = false;
          this.bridge.notify();
        }
      }
      return;
    }

    if (!livePrompt(this.approvals, card, card.expires, Date.now()) ||
      !card.options.some((item: ApprovalChoice) => item.send === choice.send)) {
      return;
    }
    let shouldReconcile = false;
    this.sending = true;
    this.bridge.notify();
    try {
      const request = approvalRequest(session.providerId, this.chatFence, card.itemId, card.revision, choice.send, util.generateRandomUUID());
      const response = readResult(await this.sessionClient(host.id).request('agentSession.respondToApproval', request));
      if (response['ok'] !== true) {
        shouldReconcile = true;
        throw new Error(t('application.feedAction.approvalNotConfirmed'));
      }
      if (revision !== this.chatRevision || scope !== this.chatScope()) {
        return;
      }
      this.approvals = this.approvals.filter((item: ApprovalCard) => item.itemId !== card.itemId || item.revision !== card.revision);
      this.syncOpenSessionLiveViewState();
      this.kits?.haptics.notify('success');
      void this.service.refresh(host.id).catch(() => {});
    } catch (error) {
      shouldReconcile = true;
      if (revision === this.chatRevision && scope === this.chatScope()) {
        this.bridge.setBanner((error as Error).message, true);
      }
    } finally {
      if (revision === this.chatRevision && scope === this.chatScope()) {
        this.sending = false;
        this.bridge.notify();
      }
      if (revision === this.chatRevision && scope === this.chatScope() && this.chatPollingFallback) {
        clearTimeout(this.chatTimer);
        this.chatFence = -1;
        this.approvals = [];
        this.questions = [];
        await this.refreshChat(++this.chatRevision);
      } else if (revision === this.chatRevision && scope === this.chatScope() && shouldReconcile) {
        await this.reconcileOpenChatPrompts(revision);
      }
    }
  }

  async answerQuestionCard(card: QuestionCard, answers: QuestionAnswer[]): Promise<void> {
    const session = this.currentSession;
    const host = this.catalogStore.currentHost;
    if (session && host && isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(host.id)) {
      this.questions = this.questions.filter((item: QuestionCard) => item.itemId !== card.itemId);
      this.kits?.haptics.notify('success');
      this.bridge.notifyChatStream();
      return;
    }
    if (!session || !host || !this.service || this.sending || this.chatFence < 0 || !this.chatMode) {
      return;
    }
    if (!livePrompt(this.questions, card, undefined, Date.now())) {
      return;
    }
    const scope = conversationKey(host.id, session.providerId);
    const revision = this.chatRevision;
    let shouldReconcile = false;
    this.sending = true;
    this.bridge.notify();
    try {
      const request = questionRequest(session.providerId, this.chatFence, card.itemId, card.revision, answers, util.generateRandomUUID());
      const response = readResult(await this.sessionClient(host.id).request('agentSession.respondToQuestion', request));
      if (response['ok'] !== true) {
        shouldReconcile = true;
        throw new Error(t('application.feedAction.answerNotConfirmed'));
      }
      if (revision !== this.chatRevision || scope !== this.chatScope()) {
        return;
      }
      this.questions = this.questions.filter((item: QuestionCard) => item.itemId !== card.itemId || item.revision !== card.revision);
      this.syncOpenSessionLiveViewState();
      this.kits?.haptics.notify('success');
      void this.service.refresh(host.id).catch(() => {});
    } catch (error) {
      shouldReconcile = true;
      if (revision === this.chatRevision && scope === this.chatScope()) {
        this.bridge.setBanner((error as Error).message, true);
      }
    } finally {
      if (revision === this.chatRevision && scope === this.chatScope()) {
        this.sending = false;
        this.bridge.notify();
      }
      if (revision === this.chatRevision && scope === this.chatScope() && this.chatPollingFallback) {
        clearTimeout(this.chatTimer);
        this.chatFence = -1;
        this.approvals = [];
        this.questions = [];
        await this.refreshChat(++this.chatRevision);
      } else if (revision === this.chatRevision && scope === this.chatScope() && shouldReconcile) {
        await this.reconcileOpenChatPrompts(revision);
      }
    }
  }

  private async reconcileOpenChatPrompts(revision: number): Promise<void> {
    const host = this.catalogStore.currentHost;
    const session = this.currentSession;
    if (
      revision !== this.chatRevision ||
      !host ||
      !session ||
      !this.service ||
      !this.chatMode ||
      session.terminal ||
      !session.providerId
    ) {
      return;
    }
    try {
      const snap = await readSessionPromptSnapshot(this.sessionClient(host.id), session.providerId);
      if (!snap || revision !== this.chatRevision) {
        return;
      }
      this.approvals = snap.approvals;
      this.questions = snap.questions;
      if (snap.fence >= 0) {
        this.chatFence = snap.fence;
      }
      this.syncOpenSessionLiveViewState();
      this.bridge.notifyChatStream();
    } catch {
      // Best-effort prompt reconciliation on failure
    }
  }

  private syncOpenSessionLiveViewState(): void {
    const hostId = this.catalogStore.currentHost?.id ?? '';
    const workspace = this.catalogStore.selectedWorkspace;
    const paneKey = this.currentSession?.paneKey ?? '';
    if (!hostId || !workspace || !paneKey) {
      return;
    }
    const waiting = this.approvals.length > 0 || this.questions.length > 0 || this.workerCards.length > 0;
    this.feedStore.updateSessionInteractionState(hostId, workspace, paneKey, waiting);
  }

  private showSendOutcome(outcome: SendOutcome, detailMessage?: string): void {
    if (outcome === 'accepted') {
      this.bridge.clearBanner();
    } else if (outcome === 'dropped') {
      return;
    } else if (outcome === 'disconnected') {
      this.bridge.setBanner(t('platform.state.sendDisconnected'), true);
    } else if (outcome === 'rejected') {
      const resolved = detailMessage && detailMessage.trim().length > 0
        ? detailMessage.trim()
        : t('platform.state.sendRejected');
      this.bridge.setBanner(resolved, true);
    } else {
      this.bridge.setBanner(t('platform.state.sendUnconfirmed'), true);
    }
  }

  private visualSourceKey(hostId: string, executionHost: string): string {
    return `${hostId}::${executionHost}`;
  }

  private resolveVisualTarget(
    sessionIdOverride?: string,
    hostIdOverride?: string,
    executionHostOverride?: string
  ): [string, string, string] {
    const hostId = hostIdOverride || this.catalogStore.currentHost?.id || '';
    const sessionId = sessionIdOverride || this.currentSession?.providerId || this.currentSession?.id || '';
    const executionHost =
      executionHostOverride !== undefined
        ? executionHostOverride
        : this.catalogStore.effectiveExecutionHostForWorkspace(hostId, this.catalogStore.selectedWorkspace);
    return [hostId, executionHost, sessionId];
  }

  activeVisualScopeKey(): string {
    const target = this.resolveVisualTarget();
    return `${target[0]}::${target[1]}::${target[2]}`;
  }

  peekSessionVisual(
    file: string,
    sessionIdOverride?: string,
    hostIdOverride?: string,
    executionHostOverride?: string
  ): HarmonyVisualReadyResult | null {
    const target = this.resolveVisualTarget(sessionIdOverride, hostIdOverride, executionHostOverride);
    const hostId = target[0];
    const executionHost = target[1];
    const sessionId = target[2];
    if (!hostId || !sessionId || !file) {
      return null;
    }
    return peekCachedVisual(this.visualSourceKey(hostId, executionHost), sessionId, file);
  }

  async readSessionVisual(
    file: string,
    forceRefresh: boolean = false,
    sessionIdOverride?: string,
    hostIdOverride?: string,
    executionHostOverride?: string
  ): Promise<HarmonyVisualReadResult> {
    const target = this.resolveVisualTarget(sessionIdOverride, hostIdOverride, executionHostOverride);
    const hostId = target[0];
    const executionHost = target[1];
    const sessionId = target[2];
    if (!hostId || !sessionId || !file || !this.service) {
      return {
        kind: 'unreachable',
        html: '',
        revision: '',
        hasLocalImages: true,
        hasRetryableImageFailure: false,
        staticLinks: []
      };
    }
    const client = this.sessionClient(hostId, executionHost);
    const source: HarmonyVisualRpcSource = {
      sourceKey: this.visualSourceKey(hostId, executionHost),
      sessionId,
      request: async (
        method: string,
        params: Record<string, object | string | number | boolean>,
        timeoutMs: number
      ): Promise<HarmonyVisualRpcResponse> => {
        const res = await client.request(method, params as Object, undefined, timeoutMs);
        return {
          ok: res.ok,
          result: res.result as object | undefined,
          errorCode: res.error?.code,
          errorMessage: res.error?.message
        };
      }
    };
    const labels: HarmonyVisualImageLabels = {
      notFound: t('chat.nativeChatVisual.imageNotFound'),
      notAnImage: t('chat.nativeChatVisual.imageNotAnImage'),
      tooLarge: t('chat.nativeChatVisual.imageTooLarge'),
      unavailable: t('chat.nativeChatVisual.imageUnavailable')
    };
    return await readHarmonyVisual(source, file, labels, forceRefresh);
  }

  hostCapabilities(hostId?: string): string[] {
    const resolvedHostId = hostId ?? this.catalogStore.currentHost?.id ?? '';
    if (!resolvedHostId || !this.service) {
      return [];
    }
    return this.service.capabilities.get(resolvedHostId) ?? [];
  }

  harnessSwitchUnavailableReason(hostId?: string): HarnessSwitchUnavailableReason {
    const resolvedHostId = hostId ?? this.catalogStore.currentHost?.id ?? '';
    if (!resolvedHostId || !this.service || this.chatReadOnlyOffline) {
      return 'host-unreachable';
    }
    if (isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(resolvedHostId)) {
      return '';
    }
    if (!this.catalogStore.connectedIds.includes(resolvedHostId)) {
      return 'host-unreachable';
    }
    const caps = this.hostCapabilities(resolvedHostId);
    if (caps.includes(AGENT_SESSION_SWITCH_PROVIDER_V2_CAPABILITY)) {
      return '';
    }
    if (caps.includes(AGENT_SESSION_CONVERSATION_STOP_RUNTIME_CAPABILITY) || this.chatFence >= 0) {
      return 'host-outdated';
    }
    return 'host-unsupported';
  }

  supportsStagedTargetSelection(hostId?: string): boolean {
    return this.hostCapabilities(hostId).includes(AGENT_SESSION_STAGED_TARGET_SELECTION_V1_CAPABILITY);
  }

  private toHarnessModelOptions(items: SessionOptionItem[]): HarnessSwitchModelOption[] {
    const result: HarnessSwitchModelOption[] = [];
    for (let i = 0; i < items.length; i++) {
      result.push({
        id: items[i].id,
        label: items[i].label,
        isDefault: i === 0
      });
    }
    return result;
  }

  async loadHarnessAgents(currentAgentId: string, currentAgentModels: SessionOptionItem[] = []): Promise<void> {
    const host = this.catalogStore.currentHost;
    const baseAgents: HarnessSwitchAgentOption[] = [];
    for (let i = 0; i < chatAgents.length; i++) {
      const entry: ChatAgent = chatAgents[i];
      const option: HarnessSwitchAgentOption = {
        agentId: entry.id,
        label: entry.label
      };
      if (entry.id === currentAgentId && currentAgentModels.length > 0) {
        option.models = this.toHarnessModelOptions(currentAgentModels);
      }
      baseAgents.push(option);
    }
    this.harnessAgents = baseAgents;
    this.harnessInventoryFailed = false;
    if (!host || !this.service || !this.catalogStore.connectedIds.includes(host.id)) {
      return;
    }
    if (isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(host.id)) {
      return;
    }
    const client = this.sessionClient(host.id);
    const workspaceId = this.catalogStore.selectedWorkspace ?? '';
    const updated: HarnessSwitchAgentOption[] = [];
    let anyFailed = false;
    for (let i = 0; i < baseAgents.length; i++) {
      const item = baseAgents[i];
      if (item.models && item.models.length > 0) {
        updated.push(item);
        continue;
      }
      try {
        const params: Record<string, Object> = { 'agent': item.agentId };
        if (workspaceId) {
          params['worktree'] = workspaceId.startsWith('id:') ? workspaceId : ('id:' + workspaceId);
        }
        const raw = readResult(await client.request('agentSession.modelCatalog', params, undefined, 8000));
        const parsed = this.parseModelOptionsFromRaw(raw['models']);
        updated.push({
          agentId: item.agentId,
          label: item.label,
          models: parsed.length > 0 ? this.toHarnessModelOptions(parsed) : undefined
        });
      } catch {
        anyFailed = true;
        updated.push(item);
      }
    }
    if (this.catalogStore.currentHost?.id === host.id) {
      this.harnessAgents = updated;
      this.harnessInventoryFailed = anyFailed && updated.every(
        (entry: HarnessSwitchAgentOption) => !entry.models || entry.models.length === 0
      );
      this.bridge.notifyImmediate('chat');
    }
  }

  async confirmHarnessSwitch(
    target: HarnessSwitchTarget,
    currentAgentId: string,
    currentModelId: string
  ): Promise<boolean> {
    if (target.agentId === currentAgentId && target.modelId === currentModelId) {
      return await this.clearStagedTargetSelection();
    }
    const host = this.catalogStore.currentHost;
    const session = this.currentSession;
    if (!host || !session || session.terminal || !session.providerId) {
      return false;
    }
    if (isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(host.id)) {
      this.stagedTargetSelection = target;
      this.kits?.haptics.impact('light');
      this.bridge.notifyImmediate('chat');
      return true;
    }
    const reason = this.harnessSwitchUnavailableReason(host.id);
    if (reason.length > 0 || !this.service) {
      return false;
    }
    const opts: Record<string, string> = {};
    if (target.modelId.length > 0) {
      opts['model'] = target.modelId;
    }
    const payload: TargetSelectionPayload | null = buildTargetSelection(
      target.agentId,
      target.modelId.length > 0 ? opts : undefined
    );
    if (!payload) {
      return false;
    }
    if (this.supportsStagedTargetSelection(host.id) && this.chatFence >= 0) {
      this.harnessSwitchBusy = true;
      this.bridge.notifyImmediate('chat');
      try {
        const client = this.sessionClient(host.id);
        const req = setTargetSelectionRequest(
          session.providerId,
          this.chatFence,
          payload,
          util.generateRandomUUID()
        );
        const resp = await client.request(AGENT_SESSION_SET_TARGET_SELECTION_METHOD, req as Object);
        if (!resp.ok) {
          this.bridge.setBanner(
            resp.error?.message || tDynamic('session.harnessSwitch.loadFailed', undefined, "Couldn't load agents"),
            true
          );
          return false;
        }
        this.stagedTargetSelection = target;
        this.kits?.haptics.impact('light');
        this.bridge.notifyImmediate('chat');
        return true;
      } catch (err) {
        this.bridge.setBanner((err as Error).message || t('platform.state.updateOptionFailed'), true);
        return false;
      } finally {
        this.harnessSwitchBusy = false;
        this.bridge.notifyImmediate('chat');
      }
    }
    this.stagedTargetSelection = target;
    this.kits?.haptics.impact('light');
    this.bridge.notifyImmediate('chat');
    return true;
  }

  async clearStagedTargetSelection(): Promise<boolean> {
    const host = this.catalogStore.currentHost;
    const session = this.currentSession;
    if (
      host &&
      session &&
      !session.terminal &&
      session.providerId &&
      this.service &&
      this.catalogStore.connectedIds.includes(host.id) &&
      this.supportsStagedTargetSelection(host.id) &&
      this.chatFence >= 0 &&
      !(isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(host.id))
    ) {
      this.harnessSwitchBusy = true;
      this.bridge.notifyImmediate('chat');
      try {
        const client = this.sessionClient(host.id);
        const req = setTargetSelectionRequest(
          session.providerId,
          this.chatFence,
          null,
          util.generateRandomUUID()
        );
        const resp = await client.request(AGENT_SESSION_SET_TARGET_SELECTION_METHOD, req as Object);
        if (!resp.ok) {
          this.bridge.setBanner(resp.error?.message || t('platform.state.updateOptionFailed'), true);
          return false;
        }
      } catch (err) {
        this.bridge.setBanner((err as Error).message || t('platform.state.updateOptionFailed'), true);
        return false;
      } finally {
        this.harnessSwitchBusy = false;
      }
    }
    this.stagedTargetSelection = null;
    this.bridge.notifyImmediate('chat');
    return true;
  }

  private extractQueuedMessageText(body: Record<string, Object> | undefined): string {
    if (!body || typeof body !== 'object') {
      return '';
    }
    const blocks = body['blocks'];
    const content = Array.isArray(blocks) ? blocks : body['content'];
    if (typeof content === 'string') {
      return content.trim();
    }
    if (Array.isArray(content)) {
      const parts: string[] = [];
      const arr = content as Object[];
      for (let i = 0; i < arr.length; i++) {
        const block = arr[i];
        if (typeof block === 'string' && block.trim()) {
          parts.push(block.trim());
        } else if (block && typeof block === 'object') {
          const rec = block as Record<string, Object>;
          if (typeof rec['text'] === 'string' && (rec['text'] as string).trim()) {
            parts.push((rec['text'] as string).trim());
          }
        }
      }
      if (parts.length > 0) {
        return parts.join('\n');
      }
    }
    if (typeof body['text'] === 'string') {
      return (body['text'] as string).trim();
    }
    return '';
  }

  private countQueuedMessageAttachments(body: Record<string, Object> | undefined): number {
    if (!body || typeof body !== 'object') {
      return 0;
    }
    const blocks = body['blocks'];
    const content = Array.isArray(blocks) ? blocks : body['content'];
    if (!Array.isArray(content)) {
      return 0;
    }
    let count = 0;
    const arr = content as Object[];
    for (let i = 0; i < arr.length; i++) {
      const block = arr[i];
      if (block && typeof block === 'object') {
        const kind = (block as Record<string, Object>)['type'];
        if (kind === 'image' || kind === 'attachment' || kind === 'file') {
          count++;
        }
      }
    }
    return count;
  }

  private parseQueuedMessagesFromPage(page: Record<string, Object> | undefined): void {
    if (!page || typeof page !== 'object') {
      return;
    }
    const rawList = page['queuedMessages'];
    if (rawList === undefined) {
      return;
    }
    const nextItems: QueuedMessageItem[] = [];
    let nextRevision = '';
    let nextBlock = '';
    if (Array.isArray(rawList)) {
      const arr = rawList as Object[];
      for (let i = 0; i < arr.length; i++) {
        const rawEntry = arr[i];
        if (!rawEntry || typeof rawEntry !== 'object') {
          continue;
        }
        const rec = rawEntry as Record<string, Object>;
        const id = typeof rec['messageId'] === 'string' ? (rec['messageId'] as string).trim() : '';
        if (!id) {
          continue;
        }
        if (i === 0 && typeof rec['batchRevision'] === 'string') {
          nextRevision = (rec['batchRevision'] as string).trim();
        }
        if (i === 0 && typeof rec['batchBlock'] === 'string') {
          nextBlock = (rec['batchBlock'] as string).trim();
        }
        const body = rec['body'] as Record<string, Object> | undefined;
        const isReturned = rec['state'] === 'returned';
        const isPaused = rec['paused'] === true;
        const itemState: QueuedMessageState = isReturned ? 'returned' : (isPaused ? 'paused' : 'queued');
        const reason = typeof rec['returnedReason'] === 'string' ? (rec['returnedReason'] as string).trim() : '';
        const canMutateServerQueue = !this.chatReadOnlyOffline;
        const item: QueuedMessageItem = {
          id: id,
          text: this.extractQueuedMessageText(body),
          state: itemState,
          attachmentCount: this.countQueuedMessageAttachments(body),
          caption: reason.length > 0 ? reason : undefined,
          needsAttention: isReturned || isPaused,
          canEdit: false,
          canRemove: canMutateServerQueue
        };
        nextItems.push(item);
      }
    }
    const nextPaused = page['queuePause'] !== undefined && page['queuePause'] !== null;
    const nextSendsNext = page['nextQueuedMessageId'] === undefined
      ? true
      : page['nextQueuedMessageId'] !== null;
    this.serverQueuedMessages = nextItems;
    this.queueBatchRevision = nextRevision;
    this.queueBatchBlock = nextBlock;
    this.serverQueuePaused = nextPaused;
    this.serverQueueSendsNext = nextSendsNext;
    this.prunePendingRowsMatchedByServerQueue();
    this.syncQueuedMessagesView();
  }

  private prunePendingRowsMatchedByServerQueue(): void {
    if (this.serverQueuedMessages.length === 0) {
      return;
    }
    const scope = this.chatScope();
    const pending = this.pendingUserMessages.get(scope);
    if (!pending || pending.length === 0) {
      return;
    }
    const queuedTexts: string[] = [];
    for (let i = 0; i < this.serverQueuedMessages.length; i++) {
      const text = this.serverQueuedMessages[i].text.trim();
      if (text.length > 0) {
        queuedTexts.push(text);
      }
    }
    if (queuedTexts.length === 0) {
      return;
    }
    const removedIds = new Set<string>();
    const kept: ChatRow[] = [];
    for (let i = 0; i < pending.length; i++) {
      const row = pending[i];
      const idx = queuedTexts.indexOf(row.text.trim());
      if (idx >= 0) {
        queuedTexts.splice(idx, 1);
        removedIds.add(row.id);
      } else {
        kept.push(row);
      }
    }
    if (removedIds.size === 0) {
      return;
    }
    if (kept.length === 0) {
      this.pendingUserMessages.delete(scope);
    } else {
      this.pendingUserMessages.set(scope, kept);
    }
    this.chat = this.chat.filter((row: ChatRow) => !removedIds.has(row.id));
  }

  private async fetchFreshChatFence(client: DirectTransport, sessionId: string): Promise<number> {
    if (!sessionId) {
      return -1;
    }
    try {
      const histParams: Record<string, Object> = {
        'sessionId': sessionId,
        'direction': 'tail',
        'limit': 1
      };
      const hist = readResult(await client.request('agentSession.history', histParams));
      const page = hist['page'] as Record<string, Object> | undefined;
      if (page && typeof page['fence'] === 'number' && (page['fence'] as number) >= 0) {
        return page['fence'] as number;
      }
    } catch {
      // Ignore history fence probe failure
    }
    return -1;
  }

  private async sendStructuredWithDetail(
    client: DirectTransport,
    sessionId: string,
    fence: number,
    text: string,
    clientMessageId: string,
    imageRefs: MessageAttachmentRef[] = [],
    delivery?: 'queue-if-active'
  ): Promise<MessageSendDetail> {
    if (fence < 0 || (!text.trim() && imageRefs.length === 0)) {
      return { outcome: 'rejected' };
    }
    const buildParams = (targetFence: number, opId: string): Object => {
      const reqObj = messageRequest(
        sessionId,
        targetFence,
        text,
        util.generateRandomUUID(),
        imageRefs,
        delivery
      ) as Record<string, Object>;
      const envelope = reqObj['envelope'] as Record<string, Object> | undefined;
      if (envelope && typeof envelope === 'object' && opId.length > 0) {
        envelope['clientOperationId'] = opId;
      }
      return reqObj as Object;
    };
    try {
      const scope = this.chatScope();
      const revision = this.chatRevision;
      const first = messageSendDetail(await client.request('agentSession.send', buildParams(fence, clientMessageId)));
      if (first.outcome === 'rejected' && first.refusalCode === 'agent_session_fence_mismatch') {
        const freshFence = await this.fetchFreshChatFence(client, sessionId);
        if (freshFence >= 0 && freshFence !== fence && scope === this.chatScope() &&
          revision === this.chatRevision && this.currentSession?.providerId === sessionId && this.chatFence === fence) {
          this.chatFence = freshFence;
          const retryOpId = formatClientOperationId(util.generateRandomUUID());
          return messageSendDetail(await client.request('agentSession.send', buildParams(freshFence, retryOpId)));
        }
      }
      return first;
    } catch {
      return { outcome: 'unknown' };
    }
  }

  private async sendStructuredWithClientMessageId(
    client: DirectTransport,
    sessionId: string,
    fence: number,
    text: string,
    clientMessageId: string,
    imageRefs: MessageAttachmentRef[] = [],
    delivery?: 'queue-if-active'
  ): Promise<SendOutcome> {
    const detail = await this.sendStructuredWithDetail(
      client,
      sessionId,
      fence,
      text,
      clientMessageId,
      imageRefs,
      delivery
    );
    return detail.outcome;
  }

  private offlineSendCaption(entry: OfflineSendItem): string {
    if (entry.state === 'verifying') {
      return tDynamic(
        'session.queuedMessages.verifyingOffline',
        undefined,
        'Checking if desktop received this message…'
      );
    }
    if (entry.state === 'sending') {
      return tDynamic('session.queuedMessages.sendingOffline', undefined, 'Sending…');
    }
    if (entry.state === 'paused') {
      if (entry.pausedReason === 'ambiguous') {
        return tDynamic(
          'session.queuedMessages.ambiguousOffline',
          undefined,
          'Delivery unconfirmed · tap retry to verify'
        );
      }
      if (entry.pausedReason === 'closed') {
        return tDynamic(
          'session.queuedMessages.restoredOffline',
          undefined,
          'Paused after restart · tap retry to verify'
        );
      }
      return entry.lastError || tDynamic(
        'session.queuedMessages.pausedOffline',
        undefined,
        'Paused · tap retry to send'
      );
    }
    if (entry.state === 'failed') {
      return entry.lastError || tDynamic(
        'session.queuedMessages.failedOffline',
        undefined,
        'Send failed · tap retry'
      );
    }
    return tDynamic('session.queuedMessages.waitingOffline', undefined, 'Waiting to reconnect');
  }

  private syncQueuedMessagesView(): void {
    const hostId = this.catalogStore.currentHost?.id ?? '';
    const sessionId = (this.currentSession && !this.currentSession.terminal)
      ? this.currentSession.providerId
      : '';
    const offlineItems = (hostId && sessionId)
      ? this.offlineSendQueue.list(hostId, sessionId)
      : [];
    const merged: QueuedMessageItem[] = this.serverQueuedMessages.slice();
    let offlinePaused = false;
    for (let i = 0; i < offlineItems.length; i++) {
      const entry = offlineItems[i];
      const needsAttention = entry.state === 'paused' || entry.state === 'failed';
      if (needsAttention) {
        offlinePaused = true;
      }
      const inFlight = entry.state === 'sending' || entry.state === 'verifying';
      const entryId = entry.clientMessageId;
      const mapped: QueuedMessageItem = {
        id: entryId,
        text: entry.text,
        state: entry.state,
        caption: this.offlineSendCaption(entry),
        needsAttention: needsAttention,
        canEdit: !inFlight,
        canRemove: !inFlight,
        canRetry: needsAttention,
        isOffline: true,
        onRetry: () => {
          void this.retryOfflineQueuedMessage(entryId);
        }
      };
      merged.push(mapped);
    }
    this.queuedMessages = merged;
    this.queuePaused = this.serverQueuePaused || offlinePaused;
    this.queueSendsNext = this.serverQueueSendsNext;
    this.bridge.notifyImmediate('chat');
  }

  private hasRecentUserMessageInChat(clientMessageId: string, text: string): boolean {
    const targetText = text.trim();
    const pendingId = 'pending:' + clientMessageId;
    const start = Math.max(0, this.chat.length - 20);
    for (let i = this.chat.length - 1; i >= start; i--) {
      const row = this.chat[i];
      if (row.role !== 'user' || row.pending === true) {
        continue;
      }
      if (row.pendingClientId === pendingId || row.pendingClientId === clientMessageId) {
        return true;
      }
      if (targetText.length > 0 && row.text.trim() === targetText) {
        return true;
      }
    }
    return false;
  }

  async flushOfflineSends(
    hostIdOverride?: string,
    sessionIdOverride?: string,
    manualClientMessageId?: string,
    includePaused: boolean = false
  ): Promise<void> {
    const host = this.catalogStore.currentHost;
    const session = this.currentSession;
    const hostId = hostIdOverride || host?.id || '';
    const sessionId = sessionIdOverride || (session && !session.terminal ? session.providerId : '');
    if (!hostId || !sessionId || !this.service) {
      return;
    }
    const scope = conversationKey(hostId, sessionId);
    const revision = this.chatRevision;
    const stillHere = (): boolean => scope === this.chatScope() && revision === this.chatRevision;
    if (!stillHere() || !this.offlineSendQueue.hasPendingForScope(hostId, sessionId)) {
      return;
    }
    const caps = this.hostCapabilities(hostId);
    if (caps.length > 0) {
      this.commands.setHostCapabilities(hostId, caps);
    }
    const client = this.sessionClient(hostId);
    if (!client.isAuthenticated() || this.chatFence < 0) {
      this.syncQueuedMessagesView();
      return;
    }
    const workspace = this.catalogStore.selectedWorkspace;
    const summary = await this.offlineSendQueue.flushScope(
      hostId,
      sessionId,
      {
        checkSendRecorded: (targetHostId: string, targetSessionId: string, messageId: string) =>
          this.commands.checkSendRecorded(client, targetHostId, targetSessionId, messageId),
        isConnected: (_targetHostId: string): boolean => stillHere() && client.isAuthenticated(),
        hasMessageInHistory: (_targetHostId: string, _targetSessionId: string, messageId: string, text: string): boolean =>
          stillHere() && this.hasRecentUserMessageInChat(messageId, text),
        sendMessage: async (item: OfflineSendItem): Promise<OfflineSendReplayOutcome> => {
          if (!stillHere() || !client.isAuthenticated() || this.stoppingTurn) {
            return 'disconnected';
          }
          if (this.chatFence < 0) {
            return 'disconnected';
          }
          const outcome = await this.sendStructuredWithClientMessageId(
            client,
            item.sessionId,
            this.chatFence,
            item.text,
            item.clientMessageId,
            [],
            this.queuesDuringTurn() ? 'queue-if-active' : undefined
          );
          if (outcome === 'accepted') {
            return 'accepted';
          }
          if (outcome === 'rejected') {
            return 'rejected';
          }
          return 'unknown';
        }
      },
      {
        manualClientMessageId,
        includePaused
      }
    );
    if (!stillHere()) {
      return;
    }
    this.syncQueuedMessagesView();
    if (summary.sent.length > 0 || summary.confirmedRecorded.length > 0) {
      if (host && session) {
        this.feedStore.beginUserLiveView(host, workspace, session);
      }
      this.bridge.clearBanner();
      void this.refreshQueuedMessages(true);
      if (this.chatPollingFallback) {
        void this.refreshChat(this.chatRevision);
      }
    }
  }

  async retryOfflineQueuedMessage(clientMessageId: string): Promise<void> {
    const hostId = this.catalogStore.currentHost?.id ?? '';
    const sessionId = (this.currentSession && !this.currentSession.terminal)
      ? this.currentSession.providerId
      : '';
    if (!hostId || !sessionId || !clientMessageId) {
      return;
    }
    this.queueBusyItemId = clientMessageId;
    this.queueBusyAction = 'retry';
    this.bridge.notifyImmediate('chat');
    try {
      await this.flushOfflineSends(hostId, sessionId, clientMessageId, false);
    } finally {
      if (this.queueBusyItemId === clientMessageId) {
        this.queueBusyItemId = '';
        this.queueBusyAction = '';
        this.bridge.notifyImmediate('chat');
      }
    }
  }

  async refreshQueuedMessages(force: boolean = false): Promise<void> {
    const host = this.catalogStore.currentHost;
    const session = this.currentSession;
    if (
      !host ||
      !session ||
      session.terminal ||
      !session.providerId ||
      !this.service ||
      this.chatReadOnlyOffline ||
      !this.catalogStore.connectedIds.includes(host.id)
    ) {
      return;
    }
    if (isDemoModeEffective(this.settingsState.demoModeEnabled) && isDemoShowcaseHostId(host.id)) {
      return;
    }
    const now = Date.now();
    if (!force && (this.queueProbeInFlight || now - this.lastQueueProbeAt < 1500)) {
      return;
    }
    const revision = this.chatRevision;
    this.queueProbeInFlight = true;
    this.lastQueueProbeAt = now;
    try {
      const params: Record<string, Object> = {
        'sessionId': session.providerId,
        'direction': 'tail',
        'limit': 1
      };
      const hist = readResult(await this.sessionClient(host.id).request('agentSession.history', params));
      if (revision !== this.chatRevision) {
        return;
      }
      const page = hist['page'] as Record<string, Object> | undefined;
      this.parseQueuedMessagesFromPage(page);
    } catch {
      // Best-effort tail probe for queued drafts; keep existing state.
    } finally {
      if (revision === this.chatRevision) {
        this.queueProbeInFlight = false;
      }
    }
  }

  queueBatchEligibility(): QueueBatchEligibility {
    const hostId = this.catalogStore.currentHost?.id ?? '';
    const ids = this.serverQueuedMessages.map((m: QueuedMessageItem) => m.id);
    const working = this.runningTurnId.length > 0 || this.sending;
    const unavailable = !hostId || !this.service || this.chatReadOnlyOffline ||
      !this.catalogStore.connectedIds.includes(hostId) || this.chatFence < 0;
    return evaluateQueueBatchEligibility(
      this.hostCapabilities(hostId),
      this.queueBatchRevision || undefined,
      ids,
      working,
      this.runningTurnId || null,
      this.queueSendsNext,
      this.stoppingTurn,
      this.approvals.length > 0 || this.questions.length > 0 || this.workerCards.length > 0,
      this.queueEditingItemId.length > 0,
      unavailable
    );
  }

  canSendQueuedBatchLive(): boolean {
    return canSendQueueBatchLive(
      this.hostCapabilities(),
      this.runningTurnId || null,
      this.queueSendsNext
    );
  }

  canSendSingleQueuedMessageNow(): boolean {
    const hostId = this.catalogStore.currentHost?.id ?? '';
    const session = this.currentSession;
    if (
      !hostId ||
      !session ||
      session.terminal ||
      !session.providerId ||
      !this.service ||
      this.chatReadOnlyOffline ||
      this.stoppingTurn ||
      !this.catalogStore.connectedIds.includes(hostId)
    ) {
      return false;
    }
    return this.serverQueuedMessages.length === 1;
  }

  canSendQueuedAction(): boolean {
    const hostId = this.catalogStore.currentHost?.id ?? '';
    const sessionId = (this.currentSession && !this.currentSession.terminal)
      ? this.currentSession.providerId
      : '';
    if (this.queuedMessages.length === 0) {
      return false;
    }
    if (this.canSendSingleQueuedMessageNow()) {
      return true;
    }
    if (this.serverQueuedMessages.length >= 2 && this.queueBatchEligibility().eligible) {
      return true;
    }
    if (
      hostId.length > 0 &&
      sessionId.length > 0 &&
      this.serverQueuedMessages.length === 0 &&
      this.catalogStore.connectedIds.includes(hostId) &&
      this.offlineSendQueue.hasPendingForScope(hostId, sessionId)
    ) {
      return true;
    }
    return false;
  }

  async sendQueuedMessageNow(messageId: string): Promise<boolean> {
    const host = this.catalogStore.currentHost;
    const session = this.currentSession;
    if (!host || !session || session.terminal || !session.providerId || !this.service || !messageId) {
      return false;
    }
    const client = this.trySessionClient(host.id);
    if (!client || !client.isAuthenticated()) {
      this.showSendOutcome('disconnected');
      return false;
    }
    let fence = this.chatFence;
    if (fence < 0) {
      fence = await this.fetchFreshChatFence(client, session.providerId);
      if (fence >= 0) {
        this.chatFence = fence;
      }
    }
    if (fence < 0) {
      return false;
    }
    const req = buildQueuedMessageSendRequest(
      session.providerId,
      fence,
      messageId,
      util.generateRandomUUID()
    );
    if (!req) {
      return false;
    }
    const revision = this.chatRevision;
    const scope = this.chatScope();
    this.queueSendAllBusy = true;
    this.queueBusyItemId = messageId;
    this.queueBusyAction = 'retry';
    this.bridge.notifyImmediate('chat');
    try {
      let detail = messageSendDetail(
        await client.request(AGENT_SESSION_QUEUED_MESSAGE_SEND_METHOD, req as Object)
      );
      if (detail.outcome === 'rejected' && detail.refusalCode === 'agent_session_fence_mismatch') {
        const freshFence = await this.fetchFreshChatFence(client, session.providerId);
        if (freshFence >= 0 && freshFence !== fence && revision === this.chatRevision && scope === this.chatScope()) {
          this.chatFence = freshFence;
          const retryReq = buildQueuedMessageSendRequest(
            session.providerId,
            freshFence,
            messageId,
            util.generateRandomUUID()
          );
          if (retryReq) {
            detail = messageSendDetail(
              await client.request(AGENT_SESSION_QUEUED_MESSAGE_SEND_METHOD, retryReq as Object)
            );
          }
        }
      }
      if (revision !== this.chatRevision || scope !== this.chatScope()) {
        return detail.outcome === 'accepted';
      }
      if (detail.outcome === 'accepted') {
        this.kits?.haptics.impact('medium');
        this.bridge.clearBanner();
      } else {
        this.showSendOutcome(detail.outcome, detail.refusalMessage ?? '');
      }
      void this.refreshQueuedMessages(true);
      return detail.outcome === 'accepted';
    } catch (err) {
      if (revision === this.chatRevision && scope === this.chatScope()) {
        this.bridge.setBanner((err as Error).message || t('session.failure.writeFailed'), true);
        void this.refreshQueuedMessages(true);
      }
      return false;
    } finally {
      if (revision === this.chatRevision && scope === this.chatScope()) {
        this.queueSendAllBusy = false;
        this.queueBusyItemId = '';
        this.queueBusyAction = '';
        this.bridge.notifyImmediate('chat');
      }
    }
  }

  async sendAllQueuedMessages(): Promise<boolean> {
    if (this.queueSendAllBusy) {
      return false;
    }
    const host = this.catalogStore.currentHost;
    const session = this.currentSession;
    if (!host || !session || session.terminal || !session.providerId || !this.service) {
      return false;
    }
    const hasOffline = this.offlineSendQueue.hasPendingForScope(host.id, session.providerId);
    if (this.serverQueuedMessages.length === 1) {
      return await this.sendQueuedMessageNow(this.serverQueuedMessages[0].id);
    }
    if (this.serverQueuedMessages.length < 2) {
      if (hasOffline) {
        this.queueSendAllBusy = true;
        this.bridge.notifyImmediate('chat');
        try {
          this.offlineSendQueue.resumeScope(host.id, session.providerId);
          await this.flushOfflineSends(host.id, session.providerId, undefined, true);
          return true;
        } finally {
          this.queueSendAllBusy = false;
          this.bridge.notifyImmediate('chat');
        }
      }
      return false;
    }
    if (this.chatFence < 0) {
      return false;
    }
    const eligibility = this.queueBatchEligibility();
    if (!eligibility.eligible) {
      if (eligibility.block.length > 0) {
        this.bridge.setBanner(formatQueueBatchBlockReason(eligibility.block), true);
      }
      return false;
    }
    const ids = this.serverQueuedMessages.map((m: QueuedMessageItem) => m.id);
    const req = buildQueueBatchSendRequest(
      session.providerId,
      this.chatFence,
      this.queueBatchRevision,
      ids,
      util.generateRandomUUID()
    );
    if (!req) {
      return false;
    }
    const revision = this.chatRevision;
    const scope = this.chatScope();
    this.queueSendAllBusy = true;
    this.bridge.notifyImmediate('chat');
    try {
      readResult(await this.sessionClient(host.id).request(AGENT_SESSION_QUEUE_BATCH_METHOD, req as Object));
      if (revision !== this.chatRevision || scope !== this.chatScope()) {
        return true;
      }
      this.kits?.haptics.impact('medium');
      void this.refreshQueuedMessages(true);
      return true;
    } catch (err) {
      if (revision === this.chatRevision && scope === this.chatScope()) {
        this.bridge.setBanner((err as Error).message || t('session.failure.writeFailed'), true);
        void this.refreshQueuedMessages(true);
      }
      return false;
    } finally {
      if (revision === this.chatRevision && scope === this.chatScope()) {
        this.queueSendAllBusy = false;
        this.bridge.notifyImmediate('chat');
      }
    }
  }

  editQueuedMessage(item: QueuedMessageItem): void {
    if (item.isOffline === true) {
      const host = this.catalogStore.currentHost;
      const session = this.currentSession;
      if (!host || !session || session.terminal || !session.providerId) {
        return;
      }
      const key = session.terminal || session.providerId;
      this.offlineEditingKey = item.id;
      this.queueEditingItemId = item.id;
      this.draft = item.text;
      this.drafts?.set(host.id, key, item.text);
      this.bridge.setBanner(
        tDynamic('session.queuedMessages.editingOffline', undefined, 'Editing queued message — send to update'),
        false
      );
      this.bridge.notifyImmediate('chat');
      return;
    }
    this.bridge.setBanner(tDynamic('session.queuedMessages.edit', undefined, 'Edit message'), false);
  }

  removeQueuedMessage(item: QueuedMessageItem): void {
    if (item.isOffline === true) {
      const hostId = this.catalogStore.currentHost?.id ?? '';
      const sessionId = (this.currentSession && !this.currentSession.terminal)
        ? this.currentSession.providerId
        : '';
      if (!hostId || !sessionId) {
        return;
      }
      this.offlineSendQueue.remove(hostId, sessionId, item.id);
      if (this.offlineEditingKey === item.id) {
        this.offlineEditingKey = '';
        this.queueEditingItemId = '';
      }
      this.kits?.haptics.impact('light');
      this.syncQueuedMessagesView();
      return;
    }
    void this.deleteServerQueuedMessage(item.id);
  }

  private async deleteServerQueuedMessage(messageId: string): Promise<boolean> {
    const host = this.catalogStore.currentHost;
    const session = this.currentSession;
    if (!host || !session || session.terminal || !session.providerId || !this.service || !messageId) {
      return false;
    }
    const client = this.trySessionClient(host.id);
    if (!client || !client.isAuthenticated() || this.chatFence < 0) {
      return false;
    }
    const req = buildQueuedMessageDeleteRequest(
      session.providerId,
      this.chatFence,
      messageId,
      util.generateRandomUUID()
    );
    if (!req) {
      return false;
    }
    const revision = this.chatRevision;
    const scope = this.chatScope();
    this.queueBusyItemId = messageId;
    this.queueBusyAction = 'remove';
    this.bridge.notifyImmediate('chat');
    try {
      readResult(await client.request(AGENT_SESSION_QUEUED_MESSAGE_DELETE_METHOD, req as Object));
      if (revision === this.chatRevision && scope === this.chatScope()) {
        this.kits?.haptics.impact('light');
        void this.refreshQueuedMessages(true);
      }
      return true;
    } catch (err) {
      if (revision === this.chatRevision && scope === this.chatScope()) {
        this.bridge.setBanner((err as Error).message || t('session.failure.writeFailed'), true);
        void this.refreshQueuedMessages(true);
      }
      return false;
    } finally {
      if (revision === this.chatRevision && scope === this.chatScope()) {
        this.queueBusyItemId = '';
        this.queueBusyAction = '';
        this.bridge.notifyImmediate('chat');
      }
    }
  }

  resumeQueuedMessages(): void {
    const hostId = this.catalogStore.currentHost?.id ?? '';
    const sessionId = (this.currentSession && !this.currentSession.terminal)
      ? this.currentSession.providerId
      : '';
    if (hostId && sessionId && this.offlineSendQueue.hasPendingForScope(hostId, sessionId)) {
      this.offlineSendQueue.resumeScope(hostId, sessionId);
      this.syncQueuedMessagesView();
      void this.flushOfflineSends(hostId, sessionId, undefined, true);
      if (!this.serverQueuePaused) {
        return;
      }
    }
    void this.resumeServerQueuedMessages();
  }

  private async resumeServerQueuedMessages(): Promise<void> {
    const host = this.catalogStore.currentHost;
    const session = this.currentSession;
    if (!host || !session || session.terminal || !session.providerId || !this.service) {
      return;
    }
    const client = this.trySessionClient(host.id);
    if (!client || !client.isAuthenticated() || this.chatFence < 0) {
      return;
    }
    const req = buildQueuedMessagesResumeRequest(
      session.providerId,
      this.chatFence,
      util.generateRandomUUID()
    );
    if (!req) {
      return;
    }
    const revision = this.chatRevision;
    const scope = this.chatScope();
    try {
      readResult(await client.request(AGENT_SESSION_QUEUED_MESSAGES_RESUME_METHOD, req as Object));
      if (revision === this.chatRevision && scope === this.chatScope()) {
        this.kits?.haptics.impact('light');
        void this.refreshQueuedMessages(true);
      }
    } catch (err) {
      if (revision === this.chatRevision && scope === this.chatScope()) {
        this.bridge.setBanner((err as Error).message || t('session.failure.writeFailed'), true);
      }
    }
  }

  clearAllQueuedMessages(): void {
    const hostId = this.catalogStore.currentHost?.id ?? '';
    const sessionId = (this.currentSession && !this.currentSession.terminal)
      ? this.currentSession.providerId
      : '';
    if (hostId && sessionId && this.offlineSendQueue.hasPendingForScope(hostId, sessionId)) {
      this.offlineSendQueue.clearScope(hostId, sessionId);
      if (this.offlineEditingKey.length > 0) {
        this.offlineEditingKey = '';
        this.queueEditingItemId = '';
      }
      this.syncQueuedMessagesView();
      if (this.serverQueuedMessages.length === 0) {
        return;
      }
    }
    void this.clearServerQueuedMessages();
  }

  private async clearServerQueuedMessages(): Promise<void> {
    const ids = this.serverQueuedMessages.map((item: QueuedMessageItem) => item.id);
    if (ids.length === 0 || this.queueClearAllBusy) {
      return;
    }
    const revision = this.chatRevision;
    const scope = this.chatScope();
    this.queueClearAllBusy = true;
    this.bridge.notifyImmediate('chat');
    try {
      for (let i = 0; i < ids.length; i++) {
        if (revision !== this.chatRevision || scope !== this.chatScope()) {
          return;
        }
        await this.deleteServerQueuedMessage(ids[i]);
      }
    } finally {
      if (revision === this.chatRevision && scope === this.chatScope()) {
        this.queueClearAllBusy = false;
        this.bridge.notifyImmediate('chat');
      }
    }
  }

  private syncUsageLimitFromRows(rows: ChatRow[]): void {
    if (this.explicitUsageLimitStatus) {
      return;
    }
    let found: ChatUsageLimitInfo | null = null;
    for (let i = rows.length - 1; i >= 0; i--) {
      const info = rows[i].usageLimit;
      if (info !== undefined) {
        found = info;
        break;
      }
    }
    this.activeUsageLimit = found;
    if (found && found.resetsAt !== undefined) {
      const raw: Record<string, Object> = {
        'turnItemId': found.turnItemId,
        'resetsAt': found.resetsAt,
        'state': found.autoContinueState || 'off'
      };
      if (found.continueAt !== undefined) {
        raw['continueAt'] = found.continueAt;
      }
      if (found.limitedAccount !== undefined) {
        raw['limitedAccount'] = found.limitedAccount;
      }
      this.parsedUsageLimitContinue = parseUsageLimitContinueStatus(raw, this.hostCapabilities());
    } else {
      this.parsedUsageLimitContinue = null;
    }
  }

  applyUsageLimitStatusRaw(raw: object | null | undefined): void {
    const parsed = parseUsageLimitContinueStatus(raw, this.hostCapabilities());
    this.parsedUsageLimitContinue = parsed;
    this.explicitUsageLimitStatus = parsed !== null;
    if (parsed !== null) {
      const info: ChatUsageLimitInfo = {
        turnItemId: parsed.turnItemId,
        resetsAt: parsed.resetsAt,
        autoContinueState: parsed.state
      };
      if (parsed.continueAt !== undefined) {
        info.continueAt = parsed.continueAt;
      }
      if (parsed.limitedAccount !== undefined) {
        info.limitedAccount = parsed.limitedAccount;
      }
      this.activeUsageLimit = info;
    }
    this.bridge.notifyImmediate('chat');
  }

  canResumeUsageLimit(): boolean {
    const caps = this.hostCapabilities();
    if (!caps.includes(AGENT_SESSION_USAGE_LIMIT_PHONE_RESUME_V1_CAPABILITY)) {
      return false;
    }
    return this.parsedUsageLimitContinue?.canResume === true;
  }

  async toggleUsageLimitAutoContinue(enable: boolean): Promise<boolean> {
    if (this.usageLimitPending) {
      return false;
    }
    const host = this.catalogStore.currentHost;
    const session = this.currentSession;
    const info = this.activeUsageLimit;
    const parsed = this.parsedUsageLimitContinue;
    const turnItemId = parsed?.turnItemId ?? info?.turnItemId ?? '';
    const resetsAt = parsed?.resetsAt ?? info?.resetsAt ?? NaN;
    if (!host || !session || session.terminal || !session.providerId || !this.service || !turnItemId || !Number.isFinite(resetsAt)) {
      return false;
    }
    if (enable && !this.canResumeUsageLimit()) {
      return false;
    }
    if (!enable && parsed !== null && !parsed.canCancel) {
      return false;
    }
    const method = usageLimitContinueMethod(enable);
    const rpcParams = usageLimitContinueRequest(session.providerId, turnItemId, resetsAt);
    const wireParams: Record<string, Object> = {
      'sessionId': rpcParams.sessionId,
      'turnItemId': rpcParams.turnItemId,
      'resetsAt': rpcParams.resetsAt
    };
    this.usageLimitPending = true;
    this.usageLimitError = '';
    this.bridge.notifyImmediate('chat');
    try {
      const resp = await this.sessionClient(host.id).request(method, wireParams as Object);
      if (!resp.ok) {
        this.usageLimitError = resp.error?.message || t('session.failure.writeFailed');
        return false;
      }
      const nextState = enable ? 'scheduled' : 'cancelled';
      const updatedRaw: Record<string, Object> = {
        'turnItemId': turnItemId,
        'resetsAt': resetsAt,
        'state': nextState
      };
      if (parsed?.continueAt !== undefined) {
        updatedRaw['continueAt'] = parsed.continueAt;
      }
      if (parsed?.limitedAccount !== undefined) {
        updatedRaw['limitedAccount'] = parsed.limitedAccount;
      }
      this.parsedUsageLimitContinue = parseUsageLimitContinueStatus(updatedRaw, this.hostCapabilities(host.id));
      if (this.activeUsageLimit) {
        this.activeUsageLimit = {
          turnItemId: this.activeUsageLimit.turnItemId,
          window: this.activeUsageLimit.window,
          resetsAt: this.activeUsageLimit.resetsAt,
          continueAt: this.activeUsageLimit.continueAt,
          limitedAccount: this.activeUsageLimit.limitedAccount,
          autoContinueState: nextState
        };
      }
      this.kits?.haptics.impact('light');
      return true;
    } catch (err) {
      this.usageLimitError = (err as Error).message || t('session.failure.writeFailed');
      return false;
    } finally {
      this.usageLimitPending = false;
      this.bridge.notifyImmediate('chat');
    }
  }

  async resumeUsageLimitContinue(): Promise<boolean> {
    return await this.toggleUsageLimitAutoContinue(true);
  }

  dispose(): void {
    this.stopChat();
    this.transcriptCache?.dispose();
  }
}
