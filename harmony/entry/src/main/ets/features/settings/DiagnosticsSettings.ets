import { common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { notificationManager } from '@kit.NotificationKit';
import { t } from '../../i18n/harmony-i18n';
import { redactConnectionLogText } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { LiveViewSupportIssue } from '../../platform/contracts';
import { diagnosticLogService } from '../../platform/diagnostic-log-service';
import {
  APP_VERSION,
  APP_VERSION_CODE,
  BUILD_MODE_NAME,
  HARMONY_API_VERSION,
  MOBILE_PROTOCOL,
  ORCA_BASELINE
} from '../../protocol/build-info';
import { AppStore, connectionStateLabel } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { isDemoModeEffective } from '../../state/demo-mode-mask';
import { connectionPathLabel, connectionPreferenceLabel } from '../../transport/transport-types';
import { showHarmonySnackBar, showToastMessage } from '../../ui/Feedback';
import { OrcaToggleRow } from '../../ui/OrcaFormRows';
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
import { SettingsRowItem } from '../../ui/SwipeRows';

@Component
export struct DiagnosticsSettings {
  store: AppStore = new AppStore();
  @Prop rev: number = 0;
  onBack: () => void = () => {};

  @State private exporting: boolean = false;
  @State private exportingLogs: boolean = false;
  @State private logLineCount: number = 0;
  @State private faultCount: number = 0;
  @State private pushNote: string = '';
  @State private pushTokenPreview: string = '';
  @State private liveViewSupported: boolean = false;
  @State private liveViewSupportIssue: LiveViewSupportIssue = 'none';
  @StorageProp('appForeground') @Watch('onForegroundChange') private appForeground: boolean = true;
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;
  @StorageProp('windowBreakpoint') private breakpoint: BreakpointType = 'sm';

  aboutToAppear(): void {
    this.liveViewSupported = this.store.liveViewSupported;
    this.liveViewSupportIssue = this.store.liveViewSupportIssue;
    this.refreshLogStats();
    if (this.store.kits) {
      this.pushNote = this.store.kits.push.getStatusNote();
      this.pushTokenPreview = this.formatPushTokenPreview(this.store.kits.push.getCachedToken());
      void this.refreshSupportState();
    }
  }

  private onForegroundChange(): void {
    if (this.appForeground) {
      this.refreshLogStats();
      void this.refreshSupportState();
    }
  }

  private refreshLogStats(): void {
    const stats = diagnosticLogService.getStats();
    this.logLineCount = stats.logLineCount;
    this.faultCount = stats.faultCount;
  }

  private async refreshSupportState(): Promise<void> {
    const supported = await this.store.refreshLiveViewSupport();
    this.liveViewSupported = supported;
    this.liveViewSupportIssue = this.store.liveViewSupportIssue;
  }

  private liveViewSubtitle(): string {
    if (this.liveViewSupported) {
      return t('settings.harmony.notifications.liveViewDescAvailable');
    }
    if (this.liveViewSupportIssue === 'no-entitlement') {
      return t('settings.harmony.notifications.liveViewNoEntitlementDesc');
    }
    return t('settings.harmony.notifications.liveViewSystemOffDesc');
  }

  private liveViewCapabilityLabel(): string {
    if (this.liveViewSupported) {
      return t('settings.harmony.notifications.supported');
    }
    if (this.liveViewSupportIssue === 'no-entitlement') {
      return t('settings.harmony.notifications.liveViewEntitlementMissing');
    }
    return t('settings.harmony.notifications.liveViewSystemDisabled');
  }

  private openSystemNotificationSettings(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    notificationManager.openNotificationSettings(ctx)
      .catch((error: Error) => {
        showHarmonySnackBar(this.getUIContext(), error.message, true);
      });
  }

  private formatPushTokenPreview(token: string): string {
    const trimmed = token.trim();
    if (trimmed.length === 0) {
      return '';
    }
    if (trimmed.length <= 16) {
      return trimmed;
    }
    return `${trimmed.slice(0, 8)}...${trimmed.slice(-6)}`;
  }

  private async copyDevicePushToken(): Promise<void> {
    if (!this.store.kits) {
      return;
    }
    let token = this.store.kits.push.getCachedToken().trim();
    if (token.length === 0) {
      const initResult = await this.store.kits.push.initialize();
      this.pushNote = initResult.statusNote;
      token = initResult.token.trim();
    }
    this.pushTokenPreview = this.formatPushTokenPreview(token);
    if (token.length === 0) {
      showToastMessage(
        this.pushNote || t('settings.harmony.diagnostics.pushTokenUnavailable'),
        2800,
        this.getUIContext()
      );
      return;
    }
    const copied = await this.store.kits.pasteboard.copyText(token);
    showToastMessage(
      copied
        ? t('settings.harmony.diagnostics.pushTokenCopied')
        : t('settings.harmony.diagnostics.pushTokenCopyFailed'),
      2400,
      this.getUIContext()
    );
  }

  private async triggerTestLiveView(): Promise<void> {
    if (!this.store.kits) {
      return;
    }
    const result = await this.store.kits.liveView.upsertAgentStatus({
      liveViewId: 402601,
      hostId: 'test',
      hostName: 'Test',
      worktreeId: 'test',
      paneKey: 'test',
      agentName: 'Orca',
      agentType: 'claude',
      title: t('settings.harmony.diagnostics.testLiveViewTitle'),
      statusText: t('platform.state.liveViewInProgress'),
      phase: 'running',
      startedAtMs: Date.now(),
      sound: false
    });
    await this.refreshSupportState();
    const msg = result.ok
      ? `OK: ${result.message}`
      : `ERR ${result.code ?? -1}: ${result.message}`;
    showToastMessage(msg, 3500, this.getUIContext());
  }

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
      `Live View: ${this.store.liveViewEnabled ? 'enabled' : 'disabled'} (${this.liveViewSupported ? 'supported' : this.liveViewSupportIssue})`,
      ''
    ];
    const demoMasked = isDemoModeEffective(this.store.demoModeEnabled);
    for (const host of this.store.hosts) {
      const state = this.store.hostStates.get(host.id) ?? 'disconnected';
      const path = this.store.hostPath(host.id);
      const caps = this.store.service?.capabilities.get(host.id) ?? [];
      lines.push(`Host: ${this.store.displayHostName(host.id, host.name)} (${demoMasked ? 'demo-host' : host.id})`);
      lines.push(`  State: ${state}`);
      lines.push(`  Active Path: ${path ?? 'offline'}`);
      lines.push(`  Preference: ${host.connectionPreference ?? 'auto'}`);
      lines.push(`  Endpoint: ${this.store.displayEndpoint(host.endpoint, host.id)}`);
      if (host.vpnEndpoint) {
        lines.push(`  VPN / Tailscale Endpoint: ${this.store.displayEndpoint(host.vpnEndpoint, host.id)}`);
      }
      if (host.relay) {
        lines.push(`  Relay Host ID: ${demoMasked ? 'demo-relay-host' : host.relay.relayHostId}`);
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
      text: diagnosticLogService.buildDiagnosticBundle(this.buildReportText())
    });
    if (!res.ok && res.message) {
      this.store.setBanner(res.message, true);
    }
  }

  private async exportAndShareLogs(): Promise<void> {
    if (!this.store.kits || this.exportingLogs) {
      return;
    }
    this.exportingLogs = true;
    try {
      const exported = await diagnosticLogService.exportLogFile(this.buildReportText());
      this.refreshLogStats();
      if (!exported.ok) {
        showToastMessage(
          t('settings.harmony.diagnostics.exportLogFailed', buildI18nParams('message', exported.message)),
          2800,
          this.getUIContext()
        );
        return;
      }
      const shareRes = await this.store.kits.share.shareFile({
        title: exported.message,
        description: 'PodPilot Diagnostics Log Bundle',
        fileUri: exported.fileUri,
        mimeType: 'text/plain'
      });
      if (!shareRes.ok && shareRes.message) {
        this.store.setBanner(shareRes.message, true);
      }
    } finally {
      this.exportingLogs = false;
    }
  }

  private buildFeedbackIssueBody(): string {
    return [
      '### 问题描述 / Issue Description',
      '请描述遇到的问题、复现步骤与预期表现：',
      '',
      '### 运行环境 / Environment',
      `- App: PodPilot ${APP_VERSION} (${APP_VERSION_CODE}) [${BUILD_MODE_NAME}]`,
      `- Device: ${deviceInfo.brand} ${deviceInfo.marketName} (${deviceInfo.productModel})`,
      `- OS: ${deviceInfo.osFullName} (SDK API ${deviceInfo.sdkApiVersion})`,
      `- Connected Hosts: ${this.store.connectedIds.length} / ${this.store.hosts.length}`,
      `- Captured Faults: ${this.faultCount} | Buffered Log Lines: ${this.logLineCount}`,
      '',
      '### 诊断日志 / Diagnostic Log',
      '（请将应用内导出的 `podpilot-diagnostics-*.log` 文件拖拽附带在此处）'
    ].join('\n');
  }

  private async submitFeedbackIssue(): Promise<void> {
    const title = encodeURIComponent(`[Beta ${APP_VERSION}] `);
    const body = encodeURIComponent(this.buildFeedbackIssueBody());
    const url = `https://github.com/warecast/next-orca-harmony/issues/new?title=${title}&body=${body}`;
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await ctx.startAbility({
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: url
      });
    } catch {
      if (this.store.kits) {
        await this.store.kits.pasteboard.copyText(this.buildFeedbackIssueBody());
      }
      showToastMessage(
        t('settings.harmony.diagnostics.feedbackFallbackCopied'),
        2800,
        this.getUIContext()
      );
    }
  }

  private async clearCollectedLogs(): Promise<void> {
    await diagnosticLogService.clearLogs();
    this.refreshLogStats();
    showToastMessage(t('settings.harmony.diagnostics.logsCleared'), 2000, this.getUIContext());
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
            heading: 'Runtime, Faults & Recent Logs',
            body: diagnosticLogService.buildDiagnosticBundle(this.buildReportText())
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
              Text(t('settings.harmony.diagnostics.feedbackAndLogsTitle'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard() {
                Column({ space: OrcaSpacing.XS }) {
                  Text(t('settings.harmony.diagnostics.feedbackAndLogsDesc'))
                    .fontSize($r('app.float.orca_rowsubtitle_size'))
                    .lineHeight(19)
                    .fontColor($r('app.color.orca_muted'))
                    .width('100%')
                  Text(t('settings.harmony.diagnostics.collectedLogsSummary', buildI18nParams('lines', this.logLineCount, 'faults', this.faultCount)))
                    .fontSize($r('app.float.orca_badge_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .width('100%')
                }
                .width('100%')
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: OrcaSpacing.MD })

                Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

                SettingsRowItem({
                  title: this.exportingLogs
                    ? t('settings.harmony.diagnostics.exporting')
                    : t('settings.harmony.diagnostics.exportShareLogTitle'),
                  subtitle: t('settings.harmony.diagnostics.exportShareLogSubtitle'),
                  leadingSymbol: $r('sys.symbol.doc_text_on_doc_text'),
                  leadingSymbolColor: $r('app.color.orca_blue'),
                  grouped: true,
                  onTap: () => {
                    void this.exportAndShareLogs();
                  }
                })

                Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

                SettingsRowItem({
                  title: t('settings.harmony.diagnostics.submitFeedbackTitle'),
                  subtitle: t('settings.harmony.diagnostics.submitFeedbackSubtitle'),
                  leadingSymbol: $r('sys.symbol.ellipsis_bubble'),
                  leadingSymbolColor: $r('app.color.orca_done'),
                  grouped: true,
                  onTap: () => {
                    void this.submitFeedbackIssue();
                  }
                })

                Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

                SettingsRowItem({
                  title: t('settings.harmony.diagnostics.clearLogsTitle'),
                  subtitle: t('settings.harmony.diagnostics.clearLogsSubtitle'),
                  leadingSymbol: $r('sys.symbol.trash'),
                  leadingSymbolColor: $r('app.color.orca_muted'),
                  grouped: true,
                  onTap: () => {
                    void this.clearCollectedLogs();
                  }
                })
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
                        Text(`Relay: ${isDemoModeEffective(this.store.demoModeEnabled) ? 'demo-relay-host' : host.relay.relayHostId} · ${this.store.displayEndpoint(host.relay.cellUrl, host.id)} (ep ${host.relay.assignmentEpoch})`)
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
              Text(t('settings.harmony.diagnostics.liveViewLabTitle'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard() {
                Text(t('settings.harmony.diagnostics.liveViewLabNotice'))
                  .fontSize($r('app.float.orca_rowsubtitle_size'))
                  .lineHeight(19)
                  .fontColor($r('app.color.orca_muted'))
                  .width('100%')
                  .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: OrcaSpacing.MD })

                Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

                OrcaToggleRow({
                  title: t('settings.harmony.notifications.liveViewTitle'),
                  subtitle: this.liveViewSubtitle(),
                  isOn: this.store.liveViewEnabled,
                  grouped: true,
                  showDivider: true,
                  onChange: (checked: boolean) => {
                    this.store.setLiveViewEnabled(checked);
                    void this.refreshSupportState();
                    showToastMessage(
                      checked
                        ? t('settings.harmony.notifications.liveViewEnabled')
                        : t('settings.harmony.notifications.liveViewDisabled'),
                      1800,
                      this.getUIContext()
                    );
                  }
                })

                Row({ space: OrcaSpacing.SM }) {
                  Text(t('settings.harmony.notifications.liveViewCapability'))
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .layoutWeight(1)
                  OrcaStatusPill({
                    label: this.liveViewCapabilityLabel(),
                    tone: this.liveViewSupported ? 'done' : 'muted'
                  })
                }
                .width('100%')
                .constraintSize({ minHeight: 56 })
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: OrcaSpacing.MD })
                .accessibilityGroup(true)

                if (this.store.liveViewEnabled && !this.liveViewSupported && this.liveViewSupportIssue !== 'no-entitlement') {
                  Divider()
                    .color($r('app.color.orca_separator'))
                    .strokeWidth(0.5)
                    .margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

                  SettingsRowItem({
                    title: t('settings.harmony.notifications.liveViewOpenSystemSettings'),
                    subtitle: t('settings.harmony.notifications.liveViewOpenSystemSettingsHint'),
                    leadingSymbol: $r('sys.symbol.gearshape'),
                    leadingSymbolColor: $r('app.color.orca_question'),
                    grouped: true,
                    onTap: () => this.openSystemNotificationSettings()
                  })
                }

                Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

                SettingsRowItem({
                  title: t('settings.harmony.diagnostics.copyPushTokenTitle'),
                  subtitle: this.pushTokenPreview
                    ? t('settings.harmony.diagnostics.copyPushTokenSubtitleWithValue', buildI18nParams('token', this.pushTokenPreview))
                    : t('settings.harmony.diagnostics.copyPushTokenSubtitleEmpty'),
                  leadingSymbol: $r('sys.symbol.doc_text_on_doc_text'),
                  leadingSymbolColor: $r('app.color.orca_blue'),
                  grouped: true,
                  onTap: () => {
                    void this.copyDevicePushToken();
                  }
                })

                if (this.store.liveViewEnabled) {
                  Divider()
                    .color($r('app.color.orca_separator'))
                    .strokeWidth(0.5)
                    .margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

                  SettingsRowItem({
                    title: t('settings.harmony.diagnostics.sendTestLiveViewTitle'),
                    subtitle: t('settings.harmony.diagnostics.sendTestLiveViewSubtitle'),
                    leadingSymbol: $r('sys.symbol.play_circle'),
                    leadingSymbolColor: $r('app.color.orca_blue'),
                    grouped: true,
                    onTap: () => {
                      void this.triggerTestLiveView();
                    }
                  })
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
