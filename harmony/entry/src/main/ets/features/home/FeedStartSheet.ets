import { BackendKind } from '../../backends/core/backend-types';
import { UnifiedHostSummary } from '../../backends/core/backend-plugin';
import { t } from '../../i18n/harmony-i18n';
import { HomeRow } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { ShellStore } from '../../state/ShellStore';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { AppIcons } from '../../ui/AppIcons';
import { AppGroupedCard } from '../../ui/AppPrimitives';
import { resolveProtocolVisualMeta } from '../../ui/AppProtocolMeta';
import { AppSheetHeader } from '../../ui/AppSheet';
import {
  AppIconSize,
  AppSpacing,
  AppTypography,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { PodPilotGlassIcon } from '../../ui/PodPilotGlassIcon';
import { StatusDot } from '../../ui/StatusViews';
import { BotAvatarView } from '../bots/BotAvatarView';
import { appAccent } from '../../ui/AppAccentTheme';

export type FeedStartTarget = 'workspace' | 'agent' | 'bot';

@ComponentV2
export struct FeedStartSheet {
  @Param shell: ShellStore = new ShellStore();
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onClose: () => void = () => {};
  @Event onSelectAction: (target: FeedStartTarget) => void = () => {};
  @Event onOpenBot: (row: HomeRow) => void = () => {};
  @Event onOpenProtocolHost: (backend: BackendKind, hostId: string) => void = () => {};
  @Event onOpenAddHost: () => void = () => {};

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  private remoteProtocolHosts(): UnifiedHostSummary[] {
    const _rev = this.shell.rev;
    void _rev;
    const out: UnifiedHostSummary[] = [];
    const plugins = this.shell.listEnabledPlugins();
    for (let i = 0; i < plugins.length; i++) {
      const p = plugins[i];
      if (p.descriptor.kind === 'orca') {
        continue;
      }
      const hosts = p.listHosts();
      for (let j = 0; j < hosts.length; j++) {
        out.push(hosts[j]);
      }
    }
    return out;
  }

  private quickBots(): HomeRow[] {
    const _rev = this.rev;
    if (_rev < 0) {
      return [];
    }
    return this.store
      .botsCatalog()
      .filter((row: HomeRow) => row.offline !== true && !!(row.botId || row.pane))
      .slice(0, 5);
  }

  @Builder
  private actionRow(icon: Resource, title: string, target: FeedStartTarget, showDivider: boolean) {
    Column() {
      if (showDivider) {
        Divider()
          .color($r('app.color.orca_separator'))
          .strokeWidth(0.5)
          .margin({ left: 48 })
      }
      Row({ space: AppSpacing.MD }) {
        SymbolGlyph(icon)
          .fontSize(AppIconSize.LG)
          .fontColor([appAccent.accent])
        Text(title)
          .fontSize($r('app.float.orca_rowtitle_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        SymbolGlyph(AppIcons.CHEVRON_RIGHT)
          .fontSize(AppIconSize.SM)
          .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
          .fontColor([$r('app.color.orca_muted')])
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
      .alignItems(VerticalAlign.Center)
      .stateStyles({
        normal: { .backgroundColor(Color.Transparent) },
        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
      })
      .onClick(() => {
        systemKits.haptics.impact('selection');
        this.onSelectAction(target);
      })
    }
    .width('100%')
  }

  build() {
    Column() {
      AppSheetHeader({
        title: t('home.feed.startTitle'),
        cancelLabel: t('common.cancel'),
        onCancel: () => this.onClose()
      })

      Scroll() {
        Column({ space: AppSpacing.LG }) {
          if (this.store.hosts.length > 0) {
            AppGroupedCard() {
              Column() {
                this.actionRow(AppIcons.WORKSPACE, t('home.feed.startNewWorkspace'), 'workspace', false)
                this.actionRow(AppIcons.AGENT, t('home.feed.startNewAgent'), 'agent', true)
                this.actionRow(AppIcons.BOT, t('home.feed.startNewBot'), 'bot', true)
              }
              .width('100%')
            }
          }

          if (this.remoteProtocolHosts().length > 0) {
            Column({ space: AppSpacing.XS }) {
              Text(t('home.feed.startMultiProtocolHosts'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .padding({ left: AppSpacing.XS })
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)

              AppGroupedCard() {
                Column() {
                  ForEach(
                    this.remoteProtocolHosts(),
                    (host: UnifiedHostSummary, idx: number) => {
                      Column() {
                        if (idx > 0) {
                          Divider()
                            .color($r('app.color.orca_separator'))
                            .strokeWidth(0.5)
                            .margin({ left: 54 })
                        }
                        Row({ space: AppSpacing.MD }) {
                          Stack({ alignContent: Alignment.BottomEnd }) {
                            PodPilotGlassIcon({
                              symbol: resolveProtocolVisualMeta(host.backend).image !== undefined
                                ? null
                                : resolveProtocolVisualMeta(host.backend).symbol,
                              image: resolveProtocolVisualMeta(host.backend).image ?? null,
                              badgeSize: 32,
                              glyphSize: AppIconSize.MD,
                              variant: host.connected ? 'vivid' : 'muted'
                            })
                            Stack({ alignContent: Alignment.Center }) {
                              StatusDot({
                                state: host.connected ? 'connected' : 'inactive',
                                dotSize: 7
                              })
                            }
                            .width(12)
                            .height(12)
                            .borderRadius(6)
                            .backgroundColor($r('app.color.orca_card'))
                            .translate({ x: 2, y: 2 })
                          }
                          .width(34)
                          .height(34)

                          Column({ space: 2 }) {
                            Text(host.name)
                              .fontSize($r('app.float.orca_rowtitle_size'))
                              .fontWeight(FontWeight.Medium)
                              .fontColor($r('app.color.orca_foreground'))
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                              .width('100%')
                            Text(resolveProtocolVisualMeta(host.backend).label)
                              .fontSize($r('app.float.orca_meta_size'))
                              .fontColor($r('app.color.orca_muted'))
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                              .width('100%')
                          }
                          .layoutWeight(1)
                          .alignItems(HorizontalAlign.Start)

                          SymbolGlyph(AppIcons.CHEVRON_RIGHT)
                            .fontSize(AppIconSize.SM)
                            .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                            .fontColor([$r('app.color.orca_muted')])
                        }
                        .width('100%')
                        .constraintSize({ minHeight: 50 })
                        .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
                        .alignItems(VerticalAlign.Center)
                        .stateStyles({
                          normal: { .backgroundColor(Color.Transparent) },
                          pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                        })
                        .onClick(() => {
                          systemKits.haptics.impact('selection');
                          this.onOpenProtocolHost(host.backend, host.hostId);
                        })
                      }
                      .width('100%')
                    },
                    (host: UnifiedHostSummary) => `start-host:${host.backend}:${host.hostId}:${host.status}`
                  )
                }
                .width('100%')
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          if (this.quickBots().length > 0) {
            Column({ space: AppSpacing.XS }) {
              Text(t('home.feed.startQuickBots'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .padding({ left: AppSpacing.XS })
                .maxFontScale(AppTypography.MAX_CHROME_SCALE)

              AppGroupedCard() {
                Column() {
                  ForEach(
                    this.quickBots(),
                    (row: HomeRow, idx: number) => {
                      Column() {
                        if (idx > 0) {
                          Divider()
                            .color($r('app.color.orca_separator'))
                            .strokeWidth(0.5)
                            .margin({ left: 52 })
                        }
                        Row({ space: AppSpacing.MD }) {
                          BotAvatarView({
                            avatarUri: row.avatarUri ?? '',
                            mascot: row.mascot ?? '',
                            avatarColor: row.avatarColor ?? '',
                            avatarText: row.avatarText ?? '',
                            avatarSize: 28
                          })
                          Column({ space: 2 }) {
                            Text(this.store.maskText(row.title))
                              .fontSize($r('app.float.orca_rowtitle_size'))
                              .fontWeight(FontWeight.Medium)
                              .fontColor($r('app.color.orca_foreground'))
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                              .width('100%')
                            if (row.desktopName || row.place) {
                              Text(this.store.maskText(row.place || row.desktopName || ''))
                                .fontSize($r('app.float.orca_meta_size'))
                                .fontColor($r('app.color.orca_muted'))
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .width('100%')
                            }
                          }
                          .layoutWeight(1)
                          .alignItems(HorizontalAlign.Start)

                          SymbolGlyph(AppIcons.CHEVRON_RIGHT)
                            .fontSize(AppIconSize.SM)
                            .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                            .fontColor([$r('app.color.orca_muted')])
                        }
                        .width('100%')
                        .constraintSize({ minHeight: 50 })
                        .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
                        .alignItems(VerticalAlign.Center)
                        .stateStyles({
                          normal: { .backgroundColor(Color.Transparent) },
                          pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                        })
                        .onClick(() => {
                          systemKits.haptics.impact('selection');
                          this.onOpenBot(row);
                        })
                      }
                      .width('100%')
                    },
                    (row: HomeRow, idx: number) => `start-bot:${row.hostId ?? ''}:${row.botId || row.pane || idx}`
                  )
                }
                .width('100%')
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          AppGroupedCard() {
            Row({ space: AppSpacing.MD }) {
              PodPilotGlassIcon({
                symbol: $r('sys.symbol.plus_circle_fill'),
                badgeSize: 32,
                glyphSize: AppIconSize.MD,
                variant: 'tinted'
              })
              Column({ space: 2 }) {
                Text(t('home.feed.startAddHost'))
                  .fontSize($r('app.float.orca_rowtitle_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_foreground'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                Text(t('home.feed.startAddHostSubtitle'))
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontColor($r('app.color.orca_muted'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              SymbolGlyph(AppIcons.CHEVRON_RIGHT)
                .fontSize(AppIconSize.SM)
                .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                .fontColor([$r('app.color.orca_muted')])
            }
            .width('100%')
            .constraintSize({ minHeight: 52 })
            .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.SM, bottom: AppSpacing.SM })
            .alignItems(VerticalAlign.Center)
            .stateStyles({
              normal: { .backgroundColor(Color.Transparent) },
              pressed: { .backgroundColor($r('app.color.orca_pressed')) }
            })
            .onClick(() => {
              systemKits.haptics.impact('selection');
              this.onOpenAddHost();
            })
          }
        }
        .width('100%')
        .padding({
          left: AppSpacing.LGX,
          right: AppSpacing.LGX,
          top: AppSpacing.SM,
          bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, AppSpacing.XL)
        })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
      .scrollBar(appScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
  }
}
