import { formatShortDateTime } from '../../i18n/harmony-date-format';
import { HarmonyI18nKey, t } from '../../i18n/harmony-i18n';
import { isTailscaleEndpoint } from '../../mobile/orca-mobile';
import { ROUTE_SETTINGS_TAILSCALE } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { embeddedTailscaleService } from '../../tailscale/embedded-tailscale-service';
import {
  createInitialTailscaleSnapshot,
  TailscaleStateSnapshot,
  tailscaleStatusLabel
} from '../../tailscale/tailscale-types';
import {
  ConnectionPath,
  ConnectionPreference,
  connectionPathLabel
} from '../../transport/transport-types';
import { showHarmonySnackBar, showToastMessage } from '../../ui/Feedback';
import { AppInlineBanner } from '../../ui/AppFormRows';
import {
  AppGroupedCard,
  AppPrimaryButton,
  AppSecondaryButton,
  AppStatusPill,
  AppTextField
} from '../../ui/AppPrimitives';
import { AppSheetHeader } from '../../ui/AppSheet';
import { AppActivityPill, AppLiveState } from '../../ui/AppStatusIndicator';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { StatusDot } from '../../ui/StatusViews';
import { appAccent } from '../../ui/AppAccentTheme';

interface PreferenceOption {
  id: ConnectionPreference;
  labelKey: HarmonyI18nKey;
  descKey: HarmonyI18nKey;
}

const PREF_OPTIONS: PreferenceOption[] = [
  {
    id: 'auto',
    labelKey: 'hosts.networkSheet.modeAuto',
    descKey: 'hosts.networkSheet.modeAutoDesc'
  },
  {
    id: 'direct',
    labelKey: 'hosts.networkSheet.modeDirect',
    descKey: 'hosts.networkSheet.modeDirectDesc'
  },
  {
    id: 'tailscale',
    labelKey: 'hosts.networkSheet.modeTailscale',
    descKey: 'hosts.networkSheet.modeTailscaleDesc'
  },
  {
    id: 'relay',
    labelKey: 'hosts.networkSheet.modeRelay',
    descKey: 'hosts.networkSheet.modeRelayDesc'
  }
];

@ComponentV2
export struct HostNetworkSheet {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param hostId: string = '';
  @Event onClose: () => void = () => {};
  @Event onOpenTailscaleSettings: (() => void) | undefined = undefined;

  @Local private vpnInput: string = '';
  @Local private candidates: string[] = [];
  @Local private discovering: boolean = false;
  @Local private verifying: boolean = false;
  @Local private switchingPref: boolean = false;
  @Local private statusNote: string = '';
  @Local private statusIsError: boolean = false;
  @Local private resumeExpiresAt: number = 0;
  @Local private selectedPref: ConnectionPreference = 'auto';
  @Local private tailscaleSnap: TailscaleStateSnapshot = createInitialTailscaleSnapshot();

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  private unsubscribeTailscale: (() => void) | null = null;

  aboutToAppear(): void {
    this.syncFromHost();
    this.tailscaleSnap = embeddedTailscaleService.getSnapshot();
    this.unsubscribeTailscale = embeddedTailscaleService.onStateChange((next: TailscaleStateSnapshot) => {
      this.tailscaleSnap = next;
    });
  }

  aboutToDisappear(): void {
    if (this.unsubscribeTailscale) {
      this.unsubscribeTailscale();
      this.unsubscribeTailscale = null;
    }
  }

  private tailscaleLiveState(): AppLiveState {
    if (this.tailscaleSnap.state === 'running') {
      return 'completed';
    }
    if (this.tailscaleSnap.state === 'starting' || this.tailscaleSnap.state === 'needs-login') {
      return 'working';
    }
    if (this.tailscaleSnap.state === 'error') {
      return 'error';
    }
    return 'offline';
  }

  private openGlobalTailscaleSettings(): void {
    this.onClose();
    if (this.onOpenTailscaleSettings) {
      this.onOpenTailscaleSettings();
      return;
    }
    this.store.openRoute({ kind: 'settings', route: ROUTE_SETTINGS_TAILSCALE });
  }

  @Monitor('hostId')
  onHostChanged(): void {
    this.syncFromHost();
  }

