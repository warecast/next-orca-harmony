import { LengthMetrics } from '@kit.ArkUI';
import { BackendKind } from '../../backends/core/backend-types';
import { maskSshFingerprint, SshHostRecord } from '../../backends/core/ssh-host-config';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { isDemoShowcaseHostId } from '../../state/demo-mode-mask';
import { buildI18nParams } from '../../state/SettingsState';
import { AppInlineBanner } from '../../ui/AppFormRows';
import { appContextMenuOptions } from '../../ui/AppMotion';
import { AppStatusPill } from '../../ui/AppPrimitives';
import { resolveProtocolVisualMeta } from '../../ui/AppProtocolMeta';
import { AppActivityPill, AppLiveState } from '../../ui/AppStatusIndicator';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography,
  responsiveCardPadding
} from '../../ui/AppTheme';
import { StatusDot } from '../../ui/StatusViews';
import { PodPilotGlassIcon } from '../../ui/PodPilotGlassIcon';
import { appAccent } from '../../ui/AppAccentTheme';

export type SshProtocolKind = BackendKind;

const EMPTY_SSH_HOST: SshHostRecord = {
  id: '',
  name: '',
  host: '',
  port: 22,
  username: '',
  dialVia: 'direct',
  authMethod: 'key',
  hostKeyFingerprint: '',
  hostKeyType: '',
  remoteCommand: '',
  lastOpenedAt: 0,
  lastCoreVersion: ''
};

function sshLiveState(status: string, reconnecting: boolean): AppLiveState {
  if (reconnecting || status === 'connecting' || status === 'reconnecting') {
    return 'working';
  }
  if (status === 'ready') {
    return 'completed';
  }
  if (status === 'auth-failed' || status === 'hc-missing' || status === 'tmux-missing' || status === 'error') {
    return 'error';
  }
  return 'offline';
}

function sshStatusDotState(status: string, reconnecting: boolean): string {
  if (status === 'ready') {
    return 'connected';
  }
  if (reconnecting || status === 'connecting' || status === 'reconnecting') {
    return 'working';
  }
  if (status === 'auth-failed' || status === 'hc-missing' || status === 'tmux-missing' || status === 'error') {
    return 'auth-failed';
  }
  return 'inactive';
}

function sshStatusLabel(protocol: SshProtocolKind, status: string, reconnecting: boolean): string {
  if (reconnecting) {
    return t('hosts.tab.reconnecting');
  }
  if (protocol === 'herdr') {
    if (status === 'ready') {
      return t('herdr.host.statusOnline');
    }
    if (status === 'connecting') {
      return t('herdr.host.statusConnecting');
    }
    if (status === 'reconnecting') {
      return t('herdr.host.statusReconnecting');
    }
    if (status === 'auth-failed') {
      return t('herdr.host.statusAuthFailed');
    }
    if (status === 'hc-missing') {
      return t('herdr.host.statusHcMissing');
    }
    if (status === 'error') {
      return t('herdr.host.statusError');
    }
    return t('herdr.host.statusOffline');
  }
  if (protocol === 'ssh') {
    if (status === 'ready') {
      return t('ssh.host.statusOnline');
    }
    if (status === 'connecting') {
      return t('ssh.host.statusConnecting');
    }
    if (status === 'reconnecting') {
      return t('ssh.host.statusReconnecting');
    }
    if (status === 'auth-failed') {
      return t('ssh.host.statusAuthFailed');
    }
    if (status === 'error') {
      return t('ssh.host.statusError');
    }
    return t('ssh.host.statusOffline');
  }
  if (protocol === 'rex') {
    if (status === 'ready') {
      return t('rex.host.statusReady');
    }
    if (status === 'connecting') {
      return t('rex.host.statusConnecting');
    }
    if (status === 'reconnecting') {
      return t('rex.host.statusReconnecting');
    }
    if (status === 'auth-failed') {
      return t('rex.host.statusAuthFailed');
    }
    if (status === 'error') {
      return t('rex.host.statusError');
    }
    return t('rex.host.statusIdle');
  }
  if (status === 'ready') {
    return t('tmux.host.statusReady');
  }
  if (status === 'connecting') {
    return t('tmux.host.statusConnecting');
  }
  if (status === 'reconnecting') {
    return t('tmux.host.statusReconnecting');
  }
  if (status === 'auth-failed') {
    return t('tmux.host.statusAuthFailed');
  }
  if (status === 'tmux-missing') {
    return t('tmux.host.statusMissing');
  }
  if (status === 'error') {
    return t('tmux.host.statusError');
  }
  return t('tmux.host.statusIdle');
}

