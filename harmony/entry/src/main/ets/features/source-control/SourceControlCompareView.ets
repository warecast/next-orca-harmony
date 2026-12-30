import {
  GitBranchCompareSnapshot,
  GitComparedFileEntry
} from '../../application/workspace-tools-service';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { OrcaInlineBanner } from '../../ui/OrcaFormRows';
import {
  OrcaFilterChip,
  OrcaGroupedCard,
  OrcaPillTone,
  OrcaSecondaryButton,
  OrcaSkeletonCard,
  OrcaStatusPill,
  OrcaTextField
} from '../../ui/OrcaPrimitives';
import {
  horizontalInset,
  orcaScrollBarState,
  orcaScrollBarWidth,
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTouch,
  OrcaTypography
} from '../../ui/OrcaTheme';
import { EmptyStateView } from '../../ui/StatusViews';
import { buildGitFileStatsLabel, isBranchCompareDiffReady } from './source-control-model';
import { scText } from './source-control-labels';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct SourceControlCompareView {
  @Param baseRef: string = '';
  @Param currentBranch: string = '';
  @Param localBranches: string[] = [];
  @Param snapshot: GitBranchCompareSnapshot | null = null;
  @Param loading: boolean = false;
  @Param refreshing: boolean = false;
  @Param errorText: string = '';
  @Param unsupported: boolean = false;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBaseRefChange: (next: string) => void = () => {};
  @Event onRunCompare: (targetBaseRef: string) => void = () => {};
  @Event onRefresh: () => void = () => {};
  @Event onSelectFile: (entry: GitComparedFileEntry) => void = () => {};

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  private readonly listScroller: Scroller = new Scroller();
  @Local private localRefreshing: boolean = false;

  @Monitor('refreshing')
  private onRefreshingPropChanged(): void {
    this.localRefreshing = this.refreshing;
  }

  private statusColor(status: string): Resource {
    const code = status.trim().toUpperCase();
    if (code.startsWith('A')) {
      return $r('app.color.orca_git_added');
    }
    if (code.startsWith('D')) {
      return $r('app.color.orca_git_deleted');
    }
    return $r('app.color.orca_git_modified');
  }

  private summaryTone(status: string): OrcaPillTone {
    if (status === 'ready') {
      return 'done';
    }
    if (status === 'loading') {
      return 'working';
    }
    return 'question';
  }

  private candidateBranches(): string[] {
    const out: string[] = [];
    for (let i = 0; i < this.localBranches.length && out.length < 6; i++) {
      const b = this.localBranches[i];
      if (b && b !== this.currentBranch && !out.includes(b)) {
        out.push(b);
      }
    }
    return out;
  }

  private canOpenDiff(): boolean {
    if (!this.snapshot) {
      return false;
    }
    return isBranchCompareDiffReady(this.snapshot.status, this.snapshot.headOid, this.snapshot.mergeBase);
  }

  private compareEntries(): GitComparedFileEntry[] {
    return this.snapshot ? this.snapshot.entries : [];
  }

  build() {
    Column({ space: OrcaSpacing.SM }) {
      Column({ space: OrcaSpacing.SM }) {
        Row({ space: OrcaSpacing.SM }) {
          Column() {
            OrcaTextField({
              value: this.baseRef,
              placeholder: scText('sourceControl.harmony.compareBasePlaceholder', 'Base branch (e.g. main)', '基准分支（如 main）'),
              fieldHeight: OrcaTouch.COMPACT_CHIP,
              fieldRadius: OrcaRadius.SURFACE,
              monospace: true,
              showClearButton: true,
              onChange: (value: string) => {
                this.onBaseRefChange(value);
              },
              onSubmit: () => {
                this.onRunCompare(this.baseRef);
              }
            })
          }
          .layoutWeight(1)

          OrcaSecondaryButton({
            label: scText('sourceControl.harmony.compareAction', 'Compare', '对比'),
            fullWidth: false,
            buttonHeight: OrcaTouch.COMPACT_CHIP,
            horizontalPadding: OrcaSpacing.MD,
            isEnabled: !this.loading && this.baseRef.trim().length > 0,
            onTap: () => this.onRunCompare(this.baseRef)
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.candidateBranches().length > 0) {
          Scroll() {
            Row({ space: OrcaSpacing.XS }) {
              ForEach(this.candidateBranches(), (branchName: string) => {
                OrcaFilterChip({
                  label: branchName,
                  selected: this.baseRef.trim() === branchName,
                  chipHeight: 32,
                  onTap: () => {
                    this.onBaseRefChange(branchName);
                    this.onRunCompare(branchName);
                  }
                })
              }, (branchName: string) => branchName)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
        }
      }
      .width('100%')
      .padding({
        left: horizontalInset(this.breakpoint),
        right: horizontalInset(this.breakpoint)
      })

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

      if (this.snapshot && this.snapshot.status !== 'ready' && !this.errorText) {
        Column() {
          OrcaInlineBanner({
            message: this.snapshot.errorMessage || this.snapshot.status,
            tone: 'warning'
          })
        }
        .width('100%')
        .padding({
          left: horizontalInset(this.breakpoint),
          right: horizontalInset(this.breakpoint)
        })
      }

      if (this.snapshot && this.snapshot.status === 'ready') {
        Column() {
          OrcaGroupedCard({
            cardRadius: OrcaRadius.SURFACE,
            cardPadding: OrcaSpacing.MD
          }) {
            Row({ space: OrcaSpacing.SM }) {
              SymbolGlyph($r('sys.symbol.arrow_triangle_merge'))
                .fontSize(OrcaIconSize.MD)
                .fontColor([appAccent.accent])
              Text(`${this.snapshot.baseRef} ... ${this.snapshot.compareRef || this.currentBranch || 'HEAD'}`)
                .fontSize($r('app.float.orca_footnote_size'))
                .fontFamily(OrcaTypography.MONO_FAMILY)
                .fontColor($r('app.color.orca_foreground'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              if (this.snapshot.commitsAhead > 0) {
                OrcaStatusPill({
                  label: `↑${this.snapshot.commitsAhead}`,
                  tone: this.summaryTone(this.snapshot.status)
                })
              }
              OrcaStatusPill({
                label: `${this.snapshot.changedFiles}`,
                tone: 'muted'
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
        .padding({
          left: horizontalInset(this.breakpoint),
          right: horizontalInset(this.breakpoint)
        })
      }

      Refresh({ refreshing: this.localRefreshing!! }) {
        if (this.loading && !this.snapshot) {
          Scroll() {
            Column() {
              OrcaSkeletonCard({ rowCount: 5, showAvatar: true })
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
        } else if (this.compareEntries().length === 0) {
          List() {
            ListItem() {
              EmptyStateView({
                symbolIcon: $r('sys.symbol.arrow_triangle_merge'),
                title: this.unsupported
                  ? scText('sourceControl.harmony.compareUnsupportedTitle', 'Branch compare unavailable', '暂不支持分支对比')
                  : scText('sourceControl.harmony.compareEmptyTitle', 'No committed branch differences', '无已提交分支差异'),
                subtitle: this.unsupported
                  ? scText('sourceControl.harmony.compareUnsupportedSubtitle', 'Update the desktop host to compare branches.', '请升级桌面端以对比分支差异。')
                  : scText('sourceControl.harmony.compareEmptySubtitle', 'Choose another base branch or pull down to refresh.', '选择其他基准分支或下拉刷新。')
              })
            }
          }
          .width('100%')
          .height('100%')
        } else {
          List({ space: OrcaSpacing.SM, scroller: this.listScroller }) {
            Repeat(this.compareEntries())
              .each((entryWrap: RepeatItem<GitComparedFileEntry>) => {
                ListItem() {
                  OrcaGroupedCard({ cardRadius: OrcaRadius.SURFACE }) {
                    Row({ space: OrcaSpacing.MD }) {
                      Text(entryWrap.item.status)
                        .fontSize($r('app.float.orca_meta_size'))
                        .fontFamily(OrcaTypography.MONO_FAMILY)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.statusColor(entryWrap.item.status))
                        .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
                        .width(26)
                        .height(26)
                        .textAlign(TextAlign.Center)
                        .borderRadius(OrcaRadius.TILE)
                        .backgroundColor($r('app.color.orca_composer_control'))

                      Column({ space: OrcaSpacing.XXS }) {
                        Text(entryWrap.item.path)
                          .fontSize($r('app.float.orca_rowtitle_size'))
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('app.color.orca_foreground'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        if (buildGitFileStatsLabel(entryWrap.item.added, entryWrap.item.removed).length > 0) {
                          Text(buildGitFileStatsLabel(entryWrap.item.added, entryWrap.item.removed))
                            .fontSize($r('app.float.orca_meta_size'))
                            .fontFamily(OrcaTypography.MONO_FAMILY)
                            .fontColor($r('app.color.orca_muted'))
                            .maxLines(1)
                        }
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      if (this.canOpenDiff()) {
                        SymbolGlyph($r('sys.symbol.chevron_right'))
                          .fontSize(OrcaIconSize.MD)
                          .fontColor([$r('app.color.orca_muted')])
                      }
                    }
                    .width('100%')
                    .padding({ left: 14, right: OrcaSpacing.MD, top: 10, bottom: 10 })
                    .backgroundColor($r('app.color.orca_card'))
                    .stateStyles({
                      normal: { .backgroundColor($r('app.color.orca_card')) },
                      pressed: { .backgroundColor($r('app.color.orca_pressed')) }
                    })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
                    .hoverEffect(HoverEffect.Highlight)
                    .accessibilityGroup(true)
                    .onClick(() => {
                      if (!this.canOpenDiff()) {
                        return;
                      }
                      systemKits.haptics.impact('selection');
                      this.onSelectFile(entryWrap.item);
                    })
                  }
                }
              })
              .key((entry: GitComparedFileEntry) => `${entry.status}:${entry.path}`)
          }
          .cachedCount(6)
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
