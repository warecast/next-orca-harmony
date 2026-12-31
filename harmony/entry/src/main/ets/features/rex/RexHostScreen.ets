import { LengthMetrics } from '@kit.ArkUI';
import { BACKEND_REX } from '../../backends/core/backend-types';
import {
  classifyRexAttention,
  RexBlockSummary,
  RexSessionSummary
} from '../../backends/rex/rex-protocol';
import { RexConnectionStatus, rexStore } from '../../backends/rex/rex-session-store';
import { t } from '../../i18n/harmony-i18n';
import { buildI18nParams } from '../../state/SettingsState';
import { ShellStore } from '../../state/ShellStore';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { showConfirmDialog } from '../../ui/Feedback';
import {
  AppFilterChip,
  AppGroupedCard,
  AppIconButton,
  AppSecondaryButton,
  AppStatusPill
} from '../../ui/AppPrimitives';
import { resolveProtocolVisualMeta } from '../../ui/AppProtocolMeta';
import { AppIconSize, AppSpacing, safeBottomInset } from '../../ui/AppTheme';
import { EmptyStateView, StatusDot } from '../../ui/StatusViews';
import { SshHostSplitShell } from '../ssh/SshHostShell';
import { SshTerminalContent } from '../ssh/SshTerminalScreen';

function rexStatusLabel(status: RexConnectionStatus): string {
  if (status === 'ready') {
    return t('rex.host.statusReady');
  }
  if (status === 'connecting') {
    return t('rex.host.statusConnecting');
  }
  if (status === 'reconnecting') {
    return t('rex.host.statusReconnecting');
  }
  if (status === 'auth-failed') {
    return t('rex.host.statusAuthFailed');
  }
  if (status === 'error') {
    return t('rex.host.statusError');
  }
  return t('rex.host.statusIdle');
}

