import { pasteboard } from '@kit.BasicServicesKit';
import {
  buildAuthorizedKeysInstallCommand,
  HerdrAuthMethod,
  HerdrDialVia,
  HerdrHostDraft
} from '../../backends/herdr/herdr-host-config';
import { HerdrHostKeyChallenge, herdrStore } from '../../backends/herdr/herdr-session-store';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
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
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTypography,
  orcaScrollBarState,
  orcaScrollBarWidth,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { PageHeaderBar } from '../../ui/StatusViews';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct HerdrPairScreen {
  @Param editHostId: string = '';
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};
  @Event onPaired: (hostId: string) => void = () => {};

  @Local private name: string = '';
  @Local private host: string = '';
  @Local private portText: string = '22';
  @Local private username: string = '';
  @Local private dialVia: HerdrDialVia = 'direct';
  @Local private authMethod: HerdrAuthMethod = 'password';
  @Local private password: string = '';
  @Local private bootstrapDeviceKey: boolean = true;
  @Local private remoteCommand: string = '';
  @Local private authorizedKey: string = '';
  @Local private deviceFingerprint: string = '';
  @Local private keyLoading: boolean = false;
  @Local private submitting: boolean = false;
  @Local private errorText: string = '';
  @Local private peers: TailscalePeer[] = [];
  @Local private pendingChallenge: HerdrHostKeyChallenge | null = null;

  private readonly metrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.metrics.windowBreakpoint || this.breakpoint;
  }

  aboutToAppear(): void {
    if (this.editHostId.length > 0) {
      const existing = herdrStore.getHost(this.editHostId);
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
      const candidates = (online.length > 0 ? online : withIp).slice();
      const isDesktopOs = (os: string): number => {
        const lower = (os || '').toLowerCase();
        if (lower.includes('mac') || lower.includes('darwin') || lower.includes('linux') || lower.includes('win')) {
          return 0;
        }
        return 1;
      };
      candidates.sort((a: TailscalePeer, b: TailscalePeer): number => {
        const osDiff = isDesktopOs(a.os) - isDesktopOs(b.os);
        if (osDiff !== 0) {
          return osDiff;
        }
        const nameA = (a.hostName || a.dnsName || a.tailscaleIps[0] || '').toLowerCase();
        const nameB = (b.hostName || b.dnsName || b.tailscaleIps[0] || '').toLowerCase();
        if (nameA < nameB) {
          return -1;
        }
        if (nameA > nameB) {
          return 1;
        }
        return 0;
      });
      this.peers = candidates;
    }
    void this.loadDeviceKey();
  }

  private async loadDeviceKey(): Promise<void> {
    const cached = herdrStore.readDeviceKeyMeta();
    if (cached) {
      this.authorizedKey = cached.authorizedKey;
      this.deviceFingerprint = cached.fingerprint;
      return;
    }
    this.keyLoading = true;
    try {
      const meta = await herdrStore.ensureDeviceKeypair();
      this.authorizedKey = meta.authorizedKey;
      this.deviceFingerprint = meta.fingerprint;
    } catch (err) {
      this.errorText = err instanceof Error ? err.message : String(err);
    } finally {
      this.keyLoading = false;
    }
  }

  private copyInstallCommand(): void {
    const cmd = buildAuthorizedKeysInstallCommand(this.authorizedKey);
    if (!cmd) {
      return;
    }
    try {
      pasteboard.getSystemPasteboard()
        .setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, cmd))
        .then(() => {
          showToastMessage(t('herdr.pair.installCommandCopied'), 1800, this.getUIContext());
        })
        .catch(() => {});
    } catch {
      // Ignore pasteboard failure
    }
  }

  private selectPeer(peer: TailscalePeer): void {
    const ip = peer.tailscaleIps[0] ?? '';
    if (!ip) {
      return;
    }
    this.host = ip;
    if (!this.name.trim()) {
      this.name = peer.hostName || peer.dnsName || ip;
    }
    this.dialVia = 'tailscale';
  }

  private mapErrorCode(errorCode: string, fallback: string): string {
    if (errorCode === 'invalid_config') {
      if (fallback === 'herdr.pair.errorHostRequired') {
        return t('herdr.pair.errorHostRequired');
      }
      if (fallback === 'herdr.pair.errorUsernameRequired') {
        return t('herdr.pair.errorUsernameRequired');
      }
      if (fallback === 'herdr.pair.errorInvalidPort') {
        return t('herdr.pair.errorInvalidPort');
      }
      if (fallback === 'herdr.pair.errorPasswordRequired') {
        return t('herdr.pair.errorPasswordRequired');
      }
    }
    if (errorCode === 'auth_failed') {
      return this.authMethod === 'password'
        ? t('herdr.pair.errorAuthFailedPassword')
        : t('herdr.pair.errorAuthFailed');
    }
    if (errorCode === 'hc_missing') {
      return t('herdr.pair.errorHcMissing');
    }
    if (errorCode === 'tailscale_not_running') {
      return t('herdr.pair.errorTailscaleNotRunning');
    }
    return fallback;
  }

  private async submitConnect(expectedFP: string, acceptUnknown: boolean): Promise<void> {
    if (this.submitting) {
      return;
    }
    this.submitting = true;
    this.errorText = '';
    const draft: HerdrHostDraft = {
      id: this.editHostId.length > 0 ? this.editHostId : undefined,
      name: this.name,
      host: this.host,
      portText: this.portText,
      username: this.username,
      dialVia: this.dialVia,
      authMethod: this.authMethod,
      password: this.authMethod === 'password' ? this.password : undefined,
      bootstrapDeviceKey: this.authMethod === 'password' ? this.bootstrapDeviceKey : false,
      remoteCommand: this.remoteCommand
    };
    try {
      const res = await herdrStore.testAndTrustHost(draft, expectedFP, acceptUnknown);
      if (res.ok) {
        this.pendingChallenge = null;
        if (res.keyBootstrapped) {
          showToastMessage(t('herdr.pair.keyBootstrappedToast'), 2600, this.getUIContext());
        }
        this.onPaired(res.hostId);
        return;
      }
      if (res.challenge) {
        this.pendingChallenge = res.challenge;
        this.showHostKeyDialog(res.challenge);
        return;
      }
      this.errorText = this.mapErrorCode(res.errorCode, res.error);
    } finally {
      this.submitting = false;
    }
  }

  private showHostKeyDialog(challenge: HerdrHostKeyChallenge): void {
    const isMismatch = challenge.errorCode === 'host_key_mismatch';
    const title = isMismatch ? t('herdr.pair.hostKeyMismatchTitle') : t('herdr.pair.hostKeyUnknownTitle');
    const body = isMismatch ? t('herdr.pair.hostKeyMismatchBody') : t('herdr.pair.hostKeyUnknownBody');
    try {
      this.getUIContext().showAlertDialog({
        title,
        message: `${body}\n\n${challenge.keyType}\n${challenge.fingerprint}`,
        autoCancel: true,
        alignment: DialogAlignment.Center,
        primaryButton: {
          value: t('common.cancel'),
          action: () => {
            this.pendingChallenge = null;
          }
        },
        secondaryButton: {
          value: t('herdr.pair.trustAndConnect'),
          fontColor: isMismatch ? $r('app.color.orca_destructive') : appAccent.accent,
          action: () => {
            const fp = challenge.fingerprint;
            this.pendingChallenge = null;
            void this.submitConnect(fp, false);
          }
        }
      });
    } catch {
      this.errorText = `${title} (${challenge.fingerprint})`;
    }
  }

  build() {
    Column({ space: 0 }) {
      PageHeaderBar({
        title: this.editHostId.length > 0 ? t('herdr.pair.editTitle') : t('herdr.pair.title'),
        subtitle: t('herdr.sectionSubtitle'),
        showBack: true,
        backA11y: t('common.back'),
        onBack: () => this.onBack()
      })

      Scroll() {
        Column() {
          Column({ space: OrcaSpacing.MD }) {
            // Optional Tailscale quick-pick peers
            if (this.peers.length > 0) {
              OrcaGroupedCard({ cardPadding: OrcaSpacing.LG }) {
                Column({ space: OrcaSpacing.SM }) {
                  Text(t('herdr.pair.tailscalePeersTitle'))
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                  Scroll() {
                    Row({ space: OrcaSpacing.XS }) {
                      ForEach(this.peers, (peer: TailscalePeer) => {
                        OrcaFilterChip({
                          label: peer.hostName || peer.tailscaleIps[0] || peer.dnsName,
                          selected: this.host === (peer.tailscaleIps[0] ?? ''),
                          onTap: () => this.selectPeer(peer)
                        })
                      }, (peer: TailscalePeer) => peer.id)
                    }
                    .padding({ right: OrcaSpacing.XS })
                  }
                  .scrollable(ScrollDirection.Horizontal)
                  .scrollBar(BarState.Off)
                  .width('100%')
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
            }

            // Connection & authentication form
            OrcaGroupedCard({ cardPadding: OrcaSpacing.LG }) {
              Column({ space: OrcaSpacing.MD }) {
                Text(t('herdr.pair.hostDetailsTitle'))
                  .fontSize($r('app.float.orca_rowtitle_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_foreground'))

                OrcaTextField({
                  label: t('herdr.pair.labelName'),
                  value: this.name,
                  placeholder: t('herdr.pair.placeholderName'),
                  onChange: (val: string) => { this.name = val; }
                })

                OrcaTextField({
                  label: t('herdr.pair.labelHost'),
                  value: this.host,
                  placeholder: t('herdr.pair.placeholderHost'),
                  inputType: InputType.URL,
                  monospace: true,
                  onChange: (val: string) => { this.host = val; }
                })

                Row({ space: OrcaSpacing.SM }) {
                  Column() {
                    OrcaTextField({
                      label: t('herdr.pair.labelUsername'),
                      value: this.username,
                      placeholder: t('herdr.pair.placeholderUsername'),
                      onChange: (val: string) => { this.username = val; }
                    })
                  }
                  .layoutWeight(2)

                  Column() {
                    OrcaTextField({
                      label: t('herdr.pair.labelPort'),
                      value: this.portText,
                      placeholder: '22',
                      inputType: InputType.Number,
                      monospace: true,
                      onChange: (val: string) => { this.portText = val; }
                    })
                  }
                  .layoutWeight(1)
                }
                .width('100%')

                Column({ space: OrcaSpacing.XS }) {
                  Text(t('herdr.pair.labelDialVia'))
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontColor($r('app.color.orca_muted'))
                  Row({ space: OrcaSpacing.SM }) {
                    OrcaFilterChip({
                      label: t('herdr.pair.pathDirect'),
                      selected: this.dialVia === 'direct',
                      onTap: () => { this.dialVia = 'direct'; }
                    })
                    OrcaFilterChip({
                      label: t('herdr.pair.pathTailscale'),
                      selected: this.dialVia === 'tailscale',
                      onTap: () => { this.dialVia = 'tailscale'; }
                    })
                  }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)

                Column({ space: OrcaSpacing.XS }) {
                  Text(t('herdr.pair.labelAuthMethod'))
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontColor($r('app.color.orca_muted'))
                  Row({ space: OrcaSpacing.SM }) {
                    OrcaFilterChip({
                      label: t('herdr.pair.authPassword'),
                      selected: this.authMethod === 'password',
                      onTap: () => { this.authMethod = 'password'; }
                    })
                    OrcaFilterChip({
                      label: t('herdr.pair.authKey'),
                      selected: this.authMethod === 'key',
                      onTap: () => { this.authMethod = 'key'; }
                    })
                  }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)

                if (this.authMethod === 'password') {
                  OrcaTextField({
                    label: t('herdr.pair.labelPassword'),
                    value: this.password,
                    placeholder: this.editHostId.length > 0
                      ? t('herdr.pair.placeholderPasswordKeep')
                      : t('herdr.pair.placeholderPassword'),
                    inputType: InputType.Password,
                    onChange: (val: string) => { this.password = val; }
                  })

                  OrcaToggleRow({
                    title: t('herdr.pair.bootstrapKeyTitle'),
                    subtitle: this.bootstrapDeviceKey
                      ? t('herdr.pair.bootstrapKeyDescOn')
                      : t('herdr.pair.bootstrapKeyDescOff'),
                    isOn: this.bootstrapDeviceKey,
                    grouped: false,
                    showDivider: false,
                    onChange: (val: boolean) => { this.bootstrapDeviceKey = val; }
                  })
                }

                OrcaTextField({
                  label: t('herdr.pair.labelRemoteCommand'),
                  value: this.remoteCommand,
                  placeholder: t('herdr.pair.placeholderRemoteCommand'),
                  monospace: true,
                  onChange: (val: string) => { this.remoteCommand = val; }
                })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }

            // Device Ed25519 key card (shown only in SSH Key mode)
            if (this.authMethod === 'key') {
              OrcaGroupedCard({ cardPadding: OrcaSpacing.LG }) {
                Column({ space: OrcaSpacing.SM }) {
                  Row({ space: OrcaSpacing.SM }) {
                    SymbolGlyph($r('sys.symbol.key'))
                      .fontSize(OrcaIconSize.MD)
                      .fontColor([appAccent.accent])
                    Text(t('herdr.pair.deviceKeyTitle'))
                      .fontSize($r('app.float.orca_rowtitle_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.orca_foreground'))
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (this.keyLoading) {
                    Text(t('herdr.pair.deviceKeyGenerating'))
                      .fontSize($r('app.float.orca_footnote_size'))
                      .fontColor($r('app.color.orca_muted'))
                  } else {
                    if (this.deviceFingerprint.length > 0) {
                      Text(this.deviceFingerprint)
                        .fontFamily(OrcaTypography.MONO_FAMILY)
                        .fontSize($r('app.float.orca_badge_size'))
                        .fontColor($r('app.color.orca_foreground'))
                        .copyOption(CopyOptions.LocalDevice)
                        .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM, top: OrcaSpacing.XS, bottom: OrcaSpacing.XS })
                        .borderRadius(OrcaRadius.CONTROL)
                        .backgroundColor($r('app.color.orca_composer_control'))
                        .width('100%')
                    }
                    if (this.authorizedKey.length > 0) {
                      Text(this.authorizedKey)
                        .fontFamily(OrcaTypography.MONO_FAMILY)
                        .fontSize(11)
                        .fontColor($r('app.color.orca_muted'))
                        .copyOption(CopyOptions.LocalDevice)
                        .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM, top: OrcaSpacing.XS, bottom: OrcaSpacing.XS })
                        .borderRadius(OrcaRadius.CONTROL)
                        .backgroundColor($r('app.color.orca_composer_control'))
                        .width('100%')
                    }
                    Text(t('herdr.pair.deviceKeyHint'))
                      .fontSize($r('app.float.orca_footnote_size'))
                      .fontColor($r('app.color.orca_muted'))
                    OrcaSecondaryButton({
                      label: t('herdr.pair.copyInstallCommand'),
                      leadingSymbol: $r('sys.symbol.doc_text_on_doc_text'),
                      isEnabled: this.authorizedKey.length > 0,
                      onTap: () => this.copyInstallCommand()
                    })
                  }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
            }

            if (this.errorText.length > 0) {
              Text(this.errorText)
                .fontSize($r('app.float.orca_footnote_size'))
                .fontColor($r('app.color.orca_destructive'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, right: OrcaSpacing.XS })
            }

            OrcaPrimaryButton({
              label: this.submitting ? t('herdr.pair.connecting') : t('herdr.pair.connectAndSave'),
              loading: this.submitting,
              isEnabled: !this.submitting && !this.keyLoading,
              onTap: () => {
                const existingPin = this.editHostId.length > 0
                  ? (herdrStore.getHost(this.editHostId)?.hostKeyFingerprint ?? '')
                  : '';
                void this.submitConnect(existingPin, false);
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
      .align(Alignment.TopStart)
      .scrollBar(orcaScrollBarState(this.effectiveBreakpoint(), this.metrics.is2in1))
      .scrollBarWidth(orcaScrollBarWidth(this.effectiveBreakpoint(), this.metrics.is2in1))
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
  }
}
