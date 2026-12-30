import { LengthMetrics } from '@kit.ArkUI';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import { hostFingerprint } from '../../security/byte-codec';
import { AppStore, HostSummary, connectionStateLabel } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { connectionPathLabel, connectionPreferenceLabel } from '../../transport/transport-types';
import { OrcaInlineBanner } from '../../ui/OrcaFormRows';
import { orcaContextMenuOptions } from '../../ui/OrcaMotion';
import { OrcaStatusPill } from '../../ui/OrcaPrimitives';
import { OrcaActivityPill } from '../../ui/OrcaStatusIndicator';
import {
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTouch,
  OrcaTypography,
  responsiveCardPadding
} from '../../ui/OrcaTheme';
import { StatusDot } from '../../ui/StatusViews';
import {
  hostLiveState,
  hostOfflineDiagnosticText,
  hostStatusDotState
} from './host-device-actions';
import { appAccent } from '../../ui/AppAccentTheme';

const EMPTY_PAIRED_HOST: PairedHost = {
  id: '',
  name: '',
  endpoint: '',
  publicKeyB64: '',
  fingerprint: ''
};

const EMPTY_HOST_SUMMARY: HostSummary = {
  hostId: '',
  hostName: '',
  connected: false,
  state: 'disconnected',
  offlineSince: 0,
  worktreeCount: 0,
  activeAgentCount: 0,
  worktreeSummary: '',
  machineLine: '',
  needsYouCount: 0
};

@Builder
export function buildHostDeviceOverflowMenu(
  connected: boolean,
  showCopyAction: boolean,
  onOpenNetwork: () => void,
  onReconnect: () => void,
  onCopyEndpoint: () => void,
  onDisconnect: () => void,
  onDiagnostics: () => void,
  onRemove: () => void,
  onOpenHost?: () => void
) {
  Menu() {
    if (onOpenHost) {
      MenuItem({ content: t('hosts.tab.openHost') })
        .onClick(() => onOpenHost())
    }
    MenuItem({ content: t('hosts.devices.connectionSettings') })
      .onClick(() => onOpenNetwork())
    MenuItem({ content: t('hosts.devices.reconnect') })
      .onClick(() => onReconnect())
    if (showCopyAction) {
      MenuItem({ content: t('hosts.tab.copyEndpoint') })
        .onClick(() => onCopyEndpoint())
    }
    if (connected) {
      MenuItem({ content: t('hosts.tab.disconnect') })
        .onClick(() => onDisconnect())
    }
    MenuItem({ content: t('hosts.tab.diagnostics') })
      .onClick(() => onDiagnostics())
    MenuItem({ content: t('home.screen.removeComputerTitle') })
      .contentFontColor($r('app.color.orca_destructive'))
      .onClick(() => onRemove())
  }
}

@ComponentV2
export struct HostDeviceCardUpper {
  @Param store: AppStore = new AppStore();
  @Param host: PairedHost = EMPTY_PAIRED_HOST;
  @Param summary: HostSummary = EMPTY_HOST_SUMMARY;
  @Param reconnecting: boolean = false;
  @Param showCopyAction: boolean = false;
  @Param breakpoint: BreakpointType = 'sm';

  @Event onOpenHost: () => void = () => {};
  @Event onOpenNetwork: () => void = () => {};
  @Event onReconnect: () => void = () => {};
  @Event onDisconnect: () => void = () => {};
  @Event onDiagnostics: () => void = () => {};
  @Event onRemove: () => void = () => {};
  @Event onCopyEndpoint: () => void = () => {};

  @Computed
  private get effectiveSummary(): HostSummary {
    return this.host.id ? this.store.hostSummary(this.host) : this.summary;
  }

