import { BackendAttentionEvent } from '../backends/core/backend-plugin';
import {
  LocalNotificationController,
  ExternalAttentionNotificationInput
} from '../notifications/local-notification-controller';
import { AgentSnapshot } from './agent-awareness/agent-awareness-types';
import { ReminderNoiseBudget } from './agent-awareness/agent-attention-coordinator';
import { buildNativeReminderSummary, NativeReminderSummary } from './native-reminder-summary';

export interface NativeReminderSink {
  syncWidgetAndLiveView(summary: NativeReminderSummary): void;
  publishAttention(input: ExternalAttentionNotificationInput): void;
}

/**
 * Protocol-agnostic reminder publisher owned by ShellStore.
 * Dispatches useful Need-You alerts to HarmonyOS Notifications, LiveView, and
 * Form Widgets across all backends — works identically when 0 Orca hosts are paired.
 */
export class NativeReminderPublisher {
  private readonly budget: ReminderNoiseBudget = new ReminderNoiseBudget(15_000);
  private readonly localNotifications: LocalNotificationController = new LocalNotificationController();
  private sink: NativeReminderSink | null = null;
  private viewingBackend: string = '';
  private viewingHostId: string = '';
  private viewingTargetId: string = '';
  private lastSummarySignature: string = '';

  attachSink(sink: NativeReminderSink | null): void {
    this.sink = sink;
  }

  getNotificationController(): LocalNotificationController {
    return this.localNotifications;
  }

  setViewingTarget(backend: string, hostId: string, targetId: string): void {
    this.viewingBackend = backend;
    this.viewingHostId = hostId;
    this.viewingTargetId = targetId;
  }

  syncFromSnapshots(snapshots: readonly AgentSnapshot[], isZh: boolean, enabled: boolean): NativeReminderSummary {
    const summary = buildNativeReminderSummary(snapshots, isZh, 4);
    const sig = `${summary.needsYouCount}|${summary.workingCount}|${summary.errorCount}|${summary.capsuleTitle}|${summary.capsuleSubtitle}|${summary.highlights.length}`;
    if (sig !== this.lastSummarySignature) {
      this.lastSummarySignature = sig;
      this.sink?.syncWidgetAndLiveView(summary);
    }
    if (enabled) {
      for (let i = 0; i < snapshots.length; i++) {
        const snap = snapshots[i];
        const decision = this.budget.evaluate(snap, {
          enabled,
          viewingBackend: this.viewingBackend,
          viewingHostId: this.viewingHostId,
          viewingTargetId: this.viewingTargetId
        });
        if (!decision.shouldNotify) {
          continue;
        }
        const input: ExternalAttentionNotificationInput = {
          key: snap.key,
          backend: snap.backend,
          hostId: snap.hostId,
          hostName: snap.hostName,
          targetId: snap.targetId,
          title: snap.title,
          body: snap.needYou?.prompt || snap.preview || snap.subtitle,
          agentType: snap.agentType,
          cwd: snap.workspacePath,
          blockedKind: snap.needYou?.kind ?? ''
        };
        this.sink?.publishAttention(input);
      }
    }
    return summary;
  }

  publishEvent(event: BackendAttentionEvent): void {
    const input: ExternalAttentionNotificationInput = {
      key: `${event.backend}:${event.hostId}:${event.targetId}`,
      backend: event.backend,
      hostId: event.hostId,
      hostName: event.hostName,
      targetId: event.targetId,
      title: event.title,
      body: event.detail,
      agentType: event.agentType,
      cwd: event.cwd,
      blockedKind: event.blockedKind,
      options: event.options
    };
    this.sink?.publishAttention(input);
  }
}
