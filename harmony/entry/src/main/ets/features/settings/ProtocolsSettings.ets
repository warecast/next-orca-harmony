import { BackendKind } from '../../backends/core/backend-types';
import { BackendPlugin } from '../../backends/core/backend-plugin-runtime';
import {
  resolveProtocolCapabilityLabels,
  resolveProtocolWireSummary
} from '../../backends/core/protocol-compatibility-summary';
import { buildAuthorizedKeysInstallCommand, maskSshFingerprint } from '../../backends/core/ssh-host-config';
import { isSshNativeAvailable } from '../../backends/core/ssh-native-bridge';
import { t } from '../../i18n/harmony-i18n';
import {
  BreakpointType,
  ROUTE_SETTINGS_DEVICES,
  ROUTE_SETTINGS_ORCA
} from '../../navigation/Routes';
import { buildI18nParams } from '../../state/SettingsState';
import { ShellStore } from '../../state/ShellStore';
import { showToastMessage } from '../../ui/Feedback';
import { AppIconButton, AppSecondaryButton } from '../../ui/AppPrimitives';
import { resolveProtocolVisualMeta } from '../../ui/AppProtocolMeta';
import {
  AppSettingsDivider,
  AppSettingsPage,
  AppSettingsSection,
  SETTINGS_DIVIDER_INSET_ICON
} from '../../ui/AppSettingsShell';
import { AppIconSize, AppSpacing, AppTouch, AppTypography } from '../../ui/AppTheme';
import { SettingsRowItem } from '../../ui/SwipeRows';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
struct ProtocolSshKeyRow {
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
struct ProtocolCompatibilityRow {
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
export struct ProtocolsSettings {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};
  @Event onNavigate: (route: string) => void = () => {};
  @Event onOpenPairSheet: () => void = () => {};
  @Event onOpenProtocolPair: (backend: BackendKind) => void = () => {};

  @Local private keyFingerprints: Record<string, string> = {};
  @Local private keyBusyByBackend: Record<string, boolean> = {};
  @Local private revealedKeyBackends: Record<string, boolean> = {};

  aboutToAppear(): void {
    this.refreshDeviceKeys();
  }

  aboutToDisappear(): void {
    this.revealedKeyBackends = {};
  }

  private isKeyRevealed(kind: BackendKind): boolean {
    return this.revealedKeyBackends[kind] === true;
  }

  private toggleKeyReveal(kind: BackendKind): void {
    const next: Record<string, boolean> = {};
    const keys = Object.keys(this.revealedKeyBackends);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = this.revealedKeyBackends[keys[i]];
    }
    next[kind] = !this.isKeyRevealed(kind);
    this.revealedKeyBackends = next;
  }

  private isZh(): boolean {
    return this.shell.language.toLowerCase().startsWith('zh');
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
    if (kind === 'rex') {
      return t('settings.harmony.protocols.rexSubtitle');
    }
    if (kind === 'orca') {
      return t('settings.harmony.protocols.orcaSubtitle');
    }
    return '';
  }

  private imageForBackend(kind: BackendKind): Resource | null {
    return resolveProtocolVisualMeta(kind).image ?? null;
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
    if (plugin.descriptor.kind === 'rex') {
      return t('settings.harmony.protocols.rexKeyTitle');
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
    const copied = this.shell.kits ? await this.shell.kits.pasteboard.copyText(cmd) : false;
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
                leadingSymbol: resolveProtocolVisualMeta(plugin.descriptor.kind).symbol,
                leadingImage: this.imageForBackend(plugin.descriptor.kind),
                leadingSymbolColor: appAccent.accent,
                leadingVariant: 'tinted',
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
                ProtocolSshKeyRow({
                  title: this.keyTitleForBackend(plugin),
                  fingerprint: this.fingerprintFor(plugin.descriptor.kind),
                  revealed: this.isKeyRevealed(plugin.descriptor.kind),
                  busy: this.isKeyBusy(plugin.descriptor.kind),
                  copyLabel: t('settings.harmony.protocols.copyInstallCmd'),
                  generateLabel: t('settings.harmony.protocols.generateAndCopy'),
                  notGeneratedLabel: t('settings.harmony.protocols.keyNotGenerated'),
                  toggleRevealA11y: this.isKeyRevealed(plugin.descriptor.kind)
                    ? (this.isZh() ? '隐藏密钥指纹' : 'Hide key fingerprint')
                    : (this.isZh() ? '显示密钥指纹' : 'Show key fingerprint'),
                  onToggleReveal: () => this.toggleKeyReveal(plugin.descriptor.kind),
                  onAction: () => {
                    void this.handleSshKeyAction(plugin);
                  }
                })
              }
              .width('100%')
            },
            (plugin: BackendPlugin) => `key:${plugin.descriptor.kind}:${this.fingerprintFor(plugin.descriptor.kind)}:${this.isKeyRevealed(plugin.descriptor.kind) ? 1 : 0}`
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
          leadingSymbol: resolveProtocolVisualMeta('ssh').symbol,
          leadingImage: this.imageForBackend('ssh'),
          leadingSymbolColor: isSshNativeAvailable()
            ? appAccent.accent
            : $r('app.color.orca_muted'),
          leadingVariant: isSshNativeAvailable() ? 'tinted' : 'muted',
          grouped: true,
          onTap: () => {}
        })
      }

      AppSettingsSection({
        title: t('settings.harmony.protocols.compatSection'),
        footer: t('settings.harmony.protocols.compatFooter')
      }) {
        ForEach(
          this.enabledPlugins(),
          (plugin: BackendPlugin, idx: number) => {
            Column() {
              if (idx > 0) {
                AppSettingsDivider()
              }
              ProtocolCompatibilityRow({
                name: plugin.descriptor.kind === 'orca'
                  ? t('settings.harmony.orca.title')
                  : plugin.descriptor.displayName,
                wireProtocol: resolveProtocolWireSummary(plugin.descriptor.kind),
                capabilities: resolveProtocolCapabilityLabels(
                  plugin.descriptor.capabilities,
                  this.isZh()
                )
              })
            }
            .width('100%')
          },
          (plugin: BackendPlugin) => `compat:${plugin.descriptor.kind}:${this.shell.language}`
        )
      }
    }
  }
}
