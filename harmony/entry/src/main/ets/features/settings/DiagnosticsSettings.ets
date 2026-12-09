import { t } from '../../i18n/harmony-i18n';
import { redactConnectionLogText } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { APP_VERSION, HARMONY_API_VERSION, MOBILE_PROTOCOL, ORCA_BASELINE } from '../../protocol/build-info';
import { AppStore, connectionStateLabel } from '../../state/AppStore';
import { connectionPathLabel, connectionPreferenceLabel } from '../../transport/transport-types';
import {
  OrcaGroupedCard,
  OrcaPrimaryButton,
  OrcaSecondaryButton,
  OrcaStatusPill
} from '../../ui/OrcaPrimitives';
import {
  OrcaSpacing,
  OrcaTouch,
  OrcaTypography,
  contentMaxWidth,
  horizontalInset,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { PageHeaderBar, StatusDot } from '../../ui/StatusViews';

@Component
export struct DiagnosticsSettings {
  store: AppStore = new AppStore();
  @Prop rev: number = 0;
  onBack: () => void = () => {};

  @State private exporting: boolean = false;
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;
  @StorageProp('windowBreakpoint') private breakpoint: BreakpointType = 'sm';

  private buildReportText(): string {
    const lines: string[] = [
      `PodPilot Diagnostics`,
      `App Version: ${APP_VERSION}`,
      `Harmony API: ${HARMONY_API_VERSION}`,
      `Protocol: v${MOBILE_PROTOCOL}`,
      `Baseline: ${ORCA_BASELINE}`,
      `Paired Hosts: ${this.store.hosts.length}`,
      `Connected Hosts: ${this.store.connectedIds.length}`,
      `Push Status: ${this.store.kits?.push.getStatusNote() ?? 'N/A'}`,
      ''
    ];
    for (const host of this.store.hosts) {
      const state = this.store.hostStates.get(host.id) ?? 'disconnected';
      const path = this.store.hostPath(host.id);
      const caps = this.store.service?.capabilities.get(host.id) ?? [];
      lines.push(`Host: ${this.store.displayHostName(host.id, host.name)} (${this.store.demoModeEnabled ? 'demo-host' : host.id})`);
      lines.push(`  State: ${state}`);
      lines.push(`  Active Path: ${path ?? 'offline'}`);
      lines.push(`  Preference: ${host.connectionPreference ?? 'auto'}`);
      lines.push(`  Endpoint: ${this.store.displayEndpoint(host.endpoint, host.id)}`);
      if (host.vpnEndpoint) {
        lines.push(`  VPN / Tailscale Endpoint: ${this.store.displayEndpoint(host.vpnEndpoint, host.id)}`);
      }
      if (host.relay) {
        lines.push(`  Relay Host ID: ${this.store.demoModeEnabled ? 'demo-relay-host' : host.relay.relayHostId}`);
        lines.push(`  Relay Cell: ${this.store.displayEndpoint(host.relay.cellUrl, host.id)} (epoch ${host.relay.assignmentEpoch})`);
        lines.push(`  Relay Director: ${this.store.displayEndpoint(host.relay.directorUrl, host.id)}`);
      }
      lines.push(`  Capabilities (${caps.length}): ${caps.join(', ')}`);
    }
    return redactConnectionLogText(lines.join('\n'));
  }

  private async shareDiagnostics(): Promise<void> {
    if (!this.store.kits) {
      return;
    }
    const res = await this.store.kits.share.shareText({
      title: 'PodPilot Diagnostics',
      text: this.buildReportText()
    });
    if (!res.ok && res.message) {
      this.store.setBanner(res.message, true);
    }
  }

  private async exportDiagnosticsPdf(): Promise<void> {
    if (!this.store.kits || this.exporting) {
      return;
    }
    this.exporting = true;
    try {
      const res = await this.store.kits.pdf.exportAndSharePdf({
        title: 'PodPilot Diagnostics Report',
        subtitle: `${APP_VERSION} · API ${HARMONY_API_VERSION}`,
        fileName: 'podpilot-diagnostics.pdf',
        sections: [
          {
            heading: 'Runtime & Hosts',
            body: this.buildReportText()
          }
        ]
      });
      if (!res.ok) {
        this.store.setBanner(res.message, true);
      }
    } finally {
      this.exporting = false;
    }
  }

  build() {
    Column({ space: 0 }) {
      PageHeaderBar({
        title: t('settings.harmony.diagnostics.title'),
        onBack: () => this.onBack()
      })

      Scroll() {
        Column() {
          Column({ space: OrcaSpacing.LG }) {
            Column() {
              Text(t('settings.harmony.diagnostics.clientRuntime'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard() {
                Row() {
                  Text(t('settings.harmony.diagnostics.appVersion'))
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .layoutWeight(1)
                  Text(`${APP_VERSION} · API ${HARMONY_API_VERSION}`)
                    .fontSize($r('app.float.orca_rowsubtitle_size'))
                    .fontColor($r('app.color.orca_muted'))
                }
                .width('100%')
                .constraintSize({ minHeight: 52 })
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: 10, bottom: 10 })

                Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

                Row() {
                  Text(t('settings.harmony.diagnostics.protocolAndBaseline'))
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .layoutWeight(1)
                  Text(`v${MOBILE_PROTOCOL} · ${ORCA_BASELINE.slice(0, 8)}`)
                    .fontSize($r('app.float.orca_rowsubtitle_size'))
                    .fontFamily(OrcaTypography.MONO_FAMILY)
                    .fontColor($r('app.color.orca_muted'))
                }
                .width('100%')
                .constraintSize({ minHeight: 52 })
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: 10, bottom: 10 })
              }
            }
            .width('100%')

            Column() {
              Text(t('settings.harmony.diagnostics.pairedComputers'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard() {
                if (this.store.hosts.length === 0) {
                  Text(t('settings.harmony.diagnostics.noPairedComputers'))
                    .fontSize($r('app.float.orca_rowsubtitle_size'))
                    .fontColor($r('app.color.orca_muted'))
                    .width('100%')
                    .padding(OrcaSpacing.LG)
                } else {
                  ForEach(this.store.hosts, (host: PairedHost, idx: number) => {
                    if (idx > 0) {
                      Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
                    }
                    Column({ space: OrcaSpacing.XS }) {
                      Row({ space: 10 }) {
                        StatusDot({
                          state: this.store.connectedIds.includes(host.id) ? 'connected' : 'inactive',
                          dotSize: 8
                        })
                        Column({ space: OrcaSpacing.XXS }) {
                          Text(this.store.displayHostName(host.id, host.name))
                            .fontSize($r('app.float.orca_rowtitle_size'))
                            .fontWeight(FontWeight.Medium)
                            .fontColor($r('app.color.orca_foreground'))
                          Text(`${connectionStateLabel(this.store.hostStates.get(host.id) ?? 'disconnected', this.store.language)} · ${connectionPathLabel(this.store.hostPath(host.id), this.store.language)}`)
                            .fontSize($r('app.float.orca_rowsubtitle_size'))
                            .fontColor($r('app.color.orca_muted'))
                        }
                        .layoutWeight(1)
                        .alignItems(HorizontalAlign.Start)

                        OrcaStatusPill({
                          label: `${(this.store.service?.capabilities.get(host.id) ?? []).length} caps`,
                          tone: this.store.connectedIds.includes(host.id) ? 'accent' : 'muted'
                        })
                      }
                      .width('100%')

                      Text(`${t('settings.harmony.diagnostics.mode')}: ${connectionPreferenceLabel(host.connectionPreference ?? 'auto', this.store.language)}`)
                        .fontSize($r('app.float.orca_badge_size'))
                        .fontColor($r('app.color.orca_muted'))
                        .padding({ left: 18 })
                      if (host.vpnEndpoint) {
                        Text(`VPN / Tailscale: ${this.store.displayEndpoint(host.vpnEndpoint, host.id)}`)
                          .fontSize($r('app.float.orca_badge_size'))
                          .fontFamily(OrcaTypography.MONO_FAMILY)
                          .fontColor($r('app.color.orca_muted'))
                          .padding({ left: 18 })
                          .wordBreak(WordBreak.BREAK_ALL)
                      }
                      if (host.relay) {
                        Text(`Relay: ${this.store.demoModeEnabled ? 'demo-relay-host' : host.relay.relayHostId} · ${this.store.displayEndpoint(host.relay.cellUrl, host.id)} (ep ${host.relay.assignmentEpoch})`)
                          .fontSize($r('app.float.orca_badge_size'))
                          .fontFamily(OrcaTypography.MONO_FAMILY)
                          .fontColor($r('app.color.orca_muted'))
                          .padding({ left: 18 })
                          .wordBreak(WordBreak.BREAK_ALL)
                      }
                    }
                    .width('100%')
                    .alignItems(HorizontalAlign.Start)
                    .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: OrcaSpacing.MD })
                    .hoverEffect(HoverEffect.Highlight)
                    .accessibilityGroup(true)
                  }, (host: PairedHost) => host.id)
                }
              }
            }
            .width('100%')

            Column() {
              Text(t('settings.harmony.diagnostics.troubleshootingTitle'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard({ cardPadding: OrcaSpacing.LG }) {
                Text(t('settings.harmony.diagnostics.troubleshootingBody'))
                  .fontSize($r('app.float.orca_rowsubtitle_size'))
                  .lineHeight(19)
                  .fontColor($r('app.color.orca_muted'))
                  .width('100%')
              }
            }
            .width('100%')

            if (this.store.kits) {
              Row({ space: 10 }) {
                Column() {
                  OrcaPrimaryButton({
                    label: t('settings.harmony.diagnostics.shareReport'),
                    leadingSymbol: $r('sys.symbol.share'),
                    buttonHeight: OrcaTouch.ICON_BUTTON,
                    onTap: () => {
                      void this.shareDiagnostics();
                    }
                  })
                }
                .layoutWeight(1)

                Column() {
                  OrcaSecondaryButton({
                    label: this.exporting
                      ? t('settings.harmony.diagnostics.exporting')
                      : t('settings.harmony.diagnostics.exportPdf'),
                    leadingSymbol: $r('sys.symbol.doc_text'),
                    buttonHeight: OrcaTouch.ICON_BUTTON,
                    isEnabled: !this.exporting,
                    onTap: () => {
                      void this.exportDiagnosticsPdf();
                    }
                  })
                }
                .layoutWeight(1)
              }
              .width('100%')
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
          .padding({
            left: horizontalInset(this.breakpoint),
            right: horizontalInset(this.breakpoint),
            top: OrcaSpacing.SM,
            bottom: safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.XL)
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
  }
}
