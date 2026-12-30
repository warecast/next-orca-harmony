import { pasteboard } from '@kit.BasicServicesKit';
import {
  buildAuthorizedKeysInstallCommand,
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
import { OrcaToggleRow } from '../../ui/OrcaFormRows';
import {
  OrcaFilterChip,
  OrcaGroupedCard,
  OrcaPrimaryButton,
  OrcaSecondaryButton,
  OrcaTextField
} from '../../ui/OrcaPrimitives';
import {
  contentMaxWidth,
  horizontalInset,
  OrcaRadius,
  OrcaSpacing,
  OrcaTypography,
  orcaScrollBarState,
  orcaScrollBarWidth,
  safeBottomInset
} from '../../ui/OrcaTheme';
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
  @Local private keyLoading: boolean = false;
  @Local private submitting: boolean = false;
  @Local private errorText: string = '';
  @Local private peers: TailscalePeer[] = [];
  @Local private pendingChallenge: SshHostKeyChallenge | null = null;

  private readonly metrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.metrics.windowBreakpoint || this.breakpoint;
  }

  private i18nPrefix(): string {
    const cfg = this.shell.getPlugin(this.backend)?.getSshPairConfig?.();
    return cfg ? cfg.i18nPrefix : 'herdr.pair';
  }

  private keyStr(suffix: string): string {
    return `${this.i18nPrefix()}.${suffix}`;
  }

  private remoteCommandPlaceholder(): string {
    const cfg = this.shell.getPlugin(this.backend)?.getSshPairConfig?.();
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
      showToastMessage(tDynamic(this.keyStr('keyCopied')), 2000, this.getUIContext());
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
        return;
      }
      const errText = res.error.includes('.') ? tDynamic(res.error) : res.error;
      this.errorText = errText || tDynamic(this.keyStr('connectFailed'));
    } catch (err) {
      this.errorText = err instanceof Error ? err.message : String(err);
    } finally {
      this.submitting = false;
    }
  }

  build() {
    Column() {
      PageHeaderBar({
        title: this.editHostId.length > 0
          ? `${this.displayName()} · ${t('common.edit')}`
          : tDynamic(this.keyStr('title')),
        showBack: true,
        onBack: () => this.onBack()
      })

      Scroll() {
        Column({ space: OrcaSpacing.MD }) {
          if (this.errorText.length > 0) {
            OrcaGroupedCard() {
              Text(this.errorText)
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_destructive'))
                .padding(OrcaSpacing.MD)
                .width('100%')
            }
          }

          if (this.pendingChallenge !== null) {
            OrcaGroupedCard() {
              Column({ space: OrcaSpacing.SM }) {
                Text(
                  this.pendingChallenge.errorCode === 'host_key_mismatch'
                    ? t('herdr.pair.hostKeyMismatchTitle')
                    : t('herdr.pair.hostKeyUnknownTitle')
                )
                  .fontSize($r('app.float.orca_rowtitle_size'))
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.orca_question'))
                  .width('100%')
                Text(`${this.pendingChallenge.keyType} · ${this.pendingChallenge.fingerprint}`)
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontFamily(OrcaTypography.MONO_FAMILY)
                  .fontColor($r('app.color.orca_foreground'))
                  .width('100%')
                Row({ space: OrcaSpacing.SM }) {
                  OrcaSecondaryButton({
                    label: t('common.cancel'),
                    onTap: () => {
                      this.pendingChallenge = null;
                    }
                  })
                  OrcaPrimaryButton({
                    label: t('herdr.pair.trustAndConnect'),
                    onTap: () => {
                      const fp = this.pendingChallenge?.fingerprint ?? '';
                      void this.submit(fp, true);
                    }
                  })
                }
                .width('100%')
              }
              .padding(OrcaSpacing.MD)
              .width('100%')
            }
          }

          OrcaGroupedCard() {
            Column({ space: OrcaSpacing.MD }) {
              OrcaTextField({
                label: t('herdr.pair.labelName'),
                value: this.name,
                placeholder: this.host || this.displayName(),
                onChange: (val: string) => {
                  this.name = val;
                }
              })
              OrcaTextField({
                label: t('herdr.pair.labelHost'),
                value: this.host,
                placeholder: '192.168.1.10',
                onChange: (val: string) => {
                  this.host = val;
                }
              })
              OrcaTextField({
                label: t('herdr.pair.labelPort'),
                value: this.portText,
                placeholder: '22',
                onChange: (val: string) => {
                  this.portText = val;
                }
              })
              OrcaTextField({
                label: t('herdr.pair.labelUsername'),
                value: this.username,
                placeholder: 'user',
                onChange: (val: string) => {
                  this.username = val;
                }
              })

              if (this.peers.length > 0) {
                Scroll() {
                  Row({ space: OrcaSpacing.XS }) {
                    ForEach(
                      this.peers,
                      (peer: TailscalePeer) => {
                        OrcaFilterChip({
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
              }

              Row({ space: OrcaSpacing.SM }) {
                OrcaFilterChip({
                  label: t('herdr.pair.pathDirect'),
                  selected: this.dialVia === 'direct',
                  onTap: () => {
                    this.dialVia = 'direct';
                  }
                })
                OrcaFilterChip({
                  label: t('herdr.pair.pathTailscale'),
                  selected: this.dialVia === 'tailscale',
                  onTap: () => {
                    this.dialVia = 'tailscale';
                  }
                })
              }
              .width('100%')

              Row({ space: OrcaSpacing.SM }) {
                OrcaFilterChip({
                  label: t('herdr.pair.authPassword'),
                  selected: this.authMethod === 'password',
                  onTap: () => {
                    this.authMethod = 'password';
                  }
                })
                OrcaFilterChip({
                  label: t('herdr.pair.authKey'),
                  selected: this.authMethod === 'key',
                  onTap: () => {
                    this.authMethod = 'key';
                  }
                })
              }
              .width('100%')

              if (this.authMethod === 'password') {
                OrcaTextField({
                  label: t('herdr.pair.labelPassword'),
                  value: this.password,
                  placeholder: '••••••••',
                  inputType: InputType.Password,
                  onChange: (val: string) => {
                    this.password = val;
                  }
                })
                OrcaToggleRow({
                  title: t('herdr.pair.bootstrapKeyTitle'),
                  isOn: this.bootstrapDeviceKey,
                  onChange: (checked: boolean) => {
                    this.bootstrapDeviceKey = checked;
                  }
                })
              } else {
                Column({ space: OrcaSpacing.XS }) {
                  Text(
                    this.keyLoading
                      ? t('common.loading')
                      : (this.deviceFingerprint || t('settings.harmony.protocols.keyNotGenerated'))
                  )
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontFamily(OrcaTypography.MONO_FAMILY)
                    .fontColor(appAccent.accent)
                    .maxLines(2)
                    .width('100%')
                  OrcaSecondaryButton({
                    label: t('settings.harmony.protocols.copyInstallCmd'),
                    isEnabled: this.authorizedKey.length > 0,
                    onTap: () => this.copyInstallCommand()
                  })
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding(OrcaSpacing.SM)
                .borderRadius(OrcaRadius.SURFACE)
                .backgroundColor($r('app.color.orca_surface_raised'))
              }

              OrcaTextField({
                label: t('herdr.pair.labelRemoteCommand'),
                value: this.remoteCommand,
                placeholder: this.remoteCommandPlaceholder(),
                onChange: (val: string) => {
                  this.remoteCommand = val;
                }
              })
            }
            .padding(OrcaSpacing.MD)
            .width('100%')
          }

          OrcaPrimaryButton({
            label: this.submitting ? t('common.loading') : tDynamic(this.keyStr('connectAction')),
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
          top: OrcaSpacing.MD,
          bottom: safeBottomInset(this.metrics.navIndicatorHeightVp)
        })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(orcaScrollBarState(this.effectiveBreakpoint(), this.metrics.is2in1))
      .scrollBarWidth(orcaScrollBarWidth(this.effectiveBreakpoint(), this.metrics.is2in1))
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_background'))
  }
}
