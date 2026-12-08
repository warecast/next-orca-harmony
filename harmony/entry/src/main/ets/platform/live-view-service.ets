import { bundleManager, wantAgent } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { liveViewManager } from '@kit.LiveViewKit';
import { t } from '../i18n/harmony-i18n';
import {
  KitOperationResult,
  LiveViewAgentPayload,
  LiveViewPhase,
  LiveViewService
} from './contracts';

const LIVE_VIEW_EVENT = 'PROGRESS';
const DEFAULT_LIVE_VIEW_ID = 402601;
const COMPLETED_AUTO_DISMISS_MS = 15000;
const ERR_LIVE_VIEW_NOT_FOUND = 1003500009;
const ERR_LIVE_VIEW_ENDED = 1003500010;

interface LiveViewSessionState {
  phase: LiveViewPhase;
  sequence: number;
  dismissTimerId: number | null;
}

export class HarmonyLiveViewService implements LiveViewService {
  private readonly sessions: Map<number, LiveViewSessionState> = new Map();
  private readonly queues: Map<number, Promise<void>> = new Map();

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
      return await liveViewManager.isLiveViewEnabled();
    } catch {
      // LiveViewKit requires AGC LiveView entitlement + system toggle; degrade gracefully
      return false;
    }
  }

  async upsertAgentStatus(payload: LiveViewAgentPayload): Promise<KitOperationResult> {
    const id = payload.liveViewId ?? DEFAULT_LIVE_VIEW_ID;
    return this.enqueue(id, () => this.upsertAgentStatusInternal(id, payload));
  }

  private async upsertAgentStatusInternal(id: number, payload: LiveViewAgentPayload): Promise<KitOperationResult> {
    const existing = this.sessions.get(id);

    try {
      if (!await liveViewManager.isLiveViewEnabled()) {
        return { ok: false, message: t('platform.liveView.disabled') };
      }
      const wantParams: Record<string, Object> = {};
      if (payload.hostId && (payload.paneKey || payload.worktreeId)) {
        wantParams['hostId'] = payload.hostId;
        wantParams['worktreeId'] = payload.worktreeId;
        wantParams['paneKey'] = payload.paneKey;
      } else {
        wantParams['targetTab'] = payload.phase === 'approval' ? 'bots' : 'agents';
      }
      const clickAction = await wantAgent.getWantAgent({
        wants: [{
          bundleName: bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).name,
          abilityName: 'EntryAbility',
          parameters: wantParams
        }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: id,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      });

      let activeSequence = existing ? existing.sequence : await this.readActiveSystemSequence(id);
      let hasActive = existing !== undefined || activeSequence >= 0;
      if (activeSequence === -2) {
        // System has a legacy live view without a usable sequence; clear it before starting fresh
        await this.stopRawLiveView(id, 1);
        activeSequence = -1;
        hasActive = false;
      }

      const nextSequence = hasActive ? activeSequence + 1 : 1;
      const liveView = this.buildLiveViewPayload(id, nextSequence, payload, clickAction);

      if (hasActive) {
        await this.updateOrRestartLiveView(id, nextSequence, payload, clickAction, liveView);
      } else {
        try {
          await liveViewManager.startLiveView(liveView);
        } catch (startErr) {
          const code = (startErr as BusinessError).code;
          if (code === 1003500006) {
            const recoveredSeq = await this.readActiveSystemSequence(id);
            const seq = recoveredSeq >= 0 ? recoveredSeq + 1 : nextSequence + 1;
            const retryPayload = this.buildLiveViewPayload(id, seq, payload, clickAction);
            await liveViewManager.updateLiveView(retryPayload);
            liveView.sequence = seq;
          } else {
            throw startErr as Error;
          }
        }
      }

      const finalSequence = liveView.sequence ?? nextSequence;
      const nextState: LiveViewSessionState = {
        phase: payload.phase,
        sequence: finalSequence,
        dismissTimerId: null
      };

      if (existing && existing.dismissTimerId !== null) {
        clearTimeout(existing.dismissTimerId);
        existing.dismissTimerId = null;
      }
      if (payload.phase === 'completed') {
        nextState.dismissTimerId = setTimeout(() => {
          void this.autoDismissCompleted(id);
        }, COMPLETED_AUTO_DISMISS_MS);
      }

      this.sessions.set(id, nextState);
      return { ok: true, message: this.phaseSuccessMessage(payload.phase) };
    } catch (err) {
      const error = err as BusinessError;
      return {
        ok: false,
        message: error.message || t('platform.liveView.updateFailed'),
        code: error.code
      };
    }
  }

  async stopAgentStatus(liveViewId: number = DEFAULT_LIVE_VIEW_ID): Promise<KitOperationResult> {
    return this.enqueue(liveViewId, () => this.stopAgentStatusInternal(liveViewId));
  }

  private async stopAgentStatusInternal(liveViewId: number): Promise<KitOperationResult> {
    const existing = this.sessions.get(liveViewId);
    try {
      const currentSequence = existing ? existing.sequence : await this.readActiveSystemSequence(liveViewId);
      if (currentSequence === -1) {
        return { ok: true, message: t('platform.liveView.noneActive') };
      }
      await this.stopRawLiveView(liveViewId, currentSequence > 0 ? currentSequence + 1 : 1);
    } catch (err) {
      const error = err as BusinessError;
      if (error.code !== ERR_LIVE_VIEW_NOT_FOUND && error.code !== ERR_LIVE_VIEW_ENDED) {
        return {
          ok: false,
          message: error.message || t('platform.liveView.closeFailed'),
          code: error.code
        };
      }
    }
    if (existing && existing.dismissTimerId !== null) {
      clearTimeout(existing.dismissTimerId);
    }
    this.sessions.delete(liveViewId);
    return { ok: true, message: t('platform.liveView.closed') };
  }

  private async readActiveSystemSequence(liveViewId: number): Promise<number> {
    try {
      const active = await liveViewManager.getActiveLiveView(liveViewId);
      if (typeof active.sequence === 'number' && active.sequence >= 0 && active.sequence < 2147483647) {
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

  private async updateOrRestartLiveView(
    id: number,
    sequence: number,
    payload: LiveViewAgentPayload,
    clickAction: object,
    liveView: liveViewManager.LiveView
  ): Promise<void> {
    try {
      await liveViewManager.updateLiveView(liveView);
    } catch (updateErr) {
      const code = (updateErr as BusinessError).code;
      if (code === 1003500011) {
        const activeSeq = await this.readActiveSystemSequence(id);
        if (activeSeq >= 0) {
          const retryView = this.buildLiveViewPayload(id, activeSeq + 1, payload, clickAction);
          try {
            await liveViewManager.updateLiveView(retryView);
            liveView.sequence = activeSeq + 1;
            return;
          } catch (retryErr) {
            throw retryErr as Error;
          }
        }
        if (activeSeq !== -1) {
          throw updateErr as Error;
        }
      } else if (code !== ERR_LIVE_VIEW_NOT_FOUND && code !== ERR_LIVE_VIEW_ENDED) {
        throw updateErr as Error;
      }
      // If the system already dismissed/ended the previous live view, restart cleanly
      const restartView = this.buildLiveViewPayload(id, sequence + 1, payload, clickAction);
      try {
        await liveViewManager.startLiveView(restartView);
        liveView.sequence = sequence + 1;
      } catch (restartErr) {
        throw restartErr as Error;
      }
    }
  }

  private async stopRawLiveView(liveViewId: number, sequence: number): Promise<void> {
    const capsule: liveViewManager.TextCapsule = {
      type: liveViewManager.CapsuleType.CAPSULE_TYPE_TEXT,
      status: -1,
      title: 'Orca',
      content: t('platform.liveView.ended')
    };
    const liveView: liveViewManager.LiveView = {
      id: liveViewId,
      event: LIVE_VIEW_EVENT,
      sequence: sequence,
      liveViewData: {
        primary: {
          title: t('platform.liveView.sessionEndedTitle'),
          content: [{ text: t('platform.liveView.taskCompleted') }],
          keepTime: 0
        },
        capsule: capsule
      }
    };
    try {
      await liveViewManager.stopLiveView(liveView);
    } catch (err) {
      throw err as Error;
    }
  }

  async stopAll(): Promise<void> {
    const ids: number[] = [];
    this.sessions.forEach((_state: LiveViewSessionState, id: number) => {
      ids.push(id);
    });
    for (let i = 0; i < ids.length; i++) {
      try {
        await this.stopAgentStatus(ids[i]);
      } catch {
        // Best-effort cleanup
      }
    }
  }

  private async autoDismissCompleted(liveViewId: number): Promise<void> {
    const current = this.sessions.get(liveViewId);
    if (!current || current.phase !== 'completed') {
      return;
    }
    current.dismissTimerId = null;
    try {
      await this.stopAgentStatus(liveViewId);
    } catch {
      // Ignore auto-dismiss failure
    }
  }

  private buildLiveViewPayload(
    id: number,
    sequence: number,
    payload: LiveViewAgentPayload,
    clickAction: object
  ): liveViewManager.LiveView {
    const accentColor = this.accentColorFor(payload.phase);
    const capsuleContent = this.capsuleLabelFor(payload.phase);
    const keepTime = this.keepTimeFor(payload.phase);
    const progressValue = this.progressFor(payload.phase);

    const progressLayout: liveViewManager.ProgressLayout = {
      layoutType: liveViewManager.LayoutType.LAYOUT_TYPE_PROGRESS,
      progress: progressValue,
      color: accentColor,
      backgroundColor: '#33787880'
    };

    const trimmedAgent = (payload.agentName || '').trim();
    const capsuleTitle = (trimmedAgent || 'Orca').slice(0, 12);
    const primaryTitle = ((payload.title || '').trim() || `${trimmedAgent || 'Orca'} · ${(payload.hostName || '').trim() || 'Orca'}`).slice(0, 1000);
    const primaryStatus = ((payload.statusText || '').trim() || this.defaultStatusFor(payload.phase)).slice(0, 1000);

    const capsule: liveViewManager.TextCapsule = {
      type: liveViewManager.CapsuleType.CAPSULE_TYPE_TEXT,
      status: 1,
      backgroundColor: accentColor,
      title: capsuleTitle,
      content: capsuleContent
    };

    return {
      id,
      event: LIVE_VIEW_EVENT,
      sequence,
      isMute: payload.phase !== 'approval',
      liveViewData: {
        primary: {
          title: primaryTitle,
          content: [
            { text: primaryStatus }
          ],
          keepTime,
          clickAction,
          layoutData: progressLayout
        },
        capsule
      }
    };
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
      return t('platform.liveView.stateApproval');
    }
    if (phase === 'error') {
      return t('platform.liveView.stateNeedsInput');
    }
    if (phase === 'completed') {
      return t('platform.liveView.stateDone');
    }
    return t('platform.liveView.stateWorking');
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

  private keepTimeFor(phase: LiveViewPhase): number {
    if (phase === 'completed') {
      return 15;
    }
    if (phase === 'approval') {
      return 600;
    }
    if (phase === 'error') {
      return 120;
    }
    return 300;
  }

  private progressFor(phase: LiveViewPhase): number {
    if (phase === 'completed') {
      return 100;
    }
    if (phase === 'approval') {
      return 75;
    }
    if (phase === 'error') {
      return 100;
    }
    return 45;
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
