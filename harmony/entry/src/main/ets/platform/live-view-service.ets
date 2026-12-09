import { bundleManager, common, WantAgent, wantAgent } from '@kit.AbilityKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { liveViewManager } from '@kit.LiveViewKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { t } from '../i18n/harmony-i18n';
import { resolveAgentIcon } from '../mobile/agent-icons';
import { BOT_MASCOTS } from '../mobile/bot-mascots';
import { stripMarkdownForNotification } from '../notifications/notification-text-formatter';
import {
  KitOperationResult,
  LiveViewAgentPayload,
  LiveViewPhase,
  LiveViewService,
  LiveViewSupportIssue
} from './contracts';

const LIVE_VIEW_EVENT = 'PROGRESS';
const DEFAULT_LIVE_VIEW_ID = 402601;
const KEEP_TIME_COMPLETED_SEC = 15;
const KEEP_TIME_ERROR_SEC = 30;
const FALLBACK_CAPSULE_ICON = 'live_view_orca.png';
const ICON_SIZE_LEGACY_PX = 48;
const ICON_SIZE_API26_PX = 96;
const MAX_PIXELMAP_BYTES_LEGACY = 30 * 1024;
const MAX_PIXELMAP_BYTES_API26 = 192 * 1024;
const CUSTOM_CARD_ABILITY_NAME = 'OrcaLiveViewCardAbility';
const MAX_ICON_CACHE_ENTRIES = 16;
const MAX_SEQUENCE = 2147483647;
const INVALID_SYSTEM_SEQUENCE = 4294967295;
const RATE_LIMIT_RETRY_DELAY_MS = 1100;

const ERR_LIVE_VIEW_DISABLED = 1003500004;
const ERR_LIVE_VIEW_NO_ENTITLEMENT = 1003500005;
const ERR_LIVE_VIEW_ALREADY_EXISTS = 1003500006;
const ERR_LIVE_VIEW_RATE_LIMIT = 1003500008;
const ERR_LIVE_VIEW_NOT_FOUND = 1003500009;
const ERR_LIVE_VIEW_ENDED = 1003500010;
const ERR_LIVE_VIEW_BAD_SEQUENCE = 1003500011;
const ERR_LIVE_VIEW_CUSTOM_ABILITY_NOT_FOUND = 1003500021;

interface LiveViewSessionState {
  phase: LiveViewPhase;
  sequence: number;
  lastAlertKey: string;
}

export class HarmonyLiveViewService implements LiveViewService {
  private readonly sessions: Map<number, LiveViewSessionState> = new Map();
  private readonly queues: Map<number, Promise<void>> = new Map();
  private readonly iconCache: Map<string, image.PixelMap> = new Map();
  private appContext: common.Context | null = null;
  private cachedBundleName: string = '';
  private supportIssue: LiveViewSupportIssue = 'none';
  private customCardDisabled: boolean = false;

  setContext(context: common.Context): void {
    this.appContext = context;
  }

  getSupportIssue(): LiveViewSupportIssue {
    return this.supportIssue;
  }

  private enqueue<T>(liveViewId: number, work: () => Promise<T>): Promise<T> {
    const prev = this.queues.get(liveViewId) ?? Promise.resolve();
    const result = prev.then(
      () => work(),
      () => work()
    );
    let tailRef: Promise<void> | null = null;
    const cleanup = (): void => {
      if (this.queues.get(liveViewId) === tailRef) {
        this.queues.delete(liveViewId);
      }
    };
    tailRef = result.then(cleanup, cleanup);
    this.queues.set(liveViewId, tailRef);
    return result;
  }

  async isSupported(): Promise<boolean> {
    try {
      const enabled = await liveViewManager.isLiveViewEnabled();
      if (enabled) {
        if (this.supportIssue === 'system-disabled') {
          this.supportIssue = 'none';
        }
        return true;
      }
      this.supportIssue = 'system-disabled';
      return false;
    } catch {
      // LiveViewKit requires AGC LiveView entitlement + system toggle; degrade gracefully
      this.supportIssue = 'system-disabled';
      return false;
    }
  }

  async upsertAgentStatus(payload: LiveViewAgentPayload): Promise<KitOperationResult> {
    const id = normalizeLiveViewId(payload.liveViewId);
    return this.enqueue(id, () => this.upsertAgentStatusInternal(id, payload));
  }

