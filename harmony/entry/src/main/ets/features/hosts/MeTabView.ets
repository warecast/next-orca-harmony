import { ProtocolExtensionContribution } from '../../backends/core/protocol-extension';
import { ShellStore } from '../../state/ShellStore';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { embeddedTailscaleService } from '../../tailscale/embedded-tailscale-service';
import { showToastMessage } from '../../ui/Feedback';
import { AppGroupedCard, AppPrimaryButton } from '../../ui/AppPrimitives';
import {
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  contentMaxWidth,
  floatingTabBottomClearance,
  horizontalInset,
  appScrollBarState,
  appScrollBarWidth,
  responsiveSectionGap
} from '../../ui/AppTheme';
import { appAccent } from '../../ui/AppAccentTheme';
import { AppSettingsDivider, AppSettingsSection, SETTINGS_DIVIDER_INSET_ICON } from '../../ui/AppSettingsShell';
import { PodPilotIconId } from '../../ui/icons/AppIconRegistry';
import { SettingsRowItem } from '../../ui/SwipeRows';
import { SettingsMenuSections } from '../settings/SettingsMenuSections';
import { PodPilotGlassIcon } from '../../ui/PodPilotGlassIcon';

@ComponentV2
export struct MeTabView {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Param inSplitPane: boolean = false;
  @Param navDepth: number = 0;
  @Param scrollToTopTrigger: number = 0;
  @Event onOpenPairSheet: () => void = () => {};

  @Local private refreshing: boolean = false;
  private refreshInFlight: boolean = false;
  @Local private overviewHovered: boolean = false;
  @Local private activeSettingsRoute: string = '';

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  private readonly scrollController: Scroller = new Scroller();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  @Monitor('navDepth')
  onNavDepthChanged(): void {
    if (this.navDepth <= 0) {
      this.activeSettingsRoute = '';
    }
  }

  @Monitor('scrollToTopTrigger')
  onScrollToTopTrigger(): void {
    if (this.scrollToTopTrigger > 0) {
      try {
        this.scrollController.scrollTo({ xOffset: 0, yOffset: 0, animation: { duration: 220, curve: Curve.EaseOut } });
      } catch {
        // Ignore if scroller is not attached
      }
    }
  }

  private openSettingsRoute(route: string): void {
    this.activeSettingsRoute = route;
    const bp = this.effectiveBreakpoint();
    this.shell.openRoute({
      kind: 'settings',
      route: route,
      replaceRoot: this.inSplitPane || bp === 'lg' || bp === 'xl'
    });
  }

  private hasAnyPairedHost(): boolean {
    const _rev = this.rev;
    void _rev;
    return this.shell.peekAggregateHostStats().hostCount > 0;
  }

  private visibleExtensions(): ProtocolExtensionContribution[] {
    const _rev = this.rev;
    void _rev;
    return this.shell.collectVisibleExtensions();
  }

  private isZh(): boolean {
    return this.shell.languagePreference === 'zh-Hans' || this.shell.language.startsWith('zh');
  }

  private resolveExtensionIconId(rawId: string): PodPilotIconId {
    if (rawId === 'bot_ext') {
      return 'bot_ext';
    }
    return 'pulse';
  }

  private async handleRefreshAll(): Promise<void> {
    if (this.refreshInFlight) {
      return;
    }
    this.refreshInFlight = true;
    this.refreshing = true;
    try {
      await this.shell.refreshAllHosts();
      this.shell.onNetworkAvailable('orca');
      if (embeddedTailscaleService.isAvailable()) {
        void embeddedTailscaleService.refreshStatus();
      }
      if (!this.shell.demoModeEnabled) {
        showToastMessage(
          t('hosts.tab.refreshed'),
          1800,
          this.getUIContext()
        );
      }
    } finally {
      this.refreshInFlight = false;
      this.refreshing = false;
    }
  }