  private activeEndpointLine(): string {
    const activePath = this.store.hostPath(this.host.id);
    if (activePath === 'tailscale' && this.host.vpnEndpoint) {
      return `${t('hosts.networkSheet.privateMeshLabel')}: ${this.store.displayEndpoint(this.host.vpnEndpoint, this.host.id)}`;
    }
    if (activePath === 'relay' && this.host.relay) {
      return `Orca Relay: ${this.store.displayEndpoint(this.host.relay.cellUrl, this.host.id)}`;
    }
    return `${t('hosts.tab.primary')}: ${this.store.displayEndpoint(this.host.endpoint, this.host.id)}`;
  }

  private hostKeyFingerprint(): string {
    if (this.store.demoModeEnabled) {
      return '•••• •••• •••• ••••';
    }
    if (this.host.publicKeyB64) {
      try {
        return hostFingerprint(this.host.publicKeyB64);
      } catch {
        // Fall back to persisted fingerprint if publicKeyB64 is malformed
      }
    }
    return this.host.fingerprint ?? '';
  }

  @Builder
  private overflowMenu() {
    buildHostDeviceOverflowMenu(
      this.effectiveSummary.connected,
      this.showCopyAction,
      () => this.onOpenNetwork(),
      () => this.onReconnect(),
      () => this.onCopyEndpoint(),
      () => this.onDisconnect(),
      () => this.onDiagnostics(),
      () => this.onRemove(),
      () => this.onOpenHost()
    );
  }