  private async upsertAgentStatusInternal(id: number, payload: LiveViewAgentPayload): Promise<KitOperationResult> {
    const existing = this.sessions.get(id);

    try {
      if (!await this.isSupported()) {
        const isEntitlementIssue = this.supportIssue === 'no-entitlement';
        return {
          ok: false,
          message: isEntitlementIssue
            ? t('platform.liveView.updateFailed')
            : t('platform.liveView.systemDisabled'),
          code: isEntitlementIssue ? ERR_LIVE_VIEW_NO_ENTITLEMENT : ERR_LIVE_VIEW_DISABLED
        };
      }

      const clickAction = await this.createClickAction(id, payload);
      const icon = await this.resolveCapsuleIcon(payload);

      let activeSequence = existing ? existing.sequence : await this.readActiveSystemSequence(id);
      let hasActive = existing !== undefined || activeSequence >= 0;
      if (activeSequence === -2 || (hasActive && activeSequence + 1 >= MAX_SEQUENCE)) {
        // Clear legacy/invalid sequence or approaching int32 limit before starting fresh
        await this.safeStopRawLiveView(id, 1, 0);
        activeSequence = -1;
        hasActive = false;
      }

      const isTerminal = payload.phase === 'completed' || payload.phase === 'error';
      if (isTerminal && !hasActive) {
        this.sessions.delete(id);
        return { ok: true, message: t('platform.liveView.noneActive') };
      }

      const nextSequence = hasActive ? activeSequence + 1 : 1;
      const alertKey = this.alertKeyFor(payload);
      const shouldAlert = payload.sound !== false &&
        (payload.phase === 'approval' || payload.phase === 'error') &&
        alertKey !== (existing?.lastAlertKey ?? '');
      const liveView = this.buildLiveViewPayload(
        id,
        nextSequence,
        payload,
        clickAction,
        icon,
        !shouldAlert
      );

      if (isTerminal) {
        await this.stopWithRecovery(id, nextSequence, payload, clickAction, icon, !shouldAlert, liveView);
        this.sessions.delete(id);
        this.supportIssue = 'none';
        return { ok: true, message: this.phaseSuccessMessage(payload.phase) };
      }

      if (hasActive) {
        await this.updateOrRestartLiveView(
          id,
          nextSequence,
          payload,
          clickAction,
          icon,
          !shouldAlert,
          liveView
        );
      } else {
        await this.startOrUpdateLiveView(
          id,
          nextSequence,
          payload,
          clickAction,
          icon,
          !shouldAlert,
          liveView
        );
      }

      const finalSequence = liveView.sequence ?? nextSequence;
      this.sessions.set(id, {
        phase: payload.phase,
        sequence: finalSequence,
        lastAlertKey: shouldAlert ? alertKey : (existing?.lastAlertKey ?? '')
      });
      this.supportIssue = 'none';
      hilog.info(
        0x0001,
        'OrcaLiveView',
        'upsert ok id=%{public}d phase=%{public}s seq=%{public}d hasActive=%{public}s customDisabled=%{public}s',
        id,
        payload.phase,
        finalSequence,
        String(hasActive),
        String(this.customCardDisabled)
      );
      return { ok: true, message: this.phaseSuccessMessage(payload.phase) };
    } catch (err) {
      const error = err as BusinessError;
      hilog.error(
        0x0001,
        'OrcaLiveView',
        'upsert failed id=%{public}d phase=%{public}s code=%{public}d msg=%{public}s',
        id,
        payload.phase,
        error.code ?? -1,
        error.message ?? String(err)
      );
      this.recordSupportError(error.code);
      return {
        ok: false,
        message: this.errorMessageFor(error),
        code: error.code
      };
    }
  }

  async stopAgentStatus(liveViewId: number = DEFAULT_LIVE_VIEW_ID): Promise<KitOperationResult> {
    const id = normalizeLiveViewId(liveViewId);
    return this.enqueue(id, () => this.stopAgentStatusInternal(id));
  }