function sshDiagnosticMessage(
  protocol: SshProtocolKind,
  status: string,
  errorText: string
): string {
  if (errorText.trim().length > 0) {
    return errorText.trim();
  }
  if (status === 'auth-failed') {
    return protocol === 'herdr'
      ? t('herdr.pair.errorAuthFailed')
      : t('tmux.host.passwordReconnectHint');
  }
  if (status === 'hc-missing') {
    return t('herdr.pair.errorHcMissing');
  }
  if (status === 'tmux-missing') {
    return t('tmux.host.statusMissing');
  }
  return '';
}

function sshAuthLabel(protocol: SshProtocolKind, authMethod: string): string {
  if (authMethod === 'password') {
    return protocol === 'herdr'
      ? t('herdr.pair.authPassword')
      : (protocol === 'tmux'
        ? t('tmux.pair.authPassword')
        : (protocol === 'rex' ? t('rex.pair.authPassword') : t('ssh.pair.authPassword')));
  }
  return protocol === 'herdr'
    ? t('herdr.pair.authKey')
    : (protocol === 'tmux'
      ? t('tmux.pair.authKey')
      : (protocol === 'rex' ? t('rex.pair.authKey') : t('ssh.pair.authKey')));
}

function maskedSshTarget(host: SshHostRecord, demoMode: boolean): string {
  if (demoMode) {
    return 'user@•••.•••:22';
  }
  return `${host.username}@${host.host}:${host.port}`;
}

@Builder
export function buildSshHostOverflowMenu(
  connected: boolean,
  onOpenHost: () => void,
  onEditHost: () => void,
  onReconnect: () => void,
  onCopyEndpoint: () => void,
  onDisconnect: () => void,
  onRemove: () => void
) {
  Menu() {
    MenuItem({ content: t('hosts.tab.openHost') })
      .onClick(() => onOpenHost())
    MenuItem({ content: t('tmux.host.edit') })
      .onClick(() => onEditHost())
    MenuItem({ content: t('hosts.devices.reconnect') })
      .onClick(() => onReconnect())
    MenuItem({ content: t('hosts.tab.copyEndpoint') })
      .onClick(() => onCopyEndpoint())
    if (connected) {
      MenuItem({ content: t('hosts.tab.disconnect') })
        .onClick(() => onDisconnect())
    }
    MenuItem({ content: t('tmux.host.removeHost') })
      .contentFontColor($r('app.color.orca_destructive'))
      .onClick(() => onRemove())
  }
}

@ComponentV2
export struct SshHostCardUpper {
  @Param protocol: SshProtocolKind = 'herdr';
  @Param host: SshHostRecord = EMPTY_SSH_HOST;
  @Param status: string = 'idle';
  @Param errorText: string = '';
  @Param reconnecting: boolean = false;
  @Param activeCountLabel: string = '';
  @Param needsYouCount: number = 0;
  @Param demoMode: boolean = false;
  @Param breakpoint: BreakpointType = 'sm';

  @Event onOpenHost: () => void = () => {};
  @Event onEditHost: () => void = () => {};
  @Event onReconnect: () => void = () => {};
  @Event onDisconnect: () => void = () => {};
  @Event onCopyEndpoint: () => void = () => {};
  @Event onRemove: () => void = () => {};

  @Local private fingerprintRevealed: boolean = false;

  aboutToDisappear(): void {
    this.fingerprintRevealed = false;
  }

  private displayName(): string {
    if (this.demoMode && !isDemoShowcaseHostId(this.host.id)) {
      return this.protocol === 'herdr'
        ? 'Herdr Host'
        : (this.protocol === 'tmux' ? 'tmux Host' : `${this.protocol.toUpperCase()} Host`);
    }
    return this.host.name;
  }

  private fingerprintLine(): string {
    if (this.demoMode) {
      return '•••• •••• •••• ••••';
    }
    if (!this.host.hostKeyFingerprint) {
      return '';
    }
    return this.fingerprintRevealed
      ? this.host.hostKeyFingerprint
      : maskSshFingerprint(this.host.hostKeyFingerprint);
  }