@ComponentV2
export struct RexHostScreen {
  @Param shell: ShellStore = new ShellStore();
  @Param hostId: string = '';
  @Param fontSize: number = 13;
  @Param fontFamily: string = 'system';
  @Param isDark: boolean = false;
  @Param disableInnerSplit: boolean = false;
  @Event onBack: () => void = () => {};
  @Event onEditHost: (hostId: string) => void = () => {};
  @Event onOpenTerminal: (hostId: string, targetId: string) => void = () => {};
  @Event onFontSizeChange: (size: number) => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};

  @Local private selectedSessionId: string = '';
  @Local private activeTargetId: string = '';
  @Local private containerWidthVp: number = 0;

  private readonly metrics: WindowMetricsState = getWindowMetrics();

  private get connStatus(): RexConnectionStatus {
    const _rev = rexStore.rev;
    void _rev;
    return rexStore.getStatus(this.hostId);
  }

  private get sessions(): RexSessionSummary[] {
    const _rev = rexStore.rev;
    void _rev;
    return rexStore.getSessions(this.hostId);
  }

  private get blocks(): RexBlockSummary[] {
    const _rev = rexStore.rev;
    void _rev;
    return rexStore.getBlocks(this.hostId);
  }

  private activeSessionId(): string {
    if (this.selectedSessionId.length > 0) {
      return this.selectedSessionId;
    }
    return this.sessions.length > 0 ? this.sessions[0].sessionId : '';
  }

  private visibleBlocks(): RexBlockSummary[] {
    const all = this.blocks;
    if (all.length === 0) {
      return [];
    }
    const sid = this.activeSessionId();
    return sid.length > 0 ? all.filter((b: RexBlockSummary) => b.sessionId === sid) : all;
  }

  private resolvedSplitTargetId(): string {
    const all = this.blocks;
    if (all.length === 0) {
      return '';
    }
    if (this.activeTargetId.length > 0) {
      const exists = all.some((b: RexBlockSummary) => `${b.sessionId}/${b.blockId}` === this.activeTargetId);
      if (exists) {
        return this.activeTargetId;
      }
    }
    const focused = all.find((b: RexBlockSummary) => b.focused);
    const chosen = focused ?? all[0];
    return `${chosen.sessionId}/${chosen.blockId}`;
  }

  private useSplitLayout(): boolean {
    return !this.disableInnerSplit && this.containerWidthVp >= 720;
  }

  aboutToAppear(): void {
    void this.ensureConnected();
  }

  private async ensureConnected(): Promise<void> {
    const st = rexStore.getStatus(this.hostId);
    if (st === 'idle') {
      const challenge = await rexStore.connectHost(this.hostId);
      if (challenge) {
        showConfirmDialog({
          title: challenge.errorCode === 'host_key_mismatch'
            ? t('rex.pair.hostKeyMismatchTitle')
            : t('rex.pair.hostKeyUnknownTitle'),
          message: `${challenge.keyType}\n${challenge.fingerprint}`,
          confirmLabel: t('rex.pair.trustAndConnect'),
          cancelLabel: t('common.cancel'),
          destructive: challenge.errorCode === 'host_key_mismatch',
          onConfirm: () => {
            void rexStore.acceptHostKeyAndReconnect(this.hostId, challenge.fingerprint, challenge.keyType);
          }
        }, this.getUIContext());
      }
    } else if (st === 'ready') {
      await rexStore.refreshTopology(this.hostId);
    }
  }

  private openBlock(targetId: string): void {
    this.activeTargetId = targetId;
    if (!this.useSplitLayout()) {
      this.onOpenTerminal(this.hostId, targetId);
    }
  }

  private confirmRemoveHost(): void {
    const host = rexStore.getHost(this.hostId);
    const label = host ? host.name : this.hostId;
    showConfirmDialog({
      title: t('rex.host.removeHost'),
      message: t('rex.host.removeHostConfirm', buildI18nParams('name', label)),
      confirmLabel: t('rex.host.removeHost'),
      cancelLabel: t('common.cancel'),
      destructive: true,
      onConfirm: () => {
        void rexStore.removeHost(this.hostId).then(() => this.onBack());
      }
    }, this.getUIContext());
  }

  private confirmCloseBlock(block: RexBlockSummary): void {
    const targetId = `${block.sessionId}/${block.blockId}`;
    showConfirmDialog({
      title: t('rex.host.killBlockConfirmTitle'),
      message: t('rex.host.killBlockConfirmBody', buildI18nParams('block', block.label || block.blockId)),
      confirmLabel: t('rex.host.actionKill'),
      cancelLabel: t('common.cancel'),
      destructive: true,
      onConfirm: () => {
        void rexStore.closeBlock(this.hostId, targetId);
      }
    }, this.getUIContext());
  }

  @Builder
  private hostListColumn() {
    Scroll() {
      Column({ space: AppSpacing.MD }) {
        Row({ space: AppSpacing.XS }) {
          StatusDot({
            state: this.connStatus === 'ready'
              ? 'connected'
              : (this.connStatus === 'connecting' || this.connStatus === 'reconnecting' ? 'working' : 'inactive'),
            dotSize: 8
          })
          Text(rexStatusLabel(this.connStatus))
            .fontSize($r('app.float.orca_footnote_size'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.connStatus !== 'ready' && this.connStatus !== 'connecting' && this.connStatus !== 'reconnecting') {
            AppSecondaryButton({
              label: t('rex.host.reconnect'),
              fullWidth: false,
              buttonHeight: 32,
              horizontalPadding: AppSpacing.MD,
              onTap: () => { void this.ensureConnected(); }
            })
          }
          AppSecondaryButton({
            label: t('rex.host.refresh'),
            fullWidth: false,
            buttonHeight: 32,
            horizontalPadding: AppSpacing.MD,
            onTap: () => { void rexStore.refreshTopology(this.hostId); }
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.sessions.length > 0) {
          Flex({
            wrap: FlexWrap.Wrap,
            space: { main: LengthMetrics.vp(AppSpacing.XS), cross: LengthMetrics.vp(AppSpacing.XS) }
          }) {
            ForEach(this.sessions, (sess: RexSessionSummary) => {
              AppFilterChip({
                label: `${sess.label} (${sess.blockCount})`,
                selected: this.activeSessionId() === sess.sessionId,
                onTap: () => {
                  this.selectedSessionId = sess.sessionId;
                }
              })
            }, (sess: RexSessionSummary) => `${sess.sessionId}:${sess.label}:${sess.blockCount}`)
          }
          .width('100%')
        }

        if (this.visibleBlocks().length === 0) {
          EmptyStateView({
            symbolIcon: resolveProtocolVisualMeta('rex').symbol,
            title: t('rex.host.emptyBlocks'),
            subtitle: rexStatusLabel(this.connStatus),
            actionLabel: t('rex.host.refresh'),
            actionSymbol: $r('sys.symbol.arrow_clockwise'),
            onAction: () => {
              void this.ensureConnected();
            }
          })
        } else {
          Column({ space: AppSpacing.XS }) {
            ForEach(this.visibleBlocks(), (blk: RexBlockSummary) => {
              AppGroupedCard({ cardPadding: AppSpacing.SM }) {
                Row({ space: AppSpacing.SM }) {
                  Column({ space: 2 }) {
                    Row({ space: AppSpacing.XS }) {
                      Text(blk.title || blk.label || blk.blockId)
                        .fontSize($r('app.float.orca_code_size'))
                        .fontWeight(blk.focused ? FontWeight.Bold : FontWeight.Medium)
                        .fontColor($r('app.color.orca_foreground'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (classifyRexAttention(blk) === 'needs_you') {
                        AppStatusPill({ label: t('rex.host.badgeNeedsYou'), tone: 'question' })
                      } else if (classifyRexAttention(blk) === 'working') {
                        AppStatusPill({ label: t('rex.host.badgeWorking'), tone: 'accent' })
                      }
                    }
                    Text(`${blk.windowLabel || blk.sessionId} · ${blk.flavor || blk.creatorName}`)
                      .fontSize($r('app.float.orca_badge_size'))
                      .fontColor($r('app.color.orca_muted'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  .onClick(() => this.openBlock(`${blk.sessionId}/${blk.blockId}`))

                  AppIconButton({
                    symbol: $r('sys.symbol.trash'),
                    iconSize: AppIconSize.SM,
                    buttonSize: 36,
                    iconColor: $r('app.color.orca_destructive'),
                    a11yLabel: t('rex.host.actionKill'),
                    onTap: () => this.confirmCloseBlock(blk)
                  })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
            }, (blk: RexBlockSummary) => `${blk.sessionId}/${blk.blockId}:${blk.focused}:${blk.title}:${blk.statusState}`)
          }
          .width('100%')
        }

        Row({ space: AppSpacing.SM }) {
          Column() {
            AppSecondaryButton({
              label: t('rex.host.edit'),
              onTap: () => this.onEditHost(this.hostId)
            })
          }
          .layoutWeight(1)

          Column() {
            AppSecondaryButton({
              label: t('rex.host.removeHost'),
              destructive: true,
              onTap: () => this.confirmRemoveHost()
            })
          }
          .layoutWeight(1)
        }
        .width('100%')
      }
      .width('100%')
      .padding({
        left: AppSpacing.MD,
        right: AppSpacing.MD,
        top: AppSpacing.SM,
        bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, AppSpacing.XL)
      })
    }
    .width('100%')
    .height('100%')
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }

  @Builder
  private terminalDetailPane() {
    if (this.resolvedSplitTargetId().length > 0) {
      SshTerminalContent({
        shell: this.shell,
        backend: BACKEND_REX,
        hostId: this.hostId,
        targetId: this.resolvedSplitTargetId(),
        fontSize: this.fontSize,
        fontFamily: this.fontFamily,
        isDark: this.isDark,
        onFontSizeChange: this.onFontSizeChange,
        onOpenLink: this.onOpenLink
      })
    } else {
      EmptyStateView({
        symbolIcon: resolveProtocolVisualMeta('rex').symbol,
        title: t('rex.host.emptyBlocks'),
        subtitle: rexStatusLabel(this.connStatus),
        actionLabel: t('rex.host.refresh'),
        actionSymbol: $r('sys.symbol.arrow_clockwise'),
        onAction: () => {
          void this.ensureConnected();
        }
      })
    }
  }

  build() {
    SshHostSplitShell({
      title: rexStore.getHost(this.hostId)?.name || 'Rex',
      subtitle: rexStatusLabel(this.connStatus),
      isSplit: this.useSplitLayout(),
      onBack: () => this.onBack(),
      onContainerWidthChange: (widthVp: number) => {
        this.containerWidthVp = widthVp;
      },
      listPane: () => {
        this.hostListColumn();
      },
      detailPane: () => {
        this.terminalDetailPane();
      }
    })
  }
}
