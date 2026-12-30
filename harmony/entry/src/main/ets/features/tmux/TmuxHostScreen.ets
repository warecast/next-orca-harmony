import { LengthMetrics } from '@kit.ArkUI';
import {
  classifyTmuxPaneAttention,
  computeNormalizedPaneRects,
  TmuxPaneInfo,
  TmuxPaneRect,
  TmuxSessionInfo,
  TmuxWindowInfo
} from '../../backends/tmux/tmux-protocol';
import { TmuxConnectionStatus, tmuxStore } from '../../backends/tmux/tmux-session-store';
import { t } from '../../i18n/harmony-i18n';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { showConfirmDialog } from '../../ui/Feedback';
import {
  OrcaFilterChip,
  OrcaGroupedCard,
  OrcaIconButton,
  OrcaSecondaryButton,
  OrcaStatusPill,
  OrcaTextField
} from '../../ui/OrcaPrimitives';
import {
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { BACKEND_TMUX } from '../../backends/core/backend-types';
import { ShellStore } from '../../state/ShellStore';
import { PageHeaderBar, StatusDot } from '../../ui/StatusViews';
import { SshTerminalContent } from '../ssh/SshTerminalScreen';
import { appAccent } from '../../ui/AppAccentTheme';

function tmuxStatusLabel(status: TmuxConnectionStatus): string {
  if (status === 'ready') {
    return t('tmux.host.statusReady');
  }
  if (status === 'connecting') {
    return t('tmux.host.statusConnecting');
  }
  if (status === 'reconnecting') {
    return t('tmux.host.statusReconnecting');
  }
  if (status === 'auth-failed') {
    return t('tmux.host.statusAuthFailed');
  }
  if (status === 'tmux-missing') {
    return t('tmux.host.statusMissing');
  }
  if (status === 'error') {
    return t('tmux.host.statusError');
  }
  return t('tmux.host.statusIdle');
}

@ComponentV2
export struct TmuxHostScreen {
  @Param shell: ShellStore = new ShellStore();
  @Param hostId: string = '';
  @Param fontSize: number = 13;
  @Param fontFamily: string = 'system';
  @Param isDark: boolean = false;
  @Param disableInnerSplit: boolean = false;
  @Event onBack: () => void = () => {};
  @Event onEditHost: (hostId: string) => void = () => {};
  @Event onOpenTerminal: (hostId: string, paneId: string) => void = () => {};
  @Event onFontSizeChange: (size: number) => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};

  @Local private selectedSessionId: string = '';
  @Local private selectedWindowId: string = '';
  @Local private activePaneId: string = '';
  @Local private showNewSession: boolean = false;
  @Local private newSessionName: string = '';
  @Local private showRenameWindow: boolean = false;
  @Local private renameWindowName: string = '';

  private readonly metrics: WindowMetricsState = getWindowMetrics();

  private get connStatus(): TmuxConnectionStatus {
    const _rev = tmuxStore.rev;
    void _rev;
    return tmuxStore.getStatus(this.hostId);
  }

  private get sessions(): TmuxSessionInfo[] {
    const _rev = tmuxStore.rev;
    void _rev;
    return tmuxStore.getSessions(this.hostId);
  }

  private get windows(): TmuxWindowInfo[] {
    const _rev = tmuxStore.rev;
    void _rev;
    return tmuxStore.getWindows(this.hostId);
  }

  private get panes(): TmuxPaneInfo[] {
    const _rev = tmuxStore.rev;
    void _rev;
    return tmuxStore.getPanes(this.hostId);
  }

  private windowForId(windowId: string): TmuxWindowInfo | undefined {
    const all = this.windows;
    for (let i = 0; i < all.length; i++) {
      if (all[i].windowId === windowId) {
        return all[i];
      }
    }
    return undefined;
  }

  private activeSessionId(): string {
    if (this.selectedSessionId.length > 0) {
      return this.selectedSessionId;
    }
    return this.sessions.length > 0 ? this.sessions[0].sessionId : '';
  }

  private sessionWindows(): TmuxWindowInfo[] {
    const sid = this.activeSessionId();
    if (sid.length === 0) {
      return this.windows;
    }
    return this.windows.filter((w: TmuxWindowInfo) => w.sessionId === sid);
  }

  private visiblePanes(): TmuxPaneInfo[] {
    const all = this.panes;
    if (all.length === 0) {
      return [];
    }
    const sid = this.activeSessionId();
    const bySession = sid.length > 0 ? all.filter((p: TmuxPaneInfo) => p.sessionId === sid) : all;
    if (this.selectedWindowId.length > 0) {
      const byWindow = bySession.filter((p: TmuxPaneInfo) => p.windowId === this.selectedWindowId);
      if (byWindow.length > 0) {
        return byWindow;
      }
    }
    return bySession;
  }

  private activeWindowPanes(): TmuxPaneInfo[] {
    const all = this.visiblePanes();
    if (all.length === 0) {
      return [];
    }
    const targetWinId = this.selectedWindowId || all[0].windowId;
    return all.filter((p: TmuxPaneInfo) => p.windowId === targetWinId);
  }

  private resolvedSplitPaneId(): string {
    const all = this.panes;
    if (all.length === 0) {
      return '';
    }
    if (this.activePaneId.length > 0 && all.some((p: TmuxPaneInfo) => p.paneId === this.activePaneId)) {
      return this.activePaneId;
    }
    const preferred = all.find((p: TmuxPaneInfo) => p.active);
    return preferred ? preferred.paneId : all[0].paneId;
  }

  private showPasswordReconnectHint(): boolean {
    const host = tmuxStore.getHost(this.hostId);
    if (!host || host.authMethod !== 'password') {
      return false;
    }
    return this.connStatus === 'idle' || this.connStatus === 'auth-failed';
  }

  private paneAttention(pane: TmuxPaneInfo): string {
    return classifyTmuxPaneAttention(pane, this.windowForId(pane.windowId));
  }

  private paneMapRects(): TmuxPaneRect[] {
    const wPanes = this.activeWindowPanes();
    const winId = wPanes.length > 0 ? wPanes[0].windowId : '';
    return computeNormalizedPaneRects(wPanes, this.windowForId(winId));
  }

  private useSplitLayout(): boolean {
    return !this.disableInnerSplit && this.metrics.windowWidthVp >= 840;
  }

  aboutToAppear(): void {
    void this.ensureConnected();
  }

  private async ensureConnected(): Promise<void> {
    const st = tmuxStore.getStatus(this.hostId);
    if (st === 'idle') {
      const challenge = await tmuxStore.connectHost(this.hostId);
      if (challenge) {
        showConfirmDialog({
          title: challenge.errorCode === 'host_key_mismatch'
            ? t('tmux.pair.hostKeyMismatchTitle')
            : t('tmux.pair.hostKeyUnknownTitle'),
          message: `${challenge.keyType}\n${challenge.fingerprint}`,
          confirmLabel: t('tmux.pair.hostKeyTrust'),
          cancelLabel: t('tmux.pair.hostKeyCancel'),
          destructive: challenge.errorCode === 'host_key_mismatch',
          onConfirm: () => {
            void tmuxStore.acceptHostKeyAndReconnect(this.hostId, challenge.fingerprint, challenge.keyType);
          }
        }, this.getUIContext());
      }
    } else if (st === 'ready') {
      await tmuxStore.refreshTopology(this.hostId);
    }
  }

  private openPane(paneId: string): void {
    this.activePaneId = paneId;
    void tmuxStore.selectPane(this.hostId, paneId);
    if (!this.useSplitLayout()) {
      this.onOpenTerminal(this.hostId, paneId);
    }
  }

  private confirmRemoveHost(): void {
    const host = tmuxStore.getHost(this.hostId);
    const label = host ? host.name : this.hostId;
    showConfirmDialog({
      title: t('tmux.host.removeHost'),
      message: t('tmux.host.removeHostConfirm', buildI18nParams('name', label)),
      confirmLabel: t('tmux.host.removeHost'),
      cancelLabel: t('tmux.pair.hostKeyCancel'),
      destructive: true,
      onConfirm: () => {
        void tmuxStore.removeHost(this.hostId).then(() => this.onBack());
      }
    }, this.getUIContext());
  }

  private confirmKillPane(paneId: string): void {
    showConfirmDialog({
      title: t('tmux.host.killPane'),
      message: t('tmux.host.killPaneConfirm', buildI18nParams('pane', paneId)),
      confirmLabel: t('tmux.host.killPane'),
      cancelLabel: t('tmux.pair.hostKeyCancel'),
      destructive: true,
      onConfirm: () => {
        void tmuxStore.killPane(this.hostId, paneId);
      }
    }, this.getUIContext());
  }

  @Builder
  private paneMapSection() {
    Column({ space: OrcaSpacing.XS }) {
      Text(t('tmux.host.paneMap'))
        .fontSize($r('app.float.orca_meta_size'))
        .fontColor($r('app.color.orca_muted'))

      Stack() {
        ForEach(this.paneMapRects(), (rect: TmuxPaneRect) => {
          Column({ space: 2 }) {
            Text(rect.paneId)
              .fontSize($r('app.float.orca_badge_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
            Text(rect.command)
              .fontSize(10)
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .width(`${Math.max(12, Math.round(rect.w * 100))}%`)
          .height(`${Math.max(30, Math.round(rect.h * 100))}%`)
          .position({
            x: `${Math.round(rect.x * 100)}%`,
            y: `${Math.round(rect.y * 100)}%`
          })
          .padding(4)
          .borderRadius(OrcaRadius.CONTROL)
          .backgroundColor(
            rect.attention === 'needs_you'
              ? $r('app.color.orca_question_tint')
              : (rect.active ? appAccent.selectedBg : $r('app.color.orca_surface_raised'))
          )
          .border({
            width: rect.active ? 1.5 : 0.5,
            color: rect.active ? appAccent.accent : $r('app.color.orca_border')
          })
          .onClick(() => this.openPane(rect.paneId))
        }, (rect: TmuxPaneRect) => `${rect.paneId}:${rect.x}:${rect.y}:${rect.w}:${rect.h}:${rect.active}:${rect.attention}`)
      }
      .width('100%')
      .height(104)
      .borderRadius(OrcaRadius.SURFACE)
      .backgroundColor($r('app.color.orca_grouped'))
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private hostListColumn() {
    Scroll() {
      Column({ space: OrcaSpacing.MD }) {
        Row({ space: OrcaSpacing.XS }) {
          StatusDot({
            state: this.connStatus === 'ready'
              ? 'connected'
              : (this.connStatus === 'connecting' || this.connStatus === 'reconnecting' ? 'working' : 'inactive'),
            dotSize: 8
          })
          Text(tmuxStatusLabel(this.connStatus))
            .fontSize($r('app.float.orca_footnote_size'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.connStatus !== 'ready' && this.connStatus !== 'connecting' && this.connStatus !== 'reconnecting') {
            OrcaSecondaryButton({
              label: t('tmux.host.reconnect'),
              fullWidth: false,
              buttonHeight: 32,
              horizontalPadding: OrcaSpacing.MD,
              onTap: () => { void this.ensureConnected(); }
            })
          }
          OrcaSecondaryButton({
            label: t('tmux.host.refresh'),
            fullWidth: false,
            buttonHeight: 32,
            horizontalPadding: OrcaSpacing.MD,
            onTap: () => { void tmuxStore.refreshTopology(this.hostId); }
          })
          OrcaSecondaryButton({
            label: t('tmux.host.newSession'),
            fullWidth: false,
            buttonHeight: 32,
            horizontalPadding: OrcaSpacing.MD,
            onTap: () => {
              this.showRenameWindow = false;
              this.showNewSession = !this.showNewSession;
            }
          })
          OrcaSecondaryButton({
            label: t('tmux.host.newWindow'),
            fullWidth: false,
            buttonHeight: 32,
            horizontalPadding: OrcaSpacing.MD,
            onTap: () => { void tmuxStore.createWindow(this.hostId, this.activeSessionId()); }
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.showNewSession) {
          OrcaGroupedCard({ cardPadding: OrcaSpacing.SM }) {
            Row({ space: OrcaSpacing.SM }) {
              Column() {
                OrcaTextField({
                  value: this.newSessionName,
                  placeholder: t('tmux.host.newSessionPlaceholder'),
                  onChange: (val: string) => { this.newSessionName = val; }
                })
              }
              .layoutWeight(1)
              OrcaSecondaryButton({
                label: t('tmux.host.create'),
                fullWidth: false,
                buttonHeight: 36,
                horizontalPadding: OrcaSpacing.MD,
                onTap: () => {
                  const name = this.newSessionName;
                  this.newSessionName = '';
                  this.showNewSession = false;
                  void tmuxStore.createSession(this.hostId, name);
                }
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
        }

        if (this.showPasswordReconnectHint()) {
          Text(t('tmux.host.passwordReconnectHint'))
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
            .width('100%')
        }

        if (this.sessions.length > 0) {
          Flex({
            wrap: FlexWrap.Wrap,
            space: { main: LengthMetrics.vp(OrcaSpacing.XS), cross: LengthMetrics.vp(OrcaSpacing.XS) }
          }) {
            ForEach(this.sessions, (sess: TmuxSessionInfo) => {
              OrcaFilterChip({
                label: `${sess.name} (${sess.windows})`,
                selected: this.activeSessionId() === sess.sessionId,
                onTap: () => {
                  this.selectedSessionId = sess.sessionId;
                  const firstWin = this.windows.find((w: TmuxWindowInfo) => w.sessionId === sess.sessionId);
                  this.selectedWindowId = firstWin ? firstWin.windowId : '';
                }
              })
            }, (sess: TmuxSessionInfo) => `${sess.sessionId}:${sess.name}:${sess.windows}`)
          }
          .width('100%')
        }

        if (this.sessionWindows().length > 0) {
          Row({ space: OrcaSpacing.XS }) {
            Flex({
              wrap: FlexWrap.Wrap,
              space: { main: LengthMetrics.vp(OrcaSpacing.XS), cross: LengthMetrics.vp(OrcaSpacing.XS) }
            }) {
              ForEach(this.sessionWindows(), (win: TmuxWindowInfo) => {
                OrcaFilterChip({
                  label: `${win.index}:${win.name}`,
                  selected: (this.selectedWindowId || this.sessionWindows()[0].windowId) === win.windowId,
                  onTap: () => {
                    this.selectedWindowId = win.windowId;
                    this.renameWindowName = win.name;
                  }
                })
              }, (win: TmuxWindowInfo) => `${win.windowId}:${win.index}:${win.name}`)
            }
            .layoutWeight(1)
            OrcaIconButton({
              symbol: $r('sys.symbol.square_and_pencil'),
              iconSize: OrcaIconSize.SM,
              buttonSize: 30,
              a11yLabel: t('tmux.host.renameWindow'),
              onTap: () => {
                const winId = this.selectedWindowId || this.sessionWindows()[0].windowId;
                const currentWin = this.windowForId(winId);
                this.renameWindowName = currentWin ? currentWin.name : '';
                this.showNewSession = false;
                this.showRenameWindow = !this.showRenameWindow;
              }
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }

        if (this.showRenameWindow) {
          OrcaGroupedCard({ cardPadding: OrcaSpacing.SM }) {
            Row({ space: OrcaSpacing.SM }) {
              Column() {
                OrcaTextField({
                  value: this.renameWindowName,
                  placeholder: t('tmux.host.renameWindowPlaceholder'),
                  onChange: (val: string) => { this.renameWindowName = val; }
                })
              }
              .layoutWeight(1)
              OrcaSecondaryButton({
                label: t('tmux.host.save'),
                fullWidth: false,
                buttonHeight: 36,
                horizontalPadding: OrcaSpacing.MD,
                onTap: () => {
                  const targetWinId = this.selectedWindowId || (this.sessionWindows().length > 0 ? this.sessionWindows()[0].windowId : '');
                  const nextName = this.renameWindowName;
                  this.showRenameWindow = false;
                  if (targetWinId.length > 0 && nextName.trim().length > 0) {
                    void tmuxStore.renameWindow(this.hostId, targetWinId, nextName);
                  }
                }
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
        }

        if (this.paneMapRects().length >= 2) {
          this.paneMapSection()
        }

        if (this.visiblePanes().length === 0) {
          Text(t('tmux.host.emptyPanes'))
            .fontSize($r('app.float.orca_footnote_size'))
            .fontColor($r('app.color.orca_muted'))
            .padding({ top: OrcaSpacing.LG })
        } else {
          Column({ space: OrcaSpacing.XS }) {
            ForEach(this.visiblePanes(), (pane: TmuxPaneInfo) => {
              OrcaGroupedCard({ cardPadding: OrcaSpacing.SM }) {
                Row({ space: OrcaSpacing.SM }) {
                  Column({ space: 2 }) {
                    Row({ space: OrcaSpacing.XS }) {
                      Text(`${pane.paneId} · ${pane.currentCommand || pane.title || 'shell'}`)
                        .fontSize($r('app.float.orca_code_size'))
                        .fontWeight(pane.active ? FontWeight.Bold : FontWeight.Medium)
                        .fontColor($r('app.color.orca_foreground'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (this.paneAttention(pane) === 'needs_you') {
                        OrcaStatusPill({
                          label: pane.status?.kind || 'bell',
                          tone: 'question'
                        })
                      } else if (this.paneAttention(pane) === 'working') {
                        OrcaStatusPill({
                          label: pane.status?.msg || 'active',
                          tone: 'accent'
                        })
                      }
                    }
                    Text(`${pane.currentPath}`)
                      .fontSize($r('app.float.orca_badge_size'))
                      .fontColor($r('app.color.orca_muted'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  .onClick(() => this.openPane(pane.paneId))

                  OrcaIconButton({
                    symbol: $r('sys.symbol.trash'),
                    iconSize: OrcaIconSize.SM,
                    buttonSize: 30,
                    iconColor: $r('app.color.orca_destructive'),
                    a11yLabel: t('tmux.host.killPane'),
                    onTap: () => this.confirmKillPane(pane.paneId)
                  })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
            }, (pane: TmuxPaneInfo) => `${pane.paneId}:${pane.windowId}:${pane.active}:${pane.currentCommand}:${pane.title}:${pane.currentPath}:${pane.status?.state ?? ''}`)
          }
          .width('100%')
        }

        Row({ space: OrcaSpacing.SM }) {
          Column() {
            OrcaSecondaryButton({
              label: t('tmux.host.edit'),
              onTap: () => this.onEditHost(this.hostId)
            })
          }
          .layoutWeight(1)

          Column() {
            OrcaSecondaryButton({
              label: t('tmux.host.removeHost'),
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
        left: OrcaSpacing.MD,
        right: OrcaSpacing.MD,
        top: OrcaSpacing.SM,
        bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, OrcaSpacing.XL)
      })
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Column() {
      PageHeaderBar({
        title: tmuxStore.getHost(this.hostId)?.name || 'tmux',
        subtitle: tmuxStatusLabel(this.connStatus),
        onBack: this.onBack
      })

      if (this.useSplitLayout()) {
        Row() {
          Column() {
            this.hostListColumn()
          }
          .width(340)
          .height('100%')
          .border({ width: { right: 0.5 }, color: $r('app.color.orca_separator') })

          Column() {
            if (this.resolvedSplitPaneId().length > 0) {
              SshTerminalContent({
                shell: this.shell,
                backend: BACKEND_TMUX,
                hostId: this.hostId,
                targetId: this.resolvedSplitPaneId(),
                fontSize: this.fontSize,
                fontFamily: this.fontFamily,
                isDark: this.isDark,
                onFontSizeChange: this.onFontSizeChange,
                onOpenLink: this.onOpenLink
              })
            } else {
              Text(t('tmux.host.emptyPanes'))
                .fontSize($r('app.float.orca_footnote_size'))
                .fontColor($r('app.color.orca_muted'))
            }
          }
          .layoutWeight(1)
          .height('100%')
          .justifyContent(FlexAlign.Center)
        }
        .layoutWeight(1)
        .width('100%')
      } else {
        Column() {
          this.hostListColumn()
        }
        .layoutWeight(1)
        .width('100%')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
  }
}
