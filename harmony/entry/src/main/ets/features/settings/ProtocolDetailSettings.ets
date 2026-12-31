import { BackendKind } from '../../backends/core/backend-types';
import { UnifiedHostSummary } from '../../backends/core/backend-plugin';
import { BackendPlugin } from '../../backends/core/backend-plugin-runtime';
import {
  resolveProtocolCapabilityLabels,
  resolveProtocolWireSummary
} from '../../backends/core/protocol-compatibility-summary';
import {
  buildAuthorizedKeysInstallCommand,
  maskSshFingerprint
} from '../../backends/core/ssh-host-config';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { buildI18nParams } from '../../state/SettingsState';
import { ShellStore } from '../../state/ShellStore';
import { appAccent } from '../../ui/AppAccentTheme';
import { AppIconButton, AppSecondaryButton } from '../../ui/AppPrimitives';
import { resolveProtocolVisualMeta } from '../../ui/AppProtocolMeta';
import {
  AppSettingsDivider,
  AppSettingsPage,
  AppSettingsSection,
  SETTINGS_DIVIDER_INSET_ICON
} from '../../ui/AppSettingsShell';
import { AppIconSize, AppSpacing, AppTouch, AppTypography } from '../../ui/AppTheme';
import { showToastMessage } from '../../ui/Feedback';
import { SettingsRowItem } from '../../ui/SwipeRows';

@ComponentV2
export struct ProtocolSshKeyRow {
  @Param title: string = '';
  @Param fingerprint: string = '';
  @Param revealed: boolean = false;
  @Param busy: boolean = false;
  @Param copyLabel: string = '';
  @Param generateLabel: string = '';
  @Param notGeneratedLabel: string = '';
  @Param toggleRevealA11y: string = '';
  @Event onToggleReveal: () => void = () => {};
  @Event onAction: () => void = () => {};

  private hasFingerprint(): boolean {
    return this.fingerprint.length > 0;
  }

  private displayFingerprint(): string {
    if (!this.hasFingerprint()) {
      return this.notGeneratedLabel;
    }
    return this.revealed ? this.fingerprint : maskSshFingerprint(this.fingerprint);
  }