  @Builder
  private deviceOverviewCard() {
    AppGroupedCard() {
      Column({ space: 0 }) {
        Row({ space: AppSpacing.MD }) {
          PodPilotGlassIcon({
            symbol: $r('sys.symbol.computer'),
            badgeSize: 46,
            glyphSize: AppIconSize.XXL,
            variant: 'tinted'
          })

          Column({ space: AppSpacing.XXS }) {
            Text(t('hosts.tab.noPairedDevices'))
              .fontSize($r('app.float.orca_navtitle_size'))
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Text(t('home.emptyState.openSettingsMobile'))
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontColor($r('app.color.orca_muted'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .constraintSize({ minWidth: 0 })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding(AppSpacing.LG)
        .alignItems(VerticalAlign.Center)
        .stateStyles({
          normal: { .backgroundColor(this.overviewHovered ? $r('app.color.orca_accent') : Color.Transparent) },
          pressed: { .backgroundColor($r('app.color.orca_pressed')) }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
        .hoverEffect(HoverEffect.Highlight)
        .onHover((isHover: boolean) => {
          this.overviewHovered = isHover;
        })
        .accessibilityGroup(true)
        .onClick(() => {
          this.shell.kits?.haptics.impact('selection');
          this.onOpenPairSheet();
        })

        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)
          .margin({ left: AppSpacing.LG, right: AppSpacing.LG })

        Column() {
          AppPrimaryButton({
            label: t('hosts.tab.addDevice'),
            leadingSymbol: $r('sys.symbol.plus'),
            buttonHeight: AppTouch.COMPACT_CHIP,
            onTap: () => {
              this.onOpenPairSheet();
            }
          })
        }
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })
      }
      .width('100%')
    }
  }

  build() {
    Column() {
      Refresh({ refreshing: this.refreshing!! }) {
        Scroll(this.scrollController) {
          Column() {
            Column({ space: responsiveSectionGap(this.effectiveBreakpoint()) }) {
              if (!this.hasAnyPairedHost()) {
                this.deviceOverviewCard()
              }

              SettingsMenuSections({
                shell: this.shell,
                rev: this.rev,
                showDevicesAndWorkspaces: true,
                inSplitPane: this.inSplitPane,
                navDepth: this.navDepth,
                activeSettingsRoute: this.activeSettingsRoute,
                refreshing: this.refreshing,
                sectionGap: responsiveSectionGap(this.effectiveBreakpoint()),
                onSelectRoute: (route: string) => this.openSettingsRoute(route)
              })

              if (this.visibleExtensions().length > 0) {
                AppSettingsSection({ title: this.isZh() ? '协议扩展' : 'Extensions' }) {
                  ForEach(this.visibleExtensions(), (ext: ProtocolExtensionContribution, idx: number) => {
                    Column({ space: 0 }) {
                      if (idx > 0) {
                        AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })
                      }
                      SettingsRowItem({
                        title: ext.title,
                        subtitle: ext.subtitle,
                        trailingValue: ext.badgeCount > 0 ? String(ext.badgeCount) : '',
                        trailingDotColor: ext.badgeCount > 0 ? $r('app.color.orca_question') : null,
                        leadingIconId: this.resolveExtensionIconId(ext.iconId),
                        leadingSymbolColor: appAccent.accent,
                        leadingVariant: 'tinted',
                        selected: this.inSplitPane && this.navDepth > 0 && this.activeSettingsRoute === ext.routeKey,
                        grouped: true,
                        onTap: () => this.openSettingsRoute(ext.routeKey)
                      })
                    }
                    .width('100%')
                  }, (ext: ProtocolExtensionContribution) => `ext:${ext.backend}:${ext.id}`)
                }
              }
            }
            .width('100%')
            .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
            .padding({
              left: horizontalInset(this.effectiveBreakpoint(), this.inSplitPane),
              right: horizontalInset(this.effectiveBreakpoint(), this.inSplitPane),
              top: AppSpacing.MD,
              bottom: floatingTabBottomClearance(this.windowMetrics.navIndicatorHeightVp)
            })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
        .align(Alignment.TopStart)
        .width('100%')
        .height('100%')
        .scrollBar(appScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
        .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
        .fadingEdge(false)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }
      .layoutWeight(1)
      .width('100%')
      .onRefreshing(() => void this.handleRefreshAll())
    }
    .width('100%')
    .height('100%')
  }
}