  build() {
    Column({ space: OrcaSpacing.MD }) {
      // Header row: icon + name + overflow menu
      Row({ space: OrcaSpacing.MD }) {
        Row({ space: OrcaSpacing.MD }) {
          Stack({ alignContent: Alignment.BottomEnd }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.desktop'))
                .fontSize(OrcaIconSize.XL)
                .fontColor([this.effectiveSummary.connected ? appAccent.accent : $r('app.color.orca_muted')])
            }
            .width(40)
            .height(40)
            .borderRadius(14)
            .backgroundColor(this.effectiveSummary.connected ? appAccent.tokenBg : $r('app.color.orca_accent'))
            .border(this.effectiveSummary.connected ? { width: 0.5, color: appAccent.cardBorder } : { width: 0 })

            Stack({ alignContent: Alignment.Center }) {
              StatusDot({
                state: hostStatusDotState(this.effectiveSummary, this.reconnecting),
                dotSize: 8
              })
            }
            .width(14)
            .height(14)
            .borderRadius(7)
            .backgroundColor(appAccent.cardBg)
            .translate({ x: 3, y: 3 })
          }
          .width(40)
          .height(40)

          Column({ space: 3 }) {
            Text(this.store.displayHostName(this.host.id, this.host.name))
              .fontSize($r('app.float.orca_navtitle_size'))
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.effectiveSummary.machineLine || this.store.displayEndpoint(this.host.endpoint, this.host.id))
              .fontSize($r('app.float.orca_meta_size'))
              .fontFamily(OrcaTypography.MONO_FAMILY)
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(OrcaIconSize.SM)
            .fontColor([$r('app.color.orca_muted')])
        }
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)
        .borderRadius(OrcaRadius.SURFACE)
        .padding({ top: 2, bottom: 2, right: 4 })
        .stateStyles({
          normal: { .backgroundColor(Color.Transparent) },
          pressed: { .backgroundColor($r('app.color.orca_pressed')) }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
        .accessibilityText(`${this.store.displayHostName(this.host.id, this.host.name)} · ${t('hosts.tab.openHost')}`)
        .onClick(() => this.onOpenHost())

        // Use native Button directly so .bindMenu is not shadowed by OrcaIconButton's inner Button.onClick
        Button({ type: ButtonType.Circle }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.ellipsis_circle'))
              .fontSize(OrcaIconSize.XL)
              .fontWeight(FontWeight.Medium)
              .fontColor([$r('app.color.orca_button_secondary_fg')])
          }
          .width(40)
          .height(40)
        }
        .width(40)
        .height(40)
        .padding(0)
        .backgroundColor($r('app.color.orca_button_secondary_bg'))
        .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
        .border({ width: 0.5, color: $r('app.color.orca_border') })
        .responseRegion({ x: -2, y: -2, width: OrcaTouch.MIN_TARGET, height: OrcaTouch.MIN_TARGET })
        .stateEffect(false)
        .stateStyles({
          normal: {
            .backgroundColor($r('app.color.orca_button_secondary_bg'))
          },
          pressed: {
            .backgroundColor($r('app.color.orca_pressed'))
          }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .hoverEffect(HoverEffect.Scale)
        .accessibilityText(t('common.more'))
        .bindMenu(this.overflowMenu())
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // Status + transport path + preference + workspaces pills
      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(OrcaSpacing.XSM), cross: LengthMetrics.vp(OrcaSpacing.XSM) } }) {
        OrcaActivityPill({
          state: hostLiveState(this.effectiveSummary, this.reconnecting),
          label: this.reconnecting
            ? t('hosts.tab.reconnecting')
            : connectionStateLabel(this.effectiveSummary.state, this.store.language),
          compact: true
        })

        OrcaStatusPill({
          label: 'Orca',
          tone: 'accent'
        })

        if (this.effectiveSummary.connected && this.store.hostPath(this.host.id) !== null) {
          OrcaStatusPill({
            label: connectionPathLabel(this.store.hostPath(this.host.id), this.store.language),
            tone: 'accent'
          })
          if ((this.effectiveSummary.latencyMs ?? 0) > 0) {
            OrcaStatusPill({
              label: `${this.effectiveSummary.latencyMs} ms`,
              tone: 'done'
            })
          }
        }

        if (this.breakpoint !== 'sm' || !(this.effectiveSummary.connected && this.store.hostPath(this.host.id) !== null)) {
          OrcaStatusPill({
            label: connectionPreferenceLabel(this.host.connectionPreference ?? 'auto', this.store.language),
            tone: 'muted'
          })
        }

        if (this.effectiveSummary.worktreeCount > 0) {
          OrcaStatusPill({
            label: this.effectiveSummary.worktreeSummary,
            tone: 'muted'
          })
        }

        if (this.effectiveSummary.needsYouCount > 0) {
          OrcaActivityPill({
            state: 'needs_you',
            label: t('hosts.tab.needsYouBadge', buildI18nParams('count', this.effectiveSummary.needsYouCount)),
            solid: true,
            compact: true
          })
        }
      }
      .width('100%')

      // Endpoint details (single active line on sm phones; full list on md/lg)
      Column({ space: OrcaSpacing.XS }) {
        if (this.breakpoint === 'sm') {
          Text(this.activeEndpointLine())
            .fontSize($r('app.float.orca_badge_size'))
            .fontFamily(OrcaTypography.MONO_FAMILY)
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        } else {
          Text(`${t('hosts.tab.primary')}: ${this.store.displayEndpoint(this.host.endpoint, this.host.id)}`)
            .fontSize($r('app.float.orca_badge_size'))
            .fontFamily(OrcaTypography.MONO_FAMILY)
            .fontColor($r('app.color.orca_muted'))
            .wordBreak(WordBreak.BREAK_ALL)
          if (this.host.vpnEndpoint) {
            Text(`${t('hosts.networkSheet.privateMeshLabel')}: ${this.store.displayEndpoint(this.host.vpnEndpoint, this.host.id)}`)
              .fontSize($r('app.float.orca_badge_size'))
              .fontFamily(OrcaTypography.MONO_FAMILY)
              .fontColor($r('app.color.orca_muted'))
              .wordBreak(WordBreak.BREAK_ALL)
          }
          if (this.host.relay) {
            Text(`Orca Relay: ${this.store.displayEndpoint(this.host.relay.cellUrl, this.host.id)}`)
              .fontSize($r('app.float.orca_badge_size'))
              .fontFamily(OrcaTypography.MONO_FAMILY)
              .fontColor($r('app.color.orca_muted'))
              .wordBreak(WordBreak.BREAK_ALL)
          }
        }
        if (this.hostKeyFingerprint().length > 0) {
          Row({ space: OrcaSpacing.XSM }) {
            SymbolGlyph($r('sys.symbol.checkmark_shield_fill'))
              .fontSize(OrcaIconSize.XS)
              .fontColor([$r('app.color.orca_muted')])
            Text(`${t('app.pairConfirm.fingerprint')}: ${this.hostKeyFingerprint()}`)
              .fontSize($r('app.float.orca_badge_size'))
              .fontFamily(OrcaTypography.MONO_FAMILY)
              .fontColor($r('app.color.orca_muted'))
              .copyOption(CopyOptions.LocalDevice)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .padding(this.breakpoint === 'sm' ? OrcaSpacing.SM : 10)
      .borderRadius(OrcaRadius.SURFACE)
      .backgroundColor(appAccent.panelBg)
      .alignItems(HorizontalAlign.Start)

      // Full diagnostic / error banner when disconnected or auth-failed
      if (!this.effectiveSummary.connected && !this.store.demoModeEnabled) {
        OrcaInlineBanner({
          message: hostOfflineDiagnosticText(this.store, this.host, this.effectiveSummary),
          tone: this.effectiveSummary.state === 'auth-failed' ? 'error' : 'warning',
          cardRadius: OrcaRadius.SURFACE
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct HostDeviceCardActions {
  @Param reconnecting: boolean = false;
  @Event onOpenHost: () => void = () => {};
  @Event onOpenNetwork: () => void = () => {};
  @Event onReconnect: () => void = () => {};

  build() {
    Row({ space: OrcaSpacing.SM }) {
      Button({ type: ButtonType.Capsule }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.folder'))
            .fontSize(OrcaIconSize.SM)
            .fontColor([$r('app.color.orca_button_primary_fg')])
          Text(t('hosts.tab.openHost'))
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_button_primary_fg'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .height(38)
      .responseRegion({ x: 0, y: -3, width: '100%', height: OrcaTouch.ICON_BUTTON })
      .backgroundColor(Color.Transparent)
      .linearGradient({
        angle: 135,
        colors: [[appAccent.gradientStart, 0.0], [appAccent.gradientEnd, 1.0]]
      })
      .shadow({ radius: 10, color: appAccent.glowColor, offsetX: 0, offsetY: 3 })
      .clip(true)
      .stateEffect(false)
      .stateStyles({
        normal: {
          .opacity(1)
        },
        pressed: {
          .opacity(0.86)
        }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .hoverEffect(HoverEffect.Highlight)
      .onClick(() => this.onOpenHost())

      Button({ type: ButtonType.Capsule }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.gearshape'))
            .fontSize(OrcaIconSize.SM)
            .fontColor([appAccent.accent])
          Text(t('hosts.tab.settingsShort'))
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor(appAccent.accent)
            .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .height(38)
      .responseRegion({ x: 0, y: -3, width: '100%', height: OrcaTouch.ICON_BUTTON })
      .backgroundColor($r('app.color.orca_button_secondary_bg'))
      .stateEffect(false)
      .stateStyles({
        normal: {
          .backgroundColor($r('app.color.orca_button_secondary_bg'))
        },
        pressed: {
          .backgroundColor($r('app.color.orca_pressed'))
        }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .hoverEffect(HoverEffect.Highlight)
      .onClick(() => this.onOpenNetwork())

      Button(
        this.reconnecting
          ? t('hosts.tab.connecting')
          : t('hosts.devices.reconnect'),
        { type: ButtonType.Capsule }
      )
        .layoutWeight(1)
        .height(38)
        .responseRegion({ x: 0, y: -3, width: '100%', height: OrcaTouch.ICON_BUTTON })
        .fontSize($r('app.float.orca_meta_size'))
        .fontWeight(FontWeight.Medium)
        .backgroundColor($r('app.color.orca_button_secondary_bg'))
        .fontColor($r('app.color.orca_button_secondary_fg'))
        .enabled(!this.reconnecting)
        .stateEffect(false)
        .stateStyles({
          normal: {
            .backgroundColor($r('app.color.orca_button_secondary_bg'))
          },
          pressed: {
            .backgroundColor($r('app.color.orca_pressed'))
          }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .hoverEffect(HoverEffect.Highlight)
        .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
        .onClick(() => this.onReconnect())
    }
    .width('100%')
  }
}

@ComponentV2
export struct HostDeviceCard {
  @Param store: AppStore = new AppStore();
  @Param host: PairedHost = EMPTY_PAIRED_HOST;
  @Param summary: HostSummary = EMPTY_HOST_SUMMARY;
  @Param reconnecting: boolean = false;
  @Param embedded: boolean = false;
  @Param showCopyAction: boolean = false;
  @Param useLongPressActionSheet: boolean = false;
  @Param breakpoint: BreakpointType = 'sm';

  @Event onOpenHost: () => void = () => {};
  @Event onOpenNetwork: () => void = () => {};
  @Event onReconnect: () => void = () => {};
  @Event onDisconnect: () => void = () => {};
  @Event onDiagnostics: () => void = () => {};
  @Event onRemove: () => void = () => {};
  @Event onCopyEndpoint: () => void = () => {};
  @Event onLongPressActionSheet: () => void = () => {};

  @Computed
  private get effectiveSummary(): HostSummary {
    return this.host.id ? this.store.hostSummary(this.host) : this.summary;
  }

  @Builder
  private hostOverflowMenu() {
    buildHostDeviceOverflowMenu(
      this.effectiveSummary.connected,
      this.showCopyAction,
      () => this.onOpenNetwork(),
      () => this.onReconnect(),
      () => this.onCopyEndpoint(),
      () => this.onDisconnect(),
      () => this.onDiagnostics(),
      () => this.onRemove(),
      () => this.onOpenHost()
    );
  }

  build() {
    Column({ space: OrcaSpacing.MD }) {
      HostDeviceCardUpper({
        store: this.store,
        host: this.host,
        summary: this.summary,
        reconnecting: this.reconnecting,
        showCopyAction: this.showCopyAction,
        breakpoint: this.breakpoint,
        onOpenHost: () => this.onOpenHost(),
        onOpenNetwork: () => this.onOpenNetwork(),
        onReconnect: () => this.onReconnect(),
        onDisconnect: () => this.onDisconnect(),
        onDiagnostics: () => this.onDiagnostics(),
        onRemove: () => this.onRemove(),
        onCopyEndpoint: () => this.onCopyEndpoint()
      })

      HostDeviceCardActions({
        reconnecting: this.reconnecting,
        onOpenHost: () => this.onOpenHost(),
        onOpenNetwork: () => this.onOpenNetwork(),
        onReconnect: () => this.onReconnect()
      })
    }
    .width('100%')
    .padding(responsiveCardPadding(this.breakpoint))
    .backgroundColor(this.embedded ? Color.Transparent : appAccent.cardBg)
    .borderRadius(this.embedded ? 0 : OrcaRadius.CARD)
    .border(this.embedded ? { width: 0 } : { width: 0.5, color: appAccent.cardBorder })
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityGroup(true)
    .bindContextMenu(
      this.useLongPressActionSheet ? undefined : this.hostOverflowMenu(),
      ResponseType.LongPress,
      orcaContextMenuOptions()
    )
    .gesture(
      this.useLongPressActionSheet
        ? LongPressGesture({ repeat: false, duration: 420 })
            .onAction(() => this.onLongPressActionSheet())
        : undefined
    )
  }
}
