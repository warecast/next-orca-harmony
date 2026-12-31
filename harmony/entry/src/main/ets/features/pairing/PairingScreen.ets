import { common } from '@kit.AbilityKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { BackendKind } from '../../backends/core/backend-types';
import { BackendPlugin } from '../../backends/core/backend-plugin-runtime';
import { ShellStore } from '../../state/ShellStore';
import { BreakpointType, ROUTE_SETTINGS_TAILSCALE } from '../../navigation/Routes';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { embeddedTailscaleService } from '../../tailscale/embedded-tailscale-service';
import { createInitialTailscaleSnapshot, TailscaleStateSnapshot } from '../../tailscale/tailscale-types';
import { AppIcons } from '../../ui/AppIcons';
import { AppInlineBanner } from '../../ui/AppFormRows';
import { resolveProtocolVisualMeta, TAILSCALE_ICON_IMAGE } from '../../ui/AppProtocolMeta';
import { AppGroupedCard, AppPrimaryButton, AppTextArea } from '../../ui/AppPrimitives';
import { AppSettingsDivider, SETTINGS_DIVIDER_INSET_ICON } from '../../ui/AppSettingsShell';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  contentMaxWidth,
  horizontalInset,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { PageHeaderBar } from '../../ui/StatusViews';
