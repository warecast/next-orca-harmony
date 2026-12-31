import { ORCA_BACKEND_DESCRIPTOR } from '../../backends/core/backend-types';
import {
  resolveProtocolCapabilityLabels,
  resolveProtocolWireSummary
} from '../../backends/core/protocol-compatibility-summary';
import { t } from '../../i18n/harmony-i18n';
import {
  BreakpointType,
  ROUTE_SETTINGS_CHAT,
  ROUTE_SETTINGS_DEVICES,
  ROUTE_SETTINGS_NOTIFICATIONS,
  ROUTE_SETTINGS_USAGE,
  ROUTE_SETTINGS_WORKSPACES
} from '../../navigation/Routes';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { AppIcons } from '../../ui/AppIcons';
import {
  AppSettingsDivider,
  AppSettingsPage,
  AppSettingsSection,
  SETTINGS_DIVIDER_INSET_ICON
} from '../../ui/AppSettingsShell';
import { AppIconSize, AppRadius, AppSpacing, AppTypography } from '../../ui/AppTheme';
import { SettingsRowItem } from '../../ui/SwipeRows';
import { countConnectedHosts } from '../hosts/host-device-actions';
import { OrcaTerminalAutoRestoreSection } from './OrcaTerminalAutoRestoreSection';
import { ProtocolCompatibilityRow } from './ProtocolDetailSettings';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct OrcaSettings {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};
  @Event onNavigate: (route: string) => void = () => {};
  @Event onOpenPairSheet: () => void = () => {};

  @Computed
  get workspaceCount(): number {
    let totalWorkspaces = 0;
    for (const host of this.store.hosts) {
      totalWorkspaces += this.store.hostSummary(host).worktreeCount;
    }
    return totalWorkspaces;
  }

  @Computed
  get connectedCount(): number {
    return countConnectedHosts(this.store.hosts, this.store.connectedIds);
  }

  private isChatDefaultView(): boolean {
    return this.store.settingsState.defaultAgentView === 'chat';
  }

  private hostStatusDotColor(): Resource | null {
    if (this.store.hosts.length === 0) {
      return null;
    }
    return this.connectedCount > 0 ? $r('app.color.orca_done') : $r('app.color.orca_muted');
  }

  @Builder
  private defaultAgentViewSegment(isChat: boolean, label: string, symbol: Resource) {
    Row({ space: AppSpacing.XS }) {
      SymbolGlyph(symbol)
        .fontSize(AppIconSize.SM)
        .fontColor([
          this.isChatDefaultView() === isChat
            ? $r('app.color.orca_button_primary_fg')
            : $r('app.color.orca_muted')
        ])
      Text(label)
        .fontSize($r('app.float.orca_buttoncompact_size'))
        .fontWeight(FontWeight.Medium)
        .maxLines(1)
        .maxFontScale(AppTypography.MAX_CHROME_SCALE)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontColor(
          this.isChatDefaultView() === isChat
            ? $r('app.color.orca_button_primary_fg')
            : $r('app.color.orca_muted')
        )
    }
    .layoutWeight(1)
    .height(34)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .backgroundColor(
      this.isChatDefaultView() === isChat
        ? appAccent.primaryBg
        : Color.Transparent
    )
    .borderRadius(AppRadius.PILL)
    .hoverEffect(HoverEffect.Highlight)
    .onClick(() => {
      const target = isChat ? 'chat' : 'terminal';
      if (this.store.settingsState.defaultAgentView !== target) {
        this.store.kits?.haptics.impact('selection');
        this.store.settingsState.setDefaultAgentView(target);
      }
    })
  }

  build() {
    AppSettingsPage({
      title: t('settings.harmony.orca.title'),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      AppSettingsSection({ title: t('settings.harmony.orca.defaultViewSection') }) {
        Column({ space: AppSpacing.SM }) {
          Row({ space: AppSpacing.XSM }) {
            this.defaultAgentViewSegment(true, t('settings.harmony.defaultAgentView.chatUi'), AppIcons.CHAT)
            this.defaultAgentViewSegment(false, t('settings.harmony.defaultAgentView.tui'), AppIcons.TUI)
          }
          .width('100%')
          .padding(3)
          .borderRadius(AppRadius.PILL)
          .backgroundColor($r('app.color.orca_panel'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })

          Text(t('settings.harmony.defaultAgentView.inlineCaption'))
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_muted'))
            .width('100%')
        }
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })
      }

      AppSettingsSection({ title: t('settings.harmony.orca.workspaceAndChatSection') }) {
        SettingsRowItem({
          title: t('settings.harmony.chat.title'),
          trailingValue: `${this.store.settingsState.chatFontSize}pt`,
          leadingSymbol: AppIcons.CHAT,
          leadingSymbolColor: appAccent.accent,
          grouped: true,
          onTap: () => this.onNavigate(ROUTE_SETTINGS_CHAT)
        })
        AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsRowItem({
          title: t('home.tabs.workspaces'),
          trailingValue: this.store.hosts.length > 0 ? String(this.workspaceCount) : '',
          leadingSymbol: $r('sys.symbol.folder'),
          leadingSymbolColor: appAccent.accent,
          grouped: true,
          onTap: () => this.onNavigate(ROUTE_SETTINGS_WORKSPACES)
        })
        AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsRowItem({
          title: t('home.tabs.usage'),
          leadingSymbol: $r('sys.symbol.histogram'),
          leadingSymbolColor: appAccent.accent,
          grouped: true,
          onTap: () => this.onNavigate(ROUTE_SETTINGS_USAGE)
        })
      }

      AppSettingsSection({
        title: t('settings.harmony.orca.desktopSection'),
        footer: t('settings.harmony.orca.desktopFooter')
      }) {
        SettingsRowItem({
          title: t('settings.harmony.orca.pairedHostsTitle'),
          trailingValue: this.store.hosts.length > 0
            ? `${this.connectedCount}/${this.store.hosts.length}`
            : t('settings.harmony.orca.notPaired'),
          trailingDotColor: this.hostStatusDotColor(),
          leadingSymbol: $r('sys.symbol.desktop'),
          leadingSymbolColor: appAccent.accent,
          grouped: true,
          onTap: () => {
            if (this.store.hosts.length === 0) {
              this.onOpenPairSheet();
            } else {
              this.onNavigate(ROUTE_SETTINGS_DEVICES);
            }
          }
        })
        AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
        SettingsRowItem({
          title: t('settings.harmony.orca.offlinePushTitle'),
          subtitle: t('settings.harmony.orca.offlinePushSubtitle'),
          leadingSymbol: $r('sys.symbol.bell_fill'),
          leadingSymbolColor: appAccent.accent,
          grouped: true,
          onTap: () => this.onNavigate(ROUTE_SETTINGS_NOTIFICATIONS)
        })
      }

      if (this.store.hosts.length > 0) {
        OrcaTerminalAutoRestoreSection({
          store: this.store,
          rev: this.rev
        })
      }

      AppSettingsSection({
        title: t('settings.harmony.protocols.compatSection'),
        footer: t('settings.harmony.protocols.compatSingleFooter')
      }) {
        ProtocolCompatibilityRow({
          name: t('settings.harmony.orca.title'),
          wireProtocol: resolveProtocolWireSummary(ORCA_BACKEND_DESCRIPTOR.kind),
          capabilities: resolveProtocolCapabilityLabels(
            ORCA_BACKEND_DESCRIPTOR.capabilities,
            this.store.language.toLowerCase().startsWith('zh')
          )
        })
      }
    }
  }
}