  private async stopAgentStatusInternal(liveViewId: number): Promise<KitOperationResult> {
    const existing = this.sessions.get(liveViewId);
    try {
      const currentSequence = existing ? existing.sequence : await this.readActiveSystemSequence(liveViewId);
      if (currentSequence === -1) {
        this.sessions.delete(liveViewId);
        return { ok: true, message: t('platform.liveView.noneActive') };
      }
      const seq = currentSequence > 0 && currentSequence + 1 < MAX_SEQUENCE ? currentSequence + 1 : 1;
      await this.stopRawLiveViewWithRetry(liveViewId, seq, 0);
    } catch (err) {
      const error = err as BusinessError;
      if (error.code !== ERR_LIVE_VIEW_NOT_FOUND && error.code !== ERR_LIVE_VIEW_ENDED) {
        this.recordSupportError(error.code);
        return {
          ok: false,
          message: this.errorMessageFor(error),
          code: error.code
        };
      }
    }
    this.sessions.delete(liveViewId);
    return { ok: true, message: t('platform.liveView.closed') };
  }

  async stopAll(): Promise<void> {
    const ids: number[] = [];
    this.sessions.forEach((_state: LiveViewSessionState, id: number) => {
      ids.push(id);
    });
    if (!ids.includes(DEFAULT_LIVE_VIEW_ID)) {
      ids.push(DEFAULT_LIVE_VIEW_ID);
    }
    for (let i = 0; i < ids.length; i++) {
      try {
        await this.stopAgentStatus(ids[i]);
      } catch {
        // Best-effort cleanup
      }
    }
  }

