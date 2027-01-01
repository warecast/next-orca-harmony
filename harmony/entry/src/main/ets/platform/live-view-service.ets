import { bundleManager, common, WantAgent, wantAgent } from '@kit.AbilityKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { liveViewManager } from '@kit.LiveViewKit';
import { appLog } from './diagnostic-log-service';
import { t } from '../i18n/harmony-i18n';
import { summarizeCardMetaSlots } from '../application/card-meta-slots';
import {
  computeAttentionCount,
  computeLiveViewHeaderCounts,
  computeLiveViewOverflowBreakdown,
  extractHostInitial,
  formatHostSummary,
  formatLiveViewCapsuleTitle,
  formatLiveViewExpandedSubtitle,
  formatLiveViewExpandedTitle,
  formatLiveViewOverflowSummary,
  LiveViewExpandedLabels,
  LiveViewRowBrief,
  resolveLiveViewCapsuleDotAsset
} from '../liveview/live-view-card-layout';
import {
  formatAgentDisplayName,
  resolveReadableSessionTitle
} from '../notifications/notification-content-builder';
import { stripMarkdownForNotification } from '../notifications/notification-text-formatter';
import { loadCardMetaSlots } from '../persistence/settings-store';
import {
  KitOperationResult,
  LiveViewAgentPayload,
  LiveViewPhase,
  LiveViewService,
  LiveViewSessionItem,
  LiveViewSupportIssue
} from './contracts';

interface CompactCustomSessionItem {
  t: string;
  s: string;
  p: LiveViewPhase;
  a: string;
  at: string;
  b: string;
  h: string;
  l: string;
  r: string;
  ss: string;
  d: string;
  w: string;
}