  private prefPillLabel(opt: PreferenceOption): string {
    if (opt.id === 'direct') {
      return t('hosts.networkSheet.lanShort');
    }
    if (opt.id === 'tailscale') {
      return 'Tailscale';
    }
    if (opt.id === 'relay') {
      return 'Relay';
    }
    return t('hosts.networkSheet.modeAuto');
  }

  private selectedPrefOption(): PreferenceOption {
    return PREF_OPTIONS.find((item: PreferenceOption) => item.id === this.selectedPref) ?? PREF_OPTIONS[0];
  }

  private syncFromHost(): void {
    const host = this.currentHost();
    this.candidates = [];
    this.statusNote = '';
    this.statusIsError = false;
    if (host) {
      this.vpnInput = this.store.displayEndpoint(host.vpnEndpoint ?? '', host.id);
      this.selectedPref = host.connectionPreference ?? 'auto';
      void this.loadRelayMeta(host);
    } else {
      this.vpnInput = '';
      this.selectedPref = 'auto';
      this.resumeExpiresAt = 0;
    }
  }

  private currentHost(): PairedHost | null {
    if (this.hostId) {
      return this.store.hosts.find((item: PairedHost) => item.id === this.hostId) ?? null;
    }
    return this.store.currentHost;
  }

  private activePath(host: PairedHost): ConnectionPath | null {
    return this.store.hostPath(host.id);
  }

  private async loadRelayMeta(host: PairedHost): Promise<void> {
    try {
      const cred = await this.store.service?.hosts.relayCredentialForHost(host);
      this.resumeExpiresAt = cred?.expiresAt ?? 0;
    } catch {
      this.resumeExpiresAt = 0;
    }
  }

  private async discoverTailscale(): Promise<void> {
    const host = this.currentHost();
    if (!host || this.discovering) {
      return;
    }
    this.discovering = true;
    this.statusNote = '';
    try {
      const found = await this.store.suggestedVpn(host.id);
      this.candidates = found;
      if (found.length === 0) {
        const online = this.store.connectedIds.includes(host.id);
        const msg = online
          ? t('hosts.networkSheet.noVpnOnline')
          : t('hosts.networkSheet.noVpnOffline');
        this.statusNote = msg;
        this.statusIsError = false;
        showToastMessage(msg, 2400, this.getUIContext());
      } else if (!this.vpnInput) {
        this.vpnInput = found[0];
      }
    } finally {
      this.discovering = false;
    }
  }

  private async verifyAndSaveVpn(): Promise<void> {
    const host = this.currentHost();
    const target = this.vpnInput.trim();
    if (!host || !target || this.verifying) {
      return;
    }
    this.verifying = true;
    this.statusNote = '';
    try {
      const ok = await this.store.verifyVpn(host.id, target);
      if (ok) {
        const msg = t('hosts.networkSheet.vpnVerified');
        this.statusNote = msg;
        this.statusIsError = false;
        showHarmonySnackBar(this.getUIContext(), msg, false);
      } else {
        const msg = t('hosts.networkSheet.vpnUnreachable');
        this.statusNote = msg;
        this.statusIsError = true;
        showHarmonySnackBar(this.getUIContext(), msg, true);
      }
    } finally {
      this.verifying = false;
    }
  }

  private async selectPreference(pref: ConnectionPreference): Promise<void> {
    const host = this.currentHost();
    if (!host || this.switchingPref) {
      return;
    }
    this.switchingPref = true;
    this.statusNote = '';
    try {
      await this.store.setConnectionPreference(host.id, pref);
      const opt = PREF_OPTIONS.find((item: PreferenceOption) => item.id === pref);
      if (!this.store.connectedIds.includes(host.id) && this.store.bannerIsError && this.store.bannerMessage) {
        this.statusNote = this.store.bannerMessage;
        this.statusIsError = true;
        showHarmonySnackBar(this.getUIContext(), this.store.bannerMessage, true);
      } else if (opt) {
        showToastMessage(
          t('hosts.networkSheet.switchedTo', buildI18nParams('mode', t(opt.labelKey))),
          1800,
          this.getUIContext()
        );
      }
    } finally {
      this.switchingPref = false;
    }
  }