  private shouldShowBanner(): boolean {
    if (this.demoMode || this.status === 'ready') {
      return false;
    }
    if (this.errorText.trim().length > 0) {
      return true;
    }
    return this.status === 'auth-failed' ||
      this.status === 'hc-missing' ||
      this.status === 'tmux-missing' ||
      this.status === 'error';
  }

  @Builder
  private overflowMenu() {
    buildSshHostOverflowMenu(
      this.status === 'ready',
      () => this.onOpenHost(),
      () => this.onEditHost(),
      () => this.onReconnect(),
      () => this.onCopyEndpoint(),
      () => this.onDisconnect(),
      () => this.onRemove()
    );
  }

  build() {
    Column({ space: AppSpacing.MD }) {
      Row({ space: AppSpacing.MD }) {
        Row({ space: AppSpacing.MD }) {
          Stack({ alignContent: Alignment.BottomEnd }) {
            PodPilotGlassIcon({
              symbol: resolveProtocolVisualMeta(this.protocol).image !== undefined
                ? null
                : resolveProtocolVisualMeta(this.protocol).symbol,
              image: resolveProtocolVisualMeta(this.protocol).image ?? null,
              badgeSize: 42,
              glyphSize: AppIconSize.XL,
              variant: this.status === 'ready' ? 'vivid' : 'muted',
              showGlow: this.status === 'ready',
              effect: 'hierarchical',
              effectActive: this.reconnecting || this.status === 'connecting' || this.status === 'reconnecting'
            })

            Stack({ alignContent: Alignment.Center }) {
              StatusDot({
                state: sshStatusDotState(this.status, this.reconnecting),
                dotSize: 8
              })
            }
            .width(14)
            .height(14)
            .borderRadius(7)
            .backgroundColor(appAccent.cardBg)
            .translate({ x: 3, y: 3 })
          }
          .width(42)
          .height(42)

          Column({ space: 3 }) {
            Text(this.displayName())
              .fontSize($r('app.float.orca_navtitle_size'))
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(maskedSshTarget(this.host, this.demoMode))
              .fontSize($r('app.float.orca_meta_size'))
              .fontFamily(AppTypography.MONO_FAMILY)
              .fontColor($r('app.color.orca_muted'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(AppIconSize.SM)
            .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
            .fontColor([$r('app.color.orca_muted')])
        }
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)
        .borderRadius(AppRadius.SURFACE)
        .padding({ top: 2, bottom: 2, right: 4 })
        .stateStyles({
          normal: { .backgroundColor(Color.Transparent) },
          pressed: { .backgroundColor($r('app.color.orca_pressed')) }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
        .accessibilityText(`${this.displayName()} · ${t('hosts.tab.openHost')}`)
        .onClick(() => this.onOpenHost())

        Button({ type: ButtonType.Circle }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.ellipsis_circle'))
              .fontSize(AppIconSize.XL)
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
        .responseRegion({ x: -2, y: -2, width: AppTouch.MIN_TARGET, height: AppTouch.MIN_TARGET })
        .stateEffect(false)
        .stateStyles({
          normal: { .backgroundColor($r('app.color.orca_button_secondary_bg')) },
          pressed: { .backgroundColor($r('app.color.orca_pressed')) }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .hoverEffect(HoverEffect.Scale)
        .accessibilityText(t('common.more'))
        .bindMenu(this.overflowMenu())
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(AppSpacing.XSM), cross: LengthMetrics.vp(AppSpacing.XSM) } }) {
        AppActivityPill({
          state: sshLiveState(this.status, this.reconnecting),
          label: sshStatusLabel(this.protocol, this.status, this.reconnecting),
          compact: true
        })

        AppStatusPill({
          label: this.protocol === 'herdr'
            ? 'Herdr'
            : (this.protocol === 'tmux'
              ? 'tmux'
              : (this.protocol === 'rex' ? 'Rex' : this.protocol.toUpperCase())),
          tone: 'accent'
        })

        AppStatusPill({
          label: this.host.dialVia === 'tailscale' ? 'Tailscale' : 'SSH',
          tone: 'muted'
        })

        AppStatusPill({
          label: sshAuthLabel(this.protocol, this.host.authMethod),
          tone: 'muted'
        })

        if (this.activeCountLabel.length > 0) {
          AppStatusPill({
            label: this.activeCountLabel,
            tone: 'muted'
          })
        }

        if (this.needsYouCount > 0) {
          AppActivityPill({
            state: 'needs_you',
            label: this.protocol === 'herdr'
              ? t('herdr.host.blockedCount', buildI18nParams('count', this.needsYouCount))
              : (this.protocol === 'rex'
                ? t('rex.host.blockedCount', buildI18nParams('count', this.needsYouCount))
                : t('tmux.host.blockedCount', buildI18nParams('count', this.needsYouCount))),
            solid: true,
            compact: true
          })
        }
      }
      .width('100%')

      Column({ space: AppSpacing.XS }) {
        Text(`SSH: ${maskedSshTarget(this.host, this.demoMode)}`)
          .fontSize($r('app.float.orca_badge_size'))
          .fontFamily(AppTypography.MONO_FAMILY)
          .fontColor($r('app.color.orca_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.breakpoint !== 'sm' && this.host.remoteCommand.trim().length > 0) {
          Text(`${t('hosts.tab.remoteCommand')}: ${this.host.remoteCommand.trim()}`)
            .fontSize($r('app.float.orca_badge_size'))
            .fontFamily(AppTypography.MONO_FAMILY)
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }

        if (this.fingerprintLine().length > 0) {
          Row({ space: AppSpacing.XSM }) {
            SymbolGlyph($r('sys.symbol.checkmark_shield_fill'))
              .fontSize(AppIconSize.XS)
              .fontColor([$r('app.color.orca_muted')])
            Text(`${t('app.pairConfirm.fingerprint')}: ${this.fingerprintLine()}`)
              .fontSize($r('app.float.orca_badge_size'))
              .fontFamily(AppTypography.MONO_FAMILY)
              .fontColor($r('app.color.orca_muted'))
              .copyOption(this.fingerprintRevealed && !this.demoMode ? CopyOptions.LocalDevice : CopyOptions.None)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            if (!this.demoMode) {
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph(this.fingerprintRevealed ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                  .fontSize(AppIconSize.SM)
                  .fontColor([$r('app.color.orca_muted')])
              }
              .width(24)
              .height(24)
              .padding(0)
              .backgroundColor(Color.Transparent)
              .responseRegion({ x: -8, y: -8, width: 40, height: 40 })
              .accessibilityText(
                this.fingerprintRevealed
                  ? t('settings.harmony.protocols.hideFingerprintA11y')
                  : t('settings.harmony.protocols.showFingerprintA11y')
              )
              .onClick(() => {
                this.fingerprintRevealed = !this.fingerprintRevealed;
              })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .padding(this.breakpoint === 'sm' ? AppSpacing.SM : 10)
      .borderRadius(AppRadius.SURFACE)
      .backgroundColor(appAccent.panelBg)
      .alignItems(HorizontalAlign.Start)

      if (this.shouldShowBanner() && sshDiagnosticMessage(this.protocol, this.status, this.errorText).length > 0) {
        AppInlineBanner({
          message: sshDiagnosticMessage(this.protocol, this.status, this.errorText),
          tone: this.status === 'auth-failed' || this.status === 'hc-missing' || this.status === 'tmux-missing'
            ? 'error'
            : 'warning',
          cardRadius: AppRadius.SURFACE
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct SshHostCardActions {
  @Param reconnecting: boolean = false;
  @Event onOpenHost: () => void = () => {};
  @Event onEditHost: () => void = () => {};
  @Event onReconnect: () => void = () => {};

  build() {
    Row({ space: AppSpacing.SM }) {
      Button({ type: ButtonType.Capsule }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.folder'))
            .fontSize(AppIconSize.SM)
            .fontColor([$r('app.color.orca_button_primary_fg')])
          Text(t('hosts.tab.openHost'))
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_button_primary_fg'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .height(38)
      .responseRegion({ x: 0, y: -3, width: '100%', height: AppTouch.ICON_BUTTON })
      .backgroundColor(Color.Transparent)
      .linearGradient({
        angle: 150,
        colors: [[appAccent.gradientStart, 0.0], [appAccent.gradientEnd, 1.0]]
      })
      .shadow({ radius: 6, color: appAccent.glowColor, offsetX: 0, offsetY: 2 })
      .clip(true)
      .stateEffect(false)
      .stateStyles({
        normal: { .opacity(1) },
        pressed: { .opacity(0.86) }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .hoverEffect(HoverEffect.Highlight)
      .onClick(() => this.onOpenHost())

      Button({ type: ButtonType.Capsule }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.gearshape'))
            .fontSize(AppIconSize.SM)
            .fontColor([appAccent.accent])
          Text(t('tmux.host.edit'))
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor(appAccent.accent)
            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .height(38)
      .responseRegion({ x: 0, y: -3, width: '100%', height: AppTouch.ICON_BUTTON })
      .backgroundColor($r('app.color.orca_button_secondary_bg'))
      .stateEffect(false)
      .stateStyles({
        normal: { .backgroundColor($r('app.color.orca_button_secondary_bg')) },
        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .hoverEffect(HoverEffect.Highlight)
      .onClick(() => this.onEditHost())

      Button(
        this.reconnecting
          ? t('hosts.tab.connecting')
          : t('hosts.devices.reconnect'),
        { type: ButtonType.Capsule }
      )
        .layoutWeight(1)
        .height(38)
        .responseRegion({ x: 0, y: -3, width: '100%', height: AppTouch.ICON_BUTTON })
        .fontSize($r('app.float.orca_meta_size'))
        .fontWeight(FontWeight.Medium)
        .backgroundColor($r('app.color.orca_button_secondary_bg'))
        .fontColor($r('app.color.orca_button_secondary_fg'))
        .enabled(!this.reconnecting)
        .stateEffect(false)
        .stateStyles({
          normal: { .backgroundColor($r('app.color.orca_button_secondary_bg')) },
          pressed: { .backgroundColor($r('app.color.orca_pressed')) }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .hoverEffect(HoverEffect.Highlight)
        .maxFontScale(AppTypography.MAX_CHROME_SCALE)
        .onClick(() => this.onReconnect())
    }
    .width('100%')
  }
}

@ComponentV2
export struct SshHostCard {
  @Param protocol: SshProtocolKind = 'herdr';
  @Param host: SshHostRecord = EMPTY_SSH_HOST;
  @Param status: string = 'idle';
  @Param errorText: string = '';
  @Param reconnecting: boolean = false;
  @Param activeCountLabel: string = '';
  @Param needsYouCount: number = 0;
  @Param demoMode: boolean = false;
  @Param breakpoint: BreakpointType = 'sm';

  @Event onOpenHost: () => void = () => {};
  @Event onEditHost: () => void = () => {};
  @Event onReconnect: () => void = () => {};
  @Event onDisconnect: () => void = () => {};
  @Event onCopyEndpoint: () => void = () => {};
  @Event onRemove: () => void = () => {};

  @Builder
  private hostOverflowMenu() {
    buildSshHostOverflowMenu(
      this.status === 'ready',
      () => this.onOpenHost(),
      () => this.onEditHost(),
      () => this.onReconnect(),
      () => this.onCopyEndpoint(),
      () => this.onDisconnect(),
      () => this.onRemove()
    );
  }

  build() {
    Column({ space: AppSpacing.MD }) {
      SshHostCardUpper({
        protocol: this.protocol,
        host: this.host,
        status: this.status,
        errorText: this.errorText,
        reconnecting: this.reconnecting,
        activeCountLabel: this.activeCountLabel,
        needsYouCount: this.needsYouCount,
        demoMode: this.demoMode,
        breakpoint: this.breakpoint,
        onOpenHost: () => this.onOpenHost(),
        onEditHost: () => this.onEditHost(),
        onReconnect: () => this.onReconnect(),
        onDisconnect: () => this.onDisconnect(),
        onCopyEndpoint: () => this.onCopyEndpoint(),
        onRemove: () => this.onRemove()
      })

      SshHostCardActions({
        reconnecting: this.reconnecting,
        onOpenHost: () => this.onOpenHost(),
        onEditHost: () => this.onEditHost(),
        onReconnect: () => this.onReconnect()
      })
    }
    .width('100%')
    .padding(responsiveCardPadding(this.breakpoint))
    .backgroundColor(appAccent.cardBg)
    .borderRadius(AppRadius.CARD)
    .border({ width: 0.5, color: appAccent.cardBorder })
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityGroup(true)
    .bindContextMenu(
      this.hostOverflowMenu(),
      ResponseType.LongPress,
      appContextMenuOptions()
    )
  }
}
