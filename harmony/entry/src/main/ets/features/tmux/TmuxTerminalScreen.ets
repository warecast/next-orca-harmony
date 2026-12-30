import { tmuxStore } from '../../backends/tmux/tmux-session-store';
import { t } from '../../i18n/harmony-i18n';
import { OrcaIconButton, OrcaSecondaryButton } from '../../ui/OrcaPrimitives';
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

  private async sendSequence(bytes: string): Promise<void> {
    if (!bytes) {
      return;
    }
    const driver = tmuxStore.getStreamDriver(this.hostId);
    await driver.sendInput(this.paneId, bytes, false);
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
      const ok = await driver.sendInput(this.paneId, payload, false);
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
          Text(this.paneId)
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
          Blank()
          // Shift+Enter (CSI u) convenience key for AI coding agent prompts (inspired by mux-pod).
          OrcaSecondaryButton({
            label: t('tmux.terminal.shiftEnter'),
            onTap: () => { void this.sendSequence('\x1b[13;2u'); }
          })
          OrcaIconButton({
            symbol: $r('sys.symbol.plus_square'),
            iconSize: OrcaIconSize.SM,
            buttonSize: 30,
            a11yLabel: t('tmux.terminal.splitH'),
            onTap: () => { void tmuxStore.splitPane(this.hostId, this.paneId, true); }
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

      TerminalPane({
        customStream: tmuxStore.getStreamDriver(this.hostId),
        hostId: this.hostId,
        handle: this.paneId,
        fontSize: this.fontSize,
        fontFamily: this.fontFamily,
        lineHeight: this.lineHeight,
        fontWeight: this.fontWeight,
        isDark: this.isDark,
        draftText: this.draftText,
        sending: this.sending,
        attaching: false,
        immersive: this.immersive,
        liveState: 'idle',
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