const LIVE_VIEW_EVENT = 'PROGRESS';
const DEFAULT_LIVE_VIEW_ID = 402601;
const KEEP_TIME_COMPLETED_SEC = 120;
const KEEP_TIME_ERROR_SEC = 30;
const PODPILOT_CAPSULE_ICON = 'live_view_podpilot_badge.png';
const CUSTOM_CARD_ABILITY_NAME = 'OrcaLiveViewCardAbility';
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
  private cachedBundleName: string = '';
  private supportIssue: LiveViewSupportIssue = 'none';
  private customCardDisabled: boolean = false;
  private context: common.Context | null = null;

  setContext(context: common.Context): void {
    this.context = context;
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
      const icon = PODPILOT_CAPSULE_ICON;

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
      appLog.info(
        'OrcaLiveView',
        `upsert ok id=${id} phase=${payload.phase} seq=${finalSequence} hasActive=${String(hasActive)} customDisabled=${String(this.customCardDisabled)}`
      );
      return { ok: true, message: this.phaseSuccessMessage(payload.phase) };
    } catch (err) {
      const error = err as BusinessError;
      appLog.error(
        'OrcaLiveView',
        `upsert failed id=${id} phase=${payload.phase} code=${error.code ?? -1} msg=${error.message ?? String(err)}`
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
    const isMultiNonApproval = (payload.sessions?.length ?? 0) > 1 && payload.phase !== 'approval';
    if (isMultiNonApproval) {
      wantParams['targetTab'] = 'feed';
    } else if (payload.hostId && (payload.paneKey || payload.worktreeId || payload.botId)) {
      if (payload.backend) {
        wantParams['backend'] = payload.backend;
      }
      wantParams['hostId'] = payload.hostId;
      wantParams['worktreeId'] = payload.worktreeId;
      wantParams['paneKey'] = payload.paneKey;
      if (payload.botId) {
        wantParams['botId'] = payload.botId;
      }
      if (payload.phase === 'approval') {
        wantParams['focusApproval'] = '1';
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
    icon: string,
    isMute: boolean,
    liveView: liveViewManager.LiveView
  ): Promise<void> {
    try {
      await this.callWithRateLimitRetry(() => liveViewManager.startLiveView(liveView));
    } catch (startErr) {
      const code = (startErr as BusinessError).code;
      appLog.warn('OrcaLiveView', `startLiveView err id=${id} code=${code ?? -1} msg=${(startErr as BusinessError).message ?? ''}`);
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
    icon: string,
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
    icon: string,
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
    const capsule: liveViewManager.TextCapsule = {
      type: liveViewManager.CapsuleType.CAPSULE_TYPE_TEXT,
      status: -1,
      icon: PODPILOT_CAPSULE_ICON,
      title: '0',
      isContentDisplayed: false,
      isTailIconDisplayed: false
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
    icon: string,
    isMute: boolean
  ): liveViewManager.LiveView {
    const accentColor = this.accentColorFor(payload.phase);
    const sessions = payload.sessions ?? [];
    const totalCount = Math.max(sessions.length, payload.totalSessionCount ?? (sessions.length > 0 ? sessions.length : 1));
    const isMultiSession = sessions.length > 1;
    const rowBriefs: LiveViewRowBrief[] = sessions.map((item: LiveViewSessionItem): LiveViewRowBrief => ({
      p: item.phase
    }));
    const counts = computeLiveViewHeaderCounts(rowBriefs, payload.phase, totalCount);
    const labels = this.expandedLabels();

    const capsuleStatus = this.capsuleLabelFor(payload.phase);
    const auxText = sanitizeCapsuleTag(capsuleStatus, 'Running', 8);
    const primaryTitle = this.sanitizeText(
      formatLiveViewExpandedTitle(counts, labels),
      'PodPilot',
      64
    );

    const isTerminal = payload.phase === 'completed' || payload.phase === 'error';
    const isRunning = payload.phase === 'running';
    const hasAnyRunning = isRunning || sessions.some((s: LiveViewSessionItem) => s.phase === 'running');
    const elapsedMs = payload.startedAtMs ? Math.max(0, Date.now() - payload.startedAtMs) : 0;

    const keepTime = payload.phase === 'completed'
      ? KEEP_TIME_COMPLETED_SEC
      : (payload.phase === 'error' ? KEEP_TIME_ERROR_SEC : 0);
    const progressValue = this.progressFor(payload);
    let useCustomLayout = false;

    let layoutData: liveViewManager.LayoutData | liveViewManager.ProgressLayout | liveViewManager.CustomLayout;
    if (isTerminal) {
      layoutData = { layoutType: liveViewManager.LayoutType.LAYOUT_TYPE_DEFAULT };
      if (payload.phase === 'completed' && !this.customCardDisabled && deviceInfo.apiAvailable('26.0.0')) {
        useCustomLayout = true;
        layoutData = {
          layoutType: liveViewManager.LayoutType.LAYOUT_TYPE_CUSTOM,
          abilityName: CUSTOM_CARD_ABILITY_NAME,
          abilityParameters: this.buildCustomCardParameters(payload, accentColor)
        };
      }
    } else {
      layoutData = {
        layoutType: liveViewManager.LayoutType.LAYOUT_TYPE_PROGRESS,
        progress: progressValue,
        color: accentColor,
        lineType: liveViewManager.LineType.LINE_TYPE_NORMAL_SOLID_LINE,
        indicatorType: liveViewManager.IndicatorType.INDICATOR_TYPE_UNDISPLAYED
      };
      if (!this.customCardDisabled) {
        if (deviceInfo.apiAvailable('26.0.0')) {
          useCustomLayout = true;
          layoutData = {
            layoutType: liveViewManager.LayoutType.LAYOUT_TYPE_CUSTOM,
            abilityName: CUSTOM_CARD_ABILITY_NAME,
            abilityParameters: this.buildCustomCardParameters(payload, accentColor)
          };
        }
      }
    }

    let extensionData: liveViewManager.ExtensionData;
    if (isTerminal || useCustomLayout) {
      extensionData = {
        type: liveViewManager.ExtensionType.EXTENSION_TYPE_DEFAULT
      };
    } else {
      extensionData = {
        type: liveViewManager.ExtensionType.EXTENSION_TYPE_CAPSULE_TEXT,
        text: auxText
      };
    }

    const fallbackMultiSummary = !useCustomLayout && isMultiSession
      ? this.buildMultiSessionFallbackLine(sessions, totalCount)
      : '';
    const terminalSummary = this.sanitizeText(
      payload.title || payload.statusText,
      this.defaultStatusFor(payload.phase),
      44
    );
    const subtitleSummary = this.sanitizeText(
      fallbackMultiSummary || formatLiveViewExpandedSubtitle(counts, labels, payload.hostName),
      this.defaultStatusFor(payload.phase),
      44
    );
    const contentItems: Array<liveViewManager.RichText> = isTerminal
      ? [{ text: terminalSummary }]
      : (hasAnyRunning
          ? [{ text: '${placeholder.timer} · ' + subtitleSummary }]
          : [{ text: subtitleSummary }]);

    // Heeler-inspired minimal capsule: [PodPilot icon] [count] [colored status dot], zero titles/names.
    const capsule: liveViewManager.TextCapsule = {
      type: liveViewManager.CapsuleType.CAPSULE_TYPE_TEXT,
      status: isTerminal ? -1 : 1,
      icon: icon,
      backgroundColor: accentColor,
      title: formatLiveViewCapsuleTitle(counts),
      isContentDisplayed: false,
      tailIcon: resolveLiveViewCapsuleDotAsset(counts, payload.phase),
      isTailIconDisplayed: true
    };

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

    if (hasAnyRunning) {
      liveView.timer = {
        time: elapsedMs,
        isCountdown: false,
        isPaused: false
      };
    }

    return liveView;
  }

  private expandedLabels(): LiveViewExpandedLabels {
    return {
      done: sanitizeCapsuleTag(t('platform.liveView.summaryDone'), 'Done', 8),
      unfinished: sanitizeCapsuleTag(t('platform.liveView.summaryUnfinished'), 'Active', 8),
      approval: sanitizeCapsuleTag(t('platform.liveView.summaryApproval'), 'Approval', 8),
      running: sanitizeCapsuleTag(t('platform.liveView.summaryRunning'), 'Running', 8),
      error: sanitizeCapsuleTag(t('platform.liveView.summaryError'), 'Error', 8)
    };
  }

  private buildMultiSessionFallbackLine(
    sessions: LiveViewSessionItem[],
    totalCount: number
  ): string {
    const names = sessions
      .slice(0, 2)
      .map((s: LiveViewSessionItem) => this.sanitizeText(s.title, s.agentName || 'PodPilot', 18));
    if (names.length === 0) {
      return '';
    }
    const suffix = totalCount > 2 ? ` (+${totalCount - 2})` : '';
    return this.sanitizeText(`${names.join(' · ')}${suffix}`, names[0], 48);
  }

  private buildCustomCardParameters(
    payload: LiveViewAgentPayload,
    accentColor: string
  ): Record<string, string> {
    const hasExplicitProgress =
      typeof payload.progress === 'number' && !isNaN(payload.progress) && isFinite(payload.progress);
    const sessions = payload.sessions ?? [];
    const totalCount = Math.max(sessions.length, payload.totalSessionCount ?? (sessions.length > 0 ? sessions.length : 1));
    const visibleSessions = sessions.slice(0, 3);
    const twoColSessions = sessions.slice(0, 2);
    const overflowCount = Math.max(0, totalCount - twoColSessions.length);
    const allRowBriefs: LiveViewRowBrief[] = sessions.map((item: LiveViewSessionItem): LiveViewRowBrief => ({
      p: item.phase
    }));
    const visibleRowBriefs: LiveViewRowBrief[] = twoColSessions.map((item: LiveViewSessionItem): LiveViewRowBrief => ({
      p: item.phase
    }));
    const counts = computeLiveViewHeaderCounts(allRowBriefs, payload.phase, totalCount);
    const overflow = computeLiveViewOverflowBreakdown(visibleRowBriefs, counts);
    const labels = this.expandedLabels();
    const overflowSummary = formatLiveViewOverflowSummary(overflow, counts, labels);
    const slots = loadCardMetaSlots(this.context ?? undefined);
    const distinctHosts: string[] = [];
    for (let i = 0; i < sessions.length; i++) {
      if (sessions[i].hostName) {
        distinctHosts.push(sessions[i].hostName as string);
      }
    }
    const hostSummary = formatHostSummary(distinctHosts, payload.hostName || '');
    const compactSessions: CompactCustomSessionItem[] = visibleSessions.map((item: LiveViewSessionItem): CompactCustomSessionItem => {
      const statusLabel = this.capsuleLabelFor(item.phase);
      const statusState = item.phase === 'approval'
        ? 'needs_you'
        : (item.phase === 'completed' ? 'completed' : (item.phase === 'error' ? 'error' : 'working'));
      const meta = summarizeCardMetaSlots(slots, {
        host: (item.hostName || '').trim(),
        cwd: (item.cwd || '').trim(),
        statusLabel,
        statusState,
        statusSolid: item.phase === 'approval' || item.phase === 'error',
        worktree: (item.worktree || '').trim(),
        pr: (item.pr || '').trim()
      });
      const ss = meta.statusSide === 'left' ? 'l' : (meta.statusSide === 'right' ? 'r' : 'h');
      const displayAgent = formatAgentDisplayName(item.agentType || '') || item.agentName || 'PodPilot';
      const readableTitle = resolveReadableSessionTitle(
        item.title,
        item.agentType || item.agentName,
        item.cwd || '',
        displayAgent
      );
      return {
        t: this.sanitizeText(readableTitle, displayAgent, 36),
        s: statusLabel,
        p: item.phase,
        a: this.sanitizeText(displayAgent, 'PodPilot', 20),
        at: (item.agentType || item.agentName || '').trim().slice(0, 24),
        b: (item.backend || payload.backend || '').trim().slice(0, 12),
        h: (item.hostName || '').trim().slice(0, 20),
        l: meta.leftText.slice(0, 32),
        r: meta.rightText.slice(0, 24),
        ss,
        d: item.detail ? this.sanitizeText(item.detail, '', 84) : '',
        w: (item.cwd || '').trim().slice(0, 36)
      };
    });

    const params: Record<string, string> = {};
    params['phase'] = payload.phase;
    params['phaseLabel'] = this.capsuleLabelFor(payload.phase);
    params['sessionTitle'] = this.sanitizeText(payload.title, payload.agentName || 'PodPilot', 48);
    params['agentName'] = this.sanitizeText(payload.agentName, 'PodPilot', 48);
    params['hostName'] = (payload.hostName || '').trim().slice(0, 48);
    params['hostSummary'] = hostSummary.slice(0, 32);
    params['hostInitial'] = extractHostInitial(hostSummary || payload.hostName || '');
    params['overflowSummary'] = overflowSummary.slice(0, 32);
    params['statusText'] = this.sanitizeText(payload.statusText, this.defaultStatusFor(payload.phase), 64);
    params['approvalLabel'] = this.capsuleLabelFor('approval');
    params['runningLabel'] = this.capsuleLabelFor('running');
    params['showProgress'] = hasExplicitProgress ? '1' : '0';
    params['progress'] = hasExplicitProgress
      ? String(Math.max(0, Math.min(100, Math.round(payload.progress as number))))
      : '';
    params['accentColor'] = accentColor;
    params['isBot'] = payload.isBot ? '1' : '0';
    params['sessionsJson'] = compactSessions.length > 0 ? JSON.stringify(compactSessions) : '';
    params['totalCount'] = String(totalCount);
    params['doneCount'] = String(counts.completedCount);
    params['runningCount'] = String(counts.runningCount);
    params['attentionCount'] = String(computeAttentionCount(counts));
    params['overflowCount'] = String(overflowCount);
    params['hiddenCompletedCount'] = String(overflow.hiddenCompleted);
    params['hiddenUnfinishedCount'] = String(overflow.hiddenUnfinished);
    params['moreLabel'] = sanitizeCapsuleTag(t('common.more'), 'More', 8);
    return params;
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
      return sanitizeCapsuleTag(t('platform.liveView.capsuleApproval'), 'Approve', 7);
    }
    if (phase === 'error') {
      return sanitizeCapsuleTag(t('platform.liveView.capsuleNeedsInput'), 'Action', 7);
    }
    if (phase === 'completed') {
      return sanitizeCapsuleTag(t('platform.liveView.capsuleDone'), 'Done', 7);
    }
    return sanitizeCapsuleTag(t('platform.liveView.capsuleWorking'), 'Running', 7);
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

function sanitizeCapsuleTag(raw: string | undefined, fallback: string, maxUnits: number): string {
  const cleaned = stripMarkdownForNotification(raw || '').replace(/\s+/g, ' ').trim();
  const value = cleaned.length > 0 ? cleaned : fallback;
  let units = 0;
  for (let i = 0; i < value.length; i++) {
    units += value.charCodeAt(i) > 0x7f ? 2 : 1;
  }
  if (units <= maxUnits) {
    return value;
  }
  const budget = Math.max(1, maxUnits - 1);
  let used = 0;
  let end = 0;
  while (end < value.length) {
    const w = value.charCodeAt(end) > 0x7f ? 2 : 1;
    if (used + w > budget) {
      break;
    }
    used += w;
    end++;
  }
  const prefix = value.slice(0, Math.max(1, end)).trimEnd();
  return `${prefix}…`;
}

function sleepMs(ms: number): Promise<void> {
  return new Promise((resolve) => {
    setTimeout(resolve, ms);
  });
}
