import { pasteboard } from '@kit.BasicServicesKit';
import {
  buildAuthorizedKeysInstallCommand,
  maskSshFingerprint,
  SshAuthMethod,
  SshDialVia,
  SshHostDraft
} from '../../backends/core/ssh-host-config';
import { SshHostKeyChallenge } from '../../backends/core/ssh-session-store-helpers';
import { t, tDynamic } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { ShellStore } from '../../state/ShellStore';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { embeddedTailscaleService } from '../../tailscale/embedded-tailscale-service';
import { TailscalePeer } from '../../tailscale/tailscale-types';
import { showToastMessage } from '../../ui/Feedback';
import { AppToggleRow } from '../../ui/AppFormRows';
import {
  AppFilterChip,
  AppGroupedCard,
  AppIconButton,
  AppPrimaryButton,
  AppSecondaryButton,
  AppTextField
} from '../../ui/AppPrimitives';
import {
  AppIconSize,
  contentMaxWidth,
  horizontalInset,
  AppRadius,
  AppSpacing,
  AppTypography,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { resolveProtocolVisualMeta } from '../../ui/AppProtocolMeta';
import { PodPilotGlassIcon } from '../../ui/PodPilotGlassIcon';
import { PageHeaderBar } from '../../ui/StatusViews';
import { appAccent } from '../../ui/AppAccentTheme';

/**
 * Shared SSH pairing screen driving any SSH-backed BackendPlugin (Herdr, tmux, future modes)
 * via BackendPlugin.getSshPairConfig() + getSshPairActions().
 */
@ComponentV2
export struct SshPairScreen {
  @Param shell: ShellStore = new ShellStore();
  @Param backend: string = '';
  @Param editHostId: string = '';
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};
  @Event onPaired: (hostId: string) => void = () => {};

  @Local private name: string = '';
  @Local private host: string = '';
  @Local private portText: string = '22';
  @Local private username: string = '';
  @Local private dialVia: SshDialVia = 'direct';
  @Local private authMethod: SshAuthMethod = 'password';
  @Local private password: string = '';
  @Local private bootstrapDeviceKey: boolean = true;
  @Local private remoteCommand: string = '';
  @Local private authorizedKey: string = '';
  @Local private deviceFingerprint: string = '';
  @Local private fingerprintRevealed: boolean = false;
  @Local private keyLoading: boolean = false;
  @Local private submitting: boolean = false;
  @Local private errorText: string = '';
  @Local private peers: TailscalePeer[] = [];
  @Local private pendingChallenge: SshHostKeyChallenge | null = null;

  private readonly metrics: WindowMetricsState = getWindowMetrics();
  private readonly scrollController: Scroller = new Scroller();

  private scrollToTop(): void {
    try {
      this.scrollController.scrollEdge(Edge.Top);
    } catch {
      // Ignore if scroller is not attached
    }
  }

  private effectiveBreakpoint(): BreakpointType {
    return this.metrics.windowBreakpoint || this.breakpoint;
  }

  private pairConfig() {
    return this.shell.getPlugin(this.backend)?.getSshPairConfig?.();
  }

  private remoteCommandPlaceholder(): string {
    const cfg = this.pairConfig();
    return cfg ? cfg.defaultRemoteCommandPlaceholder : '';
  }

  private displayName(): string {
    return this.shell.getPlugin(this.backend)?.descriptor.displayName ?? this.backend;
  }

  aboutToAppear(): void {
    const plugin = this.shell.getPlugin(this.backend);
    const cfg = plugin?.getSshPairConfig?.();
    const actions = plugin?.getSshPairActions?.();
    if (cfg) {
      this.authMethod = cfg.defaultAuthMethod;
    }
    if (this.editHostId.length > 0 && actions) {
      const existing = actions.getHost(this.editHostId);
      if (existing) {
        this.name = existing.name;
        this.host = existing.host;
        this.portText = String(existing.port);
        this.username = existing.username;
        this.dialVia = existing.dialVia;
        this.authMethod = existing.authMethod;
        this.bootstrapDeviceKey = existing.authMethod !== 'password';
        this.remoteCommand = existing.remoteCommand;
      }
    }
    const tsSnap = embeddedTailscaleService.getSnapshot();
    if (tsSnap.state === 'running' && tsSnap.peers.length > 0) {
      const withIp = tsSnap.peers.filter((p: TailscalePeer) => p.tailscaleIps.length > 0);
      const online = withIp.filter((p: TailscalePeer) => p.online);
      this.peers = (online.length > 0 ? online : withIp).slice(0, 8);
    }
    void this.loadDeviceKey();
  }

  aboutToDisappear(): void {
    this.fingerprintRevealed = false;
  }

  private async loadDeviceKey(): Promise<void> {
    const actions = this.shell.getPlugin(this.backend)?.getSshPairActions?.();
    if (!actions) {
      return;
    }
    const cached = actions.readDeviceKeyMeta();
    if (cached) {
      this.authorizedKey = cached.authorizedKey;
      this.deviceFingerprint = cached.fingerprint;
      return;
    }
    this.keyLoading = true;
    try {
      const meta = await actions.ensureDeviceKeypair();
      this.authorizedKey = meta.authorizedKey;
      this.deviceFingerprint = meta.fingerprint;
    } catch {
      // Ignore when native SSH bridge is unavailable
    } finally {
      this.keyLoading = false;
    }
  }

  private copyInstallCommand(): void {
    if (!this.authorizedKey) {
      return;
    }
    const cmd = buildAuthorizedKeysInstallCommand(this.authorizedKey);
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, cmd);
      pasteboard.getSystemPasteboard().setDataSync(data);
      const cfg = this.pairConfig();
      showToastMessage(
        cfg ? tDynamic(cfg.keyCopiedKey) : t('ssh.pair.keyCopied'),
        2000,
        this.getUIContext()
      );
    } catch {
      // Ignore clipboard failure
    }
  }

  private async submit(expectedFingerprint: string, acceptUnknown: boolean): Promise<void> {
    if (this.submitting) {
      return;
    }
    const actions = this.shell.getPlugin(this.backend)?.getSshPairActions?.();
    if (!actions) {
      this.errorText = `Backend ${this.backend} is unavailable.`;
      return;
    }
    this.submitting = true;
    this.errorText = '';
    const draft: SshHostDraft = {
      id: this.editHostId.length > 0 ? this.editHostId : undefined,
      name: this.name,
      host: this.host,
      portText: this.portText,
      username: this.username,
      dialVia: this.dialVia,
      authMethod: this.authMethod,
      password: this.password,
      bootstrapDeviceKey: this.bootstrapDeviceKey,
      remoteCommand: this.remoteCommand
    };
    try {
      const res = await actions.testAndTrustHost(draft, expectedFingerprint, acceptUnknown);
      if (res.ok) {
        this.pendingChallenge = null;
        this.onPaired(res.hostId);
        return;
      }
      if (res.challenge) {
        this.pendingChallenge = res.challenge;
        this.scrollToTop();
        return;
      }
      const cfg = this.pairConfig();
      const errText = res.error.includes('.') ? tDynamic(res.error) : res.error;
      this.errorText = errText || tDynamic(cfg ? cfg.connectFailedKey : 'ssh.pair.statusError');
      this.scrollToTop();
    } catch (err) {
      this.errorText = err instanceof Error ? err.message : String(err);
      this.scrollToTop();
    } finally {
      this.submitting = false;
    }
  }

  build() {
    Column() {
      PageHeaderBar({
        title: this.editHostId.length > 0
          ? tDynamic(this.pairConfig()?.editTitleKey ?? 'ssh.pair.editTitle')
          : tDynamic(this.pairConfig()?.titleKey ?? 'ssh.pair.title'),
        showBack: true,
        onBack: () => this.onBack()
      })

      Scroll(this.scrollController) {
        Column({ space: AppSpacing.MD }) {
          if (this.backend.length > 0) {
            AppGroupedCard({ cardPadding: AppSpacing.MD }) {
              Row({ space: AppSpacing.MD }) {
                PodPilotGlassIcon({
                  symbol: resolveProtocolVisualMeta(this.backend).image !== undefined
                    ? null
                    : resolveProtocolVisualMeta(this.backend).symbol,
                  image: resolveProtocolVisualMeta(this.backend).image ?? null,
                  badgeSize: 40,
                  glyphSize: AppIconSize.LG,
                  variant: 'vivid',
                  showGlow: true
                })
                Column({ space: 2 }) {
                  Text(this.displayName())
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Bold)
                    .fontColor($r('app.color.orca_foreground'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (tDynamic(`ssh.pair.protocolHint.${this.backend}`, undefined, '').length > 0) {
                    Text(tDynamic(`ssh.pair.protocolHint.${this.backend}`, undefined, ''))
                      .fontSize($r('app.float.orca_meta_size'))
                      .lineHeight($r('app.float.orca_meta_line'))
                      .fontColor($r('app.color.orca_muted'))
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
          }

          if (this.errorText.length > 0) {
            AppGroupedCard() {
              Text(this.errorText)
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_destructive'))
                .padding(AppSpacing.MD)
                .width('100%')
            }
          }

          if (this.pendingChallenge !== null) {
            AppGroupedCard() {
              Column({ space: AppSpacing.SM }) {
                Text(
                  this.pendingChallenge.errorCode === 'host_key_mismatch'
                    ? t('ssh.pair.hostKeyMismatchTitle')
                    : t('ssh.pair.hostKeyUnknownTitle')
                )
                  .fontSize($r('app.float.orca_rowtitle_size'))
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.orca_question'))
                  .width('100%')
                Text(`${this.pendingChallenge.keyType} · ${this.pendingChallenge.fingerprint}`)
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontFamily(AppTypography.MONO_FAMILY)
                  .fontColor($r('app.color.orca_foreground'))
                  .width('100%')
                Row({ space: AppSpacing.SM }) {
                  Column() {
                    AppSecondaryButton({
                      label: t('common.cancel'),
                      onTap: () => {
                        this.pendingChallenge = null;
                      }
                    })
                  }
                  .layoutWeight(1)

                  Column() {
                    AppPrimaryButton({
                      label: t('ssh.pair.trustAndConnect'),
                      onTap: () => {
                        const fp = this.pendingChallenge?.fingerprint ?? '';
                        void this.submit(fp, true);
                      }
                    })
                  }
                  .layoutWeight(1)
                }
                .width('100%')
              }
              .padding(AppSpacing.MD)
              .width('100%')
            }
          }

          AppGroupedCard() {
            Column({ space: AppSpacing.MD }) {
              AppTextField({
                label: t('ssh.pair.labelName'),
                value: this.name,
                placeholder: this.host || this.displayName(),
                onChange: (val: string) => {
                  this.name = val;
                }
              })
              AppTextField({
                label: t('ssh.pair.labelHost'),
                value: this.host,
                placeholder: '192.168.1.10',
                onChange: (val: string) => {
                  this.host = val;
                }
              })
              AppTextField({
                label: t('ssh.pair.labelPort'),
                value: this.portText,
                placeholder: '22',
                onChange: (val: string) => {
                  this.portText = val;
                }
              })
              AppTextField({
                label: t('ssh.pair.labelUsername'),
                value: this.username,
                placeholder: 'user',
                onChange: (val: string) => {
                  this.username = val;
                }
              })

              Row({ space: AppSpacing.SM }) {
                AppFilterChip({
                  label: t('ssh.pair.pathDirect'),
                  selected: this.dialVia === 'direct',
                  onTap: () => {
                    this.dialVia = 'direct';
                  }
                })
                AppFilterChip({
                  label: t('ssh.pair.pathTailscale'),
                  selected: this.dialVia === 'tailscale',
                  onTap: () => {
                    this.dialVia = 'tailscale';
                  }
                })
              }
              .width('100%')

              if (this.dialVia === 'tailscale' && this.peers.length > 0) {
                Column({ space: AppSpacing.XS }) {
                  Text(t('ssh.pair.tailscalePeersHint'))
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontColor($r('app.color.orca_muted'))
                    .width('100%')
                  Scroll() {
                    Row({ space: AppSpacing.XS }) {
                      ForEach(
                        this.peers,
                        (peer: TailscalePeer) => {
                          AppFilterChip({
                            label: peer.hostName || peer.dnsName || peer.tailscaleIps[0],
                            selected: this.host === peer.tailscaleIps[0],
                            onTap: () => {
                              this.host = peer.tailscaleIps[0];
                              this.dialVia = 'tailscale';
                              if (!this.name) {
                                this.name = peer.hostName || peer.dnsName || peer.tailscaleIps[0];
                              }
                            }
                          })
                        },
                        (peer: TailscalePeer) => peer.tailscaleIps[0]
                      )
                    }
                  }
                  .scrollable(ScrollDirection.Horizontal)
                  .scrollBar(BarState.Off)
                  .width('100%')
                    .edgeEffect(EdgeEffect.Spring)
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }

              Row({ space: AppSpacing.SM }) {
                AppFilterChip({
                  label: t('ssh.pair.authPassword'),
                  selected: this.authMethod === 'password',
                  onTap: () => {
                    this.authMethod = 'password';
                  }
                })
                AppFilterChip({
                  label: t('ssh.pair.authKey'),
                  selected: this.authMethod === 'key',
                  onTap: () => {
                    this.authMethod = 'key';
                  }
                })
              }
              .width('100%')

              if (this.authMethod === 'password') {
                AppTextField({
                  label: t('ssh.pair.labelPassword'),
                  value: this.password,
                  placeholder: '••••••••',
                  inputType: InputType.Password,
                  onChange: (val: string) => {
                    this.password = val;
                  }
                })
                AppToggleRow({
                  title: t('ssh.pair.bootstrapKeyTitle'),
                  isOn: this.bootstrapDeviceKey,
                  onChange: (checked: boolean) => {
                    this.bootstrapDeviceKey = checked;
                  }
                })
              } else {
                Column({ space: AppSpacing.XS }) {
                  Row({ space: AppSpacing.SM }) {
                    Text(
                      this.keyLoading
                        ? t('common.loading')
                        : (this.deviceFingerprint
                          ? (this.fingerprintRevealed
                            ? this.deviceFingerprint
                            : maskSshFingerprint(this.deviceFingerprint))
                          : t('settings.harmony.protocols.keyNotGenerated'))
                    )
                      .fontSize($r('app.float.orca_meta_size'))
                      .fontFamily(AppTypography.MONO_FAMILY)
                      .fontColor(appAccent.accent)
                      .maxLines(this.fingerprintRevealed ? 2 : 1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .copyOption(
                        this.fingerprintRevealed && this.deviceFingerprint.length > 0
                          ? CopyOptions.LocalDevice
                          : CopyOptions.None
                      )
                      .layoutWeight(1)
                    if (!this.keyLoading && this.deviceFingerprint.length > 0) {
                      AppIconButton({
                        symbol: this.fingerprintRevealed ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'),
                        iconSize: AppIconSize.MD,
                        buttonSize: 36,
                        a11yLabel: this.fingerprintRevealed
                          ? t('settings.harmony.protocols.hideFingerprintA11y')
                          : t('settings.harmony.protocols.showFingerprintA11y'),
                        onTap: () => {
                          this.fingerprintRevealed = !this.fingerprintRevealed;
                        }
                      })
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  AppSecondaryButton({
                    label: t('settings.harmony.protocols.copyInstallCmd'),
                    isEnabled: this.authorizedKey.length > 0,
                    onTap: () => this.copyInstallCommand()
                  })
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding(AppSpacing.SM)
                .borderRadius(AppRadius.SURFACE)
                .backgroundColor($r('app.color.orca_surface_raised'))
              }

              AppTextField({
                label: t('ssh.pair.labelRemoteCommand'),
                value: this.remoteCommand,
                placeholder: this.remoteCommandPlaceholder(),
                onChange: (val: string) => {
                  this.remoteCommand = val;
                }
              })
            }
            .padding(AppSpacing.MD)
            .width('100%')
          }

          AppPrimaryButton({
            label: this.submitting
              ? t('common.loading')
              : tDynamic(this.pairConfig()?.submitKey ?? 'ssh.pair.connectAndSave'),
            isEnabled: !this.submitting,
            onTap: () => {
              void this.submit('', false);
            }
          })
        }
        .width('100%')
        .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
        .padding({
          left: horizontalInset(this.effectiveBreakpoint(), false),
          right: horizontalInset(this.effectiveBreakpoint(), false),
          top: AppSpacing.MD,
          bottom: safeBottomInset(this.metrics.navIndicatorHeightVp)
        })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(appScrollBarState(this.effectiveBreakpoint(), this.metrics.is2in1))
      .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), this.metrics.is2in1))
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_background'))
  }
}
