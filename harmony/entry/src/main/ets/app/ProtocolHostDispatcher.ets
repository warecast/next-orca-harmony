import { BACKEND_HERDR, BACKEND_REX, BACKEND_SSH, BACKEND_TMUX, BackendKind } from '../backends/core/backend-types';
import { HerdrHostScreen } from '../features/herdr/HerdrHostScreen';
import { RexHostScreen } from '../features/rex/RexHostScreen';
import { SshPtyHostScreen } from '../features/ssh/SshPtyHostScreen';
import { TmuxHostScreen } from '../features/tmux/TmuxHostScreen';
import { BreakpointType } from '../navigation/Routes';
import { ShellStore } from '../state/ShellStore';
import { EmptyStateView, PageHeaderBar } from '../ui/StatusViews';

/**
 * Composition-root host detail dispatcher so Index.ets stays free of concrete
 * Herdr/tmux screen imports.
 */
@ComponentV2
export struct ProtocolHostDispatcher {
  @Param shell: ShellStore = new ShellStore();
  @Param backend: BackendKind = '';
  @Param hostId: string = '';
  @Param fontSize: number = 13;
  @Param fontFamily: string = 'system';
  @Param isDark: boolean = true;
  @Param breakpoint: BreakpointType = 'sm';
  @Param initialNewCwd: string = '';
  @Param disableInnerSplit: boolean = false;
  @Event onBack: () => void = () => {};
  @Event onEditHost: (backend: BackendKind, hostId: string) => void = () => {};
  @Event onOpenTerminal: (backend: BackendKind, hostId: string, targetId: string) => void = () => {};
  @Event onFontSizeChange: (size: number) => void = () => {};
  @Event onOpenLink: (url: string) => void = () => {};

  build() {
    if (this.backend === BACKEND_HERDR) {
      HerdrHostScreen({
        shell: this.shell,
        hostId: this.hostId,
        fontSize: this.fontSize,
        fontFamily: this.fontFamily,
        isDark: this.isDark,
        disableInnerSplit: this.disableInnerSplit,
        initialNewCwd: this.initialNewCwd,
        onBack: () => this.onBack(),
        onEditHost: (id: string) => this.onEditHost(BACKEND_HERDR, id),
        onOpenTerminal: (id: string, address: string) => this.onOpenTerminal(BACKEND_HERDR, id, address),
        onFontSizeChange: (size: number) => this.onFontSizeChange(size),
        onOpenLink: (url: string) => this.onOpenLink(url)
      })
    } else if (this.backend === BACKEND_SSH) {
      SshPtyHostScreen({
        shell: this.shell,
        hostId: this.hostId,
        fontSize: this.fontSize,
        fontFamily: this.fontFamily,
        isDark: this.isDark,
        onBack: () => this.onBack(),
        onEditHost: (id: string) => this.onEditHost(BACKEND_SSH, id),
        onFontSizeChange: (size: number) => this.onFontSizeChange(size),
        onOpenLink: (url: string) => this.onOpenLink(url)
      })
    } else if (this.backend === BACKEND_REX) {
      RexHostScreen({
        shell: this.shell,
        hostId: this.hostId,
        fontSize: this.fontSize,
        fontFamily: this.fontFamily,
        isDark: this.isDark,
        disableInnerSplit: this.disableInnerSplit,
        onBack: () => this.onBack(),
        onEditHost: (id: string) => this.onEditHost(BACKEND_REX, id),
        onOpenTerminal: (id: string, targetId: string) => this.onOpenTerminal(BACKEND_REX, id, targetId),
        onFontSizeChange: (size: number) => this.onFontSizeChange(size),
        onOpenLink: (url: string) => this.onOpenLink(url)
      })
    } else if (this.backend === BACKEND_TMUX) {
      TmuxHostScreen({
        shell: this.shell,
        hostId: this.hostId,
        fontSize: this.fontSize,
        fontFamily: this.fontFamily,
        isDark: this.isDark,
        disableInnerSplit: this.disableInnerSplit,
        onBack: () => this.onBack(),
        onEditHost: (id: string) => this.onEditHost(BACKEND_TMUX, id),
        onOpenTerminal: (id: string, paneId: string) => this.onOpenTerminal(BACKEND_TMUX, id, paneId),
        onFontSizeChange: (size: number) => this.onFontSizeChange(size),
        onOpenLink: (url: string) => this.onOpenLink(url)
      })
    } else {
      Column() {
        PageHeaderBar({
          title: this.backend || 'Host',
          showBack: true,
          onBack: () => this.onBack()
        })
        EmptyStateView({
          symbolIcon: $r('sys.symbol.desktop'),
          title: this.backend || 'Unknown protocol'
        })
          .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.orca_grouped'))
    }
  }
}