  build() {
    Column({ space: AppSpacing.SM }) {
      Row({ space: AppSpacing.SM }) {
        Column({ space: 2 }) {
          Text(this.title)
            .fontSize($r('app.float.orca_rowtitle_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .width('100%')
          Text(this.displayFingerprint())
            .fontSize($r('app.float.orca_meta_size'))
            .fontFamily(this.hasFingerprint() ? AppTypography.MONO_FAMILY : undefined)
            .fontColor($r('app.color.orca_muted'))
            .maxLines(this.revealed ? 2 : 1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .copyOption(this.revealed && this.hasFingerprint() ? CopyOptions.LocalDevice : CopyOptions.None)
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.hasFingerprint()) {
          AppIconButton({
            symbol: this.revealed ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'),
            iconSize: AppIconSize.MD,
            buttonSize: 36,
            a11yLabel: this.toggleRevealA11y,
            onTap: () => this.onToggleReveal()
          })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row() {
        AppSecondaryButton({
          label: this.hasFingerprint() ? this.copyLabel : this.generateLabel,
          fullWidth: false,
          isEnabled: !this.busy,
          buttonHeight: AppTouch.COMPACT_CHIP,
          onTap: () => this.onAction()
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.Start)
    }
    .width('100%')
    .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })
  }
}

@ComponentV2
export struct ProtocolCompatibilityRow {
  @Param name: string = '';
  @Param wireProtocol: string = '';
  @Param capabilities: string[] = [];

  build() {
    Column({ space: AppSpacing.SM }) {
      Row({ space: AppSpacing.SM }) {
        Text(this.name)
          .fontSize($r('app.float.orca_rowtitle_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
        Text(this.wireProtocol)
          .fontSize($r('app.float.orca_meta_size'))
          .fontFamily(AppTypography.MONO_FAMILY)
          .fontColor($r('app.color.orca_muted'))
          .layoutWeight(1)
          .textAlign(TextAlign.End)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.capabilities.length > 0) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(
            this.capabilities,
            (cap: string) => {
              Text(cap)
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(appAccent.accent)
                .backgroundColor(appAccent.tokenBg)
                .borderRadius(6)
                .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                .margin({ right: 6, bottom: 6 })
            },
            (cap: string) => `${this.name}:${cap}`
          )
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.SM })
  }
}

@ComponentV2
export struct ProtocolDetailSettings {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param backend: BackendKind = '';
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};
  @Event onOpenProtocolPair: (backend: BackendKind, hostId?: string) => void = () => {};
  @Event onOpenProtocolHost: (backend: BackendKind, hostId: string) => void = () => {};

  @Local private keyFingerprint: string = '';
  @Local private keyBusy: boolean = false;
  @Local private keyRevealed: boolean = false;

  aboutToAppear(): void {
    this.refreshDeviceKey();
  }

  aboutToDisappear(): void {
    this.keyRevealed = false;
  }

  private isZh(): boolean {
    return this.shell.language.toLowerCase().startsWith('zh');
  }

  private refreshDeviceKey(): void {
    this.keyFingerprint = this.shell.readDeviceKeyMeta(this.backend)?.fingerprint ?? '';
  }

  private currentPlugin(): BackendPlugin | undefined {
    const _rev = this.rev;
    void _rev;
    const _shellRev = this.shell.rev;
    void _shellRev;
    return this.shell.getPlugin(this.backend);
  }

  private hosts(): UnifiedHostSummary[] {
    const _rev = this.rev;
    void _rev;
    const _shellRev = this.shell.rev;
    void _shellRev;
    return this.shell.listHostsForBackend(this.backend);
  }

  private displayName(): string {
    return this.currentPlugin()?.descriptor.displayName ?? this.backend;
  }

  private supportsSshKey(): boolean {
    const plugin = this.currentPlugin();
    return Boolean(plugin && plugin.descriptor.transport === 'ssh' && plugin.ensureDeviceKeypair);
  }

  private keyTitle(plugin: BackendPlugin): string {
    if (plugin.descriptor.kind === 'herdr') {
      return t('settings.harmony.protocols.herdrKeyTitle');
    }
    if (plugin.descriptor.kind === 'tmux') {
      return t('settings.harmony.protocols.tmuxKeyTitle');
    }
    if (plugin.descriptor.kind === 'ssh') {
      return t('settings.harmony.protocols.sshKeyTitle');
    }
    if (plugin.descriptor.kind === 'rex') {
      return t('settings.harmony.protocols.rexKeyTitle');
    }
    return `${plugin.descriptor.displayName} SSH Key`;
  }

  private resolvedFingerprint(): string {
    return this.keyFingerprint || this.shell.readDeviceKeyMeta(this.backend)?.fingerprint || '';
  }

  private hostStatusLabel(host: UnifiedHostSummary): string {
    if (host.connected || host.status === 'ready') {
      return t('transport.state.connected');
    }
    if (host.status === 'connecting') {
      return t('hosts.tab.connecting');
    }
    if (host.status === 'reconnecting') {
      return t('hosts.tab.reconnecting');
    }
    if (host.status === 'auth-failed') {
      return t('transport.state.authFailed');
    }
    if (host.status === 'missing-binary' || host.status === 'error') {
      return t('common.status.error');
    }
    return t('common.status.offline');
  }

  private hostStatusDotColor(host: UnifiedHostSummary): Resource {
    if (host.connected || host.status === 'ready') {
      return $r('app.color.orca_done');
    }
    if (host.status === 'connecting' || host.status === 'reconnecting') {
      return $r('app.color.orca_working');
    }
    if (host.status === 'auth-failed' || host.status === 'missing-binary' || host.status === 'error') {
      return $r('app.color.orca_destructive');
    }
    return $r('app.color.orca_muted');
  }

  private async copyInstallCommandForKey(authorizedKey: string): Promise<void> {
    const cmd = buildAuthorizedKeysInstallCommand(authorizedKey);
    const copied = this.shell.kits ? await this.shell.kits.pasteboard.copyText(cmd) : false;
    if (copied) {
      showToastMessage(t('settings.harmony.protocols.installCmdCopied'), 2000, this.getUIContext());
    }
  }

  private async handleSshKeyAction(): Promise<void> {
    if (this.keyBusy) {
      return;
    }
    this.keyBusy = true;
    try {
      let meta = this.shell.readDeviceKeyMeta(this.backend);
      if (!meta || !meta.authorizedKey) {
        meta = await this.shell.ensureDeviceKeypair(this.backend);
        this.refreshDeviceKey();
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
      this.keyBusy = false;
    }
  }

  build() {
    AppSettingsPage({
      title: this.displayName(),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      AppSettingsSection({ title: t('settings.harmony.protocols.hostsSection') }) {
        if (this.hosts().length === 0) {
          Text(t('settings.harmony.protocols.hostsEmpty'))
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
            .width('100%')
            .padding({
              left: AppSpacing.LG,
              right: AppSpacing.LG,
              top: AppSpacing.MD,
              bottom: AppSpacing.MD
            })
        } else {
          ForEach(
            this.hosts(),
            (host: UnifiedHostSummary, idx: number) => {
              Column() {
                if (idx > 0) {
                  AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
                }
                SettingsRowItem({
                  title: host.name,
                  subtitle: host.endpoint || host.subtitle,
                  trailingValue: this.hostStatusLabel(host),
                  trailingDotColor: this.hostStatusDotColor(host),
                  leadingSymbol: resolveProtocolVisualMeta(this.backend).symbol,
                  leadingImage: resolveProtocolVisualMeta(this.backend).image ?? null,
                  leadingSymbolColor: appAccent.accent,
                  leadingVariant: 'tinted',
                  grouped: true,
                  onTap: () => this.onOpenProtocolHost(this.backend, host.hostId)
                })
              }
              .width('100%')
            },
            (host: UnifiedHostSummary) => `${host.backend}:${host.hostId}:${host.status}:${host.connected ? 1 : 0}`
          )
        }
        AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsRowItem({
          title: t(
            'settings.harmony.protocols.addHostAction',
            buildI18nParams('protocol', this.displayName())
          ),
          leadingSymbol: $r('sys.symbol.plus_circle'),
          leadingSymbolColor: appAccent.accent,
          leadingVariant: 'tinted',
          grouped: true,
          onTap: () => this.onOpenProtocolPair(this.backend, '')
        })
      }

      if (this.supportsSshKey() && this.currentPlugin()) {
        AppSettingsSection({
          title: t('settings.harmony.protocols.sshKeysSection'),
          footer: t('settings.harmony.protocols.sshKeysFooter')
        }) {
          ProtocolSshKeyRow({
            title: this.keyTitle(this.currentPlugin() as BackendPlugin),
            fingerprint: this.resolvedFingerprint(),
            revealed: this.keyRevealed,
            busy: this.keyBusy,
            copyLabel: t('settings.harmony.protocols.copyInstallCmd'),
            generateLabel: t('settings.harmony.protocols.generateAndCopy'),
            notGeneratedLabel: t('settings.harmony.protocols.keyNotGenerated'),
            toggleRevealA11y: this.keyRevealed
              ? t('settings.harmony.protocols.hideFingerprintA11y')
              : t('settings.harmony.protocols.showFingerprintA11y'),
            onToggleReveal: () => {
              this.keyRevealed = !this.keyRevealed;
            },
            onAction: () => {
              void this.handleSshKeyAction();
            }
          })
        }
      }

      if (this.currentPlugin()) {
        AppSettingsSection({
          title: t('settings.harmony.protocols.compatSection'),
          footer: t('settings.harmony.protocols.compatSingleFooter')
        }) {
          ProtocolCompatibilityRow({
            name: this.displayName(),
            wireProtocol: resolveProtocolWireSummary(this.backend),
            capabilities: resolveProtocolCapabilityLabels(
              (this.currentPlugin() as BackendPlugin).descriptor.capabilities,
              this.isZh()
            )
          })
        }
      }
    }
  }
}
