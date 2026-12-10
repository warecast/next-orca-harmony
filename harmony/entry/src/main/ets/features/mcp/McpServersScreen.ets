import { loadMcpServers, McpServerItem } from '../../application/workspace-tools-service';
import { I18nParams, t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { AppStore } from '../../state/AppStore';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { OrcaInlineBanner } from '../../ui/OrcaFormRows';
import {
  OrcaGroupedCard,
  OrcaPillTone,
  OrcaSkeletonCard,
  OrcaStatusPill
} from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader, orcaSheetOptions } from '../../ui/OrcaSheet';
import {
  contentMaxWidth,
  gridLanes,
  horizontalInset,
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTypography,
  orcaScrollBarState,
  orcaScrollBarWidth,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { EmptyStateView, PageHeaderBar, StatusDot } from '../../ui/StatusViews';

@ComponentV2
export struct McpServersScreen {
  @Param store: AppStore = new AppStore();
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

  private effectiveBreakpoint(): BreakpointType {
    return getWindowMetrics().windowBreakpoint;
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

  private statusTone(status: string): OrcaPillTone {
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
  serverDetailSheet() {
    Column({ space: OrcaSpacing.MD }) {
      if (this.selectedServer) {
        OrcaSheetHeader({
          title: this.selectedServer.name,
          cancelLabel: t('common.close'),
          onCancel: () => {
            this.detailOpen = false;
          }
        })

        Column({ space: OrcaSpacing.MD }) {
          Row({ space: OrcaSpacing.SM }) {
            StatusDot({ state: this.selectedServer.status, dotSize: 10 })
            OrcaStatusPill({
              label: this.statusLabel(this.selectedServer.status),
              tone: this.statusTone(this.selectedServer.status)
            })
            OrcaStatusPill({
              label: this.selectedServer.transport,
              tone: 'accent'
            })
            if (this.selectedServer.toolCount > 0) {
              OrcaStatusPill({
                label: this.toolsCountLabel(this.selectedServer.toolCount),
                tone: 'muted'
              })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.selectedServer.command) {
            Column({ space: OrcaSpacing.XS }) {
              Text(t('mcp.harmony.commandLabel'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_text_tertiary'))
              Text(this.selectedServer.command)
                .fontSize($r('app.float.orca_codedense_size'))
                .lineHeight($r('app.float.orca_codedense_line'))
                .fontFamily(OrcaTypography.MONO_FAMILY)
                .fontColor($r('app.color.orca_foreground'))
                .padding(OrcaSpacing.MD)
                .width('100%')
                .backgroundColor($r('app.color.orca_chat_panel'))
                .borderRadius(OrcaRadius.SURFACE)
                .border({ width: 0.5, color: $r('app.color.orca_border') })
                .copyOption(CopyOptions.LocalDevice)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
        }
        .width('100%')
        .padding({
          left: OrcaSpacing.LGX,
          right: OrcaSpacing.LGX,
          top: OrcaSpacing.XS,
          bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, OrcaSpacing.LGX)
        })
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column({ space: OrcaSpacing.SM }) {
      PageHeaderBar({
        title: t('mcp.harmony.title'),
        subtitle: this.store.displayHostName(this.store.currentHost?.id ?? '', this.store.currentHost?.name ?? ''),
        onBack: () => this.onBack()
      })

      Column({ space: OrcaSpacing.SM }) {
        if (this.errorText) {
          Column() {
            OrcaInlineBanner({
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
                OrcaSkeletonCard({ rowCount: 4, showAvatar: true })
              }
              .width('100%')
              .padding({
                left: horizontalInset(this.effectiveBreakpoint()),
                right: horizontalInset(this.effectiveBreakpoint()),
                top: OrcaSpacing.SM,
                bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, OrcaSpacing.LGX)
              })
            }
            .width('100%')
            .height('100%')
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
            List({ space: OrcaSpacing.SM, scroller: this.listScroller }) {
              ForEach(this.servers, (server: McpServerItem) => {
                ListItem() {
                  OrcaGroupedCard({ cardRadius: OrcaRadius.SURFACE }) {
                    Row({ space: OrcaSpacing.MD }) {
                      StatusDot({ state: server.status, dotSize: 10 })
                      Column({ space: OrcaSpacing.XS }) {
                        Text(server.name)
                          .fontSize($r('app.float.orca_rowtitle_size'))
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('app.color.orca_foreground'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Row({ space: OrcaSpacing.XSM }) {
                          OrcaStatusPill({
                            label: this.statusLabel(server.status),
                            tone: this.statusTone(server.status)
                          })
                          Text(
                            server.toolCount > 0
                              ? `${server.transport} · ${this.toolsCountLabel(server.toolCount)}`
                              : server.transport
                          )
                            .fontSize($r('app.float.orca_meta_size'))
                            .fontColor($r('app.color.orca_text_tertiary'))
                            .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
                        }
                        .alignItems(VerticalAlign.Center)
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      SymbolGlyph($r('sys.symbol.chevron_right'))
                        .fontSize(OrcaIconSize.SM)
                        .fontColor([$r('app.color.orca_text_tertiary')])
                    }
                    .width('100%')
                    .constraintSize({ minHeight: 60 })
                    .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: OrcaSpacing.MD })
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
            }
            .lanes(gridLanes(this.effectiveBreakpoint()), OrcaSpacing.MD)
            .cachedCount(6)
            .scrollBar(orcaScrollBarState(this.effectiveBreakpoint(), getWindowMetrics().is2in1))
            .scrollBarWidth(orcaScrollBarWidth(this.effectiveBreakpoint(), getWindowMetrics().is2in1))
            .chainAnimation(true)
            .fadingEdge(true)
            .width('100%')
            .height('100%')
            .edgeEffect(EdgeEffect.Spring)
            .padding({
              left: horizontalInset(this.effectiveBreakpoint()),
              right: horizontalInset(this.effectiveBreakpoint()),
              top: OrcaSpacing.XS,
              bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, OrcaSpacing.LGX)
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
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.orca_grouped'))
    .bindSheet(
      this.detailOpen!!,
      this.serverDetailSheet(),
      orcaSheetOptions(this.effectiveBreakpoint(), SheetSize.FIT_CONTENT)
    )
  }
}
