import {
  classifyTmuxPaneAttention,
  TmuxPaneInfo,
  TmuxWindowInfo
} from '../../backends/tmux/tmux-protocol';
import { tmuxStore } from '../../backends/tmux/tmux-session-store';
import { t } from '../../i18n/harmony-i18n';
import { OrcaFilterChip, OrcaIconButton, OrcaSecondaryButton, OrcaStatusPill } from '../../ui/OrcaPrimitives';
import { OrcaLiveState } from '../../ui/OrcaStatusIndicator';
import { OrcaIconSize, OrcaSpacing } from '../../ui/OrcaTheme';
import { PageHeaderBar } from '../../ui/StatusViews';
import { TerminalPane } from '../terminal/TerminalPane';

@ComponentV2
export struct TmuxTerminalContent {
  @Param hostId: string = '';
  @Param paneId: string = '';
  @Param fontSize: number = 13;
  @Param fontFamily: string = 'system';
  @Param lineHeight: number = 1.25;
  @Param fontWeight: number = 400;
  @Param isDark: boolean = false;
  @Event onFontSizeChange: (size: number) => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};

  @Local private draftText: string = '';
  @Local private sending: boolean = false;
  @Local private immersive: boolean = false;
  @Local private currentPaneId: string = '';

  aboutToAppear(): void {
    this.currentPaneId = this.paneId;
  }

  @Monitor('paneId')
  private onPaneIdChanged(): void {
    if (this.paneId.length > 0 && this.paneId !== this.currentPaneId) {
      this.currentPaneId = this.paneId;
    }
  }

  private effectivePaneId(): string {
    return this.currentPaneId || this.paneId;
  }

  private get pane(): TmuxPaneInfo | undefined {
    const _rev = tmuxStore.rev;
    void _rev;
    const target = this.effectivePaneId();
    const panes = tmuxStore.getPanes(this.hostId);
    for (let i = 0; i < panes.length; i++) {
      if (panes[i].paneId === target) {
        return panes[i];
      }
    }
    return undefined;
  }

  private get windowPanes(): TmuxPaneInfo[] {
    const _rev = tmuxStore.rev;
    void _rev;
    const current = this.pane;
    if (!current) {
      return [];
    }
    const panes = tmuxStore.getPanes(this.hostId);
    return panes.filter((p: TmuxPaneInfo) => p.windowId === current.windowId);
  }

  private get paneWindow(): TmuxWindowInfo | undefined {
    const p = this.pane;
    if (!p) {
      return undefined;
    }
    const windows = tmuxStore.getWindows(this.hostId);
    for (let i = 0; i < windows.length; i++) {
      if (windows[i].windowId === p.windowId) {
        return windows[i];
      }
    }
    return undefined;
  }

  private get paneAttention(): string {
    const p = this.pane;
    if (!p) {
      return 'idle';
    }
    return classifyTmuxPaneAttention(p, this.paneWindow);
  }

  private get paneLiveState(): OrcaLiveState {
    const att = this.paneAttention;
    if (att === 'needs_you') {
      return 'needs_you';
    }
    if (att === 'working') {
      return 'working';
    }
    return 'idle';
  }

  private paneLabel(): string {
    const p = this.pane;
    if (!p) {
      return this.effectivePaneId();
    }
    return p.currentCommand || p.title || this.effectivePaneId();
  }

  private async sendSequence(bytes: string): Promise<void> {
    if (!bytes) {
      return;
    }
    const driver = tmuxStore.getStreamDriver(this.hostId);
    await driver.sendInput(this.effectivePaneId(), bytes, false);
  }

  private async sendText(text: string, enter: boolean): Promise<void> {
    if (this.sending) {
      return;
    }
    const payload = enter ? `${text}\r` : text;
    if (!payload) {
      return;
    }
    this.sending = true;
    try {
      const driver = tmuxStore.getStreamDriver(this.hostId);
      const ok = await driver.sendInput(this.effectivePaneId(), payload, false);
      if (ok) {
        this.draftText = '';
      }
    } finally {
      this.sending = false;
    }
  }

  build() {
    Column() {
      if (!this.immersive) {
        Row({ space: OrcaSpacing.XS }) {
          Row({ space: OrcaSpacing.XS }) {
            Text(this.paneLabel())
              .fontSize($r('app.float.orca_meta_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            if (this.paneAttention === 'needs_you') {
              OrcaStatusPill({
                label: this.pane?.status?.kind || 'bell',
                tone: 'question'
              })
            } else if (this.paneAttention === 'working') {
              OrcaStatusPill({
                label: this.pane?.status?.msg || 'active',
                tone: 'working'
              })
            }
          }
          .layoutWeight(1)
          .alignItems(VerticalAlign.Center)

          // Shift+Enter (CSI u) convenience key for AI coding agent prompts (inspired by mux-pod).
          OrcaSecondaryButton({
            label: t('tmux.terminal.shiftEnter'),
            fullWidth: false,
            buttonHeight: 30,
            horizontalPadding: OrcaSpacing.MD,
            onTap: () => { void this.sendSequence('\x1b[13;2u'); }
          })
          OrcaIconButton({
            symbol: $r('sys.symbol.rectangle_split_2x1'),
            iconSize: OrcaIconSize.SM,
            buttonSize: 30,
            a11yLabel: t('tmux.host.splitH'),
            onTap: () => { void tmuxStore.splitPane(this.hostId, this.effectivePaneId(), true); }
          })
          OrcaIconButton({
            symbol: $r('sys.symbol.rectangle_on_rectangle'),
            iconSize: OrcaIconSize.SM,
            buttonSize: 30,
            a11yLabel: t('tmux.host.splitV'),
            onTap: () => { void tmuxStore.splitPane(this.hostId, this.effectivePaneId(), false); }
          })
          OrcaIconButton({
            symbol: $r('sys.symbol.stop_circle'),
            iconSize: OrcaIconSize.SM,
            buttonSize: 30,
            a11yLabel: t('tmux.terminal.interrupt'),
            onTap: () => { void this.sendSequence('\x03'); }
          })
        }
        .width('100%')
        .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.SM, top: OrcaSpacing.XS, bottom: OrcaSpacing.XS })
        .backgroundColor($r('app.color.orca_surface_raised'))
        .border({ width: { bottom: 0.5 }, color: $r('app.color.orca_separator') })
        .alignItems(VerticalAlign.Center)
      }

      if (!this.immersive && this.windowPanes.length >= 2) {
        Scroll() {
          Row({ space: OrcaSpacing.XS }) {
            ForEach(this.windowPanes, (wp: TmuxPaneInfo) => {
              OrcaFilterChip({
                label: `${wp.paneId} · ${wp.currentCommand || 'sh'}`,
                selected: wp.paneId === this.effectivePaneId(),
                onTap: () => {
                  this.currentPaneId = wp.paneId;
                  void tmuxStore.selectPane(this.hostId, wp.paneId);
                }
              })
            }, (wp: TmuxPaneInfo) => `${wp.paneId}:${wp.currentCommand}:${wp.paneId === this.effectivePaneId() ? 1 : 0}`)
          }
          .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: 4, bottom: 4 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .backgroundColor($r('app.color.orca_surface_raised'))
        .border({ width: { bottom: 0.5 }, color: $r('app.color.orca_separator') })
      }

      TerminalPane({
        customStream: tmuxStore.getStreamDriver(this.hostId),
        hostId: this.hostId,
        handle: this.effectivePaneId(),
        fontSize: this.fontSize,
        fontFamily: this.fontFamily,
        lineHeight: this.lineHeight,
        fontWeight: this.fontWeight,
        isDark: this.isDark,
        draftText: this.draftText,
        sending: this.sending,
        attaching: false,
        immersive: this.immersive,
        liveState: this.paneLiveState,
        canOpenSourceControl: false,
        canSwitchToChat: false,
        onFontSizeChange: this.onFontSizeChange,
        onToggleImmersive: () => {
          this.immersive = !this.immersive;
        },
        onSendText: (text: string, enter: boolean) => {
          void this.sendText(text, enter);
        },
        onSendSequence: (bytes: string) => {
          void this.sendSequence(bytes);
        },
        onDraftChange: (text: string) => {
          this.draftText = text;
        },
        onOpenLink: this.onOpenLink
      })
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
  }
}

@ComponentV2
export struct TmuxTerminalScreen {
  @Param hostId: string = '';
  @Param paneId: string = '';
  @Param fontSize: number = 13;
  @Param fontFamily: string = 'system';
  @Param isDark: boolean = false;
  @Event onBack: () => void = () => {};
  @Event onFontSizeChange: (size: number) => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};

  build() {
    Column() {
      PageHeaderBar({
        title: `${tmuxStore.getHost(this.hostId)?.name || 'tmux'} · ${this.paneId}`,
        onBack: this.onBack
      })
      TmuxTerminalContent({
        hostId: this.hostId,
        paneId: this.paneId,
        fontSize: this.fontSize,
        fontFamily: this.fontFamily,
        isDark: this.isDark,
        onFontSizeChange: this.onFontSizeChange,
        onOpenLink: this.onOpenLink
      })
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_background'))
  }
}
