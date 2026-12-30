import { LengthMetrics } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import {
  buildAuthorizedKeysInstallCommand,
  TmuxAuthMethod,
  TmuxDialVia,
  TmuxHostDraft
} from '../../backends/tmux/tmux-host-config';
import { TmuxHostKeyChallenge, tmuxStore } from '../../backends/tmux/tmux-session-store';
import { t, tDynamic } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { embeddedTailscaleService } from '../../tailscale/embedded-tailscale-service';
import { TailscalePeer } from '../../tailscale/tailscale-types';
import { showConfirmDialog, showToastMessage } from '../../ui/Feedback';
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
  OrcaTouch,
  orcaScrollBarState,
  orcaScrollBarWidth,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { PageHeaderBar } from '../../ui/StatusViews';

@ComponentV2
export struct TmuxPairScreen {
  @Param editHostId: string = '';
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};
  @Event onPaired: (hostId: string) => void = () => {};

  @Local private name: string = '';
  @Local private host: string = '';
  @Local private portText: string = '22';
  @Local private username: string = '';
  @Local private dialVia: TmuxDialVia = 'direct';
  @Local private authMethod: TmuxAuthMethod = 'key';
  @Local private password: string = '';
  @Local private bootstrapDeviceKey: boolean = true;
  @Local private remoteCommand: string = '';
  @Local private authorizedKey: string = '';
  @Local private deviceFingerprint: string = '';
  @Local private submitting: boolean = false;
  @Local private errorText: string = '';
  @Local private peers: TailscalePeer[] = [];

  private readonly metrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.metrics.windowBreakpoint || this.breakpoint;
  }

  aboutToAppear(): void {
    if (this.editHostId.length > 0) {
      const existing = tmuxStore.getHost(this.editHostId);
      if (existing) {
        this.name = existing.name;
        this.host = existing.host;
        this.portText = String(existing.port);
        this.username = existing.username;
        this.dialVia = existing.dialVia;
        this.authMethod = existing.authMethod;
        this.remoteCommand = existing.remoteCommand;
      }
    }
    const meta = tmuxStore.readDeviceKeyMeta();
    if (meta) {
      this.authorizedKey = meta.authorizedKey;
      this.deviceFingerprint = meta.fingerprint;
    } else {
      void this.ensureKey();
    }
    const tsSnap = embeddedTailscaleService.getSnapshot();
    if (tsSnap.state === 'running' && tsSnap.peers.length > 0) {
      this.peers = tsSnap.peers.filter((p: TailscalePeer) => p.tailscaleIps.length > 0).slice(0, 6);
    }
  }

  private async ensureKey(): Promise<void> {
    try {
      const meta = await tmuxStore.ensureDeviceKeypair();
      this.authorizedKey = meta.authorizedKey;
      this.deviceFingerprint = meta.fingerprint;
    } catch {
      // Ignore if native SSH bridge unavailable in preview
    }
  }

  private copyInstallCmd(): void {
    if (!this.authorizedKey) {
      return;
    }
    const cmd = buildAuthorizedKeysInstallCommand(this.authorizedKey);
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, cmd);
      pasteboard.getSystemPasteboard().setDataSync(data);
      showToastMessage(t('tmux.pair.keyCopied'), 2200, this.getUIContext());
    } catch {
      // Ignore clipboard failure
    }
  }

  private async submit(expectedFP: string, acceptUnknown: boolean): Promise<void> {
    if (this.submitting) {
      return;
    }
    this.submitting = true;
    this.errorText = '';
    const draft: TmuxHostDraft = {
      id: this.editHostId || undefined,
      name: this.name,
      host: this.host,
      portText: this.portText,
      username: this.username,
      dialVia: this.dialVia,
      authMethod: this.authMethod,
      password: this.authMethod === 'password' ? this.password : undefined,
      bootstrapDeviceKey: this.bootstrapDeviceKey,
      remoteCommand: this.remoteCommand
    };
    try {
      const res = await tmuxStore.testAndTrustHost(draft, expectedFP, acceptUnknown);
      if (res.ok && res.hostId) {
        this.password = '';
        this.onPaired(res.hostId);
        return;
      }
      if (res.challenge) {
        this.promptHostKey(res.challenge);
        return;
      }
      this.errorText = res.error.startsWith('tmux.') ? tDynamic(res.error) : (res.error || 'Connection failed');
    } finally {
      this.submitting = false;
    }
  }

  private promptHostKey(challenge: TmuxHostKeyChallenge): void {
    const title = challenge.errorCode === 'host_key_mismatch'
      ? t('tmux.pair.hostKeyMismatchTitle')
      : t('tmux.pair.hostKeyUnknownTitle');
    const message = `${challenge.keyType || 'ssh'}\n${challenge.fingerprint}`;
    showConfirmDialog({
      title,
      message,
      confirmLabel: t('tmux.pair.hostKeyTrust'),
      cancelLabel: t('tmux.pair.hostKeyCancel'),
      destructive: challenge.errorCode === 'host_key_mismatch',
      onConfirm: () => {
        void this.submit(challenge.fingerprint, true);
      }
    }, this.getUIContext());
  }

  build() {
    Column() {
      PageHeaderBar({
        title: this.editHostId.length > 0 ? t('tmux.pair.editTitle') : t('tmux.pair.title'),
        onBack: this.onBack
      })

      Scroll() {
        Column() {
          Column({ space: OrcaSpacing.MD }) {
          if (this.peers.length > 0) {
            Column({ space: OrcaSpacing.XS }) {
              Text(t('tmux.pair.tailnetPeers'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
              Flex({
                wrap: FlexWrap.Wrap,
                space: { main: LengthMetrics.vp(OrcaSpacing.XS), cross: LengthMetrics.vp(OrcaSpacing.XS) }
              }) {
                ForEach(this.peers, (peer: TailscalePeer) => {
                  OrcaFilterChip({
                    label: peer.hostName || peer.tailscaleIps[0],
                    selected: this.host === peer.tailscaleIps[0],
                    onTap: () => {
                      this.host = peer.tailscaleIps[0];
                      this.name = peer.hostName || peer.tailscaleIps[0];
                      this.dialVia = 'tailscale';
                    }
                  })
                }, (peer: TailscalePeer) => peer.tailscaleIps[0])
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          OrcaGroupedCard({ cardPadding: OrcaSpacing.MD }) {
            Column({ space: OrcaSpacing.SM }) {
              Text(t('tmux.pair.host'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
              OrcaTextField({
                value: this.host,
                placeholder: t('tmux.pair.hostPlaceholder'),
                onChange: (v: string) => { this.host = v; }
              })

              Row({ space: OrcaSpacing.SM }) {
                Column({ space: OrcaSpacing.XS }) {
                  Text(t('tmux.pair.username'))
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontColor($r('app.color.orca_muted'))
                  OrcaTextField({
                    value: this.username,
                    placeholder: t('tmux.pair.usernamePlaceholder'),
                    onChange: (v: string) => { this.username = v; }
                  })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Column({ space: OrcaSpacing.XS }) {
                  Text(t('tmux.pair.port'))
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontColor($r('app.color.orca_muted'))
                  OrcaTextField({
                    value: this.portText,
                    placeholder: '22',
                    onChange: (v: string) => { this.portText = v; }
                  })
                }
                .width(88)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')

              Text(t('tmux.pair.name'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
              OrcaTextField({
                value: this.name,
                placeholder: t('tmux.pair.namePlaceholder'),
                onChange: (v: string) => { this.name = v; }
              })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          OrcaGroupedCard({ cardPadding: OrcaSpacing.MD }) {
            Column({ space: OrcaSpacing.SM }) {
              Text(t('tmux.pair.dialVia'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
              Row({ space: OrcaSpacing.SM }) {
                OrcaFilterChip({
                  label: t('tmux.pair.dialDirect'),
                  selected: this.dialVia === 'direct',
                  onTap: () => { this.dialVia = 'direct'; }
                })
                OrcaFilterChip({
                  label: t('tmux.pair.dialTailscale'),
                  selected: this.dialVia === 'tailscale',
                  onTap: () => { this.dialVia = 'tailscale'; }
                })
              }

              Text(t('tmux.pair.authMethod'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
              Row({ space: OrcaSpacing.SM }) {
                OrcaFilterChip({
                  label: t('tmux.pair.authKey'),
                  selected: this.authMethod === 'key',
                  onTap: () => { this.authMethod = 'key'; }
                })
                OrcaFilterChip({
                  label: t('tmux.pair.authPassword'),
                  selected: this.authMethod === 'password',
                  onTap: () => { this.authMethod = 'password'; }
                })
              }

              if (this.authMethod === 'password') {
                Text(t('tmux.pair.password'))
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontColor($r('app.color.orca_muted'))
                TextInput({
                  text: this.password,
                  placeholder: this.editHostId.length > 0
                    ? t('tmux.pair.passwordPlaceholderKeep')
                    : t('tmux.pair.passwordPlaceholder')
                })
                  .type(InputType.Password)
                  .width('100%')
                  .height(OrcaTouch.MIN_TARGET)
                  .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
                  .backgroundColor($r('app.color.orca_surface_raised'))
                  .fontColor($r('app.color.orca_foreground'))
                  .placeholderColor($r('app.color.orca_muted'))
                  .border({ width: 0.5, color: $r('app.color.orca_border') })
                  .borderRadius(OrcaRadius.CONTROL)
                  .onChange((val: string) => { this.password = val; })
                Row({ space: OrcaSpacing.SM }) {
                  Checkbox()
                    .select(this.bootstrapDeviceKey)
                    .onChange((checked: boolean) => { this.bootstrapDeviceKey = checked; })
                  Text(t('tmux.pair.bootstrapKey'))
                    .fontSize($r('app.float.orca_footnote_size'))
                    .fontColor($r('app.color.orca_foreground'))
                }
                .alignItems(VerticalAlign.Center)
                Text(this.bootstrapDeviceKey ? t('tmux.pair.bootstrapKeyHint') : t('tmux.pair.bootstrapKeyDescOff'))
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontColor($r('app.color.orca_muted'))
              } else if (this.authorizedKey.length > 0) {
                if (this.deviceFingerprint.length > 0) {
                  Text(this.deviceFingerprint)
                    .fontSize($r('app.float.orca_badge_size'))
                    .fontColor($r('app.color.orca_muted'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                OrcaSecondaryButton({
                  label: t('tmux.pair.copyKey'),
                  onTap: () => this.copyInstallCmd()
                })
              }

              Text(t('tmux.pair.remoteCommand'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
              OrcaTextField({
                value: this.remoteCommand,
                placeholder: t('tmux.pair.remoteCommandPlaceholder'),
                onChange: (v: string) => { this.remoteCommand = v; }
              })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          if (this.errorText.length > 0) {
            Text(this.errorText)
              .fontSize($r('app.float.orca_footnote_size'))
              .fontColor($r('app.color.orca_destructive'))
              .width('100%')
          }

          OrcaPrimaryButton({
            label: this.submitting ? t('tmux.pair.saving') : t('tmux.pair.testAndSave'),
            loading: this.submitting,
            isEnabled: !this.submitting,
            onTap: () => {
              const existingFP = this.editHostId.length > 0
                ? (tmuxStore.getHost(this.editHostId)?.hostKeyFingerprint ?? '')
                : '';
              void this.submit(existingFP, false);
            }
          })
        }
        .width('100%')
        .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
        .padding({
          left: horizontalInset(this.effectiveBreakpoint()),
          right: horizontalInset(this.effectiveBreakpoint()),
          top: OrcaSpacing.SM,
          bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, OrcaSpacing.XL)
        })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(orcaScrollBarState(this.effectiveBreakpoint(), this.metrics.is2in1))
      .scrollBarWidth(orcaScrollBarWidth(this.effectiveBreakpoint(), this.metrics.is2in1))
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
  }
}