  private resolveBundleName(): string {
    if (this.cachedBundleName) {
      return this.cachedBundleName;
    }
    try {
      this.cachedBundleName = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).name;
    } catch {
      this.cachedBundleName = 'io.github.warecast.nextorca';
    }
    return this.cachedBundleName;
  }

  private async createClickAction(id: number, payload: LiveViewAgentPayload): Promise<WantAgent> {
    const wantParams: Record<string, Object> = {};
    if (payload.hostId && (payload.paneKey || payload.worktreeId || payload.botId)) {
      wantParams['hostId'] = payload.hostId;
      wantParams['worktreeId'] = payload.worktreeId;
      wantParams['paneKey'] = payload.paneKey;
      if (payload.botId) {
        wantParams['botId'] = payload.botId;
      }
    } else if (payload.isBot) {
      wantParams['targetTab'] = 'bots';
    } else {
      wantParams['targetTab'] = payload.phase === 'approval' ? 'feed' : 'agents';
    }
    try {
      return await wantAgent.getWantAgent({
        wants: [{
          bundleName: this.resolveBundleName(),
          abilityName: 'EntryAbility',
          parameters: wantParams
        }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: id,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      });
    } catch (err) {
      throw err as Error;
    }
  }

  private async readActiveSystemSequence(liveViewId: number): Promise<number> {
    try {
      const active = await liveViewManager.getActiveLiveView(liveViewId);
      if (
        typeof active.sequence === 'number' &&
        active.sequence >= 0 &&
        active.sequence < MAX_SEQUENCE &&
        active.sequence !== INVALID_SYSTEM_SEQUENCE
      ) {
        return active.sequence;
      }
      return -2;
    } catch (err) {
      if ((err as BusinessError).code !== ERR_LIVE_VIEW_NOT_FOUND) {
        throw err as Error;
      }
      return -1;
    }
  }

  private async startOrUpdateLiveView(
    id: number,
    sequence: number,
    payload: LiveViewAgentPayload,
    clickAction: WantAgent,
    icon: string | image.PixelMap,
    isMute: boolean,
    liveView: liveViewManager.LiveView
  ): Promise<void> {
    try {
      await this.callWithRateLimitRetry(() => liveViewManager.startLiveView(liveView));
    } catch (startErr) {
      const code = (startErr as BusinessError).code;
      hilog.warn(0x0001, 'OrcaLiveView', 'startLiveView err id=%{public}d code=%{public}d msg=%{public}s',
        id, code ?? -1, (startErr as BusinessError).message ?? '');
      if (code === ERR_LIVE_VIEW_CUSTOM_ABILITY_NOT_FOUND && !this.customCardDisabled) {
        this.customCardDisabled = true;
        const fallbackPayload = this.buildLiveViewPayload(id, sequence, payload, clickAction, icon, isMute);
        await this.startOrUpdateLiveView(id, sequence, payload, clickAction, icon, isMute, fallbackPayload);
        liveView.sequence = fallbackPayload.sequence;
        return;
      }
      if (code === ERR_LIVE_VIEW_ALREADY_EXISTS) {
        const recoveredSeq = await this.readActiveSystemSequence(id);
        const seq = recoveredSeq >= 0 && recoveredSeq + 1 < MAX_SEQUENCE ? recoveredSeq + 1 : sequence + 1;
        const retryPayload = this.buildLiveViewPayload(id, seq, payload, clickAction, icon, isMute);
        try {
          await this.callWithRateLimitRetry(() => liveViewManager.updateLiveView(retryPayload));
          liveView.sequence = seq;
          return;
        } catch (updateErr) {
          const updateCode = (updateErr as BusinessError).code;
          if (updateCode === ERR_LIVE_VIEW_CUSTOM_ABILITY_NOT_FOUND && !this.customCardDisabled) {
            this.customCardDisabled = true;
            const fallbackPayload = this.buildLiveViewPayload(id, seq, payload, clickAction, icon, isMute);
            await this.callWithRateLimitRetry(() => liveViewManager.updateLiveView(fallbackPayload));
            liveView.sequence = seq;
            return;
          }
          if (updateCode === ERR_LIVE_VIEW_ENDED || updateCode === ERR_LIVE_VIEW_NOT_FOUND) {
            await this.safeStopRawLiveView(id, seq + 1, 0);
            const freshPayload = this.buildLiveViewPayload(id, 1, payload, clickAction, icon, isMute);
            await this.callWithRateLimitRetry(() => liveViewManager.startLiveView(freshPayload));
            liveView.sequence = 1;
            return;
          }
          throw updateErr as Error;
        }
      }
      throw startErr as Error;
    }
  }

  private async updateOrRestartLiveView(
    id: number,
    sequence: number,
    payload: LiveViewAgentPayload,
    clickAction: WantAgent,
    icon: string | image.PixelMap,
    isMute: boolean,
    liveView: liveViewManager.LiveView
  ): Promise<void> {
    try {
      await this.callWithRateLimitRetry(() => liveViewManager.updateLiveView(liveView));
    } catch (updateErr) {
      const code = (updateErr as BusinessError).code;
      if (code === ERR_LIVE_VIEW_CUSTOM_ABILITY_NOT_FOUND && !this.customCardDisabled) {
        this.customCardDisabled = true;
        const fallbackView = this.buildLiveViewPayload(id, sequence, payload, clickAction, icon, isMute);
        await this.updateOrRestartLiveView(id, sequence, payload, clickAction, icon, isMute, fallbackView);
        liveView.sequence = fallbackView.sequence;
        return;
      }
      if (code === ERR_LIVE_VIEW_BAD_SEQUENCE) {
        const activeSeq = await this.readActiveSystemSequence(id);
        if (activeSeq >= 0 && activeSeq + 1 < MAX_SEQUENCE) {
          const retryView = this.buildLiveViewPayload(id, activeSeq + 1, payload, clickAction, icon, isMute);
          await this.callWithRateLimitRetry(() => liveViewManager.updateLiveView(retryView));
          liveView.sequence = activeSeq + 1;
          return;
        }
        if (activeSeq === -2) {
          await this.safeStopRawLiveView(id, 1, 0);
          const freshView = this.buildLiveViewPayload(id, 1, payload, clickAction, icon, isMute);
          await this.callWithRateLimitRetry(() => liveViewManager.startLiveView(freshView));
          liveView.sequence = 1;
          return;
        }
        if (activeSeq !== -1) {
          throw updateErr as Error;
        }
      } else if (code !== ERR_LIVE_VIEW_NOT_FOUND && code !== ERR_LIVE_VIEW_ENDED) {
        throw updateErr as Error;
      }
      // System dismissed or ended the previous live view; restart cleanly
      const restartSeq = sequence + 1 < MAX_SEQUENCE ? sequence + 1 : 1;
      const restartView = this.buildLiveViewPayload(id, restartSeq, payload, clickAction, icon, isMute);
      try {
        await this.callWithRateLimitRetry(() => liveViewManager.startLiveView(restartView));
        liveView.sequence = restartSeq;
      } catch (restartErr) {
        if ((restartErr as BusinessError).code === ERR_LIVE_VIEW_CUSTOM_ABILITY_NOT_FOUND && !this.customCardDisabled) {
          this.customCardDisabled = true;
          const fallbackRestart = this.buildLiveViewPayload(id, restartSeq, payload, clickAction, icon, isMute);
          await this.callWithRateLimitRetry(() => liveViewManager.startLiveView(fallbackRestart));
          liveView.sequence = restartSeq;
          return;
        }
        throw restartErr as Error;
      }
    }
  }

  private async stopWithRecovery(
    id: number,
    sequence: number,
    payload: LiveViewAgentPayload,
    clickAction: WantAgent,
    icon: string | image.PixelMap,
    isMute: boolean,
    liveView: liveViewManager.LiveView
  ): Promise<void> {
    try {
      await this.callWithRateLimitRetry(() => liveViewManager.stopLiveView(liveView));
    } catch (stopErr) {
      const code = (stopErr as BusinessError).code;
      if (code === ERR_LIVE_VIEW_NOT_FOUND || code === ERR_LIVE_VIEW_ENDED) {
        return;
      }
      if (code === ERR_LIVE_VIEW_BAD_SEQUENCE) {
        const activeSeq = await this.readActiveSystemSequence(id);
        if (activeSeq === -1) {
          return;
        }
        const retrySeq = activeSeq >= 0 && activeSeq + 1 < MAX_SEQUENCE ? activeSeq + 1 : sequence + 1;
        const retryView = this.buildLiveViewPayload(id, retrySeq, payload, clickAction, icon, isMute);
        try {
          await this.callWithRateLimitRetry(() => liveViewManager.stopLiveView(retryView));
          return;
        } catch (retryErr) {
          const retryCode = (retryErr as BusinessError).code;
          if (retryCode === ERR_LIVE_VIEW_NOT_FOUND || retryCode === ERR_LIVE_VIEW_ENDED) {
            return;
          }
          throw retryErr as Error;
        }
      }
      throw stopErr as Error;
    }
  }

  private async stopRawLiveViewWithRetry(liveViewId: number, sequence: number, keepTimeSec: number): Promise<void> {
    const appTitle = this.sanitizeText(t('settings.harmony.about.appName'), 'PodPilot', 12);
    const capsule: liveViewManager.TextCapsule = {
      type: liveViewManager.CapsuleType.CAPSULE_TYPE_TEXT,
      status: -1,
      icon: FALLBACK_CAPSULE_ICON,
      title: appTitle,
      content: this.sanitizeText(t('platform.liveView.ended'), 'Ended', 12)
    };
    const liveView: liveViewManager.LiveView = {
      id: liveViewId,
      event: LIVE_VIEW_EVENT,
      sequence: sequence,
      isMute: true,
      liveViewData: {
        primary: {
          title: this.sanitizeText(t('platform.liveView.sessionEndedTitle'), 'PodPilot session ended', 128),
          content: [{ text: this.sanitizeText(t('platform.liveView.taskCompleted'), 'Task completed', 120) }],
          keepTime: keepTimeSec
        },
        capsule: capsule
      }
    };
    try {
      await this.callWithRateLimitRetry(() => liveViewManager.stopLiveView(liveView));
    } catch (err) {
      if ((err as BusinessError).code === ERR_LIVE_VIEW_BAD_SEQUENCE) {
        const activeSeq = await this.readActiveSystemSequence(liveViewId);
        if (activeSeq === -1) {
          return;
        }
        liveView.sequence = activeSeq >= 0 && activeSeq + 1 < MAX_SEQUENCE ? activeSeq + 1 : sequence + 1;
        await this.callWithRateLimitRetry(() => liveViewManager.stopLiveView(liveView));
        return;
      }
      throw err as Error;
    }
  }

  private async safeStopRawLiveView(liveViewId: number, sequence: number, keepTimeSec: number): Promise<void> {
    try {
      await this.stopRawLiveViewWithRetry(liveViewId, sequence, keepTimeSec);
    } catch {
      // Ignore best-effort cleanup failure
    }
  }

  private async callWithRateLimitRetry<T>(operation: () => Promise<T>): Promise<T> {
    try {
      return await operation();
    } catch (err) {
      if ((err as BusinessError).code === ERR_LIVE_VIEW_RATE_LIMIT) {
        await sleepMs(RATE_LIMIT_RETRY_DELAY_MS);
        return await operation();
      }
      throw err as Error;
    }
  }

  private buildLiveViewPayload(
    id: number,
    sequence: number,
    payload: LiveViewAgentPayload,
    clickAction: WantAgent,
    icon: string | image.PixelMap,
    isMute: boolean
  ): liveViewManager.LiveView {
    const accentColor = this.accentColorFor(payload.phase);
    const capsuleTitle = this.sanitizeText(payload.agentName, 'PodPilot', 12);
    const capsuleStatus = this.capsuleLabelFor(payload.phase);
    const auxText = this.sanitizeText(payload.hostName || capsuleStatus, capsuleStatus, 32);

    const trimmedTitle = (payload.title || '').trim();
    const trimmedAgent = (payload.agentName || '').trim() || 'PodPilot';
    const trimmedHost = (payload.hostName || '').trim();
    const fallbackTitle = trimmedHost ? `${trimmedAgent} · ${trimmedHost}` : trimmedAgent;
    const primaryTitle = this.sanitizeText(trimmedTitle || fallbackTitle, 'PodPilot', 512);
    const statusBody = this.sanitizeText(payload.statusText, this.defaultStatusFor(payload.phase), 96);

    const isTerminal = payload.phase === 'completed' || payload.phase === 'error';
    const isRunning = payload.phase === 'running';
    const elapsedMs = payload.startedAtMs ? Math.max(0, Date.now() - payload.startedAtMs) : 0;

    const keepTime = payload.phase === 'completed'
      ? KEEP_TIME_COMPLETED_SEC
      : (payload.phase === 'error' ? KEEP_TIME_ERROR_SEC : 0);
    const progressValue = this.progressFor(payload);

    let layoutData: liveViewManager.LayoutData | liveViewManager.ProgressLayout | liveViewManager.CustomLayout;
    if (payload.phase === 'error') {
      layoutData = { layoutType: liveViewManager.LayoutType.LAYOUT_TYPE_DEFAULT };
    } else {
      layoutData = {
        layoutType: liveViewManager.LayoutType.LAYOUT_TYPE_PROGRESS,
        progress: progressValue,
        color: accentColor,
        lineType: liveViewManager.LineType.LINE_TYPE_NORMAL_SOLID_LINE
      };
      if (!isTerminal && !this.customCardDisabled) {
        if (deviceInfo.apiAvailable('26.0.0')) {
          layoutData = {
            layoutType: liveViewManager.LayoutType.LAYOUT_TYPE_CUSTOM,
            abilityName: CUSTOM_CARD_ABILITY_NAME,
            abilityParameters: this.buildCustomCardParameters(payload, progressValue, accentColor, statusBody)
          };
        }
      }
    }

    let extensionData: liveViewManager.ExtensionData = {
      type: liveViewManager.ExtensionType.EXTENSION_TYPE_CAPSULE_TEXT,
      text: auxText
    };
    if (!isTerminal) {
      if (deviceInfo.apiAvailable('26.0.0')) {
        extensionData = {
          type: liveViewManager.ExtensionType.EXTENSION_TYPE_PROGRESS,
          progress: progressValue,
          clickAction: clickAction,
          actionType: liveViewManager.ActionType.ACTION_TYPE_OPEN_APP_PAGE
        };
      }
    }

    const contentItems: Array<liveViewManager.RichText> = isRunning
      ? [{ text: statusBody + ' · ${placeholder.timer}' }]
      : [{ text: statusBody }];

    let capsule: liveViewManager.TextCapsule | liveViewManager.TimerCapsule;
    if (isRunning) {
      const timerCapsule: liveViewManager.TimerCapsule = {
        type: liveViewManager.CapsuleType.CAPSULE_TYPE_TIMER,
        status: 1,
        icon: icon,
        backgroundColor: accentColor,
        content: capsuleTitle,
        time: elapsedMs,
        isCountdown: false,
        isPaused: false,
        isContentDisplayed: true
      };
      capsule = timerCapsule;
    } else {
      const textCapsule: liveViewManager.TextCapsule = {
        type: liveViewManager.CapsuleType.CAPSULE_TYPE_TEXT,
        status: isTerminal ? -1 : 1,
        icon: icon,
        backgroundColor: accentColor,
        title: capsuleTitle,
        content: capsuleStatus,
        isContentDisplayed: true
      };
      capsule = textCapsule;
    }

    const liveView: liveViewManager.LiveView = {
      id: id,
      event: LIVE_VIEW_EVENT,
      sequence: sequence,
      isMute: isMute,
      liveViewData: {
        primary: {
          title: primaryTitle,
          content: contentItems,
          keepTime: keepTime,
          clickAction: clickAction,
          extensionData: extensionData,
          layoutData: layoutData
        },
        capsule: capsule
      }
    };

    if (!isTerminal) {
      if (deviceInfo.apiAvailable('26.0.0')) {
        liveView.lifeCycleMode = liveViewManager.LifeCycleMode.AUTO_STOP_WHEN_APP_TERMINATE;
      }
    }

    if (isRunning) {
      liveView.timer = {
        time: elapsedMs,
        isCountdown: false,
        isPaused: false
      };
    }

    return liveView;
  }

  private buildCustomCardParameters(
    payload: LiveViewAgentPayload,
    progressValue: number,
    accentColor: string,
    statusBody: string
  ): Record<string, string> {
    const params: Record<string, string> = {};
    params['phase'] = payload.phase;
    params['phaseLabel'] = this.capsuleLabelFor(payload.phase);
    params['agentName'] = this.sanitizeText(payload.agentName, 'PodPilot', 48);
    params['hostName'] = (payload.hostName || '').trim().slice(0, 48);
    params['statusText'] = statusBody;
    params['progress'] = String(progressValue);
    params['accentColor'] = accentColor;
    params['isBot'] = payload.isBot ? '1' : '0';
    return params;
  }

  private async resolveCapsuleIcon(payload: LiveViewAgentPayload): Promise<string | image.PixelMap> {
    if (!this.appContext) {
      return FALLBACK_CAPSULE_ICON;
    }

    let iconSizePx = ICON_SIZE_LEGACY_PX;
    let maxPixelMapBytes = MAX_PIXELMAP_BYTES_LEGACY;
    if (deviceInfo.apiAvailable('26.0.0')) {
      iconSizePx = ICON_SIZE_API26_PX;
      maxPixelMapBytes = MAX_PIXELMAP_BYTES_API26;
    }

    let cacheKey = '';
    let resource: Resource | null = null;
    const mascot = (payload.botMascot || '').trim();
    if (payload.isBot) {
      if (mascot && BOT_MASCOTS[mascot]) {
        cacheKey = `bot:${mascot}:${iconSizePx}`;
        resource = BOT_MASCOTS[mascot];
      } else {
        cacheKey = `bot:default:${iconSizePx}`;
        resource = $r('app.media.orca_bot');
      }
    } else {
      const normalizedAgent = (payload.agentType || payload.agentName || '').trim().toLowerCase();
      const agentResource = resolveAgentIcon(normalizedAgent);
      if (agentResource) {
        cacheKey = `agent:${normalizedAgent}:${iconSizePx}`;
        resource = agentResource;
      } else {
        cacheKey = `agent:default:${iconSizePx}`;
        resource = $r('app.media.orca_chat');
      }
    }

    const cached = this.iconCache.get(cacheKey);
    if (cached) {
      return cached;
    }

    try {
      const bytes = await this.appContext.resourceManager.getMediaContent(resource.id);
      const imageSource = image.createImageSource(
        bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength)
      );
      try {
        const pixelMap = await imageSource.createPixelMap({
          desiredSize: { width: iconSizePx, height: iconSizePx }
        });
        if (pixelMap.getPixelBytesNumber() > maxPixelMapBytes) {
          pixelMap.release().catch(() => {});
          return FALLBACK_CAPSULE_ICON;
        }
        if (this.iconCache.size >= MAX_ICON_CACHE_ENTRIES) {
          const oldestKey = this.iconCache.keys().next().value as string | undefined;
          if (oldestKey) {
            const stale = this.iconCache.get(oldestKey);
            this.iconCache.delete(oldestKey);
            stale?.release().catch(() => {});
          }
        }
        this.iconCache.set(cacheKey, pixelMap);
        return pixelMap;
      } finally {
        imageSource.release().catch(() => {});
      }
    } catch {
      return FALLBACK_CAPSULE_ICON;
    }
  }

  private alertKeyFor(payload: LiveViewAgentPayload): string {
    return `${payload.hostId}:${payload.worktreeId}:${payload.paneKey}:${payload.phase}`;
  }

  private recordSupportError(code?: number): void {
    if (code === ERR_LIVE_VIEW_DISABLED) {
      this.supportIssue = 'system-disabled';
    } else if (code === ERR_LIVE_VIEW_NO_ENTITLEMENT) {
      this.supportIssue = 'no-entitlement';
    }
  }

  private errorMessageFor(error: BusinessError): string {
    if (error.code === ERR_LIVE_VIEW_DISABLED) {
      return t('platform.liveView.systemDisabled');
    }
    if (error.code === ERR_LIVE_VIEW_NO_ENTITLEMENT) {
      return t('platform.liveView.updateFailed');
    }
    if (error.code === ERR_LIVE_VIEW_RATE_LIMIT) {
      return t('platform.liveView.rateLimited');
    }
    return error.message || `Error ${error.code ?? -1}`;
  }

  private sanitizeText(raw: string | undefined, fallback: string, maxLen: number): string {
    const trimmed = stripMarkdownForNotification(raw || '').replace(/\s+/g, ' ').trim();
    const value = trimmed.length > 0 ? trimmed : fallback;
    if (value.length <= maxLen) {
      return value;
    }
    return `${value.slice(0, Math.max(1, maxLen - 1)).trimEnd()}…`;
  }

  private accentColorFor(phase: LiveViewPhase): string {
    if (phase === 'approval') {
      return '#FFEA580C';
    }
    if (phase === 'error') {
      return '#FFE40014';
    }
    if (phase === 'completed') {
      return '#FF147638';
    }
    return '#FF225BE3';
  }

  private capsuleLabelFor(phase: LiveViewPhase): string {
    if (phase === 'approval') {
      return this.sanitizeText(t('platform.liveView.capsuleApproval'), 'Approve', 12);
    }
    if (phase === 'error') {
      return this.sanitizeText(t('platform.liveView.capsuleNeedsInput'), 'Action', 12);
    }
    if (phase === 'completed') {
      return this.sanitizeText(t('platform.liveView.capsuleDone'), 'Done', 12);
    }
    return this.sanitizeText(t('platform.liveView.capsuleWorking'), 'Running', 12);
  }

  private defaultStatusFor(phase: LiveViewPhase): string {
    if (phase === 'approval') {
      return t('platform.liveView.detailApproval');
    }
    if (phase === 'error') {
      return t('platform.liveView.detailFailed');
    }
    if (phase === 'completed') {
      return t('platform.liveView.detailDone');
    }
    return t('platform.liveView.detailWorking');
  }

  private progressFor(payload: LiveViewAgentPayload): number {
    if (typeof payload.progress === 'number' && !isNaN(payload.progress)) {
      return Math.max(0, Math.min(100, Math.round(payload.progress)));
    }
    if (payload.phase === 'completed') {
      return 100;
    }
    if (payload.phase === 'approval') {
      return 70;
    }
    if (payload.phase === 'error') {
      return 50;
    }
    return 35;
  }

  private phaseSuccessMessage(phase: LiveViewPhase): string {
    if (phase === 'approval') {
      return t('platform.liveView.toastApproval');
    }
    if (phase === 'completed') {
      return t('platform.liveView.toastDone');
    }
    if (phase === 'error') {
      return t('platform.liveView.toastError');
    }
    return t('platform.liveView.toastProgress');
  }
}

function normalizeLiveViewId(liveViewId?: number): number {
  const raw = typeof liveViewId === 'number' && isFinite(liveViewId)
    ? Math.trunc(liveViewId)
    : DEFAULT_LIVE_VIEW_ID;
  if (raw < -2147483648 || raw > 2147483647) {
    return DEFAULT_LIVE_VIEW_ID;
  }
  return raw;
}

function sleepMs(ms: number): Promise<void> {
  return new Promise((resolve) => {
    setTimeout(resolve, ms);
  });
}
