import { GitHistoryCommitItem } from '../../application/workspace-tools-service';
import { tDynamic } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { OrcaInlineBanner } from '../../ui/OrcaFormRows';
import {
  OrcaGroupedCard,
  OrcaSecondaryButton,
  OrcaSkeletonCard,
  OrcaStatusPill
} from '../../ui/OrcaPrimitives';
import {
  horizontalInset,
  orcaScrollBarState,
  orcaScrollBarWidth,
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTypography
} from '../../ui/OrcaTheme';
import { EmptyStateView } from '../../ui/StatusViews';
import { buildGitFileStatsLabel, formatRelativeCommitTime } from './source-control-model';

@ComponentV2
export struct SourceControlHistoryView {
  @Param items: GitHistoryCommitItem[] = [];
  @Param loading: boolean = false;
  @Param loadingMore: boolean = false;
  @Param refreshing: boolean = false;
  @Param hasMore: boolean = false;
  @Param errorText: string = '';
  @Param unsupported: boolean = false;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onRefresh: () => void = () => {};
  @Event onLoadMore: () => void = () => {};
  @Event onSelectCommit: (item: GitHistoryCommitItem) => void = () => {};

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  private readonly listScroller: Scroller = new Scroller();
  @Local private localRefreshing: boolean = false;

  @Monitor('refreshing')
  private onRefreshingPropChanged(): void {
    this.localRefreshing = this.refreshing;
  }

  private metaLine(item: GitHistoryCommitItem): string {
    const parts: string[] = [item.shortId];
    if (item.author) {
      parts.push(item.author);
    }
    const rel = formatRelativeCommitTime(item.timestamp, Date.now());
    if (rel) {
      parts.push(rel);
    }
    return parts.join(' · ');
  }

  private statsText(item: GitHistoryCommitItem): string {
    return buildGitFileStatsLabel(item.insertions, item.deletions);
  }

  build() {
    Column({ space: OrcaSpacing.SM }) {
      if (this.errorText) {
        Column() {
          OrcaInlineBanner({
            message: this.errorText,
            tone: this.unsupported ? 'warning' : 'error'
          })
        }
        .width('100%')
        .padding({
          left: horizontalInset(this.breakpoint),
          right: horizontalInset(this.breakpoint)
        })
      }

      Refresh({ refreshing: this.localRefreshing!! }) {
        if (this.loading && this.items.length === 0) {
          Scroll() {
            Column() {
              OrcaSkeletonCard({ rowCount: 6, showAvatar: false })
            }
            .width('100%')
            .padding({
              left: horizontalInset(this.breakpoint),
              right: horizontalInset(this.breakpoint),
              top: OrcaSpacing.XS,
              bottom: OrcaSpacing.LG
            })
          }
          .width('100%')
          .height('100%')
        } else if (this.items.length === 0) {
          List() {
            ListItem() {
              EmptyStateView({
                symbolIcon: $r('sys.symbol.clock'),
                title: this.unsupported
                  ? tDynamic('sourceControl.harmony.historyUnsupportedTitle', undefined, 'History unavailable')
                  : tDynamic('sourceControl.harmony.historyEmptyTitle', undefined, 'No commits yet'),
                subtitle: this.unsupported
                  ? tDynamic('sourceControl.harmony.historyUnsupportedSubtitle', undefined, 'Update the desktop host to browse commit history.')
                  : tDynamic('sourceControl.harmony.historyEmptySubtitle', undefined, 'Pull down to refresh commit history.')
              })
            }
          }
          .width('100%')
          .height('100%')
        } else {
          List({ space: OrcaSpacing.SM, scroller: this.listScroller }) {
            Repeat(this.items)
              .each((commitWrap: RepeatItem<GitHistoryCommitItem>) => {
                ListItem() {
                  OrcaGroupedCard({ cardRadius: OrcaRadius.SURFACE }) {
                    Row({ space: OrcaSpacing.MD }) {
                      Column({ space: OrcaSpacing.XS }) {
                        Text(
                          commitWrap.item.subject ||
                            tDynamic('sourceControl.harmony.noCommitMessage', undefined, '(no commit message)')
                        )
                          .fontSize($r('app.float.orca_rowtitle_size'))
                          .lineHeight($r('app.float.orca_rowtitle_line'))
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('app.color.orca_foreground'))
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })

                        Row({ space: OrcaSpacing.SM }) {
                          Text(this.metaLine(commitWrap.item))
                            .fontSize($r('app.float.orca_meta_size'))
                            .lineHeight($r('app.float.orca_meta_line'))
                            .fontFamily(OrcaTypography.MONO_FAMILY)
                            .fontColor($r('app.color.orca_muted'))
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .layoutWeight(1)

                          if (commitWrap.item.pushed === false) {
                            OrcaStatusPill({
                              label: tDynamic('sourceControl.harmony.unpushed', undefined, 'Unpushed'),
                              tone: 'accent'
                            })
                          }

                          if (this.statsText(commitWrap.item).length > 0) {
                            Text(this.statsText(commitWrap.item))
                              .fontSize($r('app.float.orca_meta_size'))
                              .fontFamily(OrcaTypography.MONO_FAMILY)
                              .fontColor($r('app.color.orca_muted'))
                              .maxLines(1)
                          }
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Center)
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      SymbolGlyph($r('sys.symbol.chevron_right'))
                        .fontSize(OrcaIconSize.MD)
                        .fontColor([$r('app.color.orca_muted')])
                    }
                    .width('100%')
                    .padding({ left: 14, right: OrcaSpacing.MD, top: 12, bottom: 12 })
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
                      this.onSelectCommit(commitWrap.item);
                    })
                  }
                }
              })
              .key((item: GitHistoryCommitItem) => item.id)

            if (this.hasMore) {
              ListItem() {
                Row() {
                  OrcaSecondaryButton({
                    label: this.loadingMore
                      ? tDynamic('sourceControl.harmony.loadingMore', undefined, 'Loading…')
                      : tDynamic('sourceControl.harmony.loadMoreCommits', undefined, 'Load more commits'),
                    fullWidth: true,
                    isEnabled: !this.loadingMore,
                    onTap: () => this.onLoadMore()
                  })
                }
                .width('100%')
                .padding({ top: OrcaSpacing.XS, bottom: OrcaSpacing.MD })
              }
            }
          }
          .cachedCount(8)
          .scrollBar(orcaScrollBarState(this.breakpoint, this.windowMetrics.is2in1))
          .scrollBarWidth(orcaScrollBarWidth(this.breakpoint, this.windowMetrics.is2in1))
          .width('100%')
          .height('100%')
          .edgeEffect(EdgeEffect.Spring)
          .padding({
            left: horizontalInset(this.breakpoint),
            right: horizontalInset(this.breakpoint),
            top: OrcaSpacing.XS,
            bottom: OrcaSpacing.LG
          })
        }
      }
      .layoutWeight(1)
      .width('100%')
      .onRefreshing(() => {
        this.localRefreshing = true;
        this.onRefresh();
      })
    }
    .width('100%')
    .height('100%')
  }
}
