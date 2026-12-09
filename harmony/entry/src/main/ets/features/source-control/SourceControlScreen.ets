import {
  commitGitChanges,
  GitChangeEntry,
  loadGitDiff,
  loadGitStatus,
  setGitFileStaged
} from '../../application/workspace-tools-service';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { AppStore } from '../../state/AppStore';
import { OrcaInlineBanner } from '../../ui/OrcaFormRows';
import {
  OrcaGroupedCard,
  OrcaIconButton,
  OrcaPrimaryButton,
  OrcaSkeletonCard,
  OrcaStatusPill,
  OrcaTextField
} from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader, orcaSheetOptions } from '../../ui/OrcaSheet';
import {
  contentMaxWidth,
  horizontalInset,
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTouch,
  OrcaTypography,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { EmptyStateView, PageHeaderBar } from '../../ui/StatusViews';
import { OrcaSwipeActionButton } from '../../ui/SwipeRows';

@Component
export struct SourceControlScreen {
  store: AppStore = new AppStore();
  @Prop rev: number = 0;
  @Prop hostId: string = '';
  @Prop workspaceId: string = '';
  @Prop workspaceName: string = '';
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;
  @StorageProp('windowBreakpoint') private windowBreakpoint: BreakpointType = 'sm';
  onBack: () => void = () => {};

  @State private branch: string = '';
  @State private ahead: number = 0;
  @State private behind: number = 0;
  @State private changes: GitChangeEntry[] = [];
  @State private loading: boolean = false;
  @State private refreshing: boolean = false;
  @State private errorText: string = '';
  @State private commitMessage: string = '';
  @State private committing: boolean = false;
  @State private diffSheetOpen: boolean = false;
  @State private diffPath: string = '';
  @State private diffContent: string = '';
  @State private diffLoading: boolean = false;

  aboutToAppear(): void {
    void this.loadStatus();
  }

  private effectiveHostId(): string {
    return this.hostId || this.store.currentHost?.id || '';
  }

  private effectiveWorkspaceId(): string {
    return this.workspaceId || this.store.selectedWorkspace || this.store.workspaces[0]?.id || '';
  }

  private async loadStatus(): Promise<void> {
    const hId = this.effectiveHostId();
    const wId = this.effectiveWorkspaceId();
    if (!hId || !wId || !this.store.service) {
      return;
    }
    this.loading = true;
    this.errorText = '';
    try {
      const snapshot = await loadGitStatus(this.store.service.client(hId), wId);
      this.branch = snapshot.branch;
      this.ahead = snapshot.ahead;
      this.behind = snapshot.behind;
      this.changes = snapshot.changes;
    } catch (err) {
      this.errorText = (err as Error).message;
    } finally {
      this.loading = false;
      this.refreshing = false;
    }
  }

  private async openDiff(entry: GitChangeEntry): Promise<void> {
    const hId = this.effectiveHostId();
    const wId = this.effectiveWorkspaceId();
    if (!hId || !wId || !this.store.service) {
      return;
    }
    this.diffPath = entry.path;
    this.diffContent = '';
    this.diffLoading = true;
    this.diffSheetOpen = true;
    try {
      const diff = await loadGitDiff(this.store.service.client(hId), wId, entry.path, entry.staged);
      this.diffContent = diff.trim().length > 0 ? diff : t('sourceControl.harmony.noDiff');
    } catch (err) {
      this.diffContent = (err as Error).message;
    } finally {
      this.diffLoading = false;
    }
  }

  private async toggleStage(entry: GitChangeEntry): Promise<void> {
    const hId = this.effectiveHostId();
    const wId = this.effectiveWorkspaceId();
    if (!hId || !wId || !this.store.service) {
      return;
    }
    try {
      await setGitFileStaged(this.store.service.client(hId), wId, entry.path, !entry.staged);
      this.store.kits?.haptics.impact('light');
      await this.loadStatus();
    } catch (err) {
      this.store.setBanner((err as Error).message, true);
    }
  }

  private async runCommit(): Promise<void> {
    const hId = this.effectiveHostId();
    const wId = this.effectiveWorkspaceId();
    if (!hId || !wId || !this.store.service || !this.commitMessage.trim() || this.committing) {
      return;
    }
    this.committing = true;
    try {
      await commitGitChanges(this.store.service.client(hId), wId, this.commitMessage);
      this.commitMessage = '';
      this.store.kits?.haptics.notify('success');
      this.store.setBanner(t('sourceControl.harmony.committed'), false);
      await this.loadStatus();
    } catch (err) {
      this.store.setBanner((err as Error).message, true);
    } finally {
      this.committing = false;
    }
  }

  private gitStatusColor(status: string): Resource {
    const code = status.trim().toUpperCase();
    if (code.startsWith('A') || code === '?') {
      return $r('app.color.orca_git_added');
    }
    if (code.startsWith('D')) {
      return $r('app.color.orca_git_deleted');
    }
    return $r('app.color.orca_git_modified');
  }

  private diffLineColor(line: string): Resource {
    if (line.startsWith('+') && !line.startsWith('+++')) {
      return $r('app.color.orca_diff_added_sign');
    }
    if (line.startsWith('-') && !line.startsWith('---')) {
      return $r('app.color.orca_diff_deleted_sign');
    }
    if (line.startsWith('@@')) {
      return $r('app.color.orca_diff_fold_text');
    }
    return $r('app.color.orca_foreground');
  }

  private diffLineBackground(line: string): ResourceColor {
    if (line.startsWith('+') && !line.startsWith('+++')) {
      return $r('app.color.orca_diff_added_bg');
    }
    if (line.startsWith('-') && !line.startsWith('---')) {
      return $r('app.color.orca_diff_deleted_bg');
    }
    if (line.startsWith('@@')) {
      return $r('app.color.orca_diff_fold_bg');
    }
    return Color.Transparent;
  }

  @Builder
  diffViewerSheet() {
    Column({ space: OrcaSpacing.MD }) {
      OrcaSheetHeader({
        title: this.diffPath,
        cancelLabel: t('common.close'),
        actionLabel: this.store.kits && this.diffContent ? t('common.share') : '',
        actionEnabled: !this.diffLoading && this.diffContent.length > 0,
        onCancel: () => {
          this.diffSheetOpen = false;
        },
        onAction: () => {
          void this.store.kits?.share.shareText({
            title: `Diff: ${this.diffPath}`,
            text: this.diffContent
          });
        }
      })

      if (this.diffLoading) {
        Column() {
          OrcaSkeletonCard({ rowCount: 4, showAvatar: false })
        }
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
      } else {
        Scroll() {
          Column({ space: 1 }) {
            ForEach(this.diffContent.split('\n').slice(0, 400), (line: string, idx: number) => {
              Text(line || ' ')
                .fontSize($r('app.float.orca_codedense_size'))
                .lineHeight($r('app.float.orca_codedense_line'))
                .fontFamily(OrcaTypography.MONO_FAMILY)
                .fontColor(this.diffLineColor(line))
                .backgroundColor(this.diffLineBackground(line))
                .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM, top: 1, bottom: 1 })
                .width('100%')
                .copyOption(CopyOptions.LocalDevice)
            }, (_line: string, idx: number) => String(idx))
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .align(Alignment.TopStart)
        .layoutWeight(1)
        .width('100%')
        .padding({ top: OrcaSpacing.SM, bottom: OrcaSpacing.SM })
        .margin({
          left: OrcaSpacing.LG,
          right: OrcaSpacing.LG,
          bottom: safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.LG)
        })
        .backgroundColor($r('app.color.orca_chat_panel'))
        .borderRadius(OrcaRadius.SURFACE)
        .border({ width: 0.5, color: $r('app.color.orca_border') })
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private stageSwipeBuilder(entry: GitChangeEntry) {
    Row() {
      OrcaSwipeActionButton({
        symbol: $r(entry.staged ? 'sys.symbol.minus' : 'sys.symbol.plus'),
        label: entry.staged
          ? t('sourceControl.harmony.unstage')
          : t('sourceControl.harmony.stage'),
        bgColor: entry.staged ? $r('app.color.orca_question') : $r('app.color.orca_blue'),
        fgColor: entry.staged ? $r('app.color.orca_on_question') : $r('app.color.orca_button_primary_fg'),
        a11yLabel: entry.staged
          ? t('sourceControl.harmony.unstageFile')
          : t('sourceControl.harmony.stageFile'),
        onTap: () => void this.toggleStage(entry)
      })
    }
    .height('100%')
    .padding({ right: OrcaSpacing.XS })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column({ space: OrcaSpacing.SM }) {
      PageHeaderBar({
        title: t('sourceControl.harmony.title'),
        subtitle: this.workspaceName || this.branch,
        onBack: () => this.onBack()
      })

      Column({ space: OrcaSpacing.SM }) {
        if (this.branch) {
          Column() {
            OrcaGroupedCard({
              cardRadius: OrcaRadius.SURFACE,
              cardPadding: OrcaSpacing.MD
            }) {
              Row({ space: OrcaSpacing.SM }) {
                SymbolGlyph($r('sys.symbol.arrow_triangle_merge'))
                  .fontSize(OrcaIconSize.LG)
                  .fontColor([$r('app.color.orca_blue')])
                Text(this.branch)
                  .fontSize($r('app.float.orca_rowtitle_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_foreground'))
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (this.ahead > 0) {
                  OrcaStatusPill({ label: `↑${this.ahead}`, tone: 'done' })
                }
                if (this.behind > 0) {
                  OrcaStatusPill({ label: `↓${this.behind}`, tone: 'question' })
                }
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
          }
          .width('100%')
          .padding({ left: horizontalInset(this.windowBreakpoint), right: horizontalInset(this.windowBreakpoint) })
        }

        if (this.errorText) {
          Column() {
            OrcaInlineBanner({
              message: this.errorText,
              tone: 'error'
            })
          }
          .width('100%')
          .padding({ left: horizontalInset(this.windowBreakpoint), right: horizontalInset(this.windowBreakpoint) })
        }

        Refresh({ refreshing: $$this.refreshing }) {
          if (this.loading && this.changes.length === 0) {
            Scroll() {
              Column() {
                OrcaSkeletonCard({ rowCount: 5, showAvatar: true })
              }
              .width('100%')
              .padding({
                left: horizontalInset(this.windowBreakpoint),
                right: horizontalInset(this.windowBreakpoint),
                top: OrcaSpacing.SM,
                bottom: OrcaSpacing.LG
              })
            }
            .width('100%')
            .height('100%')
          } else if (this.changes.length === 0) {
            List() {
              ListItem() {
                EmptyStateView({
                  symbolIcon: $r('sys.symbol.checkmark_circle'),
                  title: t('sourceControl.harmony.cleanTitle'),
                  subtitle: t('sourceControl.harmony.cleanSubtitle')
                })
              }
            }
            .width('100%')
            .height('100%')
          } else {
            List({ space: OrcaSpacing.SM }) {
              ForEach(this.changes, (entry: GitChangeEntry) => {
                ListItem() {
                  OrcaGroupedCard({ cardRadius: OrcaRadius.SURFACE }) {
                    Row({ space: OrcaSpacing.MD }) {
                      Text(entry.status)
                        .fontSize($r('app.float.orca_meta_size'))
                        .fontFamily(OrcaTypography.MONO_FAMILY)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.gitStatusColor(entry.status))
                        .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
                        .width(26)
                        .height(26)
                        .textAlign(TextAlign.Center)
                        .borderRadius(OrcaRadius.TILE)
                        .backgroundColor($r('app.color.orca_composer_control'))

                      Column({ space: OrcaSpacing.XS }) {
                        Text(entry.path)
                          .fontSize($r('app.float.orca_rowtitle_size'))
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('app.color.orca_foreground'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        OrcaStatusPill({
                          label: entry.staged
                            ? t('sourceControl.harmony.staged')
                            : t('sourceControl.harmony.unstaged'),
                          tone: entry.staged ? 'done' : 'muted'
                        })
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      OrcaIconButton({
                        symbol: $r(entry.staged ? 'sys.symbol.minus' : 'sys.symbol.plus'),
                        iconSize: OrcaIconSize.LG,
                        buttonSize: 40,
                        glass: true,
                        a11yLabel: entry.staged
                          ? t('sourceControl.harmony.unstageFile')
                          : t('sourceControl.harmony.stageFile'),
                        onTap: () => void this.toggleStage(entry)
                      })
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
                      systemKits.haptics.impact('selection');
                      void this.openDiff(entry);
                    })
                  }
                }
                .swipeAction({
                  start: {
                    builder: () => {
                      this.stageSwipeBuilder(entry);
                    }
                  },
                  edgeEffect: SwipeEdgeEffect.Spring
                })
              }, (entry: GitChangeEntry, idx: number) => `${idx}:${entry.staged}:${entry.path}`)
            }
            .cachedCount(6)
            .scrollBar(BarState.Auto)
            .width('100%')
            .height('100%')
            .edgeEffect(EdgeEffect.Spring)
            .padding({
              left: horizontalInset(this.windowBreakpoint),
              right: horizontalInset(this.windowBreakpoint),
              top: OrcaSpacing.XS,
              bottom: OrcaSpacing.LG
            })
          }
        }
        .layoutWeight(1)
        .width('100%')
        .onRefreshing(() => {
          this.refreshing = true;
          void this.loadStatus();
        })
      }
      .layoutWeight(1)
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.windowBreakpoint) })

      Column() {
        Row({ space: OrcaSpacing.SM }) {
          Column() {
            OrcaTextField({
              value: this.commitMessage,
              placeholder: t('sourceControl.harmony.commitPlaceholder'),
              fieldHeight: OrcaTouch.ICON_BUTTON,
              fieldRadius: OrcaRadius.SURFACE,
              onChange: (v: string) => {
                this.commitMessage = v;
              }
            })
          }
          .layoutWeight(1)

          OrcaPrimaryButton({
            label: this.committing ? t('sourceControl.harmony.committing') : t('sourceControl.harmony.commit'),
            fullWidth: false,
            buttonHeight: OrcaTouch.ICON_BUTTON,
            loading: this.committing,
            isEnabled: !this.committing && this.commitMessage.trim().length > 0 && this.changes.length > 0,
            onTap: () => void this.runCommit()
          })
        }
        .width('100%')
        .constraintSize({ maxWidth: contentMaxWidth(this.windowBreakpoint) })
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({
        left: horizontalInset(this.windowBreakpoint),
        right: horizontalInset(this.windowBreakpoint),
        top: 10,
        bottom: safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.MD)
      })
      .backgroundColor($r('app.color.orca_composer_surface'))
      .border({ width: { top: 0.5 }, color: $r('app.color.orca_separator') })
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.orca_grouped'))
    .bindSheet(
      $$this.diffSheetOpen,
      this.diffViewerSheet(),
      orcaSheetOptions(this.windowBreakpoint, SheetSize.LARGE)
    )
  }
}