import { SettingsRowItem } from '../../ui/SwipeRows';
import { t } from '../../i18n/harmony-i18n';
import { buildI18nParams } from '../../state/SettingsState';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct PairingScreen {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};
  @Event onOfferReady: () => void = () => {};
  @Param shell: ShellStore = new ShellStore();
  @Event onOpenTailscaleSettings: (() => void) | undefined = undefined;
  @Event onOpenProtocolPair: ((backend: BackendKind) => void) | undefined = undefined;

  @Local private code: string = '';
  @Local private errorText: string = '';
  @Local private tailscaleSnap: TailscaleStateSnapshot = createInitialTailscaleSnapshot();

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  private unsubscribeTailscale: (() => void) | null = null;

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  aboutToAppear(): void {
    this.code = this.store.pairingCode;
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

  private openTailscaleSettings(): void {
    if (this.onOpenTailscaleSettings) {
      this.onOpenTailscaleSettings();
      return;
    }
    this.store.openRoute({ kind: 'settings', route: ROUTE_SETTINGS_TAILSCALE });
  }


  private async scanQr(): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (this.store.kits) {
      const res = await this.store.kits.scan.scanQrCode(ctx);
      if (res.ok && res.text) {
        this.code = res.text;
        this.store.pairingCode = res.text;
        if (this.store.acceptPairingCode(res.text)) {
          this.errorText = '';
          this.onOfferReady();
        } else {
          this.errorText = t('platform.state.invalidPairingCode');
        }
      } else if (!res.cancelled) {
        const msg = res.message || t('home.pairing.scanFailed');
        this.errorText = msg;
        this.store.setBanner(msg, true);
      }
      return;
    }
    try {
      const result = await scanBarcode.startScanForResult(ctx, {
        scanTypes: [scanCore.ScanType.QR_CODE]
      });
      this.code = result.originalValue;
      this.store.pairingCode = result.originalValue;
      if (this.store.acceptPairingCode(result.originalValue)) {
        this.errorText = '';
        this.onOfferReady();
      } else {
        this.errorText = t('platform.state.invalidPairingCode');
      }
    } catch {
      const msg = t('home.harmony.scanFailed');
      this.errorText = msg;
      this.store.setBanner(msg, true);
    }
  }

  private async pasteFromClipboard(): Promise<void> {
    this.store.kits?.haptics.impact('light');
    if (this.store.kits) {
      const result = await this.store.kits.pasteboard.readTextDetailed();
      if (!result.ok) {
        const msg = result.denied
          ? t('home.pairing.clipboardDeniedManual')
          : (result.error || t('home.pairing.clipboardReadFailed'));
        this.store.setBanner(msg, true);
        return;
      }
      const trimmed = result.text.trim();
      if (trimmed.length > 0) {
        this.code = trimmed;
        this.store.pairingCode = this.code;
        this.errorText = '';
      } else {
        this.store.setBanner(t('home.pairing.clipboardEmpty'), false);
      }
      return;
    }

    // Fallback when kits facade is unavailable: read directly under PasteButton temporary auth.
    try {
      const board = pasteboard.getSystemPasteboard();
      const hasData = await board.hasData();
      if (!hasData) {
        this.store.setBanner(t('home.pairing.clipboardEmpty'), false);
        return;
      }
      const data = await board.getData();
      const trimmed = (data.getPrimaryText() ?? '').trim();
      if (trimmed.length > 0) {
        this.code = trimmed;
        this.store.pairingCode = this.code;
        this.errorText = '';
      } else {
        this.store.setBanner(t('home.pairing.clipboardEmpty'), false);
      }
    } catch (err) {
      const bizErr = err as BusinessError;
      const code = bizErr?.code ?? 0;
      const message = bizErr?.message ?? String(err);
      const denied = code === 201 || code === 12900003 || message.toLowerCase().includes('permission');
      this.store.setBanner(
        denied ? t('home.pairing.clipboardDeniedManual') : (message || t('home.pairing.clipboardReadFailed')),
        true
      );
    }
  }

  build() {
    Column({ space: 0 }) {
      PageHeaderBar({
        title: t('home.computers.pairComputer'),
        subtitle: t('home.pairing.subtitle'),
        backA11y: t('common.back'),
        onBack: () => this.onBack()
      })

      Scroll() {
        Column() {
          Column({ space: AppSpacing.LG }) {
            if (this.errorText.length > 0) {
              AppInlineBanner({
                message: this.errorText,
                tone: 'error',
                cardRadius: AppRadius.SURFACE
              })
            }

            AppPrimaryButton({
              label: t('app.pairScan.scanCode'),
              leadingSymbol: $r('sys.symbol.qrcode'),
              onTap: () => {
                void this.scanQr();
              }
            })

            if (this.onOpenProtocolPair && this.shell.listEnabledPlugins().some((p: BackendPlugin) => p.descriptor.kind !== 'orca' && !!p.getSshPairConfig)) {
              AppGroupedCard() {
                ForEach(
                  this.shell.listEnabledPlugins().filter((p: BackendPlugin) => p.descriptor.kind !== 'orca' && !!p.getSshPairConfig),
                  (plugin: BackendPlugin, idx: number) => {
                    Column() {
                      if (idx > 0) {
                        AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
                      }
                      SettingsRowItem({
                        title: plugin.descriptor.kind === 'herdr'
                          ? t('herdr.pair.entryTitle')
                          : (plugin.descriptor.kind === 'tmux'
                            ? t('tmux.pair.entryTitle')
                            : (plugin.descriptor.kind === 'ssh'
                              ? t('ssh.pair.entryTitle')
                              : (plugin.descriptor.kind === 'rex' ? t('rex.pair.entryTitle') : plugin.descriptor.displayName))),
                        subtitle: plugin.descriptor.kind === 'herdr'
                          ? t('herdr.pair.entrySubtitle')
                          : (plugin.descriptor.kind === 'tmux'
                            ? t('tmux.pair.entrySubtitle')
                            : (plugin.descriptor.kind === 'ssh'
                              ? t('ssh.pair.entrySubtitle')
                              : (plugin.descriptor.kind === 'rex' ? t('rex.pair.entrySubtitle') : plugin.descriptor.transport.toUpperCase()))),
                        trailingValue: plugin.descriptor.transport.toUpperCase(),
                        leadingSymbol: resolveProtocolVisualMeta(plugin.descriptor.kind).symbol,
                        leadingImage: resolveProtocolVisualMeta(plugin.descriptor.kind).image ?? null,
                        leadingSymbolColor: appAccent.accent,
                        leadingVariant: 'tinted',
                        grouped: true,
                        onTap: () => {
                          if (this.onOpenProtocolPair) {
                            this.onOpenProtocolPair(plugin.descriptor.kind);
                          }
                        }
                      })
                    }
                  },
                  (plugin: BackendPlugin) => `pair-plugin:${plugin.descriptor.kind}`
                )
              }
            }

            Column({ space: 10 }) {
              Row({ space: 10 }) {
                Text(t('home.pairing.pasteTitle'))
                  .fontSize($r('app.float.orca_rowtitle_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_foreground'))
                  .layoutWeight(1)
                PasteButton({
                  icon: PasteIconStyle.LINES,
                  text: PasteDescription.PASTE,
                  buttonType: ButtonType.Capsule
                })
                  .height(AppTouch.ICON_BUTTON)
                  .fontSize($r('app.float.orca_buttoncompact_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_foreground'))
                  .iconColor($r('app.color.orca_foreground'))
                  .backgroundColor($r('app.color.orca_composer_control'))
                  .borderWidth(0.5)
                  .borderColor($r('app.color.orca_border'))
                  .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                    if (result === PasteButtonOnClickResult.SUCCESS) {
                      void this.pasteFromClipboard();
                    } else {
                      this.store.setBanner(t('home.pairing.clipboardDeniedManual'), true);
                    }
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              AppTextArea({
                value: this.code,
                placeholder: t('home.pairing.pastePlaceholder'),
                areaHeight: 148,
                fieldRadius: AppRadius.SURFACE,
                fieldBg: $r('app.color.orca_card'),
                onChange: (value: string) => {
                  this.code = value;
                  this.store.pairingCode = value;
                  if (this.errorText.length > 0) {
                    this.errorText = '';
                  }
                }
              })
            }
            .width('100%')
            .margin({ top: AppSpacing.XS })

            AppPrimaryButton({
              label: t('common.continue'),
              isEnabled: this.code.trim().length > 0,
              onTap: () => {
                if (this.store.acceptPairingCode(this.code)) {
                  this.errorText = '';
                  this.onOfferReady();
                } else {
                  this.errorText = t('platform.state.invalidPairingCode');
                }
              }
            })

            AppGroupedCard() {
              SettingsRowItem({
                title: t('home.pairing.tailnetTitle'),
                subtitle: this.tailscaleSnap.state === 'running'
                  ? (this.tailscaleSnap.selfIp
                    ? t('home.pairing.tailnetConnectedWithIp', buildI18nParams('ip', this.store.displayIp(this.tailscaleSnap.selfIp)))
                    : t('home.pairing.tailnetConnected'))
                  : t('home.pairing.tailnetSignInFirst'),
                trailingValue: this.tailscaleSnap.state === 'running'
                  ? (this.store.displayIp(this.tailscaleSnap.selfIp) || t('home.pairing.connected'))
                  : t('home.pairing.setUp'),
                leadingImage: TAILSCALE_ICON_IMAGE,
                leadingSymbolColor: appAccent.accent,
                grouped: true,
                onTap: () => this.openTailscaleSettings()
              })
            }

            AppGroupedCard({ cardPadding: AppSpacing.LG }) {
              Column({ space: AppSpacing.XSM }) {
                Row({ space: AppSpacing.SM }) {
                  SymbolGlyph($r('sys.symbol.info_circle'))
                    .fontSize(AppIconSize.MD)
                    .fontColor([appAccent.accent])
                  Text(t('home.pairing.howToTitle'))
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Text(t('home.pairing.howToBody'))
                  .fontSize($r('app.float.orca_footnote_size'))
                  .lineHeight(20)
                  .fontColor($r('app.color.orca_muted'))
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
          .padding({
            left: horizontalInset(this.effectiveBreakpoint()),
            right: horizontalInset(this.effectiveBreakpoint()),
            top: AppSpacing.SM,
            bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, AppSpacing.XL)
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
      .scrollBar(appScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
  }
}