  private formatExpiry(epochMs: number): string {
    if (!epochMs || epochMs <= 0) {
      return t('hosts.networkSheet.autoRenewed');
    }
    return formatShortDateTime(epochMs) || t('hosts.networkSheet.autoRenewed');
  }

  build() {
    Column({ space: 0 }) {
      AppSheetHeader({
        title: t('hosts.network.title'),
        actionLabel: t('home.harmony.done'),
        onAction: () => this.onClose()
      })

      Scroll() {
        Column({ space: 14 }) {
          if (this.currentHost()) {
            // 1. Current Active Connection Path
            AppGroupedCard({ cardPadding: AppSpacing.LG }) {
              Column({ space: AppSpacing.SM }) {
                Row({ space: AppSpacing.SM }) {
                  Text(t('hosts.networkSheet.activePath'))
                    .fontSize($r('app.float.orca_sectionheader_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_muted'))
                  Blank()
                  Text(this.store.displayHostName(this.currentHost()!.id, this.currentHost()!.name))
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_text_tertiary'))
                    .flexShrink(1)
                    .constraintSize({ minWidth: 0, maxWidth: '55%' })
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .width('100%')

                Row({ space: AppSpacing.SM }) {
                  StatusDot({
                    state: this.activePath(this.currentHost()!) !== null ? 'connected' : 'inactive',
                    dotSize: 8
                  })
                  Text(connectionPathLabel(this.activePath(this.currentHost()!), this.store.language))
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                  Blank()
                  if (this.activePath(this.currentHost()!) === 'tailscale') {
                    AppStatusPill({ label: 'Tailscale', tone: 'accent' })
                  } else if (this.activePath(this.currentHost()!) === 'relay') {
                    AppStatusPill({ label: 'E2EE', tone: 'accent' })
                  }
                }
                .width('100%')

                Text(`${t('hosts.tab.primary')}: ${this.store.displayEndpoint(this.currentHost()!.endpoint, this.currentHost()!.id)}`)
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontFamily(AppTypography.MONO_FAMILY)
                  .fontColor($r('app.color.orca_muted'))
                  .wordBreak(WordBreak.BREAK_ALL)
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }

            // 2. Connection Preference Selector
            AppGroupedCard({ cardPadding: AppSpacing.LG }) {
              Column({ space: 10 }) {
                Row() {
                  Text(t('hosts.networkSheet.connectionMode'))
                    .fontSize($r('app.float.orca_sectionheader_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_muted'))
                    .layoutWeight(1)
                  Text(t(this.selectedPrefOption().labelKey))
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor(appAccent.accent)
                    .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                }
                .width('100%')

                Row({ space: 2 }) {
                  Repeat(PREF_OPTIONS)
                    .each((optWrap: RepeatItem<PreferenceOption>) => {
                      Text(this.prefPillLabel(optWrap.item))
                        .layoutWeight(1)
                        .height(32)
                        .textAlign(TextAlign.Center)
                        .padding({ left: 2, right: 2 })
                        .fontSize($r('app.float.orca_meta_size'))
                        .fontWeight(FontWeight.Medium)
                        .maxLines(1)
                        .maxFontScale(1.15)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .fontColor(
                          this.selectedPref === optWrap.item.id
                            ? $r('app.color.orca_button_primary_fg')
                            : $r('app.color.orca_muted')
                        )
                        .backgroundColor(
                          this.selectedPref === optWrap.item.id
                            ? appAccent.primaryBg
                            : Color.Transparent
                        )
                        .borderRadius(AppRadius.PILL)
                        .hoverEffect(HoverEffect.Highlight)
                        .onClick(() => {
                          if (this.switchingPref) {
                            return;
                          }
                          this.store.kits?.haptics.impact('selection');
                          this.selectedPref = optWrap.item.id;
                          void this.selectPreference(optWrap.item.id);
                        })
                    })
                    .key((opt: PreferenceOption) => opt.id)
                }
                .width('100%')
                .padding(3)
                .borderRadius(AppRadius.PILL)
                .backgroundColor($r('app.color.orca_panel'))
                .border({ width: 0.5, color: $r('app.color.orca_border') })

                Text(t(this.selectedPrefOption().descKey))
                  .fontSize($r('app.float.orca_meta_size'))
                  .lineHeight($r('app.float.orca_meta_line'))
                  .fontColor($r('app.color.orca_muted'))
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }

            // 2.5 Global Tailscale Status & Settings Link
            AppGroupedCard({ cardPadding: AppSpacing.LG }) {
              Column({ space: 10 }) {
                Row({ space: AppSpacing.SM }) {
                  SymbolGlyph($r('sys.symbol.link'))
                    .fontSize(AppIconSize.MD)
                    .fontColor([appAccent.accent])
                  Text(t('hosts.networkSheet.globalTailscale'))
                    .fontSize($r('app.float.orca_code_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .layoutWeight(1)
                  AppActivityPill({
                    state: this.tailscaleLiveState(),
                    label: this.tailscaleSnap.state === 'running'
                      ? (this.store.displayIp(this.tailscaleSnap.selfIp) || t('settings.harmony.menu.tailscaleConnected'))
                      : tailscaleStatusLabel(this.tailscaleSnap.state, this.store.language),
                    compact: true
                  })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Text(t('hosts.networkSheet.globalTailscaleDesc'))
                  .fontSize($r('app.float.orca_meta_size'))
                  .lineHeight($r('app.float.orca_meta_line'))
                  .fontColor($r('app.color.orca_muted'))

                AppSecondaryButton({
                  label: t('hosts.networkSheet.openTailscaleSettings'),
                  leadingSymbol: $r('sys.symbol.link'),
                  buttonHeight: AppTouch.COMPACT_CHIP,
                  onTap: () => this.openGlobalTailscaleSettings()
                })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }

            // 3. Private Mesh / Tailscale Endpoint
            AppGroupedCard({ cardPadding: AppSpacing.LG }) {
              Column({ space: 10 }) {
                Row({ space: AppSpacing.SM }) {
                  Text(t('hosts.network.tailscaleEndpoint'))
                    .fontSize($r('app.float.orca_sectionheader_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_muted'))
                    .layoutWeight(1)
                  if (this.currentHost()!.vpnEndpoint) {
                    AppStatusPill({
                      label: isTailscaleEndpoint(this.currentHost()!.vpnEndpoint!)
                        ? 'Tailscale'
                        : t('hosts.networkSheet.privateMeshShort'),
                      tone: 'accent'
                    })
                  }
                }
                .width('100%')

                AppTextField({
                  value: this.vpnInput,
                  placeholder: 'ws://100.x.x.x:43123 / wss://host.ts.net:43123',
                  fieldHeight: AppTouch.ICON_BUTTON,
                  fieldRadius: AppRadius.CONTROL,
                  fieldBg: $r('app.color.orca_surface_raised'),
                  monospace: true,
                  showClearButton: true,
                  onChange: (val: string) => {
                    this.vpnInput = val;
                  }
                })

                Row({ space: AppSpacing.SM }) {
                  Column() {
                    AppSecondaryButton({
                      label: this.discovering
                        ? t('hosts.networkSheet.discovering')
                        : t('hosts.networkSheet.discoverTailscale'),
                      buttonHeight: AppTouch.ICON_BUTTON,
                      isEnabled: !this.discovering,
                      onTap: () => {
                        void this.discoverTailscale();
                      }
                    })
                  }
                  .layoutWeight(1)

                  Column() {
                    AppPrimaryButton({
                      label: this.verifying
                        ? t('hosts.networkSheet.testing')
                        : t('hosts.networkSheet.verifySave'),
                      buttonHeight: AppTouch.ICON_BUTTON,
                      loading: this.verifying,
                      isEnabled: !this.verifying && this.vpnInput.trim().length > 0,
                      onTap: () => {
                        void this.verifyAndSaveVpn();
                      }
                    })
                  }
                  .layoutWeight(1)
                }
                .width('100%')

                if (this.candidates.length > 0) {
                  Column({ space: AppSpacing.XSM }) {
                    Text(t('hosts.networkSheet.discoveredCandidates'))
                      .fontSize($r('app.float.orca_badge_size'))
                      .fontColor($r('app.color.orca_muted'))
                    ForEach(this.candidates, (ep: string) => {
                      Row({ space: AppSpacing.XSM }) {
                        Text(this.store.displayEndpoint(ep, this.currentHost()!.id))
                          .fontSize($r('app.float.orca_meta_size'))
                          .fontFamily(AppTypography.MONO_FAMILY)
                          .fontColor($r('app.color.orca_foreground'))
                          .layoutWeight(1)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        if (isTailscaleEndpoint(ep)) {
                          AppStatusPill({ label: 'TS', tone: 'accent' })
                        }
                      }
                      .width('100%')
                      .height(AppTouch.ICON_BUTTON)
                      .padding({ left: AppSpacing.MD, right: AppSpacing.MD })
                      .borderRadius(AppRadius.CONTROL)
                      .backgroundColor($r('app.color.orca_surface_raised'))
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                      .hoverEffect(HoverEffect.Highlight)
                      .accessibilityGroup(true)
                      .onClick(() => {
                        this.store.kits?.haptics.impact('selection');
                        this.vpnInput = ep;
                      })
                    }, (ep: string) => ep)
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                }

                if (this.currentHost()!.vpnEndpoint) {
                  AppSecondaryButton({
                    label: t('hosts.networkSheet.clearSavedVpn'),
                    buttonHeight: AppTouch.COMPACT_CHIP,
                    destructive: true,
                    onTap: () => {
                      this.vpnInput = '';
                      this.statusNote = '';
                      void this.store.clearVpnEndpoint(this.currentHost()!.id);
                      showToastMessage(
                        t('hosts.networkSheet.clearedSavedVpn'),
                        1800,
                        this.getUIContext()
                      );
                    }
                  })
                }

                if (this.statusNote) {
                  AppInlineBanner({
                    message: this.statusNote,
                    tone: this.statusIsError ? 'error' : 'success',
                    cardRadius: AppRadius.SURFACE
                  })
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }

            // 4. Orca Relay Status
            AppGroupedCard({ cardPadding: AppSpacing.LG }) {
              Column({ space: AppSpacing.XSM }) {
                Row({ space: AppSpacing.SM }) {
                  Text(t('hosts.network.relayStatus'))
                    .fontSize($r('app.float.orca_sectionheader_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_muted'))
                    .layoutWeight(1)
                  AppStatusPill({
                    label: this.currentHost()!.relay
                      ? t('hosts.tab.configured')
                      : t('hosts.tab.notConfigured'),
                    tone: this.currentHost()!.relay ? 'done' : 'muted'
                  })
                }
                .width('100%')

                if (this.currentHost()!.relay) {
                  Text(`Host ID: ${this.store.demoModeEnabled ? 'demo-relay-host' : this.currentHost()!.relay!.relayHostId}`)
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontFamily(AppTypography.MONO_FAMILY)
                    .fontColor($r('app.color.orca_foreground'))
                  Text(`Cell: ${this.store.displayEndpoint(this.currentHost()!.relay!.cellUrl, this.currentHost()!.id)} (epoch ${this.currentHost()!.relay!.assignmentEpoch})`)
                    .fontSize($r('app.float.orca_badge_size'))
                    .fontFamily(AppTypography.MONO_FAMILY)
                    .fontColor($r('app.color.orca_muted'))
                    .wordBreak(WordBreak.BREAK_ALL)
                  Text(`${t('hosts.networkSheet.resumeCredential')}: ${this.formatExpiry(this.resumeExpiresAt)}`)
                    .fontSize($r('app.float.orca_badge_size'))
                    .fontColor($r('app.color.orca_muted'))
                } else {
                  Text(t('hosts.networkSheet.relayHint'))
                    .fontSize($r('app.float.orca_meta_size'))
                    .lineHeight($r('app.float.orca_meta_line'))
                    .fontColor($r('app.color.orca_muted'))
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
          }
        }
        .padding({
          left: AppSpacing.LGX,
          right: AppSpacing.LGX,
          top: AppSpacing.MD,
          bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, AppSpacing.XL)
        })
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
      .scrollBar(appScrollBarState(this.windowMetrics.windowBreakpoint, this.windowMetrics.is2in1))
      .scrollBarWidth(appScrollBarWidth(this.windowMetrics.windowBreakpoint, this.windowMetrics.is2in1))
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Transparent)
  }
}
