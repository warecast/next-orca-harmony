import { BackendKind } from '../../backends/core/backend-types';
import { BackendPlugin } from '../../backends/core/backend-plugin-runtime';
import { buildAuthorizedKeysInstallCommand } from '../../backends/core/ssh-host-config';
import { isSshNativeAvailable } from '../../backends/core/ssh-native-bridge';
import { t } from '../../i18n/harmony-i18n';
import {
  BreakpointType,
  ROUTE_SETTINGS_DEVICES,
  ROUTE_SETTINGS_ORCA
} from '../../navigation/Routes';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { buildI18nParams } from '../../state/SettingsState';
import { ShellStore } from '../../state/ShellStore';
import { showToastMessage } from '../../ui/Feedback';
import { AppIcons } from '../../ui/AppIcons';
import { AppSecondaryButton } from '../../ui/AppPrimitives';
import {
  AppSettingsDivider,
  AppSettingsPage,
  AppSettingsSection,
  SETTINGS_DIVIDER_INSET_ICON
} from '../../ui/AppSettingsShell';
import { AppSpacing, AppTouch, AppTypography } from '../../ui/AppTheme';
import { SettingsRowItem } from '../../ui/SwipeRows';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct ProtocolsSettings {
  @Param shell: ShellStore = new ShellStore();
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};
  @Event onNavigate: (route: string) => void = () => {};
  @Event onOpenPairSheet: () => void = () => {};
  @Event onOpenProtocolPair: (backend: BackendKind) => void = () => {};

  @Local private keyFingerprints: Record<string, string> = {};
  @Local private keyBusyByBackend: Record<string, boolean> = {};

  aboutToAppear(): void {
    this.refreshDeviceKeys();
  }

  private refreshDeviceKeys(): void {
    const next: Record<string, string> = {};
    const plugins = this.shell.listEnabledPlugins();
    for (let i = 0; i < plugins.length; i++) {
      const p = plugins[i];
      if (!p.readDeviceKeyMeta) {
        continue;
      }
      const meta = p.readDeviceKeyMeta();
      if (meta) {
        next[p.descriptor.kind] = meta.fingerprint;
      }
    }
    this.keyFingerprints = next;
  }

  private enabledPlugins(): BackendPlugin[] {
    const _rev = this.shell.rev;
    void _rev;
    return this.shell.listEnabledPlugins();
  }

  private sshKeyPlugins(): BackendPlugin[] {
    const _rev = this.shell.rev;
    void _rev;
    const out: BackendPlugin[] = [];
    const plugins = this.shell.listEnabledPlugins();
    for (let i = 0; i < plugins.length; i++) {
      if (plugins[i].descriptor.transport === 'ssh' && plugins[i].ensureDeviceKeypair) {
        out.push(plugins[i]);
      }
    }
    return out;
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

  private subtitleForBackend(kind: BackendKind): string {
    if (kind === 'herdr') {
      return t('settings.harmony.protocols.herdrSubtitle');
    }
    if (kind === 'tmux') {
      return t('settings.harmony.protocols.tmuxSubtitle');
    }
    if (kind === 'ssh') {
      return t('settings.harmony.protocols.sshSubtitle');
    }
    if (kind === 'orca') {
      return t('settings.harmony.protocols.orcaSubtitle');
    }
    return '';
  }

  private iconForBackend(kind: BackendKind): Resource {
    if (kind === 'herdr') {
      return AppIcons.TUI;
    }
    if (kind === 'tmux') {
      return AppIcons.TERMINAL;
    }
    return $r('sys.symbol.computer_host_fill');
  }

  private keyTitleForBackend(plugin: BackendPlugin): string {
    if (plugin.descriptor.kind === 'herdr') {
      return t('settings.harmony.protocols.herdrKeyTitle');
    }
    if (plugin.descriptor.kind === 'tmux') {
      return t('settings.harmony.protocols.tmuxKeyTitle');
    }
    if (plugin.descriptor.kind === 'ssh') {
      return t('settings.harmony.protocols.sshKeyTitle');
    }
    return `${plugin.descriptor.displayName} SSH Key`;
  }

  private fingerprintFor(kind: BackendKind): string {
    return this.keyFingerprints[kind] ?? this.shell.readDeviceKeyMeta(kind)?.fingerprint ?? '';
  }

  private isKeyBusy(kind: BackendKind): boolean {
    return this.keyBusyByBackend[kind] === true;
  }

  private setKeyBusy(kind: BackendKind, busy: boolean): void {
    const next: Record<string, boolean> = {};
    const keys = Object.keys(this.keyBusyByBackend);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = this.keyBusyByBackend[keys[i]];
    }
    next[kind] = busy;
    this.keyBusyByBackend = next;
  }

  private async copyInstallCommandForKey(authorizedKey: string): Promise<void> {
    const cmd = buildAuthorizedKeysInstallCommand(authorizedKey);
    const copied = this.store.kits ? await this.store.kits.pasteboard.copyText(cmd) : false;
    if (copied) {
      showToastMessage(t('settings.harmony.protocols.installCmdCopied'), 2000, this.getUIContext());
    }
  }

  private async handleSshKeyAction(plugin: BackendPlugin): Promise<void> {
    const kind = plugin.descriptor.kind;
    if (this.isKeyBusy(kind)) {
      return;
    }
    this.setKeyBusy(kind, true);
    try {
      let meta = this.shell.readDeviceKeyMeta(kind);
      if (!meta || !meta.authorizedKey) {
        meta = await this.shell.ensureDeviceKeypair(kind);
        this.refreshDeviceKeys();
      }
      await this.copyInstallCommandForKey(meta.authorizedKey);
    } catch (err) {
      const reason = err instanceof Error ? err.message : String(err);
      showToastMessage(
        t('settings.harmony.protocols.keyGenerateFailed', buildI18nParams('reason', reason)),
        2600,
        this.getUIContext()
      );
    } finally {
      this.setKeyBusy(kind, false);
    }
  }

  @Builder
  private sshKeyCardRow(plugin: BackendPlugin) {
    Column({ space: AppSpacing.SM }) {
      Column({ space: 2 }) {
        Text(this.keyTitleForBackend(plugin))
          .fontSize($r('app.float.orca_rowtitle_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .width('100%')
        Text(
          this.fingerprintFor(plugin.descriptor.kind).length > 0
            ? this.fingerprintFor(plugin.descriptor.kind)
            : t('settings.harmony.protocols.keyNotGenerated')
        )
          .fontSize($r('app.float.orca_meta_size'))
          .fontFamily(this.fingerprintFor(plugin.descriptor.kind).length > 0 ? AppTypography.MONO_FAMILY : '')
          .fontColor($r('app.color.orca_muted'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Row() {
        AppSecondaryButton({
          label: this.fingerprintFor(plugin.descriptor.kind).length > 0
            ? t('settings.harmony.protocols.copyInstallCmd')
            : t('settings.harmony.protocols.generateAndCopy'),
          fullWidth: false,
          isEnabled: !this.isKeyBusy(plugin.descriptor.kind),
          buttonHeight: AppTouch.COMPACT_CHIP,
          onTap: () => {
            void this.handleSshKeyAction(plugin);
          }
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.Start)
    }
    .width('100%')
    .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })
  }

  build() {
    AppSettingsPage({
      title: t('settings.harmony.protocols.title'),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      AppSettingsSection({
        title: t('settings.harmony.protocols.backendsSection'),
        footer: t('settings.harmony.protocols.backendsFooter')
      }) {
        ForEach(
          this.enabledPlugins(),
          (plugin: BackendPlugin, idx: number) => {
            Column() {
              if (idx > 0) {
                AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
              }
              SettingsRowItem({
                title: plugin.descriptor.kind === 'orca'
                  ? t('settings.harmony.orca.title')
                  : plugin.descriptor.displayName,
                subtitle: this.subtitleForBackend(plugin.descriptor.kind),
                trailingValue: this.countTrailing(
                  plugin.getHostStats().hostCount,
                  plugin.getHostStats().onlineHostCount
                ),
                trailingDotColor: this.countDotColor(
                  plugin.getHostStats().hostCount,
                  plugin.getHostStats().onlineHostCount
                ),
                leadingSymbol: this.iconForBackend(plugin.descriptor.kind),
                leadingSymbolColor: appAccent.accent,
                leadingVariant: 'vivid',
                grouped: true,
                onTap: () => {
                  if (plugin.descriptor.kind === 'orca') {
                    this.onNavigate(ROUTE_SETTINGS_ORCA);
                  } else if (plugin.getHostStats().hostCount === 0) {
                    this.onOpenProtocolPair(plugin.descriptor.kind);
                  } else {
                    this.onNavigate(ROUTE_SETTINGS_DEVICES);
                  }
                }
              })
            }
            .width('100%')
          },
          (plugin: BackendPlugin) =>
            `${plugin.descriptor.kind}:${plugin.getHostStats().hostCount}:${plugin.getHostStats().onlineHostCount}`
        )
        AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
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

      if (this.sshKeyPlugins().length > 0) {
        AppSettingsSection({
          title: t('settings.harmony.protocols.sshKeysSection'),
          footer: t('settings.harmony.protocols.sshKeysFooter')
        }) {
          ForEach(
            this.sshKeyPlugins(),
            (plugin: BackendPlugin, idx: number) => {
              Column() {
                if (idx > 0) {
                  AppSettingsDivider()
                }
                this.sshKeyCardRow(plugin)
              }
              .width('100%')
            },
            (plugin: BackendPlugin) => `key:${plugin.descriptor.kind}:${this.fingerprintFor(plugin.descriptor.kind)}`
          )
        }
      }

      AppSettingsSection({ title: t('settings.harmony.protocols.capabilitiesSection') }) {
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
        AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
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
