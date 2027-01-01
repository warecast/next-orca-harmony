import { GitHistoryCommitItem } from '../../backends/core/source-control-port';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { AppInlineBanner } from '../../ui/AppFormRows';
import {
  AppGroupedCard,
  AppSecondaryButton,
  AppSkeletonCard,
  AppStatusPill
} from '../../ui/AppPrimitives';
import {
  horizontalInset,
  appScrollBarState,
  appScrollBarWidth,
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTypography
} from '../../ui/AppTheme';
import { EmptyStateView } from '../../ui/StatusViews';
import { buildGitFileStatsLabel, formatRelativeCommitTime } from './source-control-model';
import { scText } from './source-control-labels';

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
    Column({ space: AppSpacing.SM }) {
      if (this.errorText) {
        Column() {
          AppInlineBanner({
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
              AppSkeletonCard({ rowCount: 6, showAvatar: false })
            }
            .width('100%')
            .padding({
              left: horizontalInset(this.breakpoint),
              right: horizontalInset(this.breakpoint),
              top: AppSpacing.XS,
              bottom: AppSpacing.LG
            })
          }
          .width('100%')
          .height('100%')
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        } else if (this.items.length === 0) {
          List() {
            ListItem() {
              EmptyStateView({
                symbolIcon: $r('sys.symbol.clock'),
                title: this.unsupported
                  ? scText('sourceControl.harmony.historyUnsupportedTitle', 'History unavailable', '暂不支持提交历史')
                  : scText('sourceControl.harmony.historyEmptyTitle', 'No commits yet', '暂无提交记录'),
                subtitle: this.unsupported
                  ? scText('sourceControl.harmony.historyUnsupportedSubtitle', 'Update the desktop host to browse commit history.', '请升级桌面端以浏览提交历史。')
                  : scText('sourceControl.harmony.historyEmptySubtitle', 'Pull down to refresh commit history.', '下拉刷新以加载提交历史。')
              })
            }
          }
          .width('100%')
          .height('100%')
        } else {
          List({ space: AppSpacing.SM, scroller: this.listScroller }) {
            Repeat(this.items)
              .each((commitWrap: RepeatItem<GitHistoryCommitItem>) => {
                ListItem() {
                  AppGroupedCard({ cardRadius: AppRadius.SURFACE }) {
                    Row({ space: AppSpacing.MD }) {
                      Column({ space: AppSpacing.XS }) {
                        Text(
                          commitWrap.item.subject ||
                            scText('sourceControl.harmony.noCommitMessage', '(no commit message)', '（无提交说明）')
                        )
                          .fontSize($r('app.float.orca_rowtitle_size'))
                          .lineHeight($r('app.float.orca_rowtitle_line'))
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('app.color.orca_foreground'))
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })

                        Row({ space: AppSpacing.SM }) {
                          Text(this.metaLine(commitWrap.item))
                            .fontSize($r('app.float.orca_meta_size'))
                            .lineHeight($r('app.float.orca_meta_line'))
                            .fontFamily(AppTypography.MONO_FAMILY)
                            .fontColor($r('app.color.orca_muted'))
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .layoutWeight(1)

                          if (commitWrap.item.pushed === false) {
                            AppStatusPill({
                              label: scText('sourceControl.harmony.unpushed', 'Unpushed', '未推送'),
                              tone: 'accent'
                            })
                          }

                          if (this.statsText(commitWrap.item).length > 0) {
                            Text(this.statsText(commitWrap.item))
                              .fontSize($r('app.float.orca_meta_size'))
                              .fontFamily(AppTypography.MONO_FAMILY)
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
                        .fontSize(AppIconSize.MD)
                        .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                        .fontColor([$r('app.color.orca_muted')])
                    }
                    .width('100%')
                    .padding({ left: 14, right: AppSpacing.MD, top: 12, bottom: 12 })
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
              .virtualScroll()

            if (this.hasMore) {
              ListItem() {
                Row() {
                  AppSecondaryButton({
                    label: this.loadingMore
                      ? scText('sourceControl.harmony.loadingMore', 'Loading…', '加载中…')
                      : scText('sourceControl.harmony.loadMoreCommits', 'Load more commits', '加载更多提交'),
                    fullWidth: true,
                    isEnabled: !this.loadingMore,
                    onTap: () => this.onLoadMore()
                  })
                }
                .width('100%')
                .padding({ top: AppSpacing.XS, bottom: AppSpacing.MD })
              }
            }
          }
          .cachedCount(8)
          .scrollBar(appScrollBarState(this.breakpoint, this.windowMetrics.is2in1))
          .scrollBarWidth(appScrollBarWidth(this.breakpoint, this.windowMetrics.is2in1))
          .width('100%')
          .height('100%')
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .padding({
            left: horizontalInset(this.breakpoint),
            right: horizontalInset(this.breakpoint),
            top: AppSpacing.XS,
            bottom: AppSpacing.LG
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
