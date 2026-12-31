import { LengthMetrics } from '@kit.ArkUI';
import { loadMcpServers, McpServerItem } from '../../backends/orca/services/workspace-tools-service';
import { I18nParams, t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { AppInlineBanner } from '../../ui/AppFormRows';
import {
  AppGroupedCard,
  AppPillTone,
  AppSkeletonCard,
  AppStatusPill
} from '../../ui/AppPrimitives';
import { AppSheetHeader, appSheetOptions } from '../../ui/AppSheet';
import {
  chunkGridRows,
  contentMaxWidth,
  emptyGridSlotIndices,
  gridLanes,
  horizontalInset,
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTypography,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';
import { EmptyStateView, PageHeaderBar, StatusDot } from '../../ui/StatusViews';

@ComponentV2
export struct McpServersScreen {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Param hostId: string = '';
  @Event onBack: () => void = () => {};

  private readonly listScroller: Scroller = new Scroller();

  @Local private servers: McpServerItem[] = [];
  @Local private loading: boolean = false;
  @Local private refreshing: boolean = false;
  @Local private errorText: string = '';
  @Local private selectedServer: McpServerItem | null = null;
  @Local private detailOpen: boolean = false;
  @Local private localWidthVp: number = 0;

  private effectiveBreakpoint(): BreakpointType {
    return getWindowMetrics().windowBreakpoint;
  }

  private effectiveLanes(): number {
    return gridLanes(this.effectiveBreakpoint(), false, this.localWidthVp);
  }

  aboutToAppear(): void {
    void this.loadServers();
  }

  private effectiveHostId(): string {
    return this.hostId || this.store.currentHost?.id || '';
  }

  private async loadServers(): Promise<void> {
    const hId = this.effectiveHostId();
    if (!hId || !this.store.service) {
      return;
    }
    this.loading = true;
    this.errorText = '';
    try {
      this.servers = await loadMcpServers(this.store.service.client(hId));
    } catch (err) {
      this.errorText = (err as Error).message;
    } finally {
      this.loading = false;
      this.refreshing = false;
    }
  }

  private statusTone(status: string): AppPillTone {
    const s = status.toLowerCase();
    if (s === 'connected' || s === 'active' || s === 'ready') {
      return 'done';
    }
    if (s === 'error' || s === 'failed' || s === 'disconnected') {
      return 'destructive';
    }
    if (s === 'connecting' || s === 'starting') {
      return 'working';
    }
    return 'muted';
  }

  private statusLabel(status: string): string {
    const s = status.toLowerCase();
    if (s === 'connected' || s === 'active' || s === 'ready') {
      return t('mcp.harmony.connected');
    }
    if (s === 'error' || s === 'failed') {
      return t('mcp.harmony.error');
    }
    if (s === 'idle' || s === 'disabled') {
      return t('mcp.harmony.disabled');
    }
    return status;
  }

  private toolsCountLabel(count: number): string {
    const p: I18nParams = {};
    p['count'] = count;
    return t('mcp.harmony.toolsCount', p);
  }

  @Builder
  private mcpServerRowContent(server: McpServerItem) {
    StatusDot({ state: server.status, dotSize: 10 })
    Column({ space: AppSpacing.XS }) {
      Text(server.name)
        .fontSize($r('app.float.orca_rowtitle_size'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.orca_foreground'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Row({ space: AppSpacing.XSM }) {
        AppStatusPill({
          label: this.statusLabel(server.status),
          tone: this.statusTone(server.status)
        })
        Text(
          server.toolCount > 0
            ? `${server.transport} · ${this.toolsCountLabel(server.toolCount)}`
            : server.transport
        )
          .layoutWeight(1)
          .fontSize($r('app.float.orca_meta_size'))
          .fontColor($r('app.color.orca_text_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .maxFontScale(AppTypography.MAX_CHROME_SCALE)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)

    SymbolGlyph($r('sys.symbol.chevron_right'))
      .fontSize(AppIconSize.SM)
      .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
      .fontColor([$r('app.color.orca_text_tertiary')])
  }

  @Builder
  serverDetailSheet() {
    Column({ space: AppSpacing.MD }) {
      if (this.selectedServer) {
        AppSheetHeader({
          title: this.selectedServer.name,
          cancelLabel: t('common.close'),
          onCancel: () => {
            this.detailOpen = false;
          }
        })

        Column({ space: AppSpacing.MD }) {
          Flex({
            wrap: FlexWrap.Wrap,
            alignItems: ItemAlign.Center,
            space: { main: LengthMetrics.vp(AppSpacing.SM), cross: LengthMetrics.vp(AppSpacing.XS) }
          }) {
            StatusDot({ state: this.selectedServer.status, dotSize: 10 })
            AppStatusPill({
              label: this.statusLabel(this.selectedServer.status),
              tone: this.statusTone(this.selectedServer.status)
            })
            AppStatusPill({
              label: this.selectedServer.transport,
              tone: 'accent'
            })
            if (this.selectedServer.toolCount > 0) {
              AppStatusPill({
                label: this.toolsCountLabel(this.selectedServer.toolCount),
                tone: 'muted'
              })
            }
          }
          .width('100%')

          if (this.selectedServer.command) {
            Column({ space: AppSpacing.XS }) {
              Text(t('mcp.harmony.commandLabel'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_text_tertiary'))
              Text(this.selectedServer.command)
                .fontSize($r('app.float.orca_codedense_size'))
                .lineHeight($r('app.float.orca_codedense_line'))
                .fontFamily(AppTypography.MONO_FAMILY)
                .fontColor($r('app.color.orca_foreground'))
                .padding(AppSpacing.MD)
                .width('100%')
                .backgroundColor($r('app.color.orca_chat_panel'))
                .borderRadius(AppRadius.SURFACE)
                .border({ width: 0.5, color: $r('app.color.orca_border') })
                .copyOption(CopyOptions.LocalDevice)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
        }
        .width('100%')
        .padding({
          left: AppSpacing.LGX,
          right: AppSpacing.LGX,
          top: AppSpacing.XS,
          bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.LGX)
        })
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column({ space: AppSpacing.SM }) {
      PageHeaderBar({
        title: t('mcp.harmony.title'),
        subtitle: this.store.displayHostName(this.store.currentHost?.id ?? '', this.store.currentHost?.name ?? ''),
        onBack: () => this.onBack()
      })

      Column({ space: AppSpacing.SM }) {
        if (this.errorText) {
          Column() {
            AppInlineBanner({
              message: this.errorText,
              tone: 'error'
            })
          }
          .width('100%')
          .padding({ left: horizontalInset(this.effectiveBreakpoint()), right: horizontalInset(this.effectiveBreakpoint()) })
        }

        Refresh({ refreshing: this.refreshing!! }) {
          if (this.loading && this.servers.length === 0) {
            Scroll() {
              Column() {
                AppSkeletonCard({ rowCount: 4, showAvatar: true })
              }
              .width('100%')
              .padding({
                left: horizontalInset(this.effectiveBreakpoint()),
                right: horizontalInset(this.effectiveBreakpoint()),
                top: AppSpacing.SM,
                bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.LGX)
              })
            }
            .width('100%')
            .height('100%')
              .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          } else if (this.servers.length === 0) {
            List() {
              ListItem() {
                EmptyStateView({
                  symbolIcon: $r('sys.symbol.puzzle'),
                  title: t('mcp.harmony.emptyTitle'),
                  subtitle: t('mcp.harmony.emptySubtitle')
                })
              }
            }
            .width('100%')
            .height('100%')
          } else {
            List({ space: AppSpacing.SM, scroller: this.listScroller }) {
              if (this.effectiveLanes() <= 1) {
                ForEach(this.servers, (server: McpServerItem) => {
                  ListItem() {
                    AppGroupedCard({ cardRadius: AppRadius.SURFACE }) {
                      Row({ space: AppSpacing.MD }) {
                        this.mcpServerRowContent(server)
                      }
                      .width('100%')
                      .constraintSize({ minHeight: 60 })
                      .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })
                      .backgroundColor($r('app.color.orca_card'))
                      .stateStyles({
                        normal: { .backgroundColor($r('app.color.orca_card')) },
                        pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                      })
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
                      .hoverEffect(HoverEffect.Highlight)
                      .accessibilityGroup(true)
                      .onClick(() => {
                        systemKits.haptics.impact('selection');
                        this.selectedServer = server;
                        this.detailOpen = true;
                      })
                    }
                  }
                }, (server: McpServerItem) => server.id)
              } else {
                ForEach(
                  chunkGridRows(this.servers, this.effectiveLanes()),
                  (row: McpServerItem[]) => {
                    ListItem() {
                      Flex({
                        direction: FlexDirection.Row,
                        alignItems: ItemAlign.Stretch,
                        space: { main: LengthMetrics.vp(AppSpacing.MD) }
                      }) {
                        ForEach(row, (server: McpServerItem) => {
                          Row({ space: AppSpacing.MD }) {
                            this.mcpServerRowContent(server)
                          }
                          .layoutWeight(1)
                          .alignItems(VerticalAlign.Center)
                          .constraintSize({ minHeight: 60 })
                          .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })
                          .backgroundColor($r('app.color.orca_card'))
                          .borderRadius(AppRadius.SURFACE)
                          .border({ width: 0.5, color: $r('app.color.orca_border') })
                          .clip(true)
                          .stateStyles({
                            normal: { .backgroundColor($r('app.color.orca_card')) },
                            pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                          })
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
                          .hoverEffect(HoverEffect.Highlight)
                          .accessibilityGroup(true)
                          .onClick(() => {
                            systemKits.haptics.impact('selection');
                            this.selectedServer = server;
                            this.detailOpen = true;
                          })
                        }, (server: McpServerItem) => server.id)

                        if (row.length < this.effectiveLanes()) {
                          ForEach(
                            emptyGridSlotIndices(this.effectiveLanes() - row.length),
                            (slotIdx: number) => {
                              Column()
                                .layoutWeight(1)
                            },
                            (slotIdx: number) => `empty:${slotIdx}`
                          )
                        }
                      }
                      .width('100%')
                    }
                    .width('100%')
                  },
                  (row: McpServerItem[]) => `${row.map((server: McpServerItem) => server.id).join('|')}:${this.effectiveLanes()}`
                )
              }
            }
            .cachedCount(6)
            .scrollBar(appScrollBarState(this.effectiveBreakpoint(), getWindowMetrics().is2in1))
            .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), getWindowMetrics().is2in1))
            .chainAnimation(true)
            .fadingEdge(true)
            .width('100%')
            .height('100%')
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            .padding({
              left: horizontalInset(this.effectiveBreakpoint()),
              right: horizontalInset(this.effectiveBreakpoint()),
              top: AppSpacing.XS,
              bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.LGX)
            })
          }
        }
        .layoutWeight(1)
        .width('100%')
        .onRefreshing(() => {
          this.refreshing = true;
          void this.loadServers();
        })
      }
      .layoutWeight(1)
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
      .onAreaChange((_old: Area, area: Area) => {
        const nextWidth = Number(area.width);
        if (nextWidth > 0 && nextWidth !== this.localWidthVp) {
          this.localWidthVp = nextWidth;
        }
      })
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.orca_grouped'))
    .bindSheet(
      this.detailOpen!!,
      this.serverDetailSheet(),
      appSheetOptions(this.effectiveBreakpoint(), SheetSize.FIT_CONTENT)
    )
  }
}
