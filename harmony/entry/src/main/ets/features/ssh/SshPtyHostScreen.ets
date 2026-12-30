import { BACKEND_SSH } from '../../backends/core/backend-types';
import { t } from '../../i18n/harmony-i18n';
import { ShellStore } from '../../state/ShellStore';
import { AppIconButton } from '../../ui/AppPrimitives';
import { AppIconSize } from '../../ui/AppTheme';
import { PageHeaderBar } from '../../ui/StatusViews';
import { SshTerminalContent } from './SshTerminalScreen';

/**
 * Direct 1-tap host + interactive PTY terminal screen for pure SSH hosts.
 */
@ComponentV2
export struct SshPtyHostScreen {
  @Param shell: ShellStore = new ShellStore();
  @Param hostId: string = '';
  @Param fontSize: number = 13;
  @Param fontFamily: string = 'system';
  @Param isDark: boolean = true;
  @Event onBack: () => void = () => {};
  @Event onEditHost: (hostId: string) => void = () => {};
  @Event onFontSizeChange: (size: number) => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};

  aboutToAppear(): void {
    void this.shell.connectHost(BACKEND_SSH, this.hostId);
  }

  private hostTitle(): string {
    const _rev = this.shell.rev;
    void _rev;
    const host = this.shell.getPlugin(BACKEND_SSH)?.getSshPairActions?.()?.getHost(this.hostId);
    return host?.name || 'SSH';
  }

  private hostSubtitle(): string {
    const _rev = this.shell.rev;
    void _rev;
    const summary = this.shell
      .listHostsForBackend(BACKEND_SSH)
      .find((h) => h.hostId === this.hostId);
    if (!summary) {
      return '';
    }
    if (summary.status === 'ready') {
      return t('ssh.host.statusOnline');
    }
    if (summary.status === 'connecting') {
      return t('ssh.host.statusConnecting');
    }
    if (summary.status === 'reconnecting') {
      return t('ssh.host.statusReconnecting');
    }
    if (summary.status === 'auth-failed') {
      return t('ssh.host.statusAuthFailed');
    }
    if (summary.status === 'error') {
      return t('ssh.host.statusError');
    }
    return t('ssh.host.statusOffline');
  }

  @Builder
  private headerTrailing() {
    Row({ space: 6 }) {
      AppIconButton({
        symbol: $r('sys.symbol.arrow_clockwise'),
        iconSize: AppIconSize.MD,
        buttonSize: 36,
        a11yLabel: t('hosts.devices.reconnect'),
        onTap: () => {
          void this.shell.connectHost(BACKEND_SSH, this.hostId);
        }
      })
      AppIconButton({
        symbol: $r('sys.symbol.gearshape'),
        iconSize: AppIconSize.MD,
        buttonSize: 36,
        a11yLabel: t('common.edit'),
        onTap: () => this.onEditHost(this.hostId)
      })
    }
  }

  build() {
    Column({ space: 0 }) {
      PageHeaderBar({
        title: this.hostTitle(),
        subtitle: this.hostSubtitle(),
        showBack: true,
        backA11y: t('common.back'),
        onBack: () => this.onBack(),
        trailing: () => {
          this.headerTrailing();
        }
      })

      SshTerminalContent({
        shell: this.shell,
        backend: BACKEND_SSH,
        hostId: this.hostId,
        targetId: 'pty',
        fontSize: this.fontSize,
        fontFamily: this.fontFamily,
        isDark: this.isDark,
        hideHeader: true,
        onFontSizeChange: (size: number) => this.onFontSizeChange(size),
        onOpenLink: (url: string) => this.onOpenLink(url)
      })
        .layoutWeight(1)
        .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_background'))
  }
}
