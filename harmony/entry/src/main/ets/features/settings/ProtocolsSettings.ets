import { buildAuthorizedKeysInstallCommand } from '../../backends/core/ssh-host-config';
import { isSshNativeAvailable } from '../../backends/core/ssh-native-bridge';
import { herdrStore } from '../../backends/herdr/herdr-session-store';
import { tmuxStore } from '../../backends/tmux/tmux-session-store';
import { t } from '../../i18n/harmony-i18n';
import {
  BreakpointType,
  ROUTE_SETTINGS_DEVICES,
  ROUTE_SETTINGS_ORCA
} from '../../navigation/Routes';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { buildI18nParams } from '../../state/SettingsState';
import { showToastMessage } from '../../ui/Feedback';
import { OrcaIcons } from '../../ui/OrcaIcons';
import { OrcaSecondaryButton } from '../../ui/OrcaPrimitives';
import {
  OrcaSettingsDivider,
  OrcaSettingsPage,
  OrcaSettingsSection,
  SETTINGS_DIVIDER_INSET_ICON
} from '../../ui/OrcaSettingsShell';
import { OrcaSpacing, OrcaTouch, OrcaTypography } from '../../ui/OrcaTheme';
import { SettingsRowItem } from '../../ui/SwipeRows';
import { countConnectedHosts } from '../hosts/host-device-actions';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct ProtocolsSettings {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};
  @Event onNavigate: (route: string) => void = () => {};
  @Event onOpenPairSheet: () => void = () => {};
  @Event onOpenHerdrPair: () => void = () => {};
  @Event onOpenTmuxPair: () => void = () => {};

  @Local private herdrKeyFingerprint: string = '';
  @Local private herdrAuthorizedKey: string = '';
  @Local private tmuxKeyFingerprint: string = '';
  @Local private tmuxAuthorizedKey: string = '';
  @Local private herdrKeyBusy: boolean = false;
  @Local private tmuxKeyBusy: boolean = false;

  aboutToAppear(): void {
    this.refreshDeviceKeyMeta();
  }

  private refreshDeviceKeyMeta(): void {
    const herdrMeta = herdrStore.readDeviceKeyMeta();
    this.herdrKeyFingerprint = herdrMeta ? herdrMeta.fingerprint : '';
    this.herdrAuthorizedKey = herdrMeta ? herdrMeta.authorizedKey : '';
    const tmuxMeta = tmuxStore.readDeviceKeyMeta();
    this.tmuxKeyFingerprint = tmuxMeta ? tmuxMeta.fingerprint : '';
    this.tmuxAuthorizedKey = tmuxMeta ? tmuxMeta.authorizedKey : '';
  }

  private get herdrHostCount(): number {
    const _rev = herdrStore.rev;
    void _rev;
    return herdrStore.listHosts().length;
  }

  private get herdrReadyCount(): number {
    const _rev = herdrStore.rev;
    void _rev;
    let count = 0;
    const hosts = herdrStore.listHosts();
    for (let i = 0; i < hosts.length; i++) {
      if (herdrStore.getStatus(hosts[i].id) === 'ready') {
        count += 1;
      }
    }
    return count;
  }

  private get tmuxHostCount(): number {
    const _rev = tmuxStore.rev;
    void _rev;
    return tmuxStore.listHosts().length;
  }

  private get tmuxReadyCount(): number {
    const _rev = tmuxStore.rev;
    void _rev;
    let count = 0;
    const hosts = tmuxStore.listHosts();
    for (let i = 0; i < hosts.length; i++) {
      if (tmuxStore.getStatus(hosts[i].id) === 'ready') {
        count += 1;
      }
    }
    return count;
  }

  private get orcaConnectedCount(): number {
    return countConnectedHosts(this.store.hosts, this.store.connectedIds);
  }

  private countDotColor(total: number, ready: number): Resource | null {
    if (total === 0) {
      return null;
    }
    return ready > 0 ? $r('app.color.orca_done') : $r('app.color.orca_muted');
  }

  private countTrailing(total: number, ready: number): string {
    if (total === 0) {
      return t('settings.harmony.protocols.addAction');
    }
    return `${ready}/${total}`;
  }

  private async copyInstallCommandForKey(authorizedKey: string): Promise<void> {
    const cmd = buildAuthorizedKeysInstallCommand(authorizedKey);
    const copied = this.store.kits ? await this.store.kits.pasteboard.copyText(cmd) : false;
    if (copied) {
      showToastMessage(t('settings.harmony.protocols.installCmdCopied'), 2000, this.getUIContext());
    }
  }

  private async handleHerdrKeyAction(): Promise<void> {
    if (this.herdrKeyBusy) {
      return;
    }
    this.herdrKeyBusy = true;
    try {
      let authorizedKey = this.herdrAuthorizedKey;
      if (!authorizedKey) {
        const meta = await herdrStore.ensureDeviceKeypair();
        this.herdrKeyFingerprint = meta.fingerprint;
        this.herdrAuthorizedKey = meta.authorizedKey;
        authorizedKey = meta.authorizedKey;
      }
      await this.copyInstallCommandForKey(authorizedKey);
    } catch (err) {
      const reason = err instanceof Error ? err.message : String(err);
      showToastMessage(
        t('settings.harmony.protocols.keyGenerateFailed', buildI18nParams('reason', reason)),
        2600,
        this.getUIContext()
      );
    } finally {
      this.herdrKeyBusy = false;
    }
  }

  private async handleTmuxKeyAction(): Promise<void> {
    if (this.tmuxKeyBusy) {
      return;
    }
    this.tmuxKeyBusy = true;
    try {
      let authorizedKey = this.tmuxAuthorizedKey;
      if (!authorizedKey) {
        const meta = await tmuxStore.ensureDeviceKeypair();
        this.tmuxKeyFingerprint = meta.fingerprint;
        this.tmuxAuthorizedKey = meta.authorizedKey;
        authorizedKey = meta.authorizedKey;
      }
      await this.copyInstallCommandForKey(authorizedKey);
    } catch (err) {
      const reason = err instanceof Error ? err.message : String(err);
      showToastMessage(
        t('settings.harmony.protocols.keyGenerateFailed', buildI18nParams('reason', reason)),
        2600,
        this.getUIContext()
      );
    } finally {
      this.tmuxKeyBusy = false;
    }
  }

  @Builder
  private sshKeyCardRow(
    title: string,
    fingerprint: string,
    busy: boolean,
    onAction: () => void
  ) {
    Column({ space: OrcaSpacing.SM }) {
      Column({ space: 2 }) {
        Text(title)
          .fontSize($r('app.float.orca_rowtitle_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .width('100%')
        Text(fingerprint.length > 0 ? fingerprint : t('settings.harmony.protocols.keyNotGenerated'))
          .fontSize($r('app.float.orca_meta_size'))
          .fontFamily(fingerprint.length > 0 ? OrcaTypography.MONO_FAMILY : '')
          .fontColor($r('app.color.orca_muted'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Row() {
        OrcaSecondaryButton({
          label: fingerprint.length > 0
            ? t('settings.harmony.protocols.copyInstallCmd')
            : t('settings.harmony.protocols.generateAndCopy'),
          fullWidth: false,
          isEnabled: !busy,
          buttonHeight: OrcaTouch.COMPACT_CHIP,
          onTap: () => onAction()
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.Start)
    }
    .width('100%')
    .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: OrcaSpacing.MD })
  }

  build() {
    OrcaSettingsPage({
      title: t('settings.harmony.protocols.title'),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      OrcaSettingsSection({
        title: t('settings.harmony.protocols.backendsSection'),
        footer: t('settings.harmony.protocols.backendsFooter')
      }) {
        SettingsRowItem({
          title: 'Herdr',
          subtitle: t('settings.harmony.protocols.herdrSubtitle'),
          trailingValue: this.countTrailing(this.herdrHostCount, this.herdrReadyCount),
          trailingDotColor: this.countDotColor(this.herdrHostCount, this.herdrReadyCount),
          leadingSymbol: OrcaIcons.TUI,
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'vivid',
          grouped: true,
          onTap: () => {
            if (this.herdrHostCount === 0) {
              this.onOpenHerdrPair();
            } else {
              this.onNavigate(ROUTE_SETTINGS_DEVICES);
            }
          }
        })
        OrcaSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsRowItem({
          title: 'tmux',
          subtitle: t('settings.harmony.protocols.tmuxSubtitle'),
          trailingValue: this.countTrailing(this.tmuxHostCount, this.tmuxReadyCount),
          trailingDotColor: this.countDotColor(this.tmuxHostCount, this.tmuxReadyCount),
          leadingSymbol: OrcaIcons.TERMINAL,
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'vivid',
          grouped: true,
          onTap: () => {
            if (this.tmuxHostCount === 0) {
              this.onOpenTmuxPair();
            } else {
              this.onNavigate(ROUTE_SETTINGS_DEVICES);
            }
          }
        })
        OrcaSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsRowItem({
          title: t('settings.harmony.orca.title'),
          subtitle: t('settings.harmony.protocols.orcaSubtitle'),
          trailingValue: this.countTrailing(this.store.hosts.length, this.orcaConnectedCount),
          trailingDotColor: this.countDotColor(this.store.hosts.length, this.orcaConnectedCount),
          leadingSymbol: $r('sys.symbol.computer_host_fill'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'vivid',
          grouped: true,
          onTap: () => this.onNavigate(ROUTE_SETTINGS_ORCA)
        })
        OrcaSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsRowItem({
          title: t('settings.harmony.protocols.rexTitle'),
          subtitle: t('settings.harmony.protocols.rexSubtitle'),
          trailingValue: t('settings.harmony.protocols.rexBadge'),
          showChevron: false,
          leadingSymbol: $r('sys.symbol.slider_horizontal_2_square_fill'),
          leadingVariant: 'muted',
          grouped: true,
          onTap: () => {
            showToastMessage(t('settings.harmony.protocols.rexSubtitle'), 2200, this.getUIContext());
          }
        })
      }

      OrcaSettingsSection({
        title: t('settings.harmony.protocols.sshKeysSection'),
        footer: t('settings.harmony.protocols.sshKeysFooter')
      }) {
        this.sshKeyCardRow(
          t('settings.harmony.protocols.herdrKeyTitle'),
          this.herdrKeyFingerprint,
          this.herdrKeyBusy,
          () => {
            void this.handleHerdrKeyAction();
          }
        )
        OrcaSettingsDivider()
        this.sshKeyCardRow(
          t('settings.harmony.protocols.tmuxKeyTitle'),
          this.tmuxKeyFingerprint,
          this.tmuxKeyBusy,
          () => {
            void this.handleTmuxKeyAction();
          }
        )
      }

      OrcaSettingsSection({ title: t('settings.harmony.protocols.capabilitiesSection') }) {
        SettingsRowItem({
          title: t('settings.harmony.protocols.osc52Title'),
          subtitle: t('settings.harmony.protocols.osc52Subtitle'),
          trailingValue: t('settings.harmony.protocols.osc52Active'),
          trailingDotColor: $r('app.color.orca_done'),
          showChevron: false,
          leadingSymbol: $r('sys.symbol.doc_text'),
          leadingSymbolColor: appAccent.accent,
          grouped: true,
          onTap: () => {}
        })
        OrcaSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsRowItem({
          title: t('settings.harmony.protocols.sshBridgeTitle'),
          trailingValue: isSshNativeAvailable()
            ? t('settings.harmony.protocols.sshBridgeReady')
            : t('settings.harmony.protocols.sshBridgeUnavailable'),
          trailingDotColor: isSshNativeAvailable()
            ? $r('app.color.orca_done')
            : $r('app.color.orca_muted'),
          showChevron: false,
          leadingSymbol: $r('sys.symbol.network_acceleration'),
          leadingSymbolColor: isSshNativeAvailable()
            ? $r('app.color.orca_foreground')
            : $r('app.color.orca_muted'),
          grouped: true,
          onTap: () => {}
        })
      }
    }
  }
}
