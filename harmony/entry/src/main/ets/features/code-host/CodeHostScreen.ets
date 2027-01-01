import { common } from '@kit.AbilityKit';
import {
  CodeHostStateFilter,
  codeHostStore,
  CodeHostTab
} from '../../application/code-host/code-host-store';
import {
  CodeHostIssueSummary,
  CodeHostPullRequestSummary
} from '../../application/code-host/code-host-types';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { ShellStore } from '../../state/ShellStore';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { AppInlineBanner } from '../../ui/AppFormRows';
import {
  AppFilterChip,
  AppGroupedCard,
  AppIconButton,
  AppPrimaryButton,
  AppSkeletonCard,
  AppStatusPill
} from '../../ui/AppPrimitives';
import { appSheetOptions } from '../../ui/AppSheet';
import {
  appScrollBarState,
  appScrollBarWidth,
  contentMaxWidth,
  horizontalInset,
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTypography
} from '../../ui/AppTheme';
import { EmptyStateView, PageHeaderBar } from '../../ui/StatusViews';
import { CodeHostDetailSheet } from './CodeHostDetailSheet';

@ComponentV2
export struct CodeHostScreen {
  @Param shell: ShellStore = new ShellStore();
  @Param breakpoint: BreakpointType = 'sm';
  @Param initialRepo: string = '';
  @Param initialPrNumber: number = 0;
  @Event onBack: () => void = () => {};
  @Event onOpenSettings: () => void = () => {};

  @Local private storeRev: number = 0;
  @Local private activeTab: CodeHostTab = 'prs';
  @Local private stateFilter: CodeHostStateFilter = 'open';
  @Local private refreshing: boolean = false;
  @Local private detailOpen: boolean = false;
  @Local private detailRepo: string = '';
  @Local private detailNumber: number = 0;
  @Local private detailIsPr: boolean = true;

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  private unsubStore: (() => void) | null = null;

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  aboutToAppear(): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      codeHostStore.ensureLoaded(ctx);
    } catch {
      // Context optional if already initialized
    }
    if (this.initialRepo.length > 0) {
      codeHostStore.setActiveRepo(this.initialRepo);
    }
    this.storeRev = codeHostStore.rev;
    this.unsubStore = codeHostStore.subscribe(() => {
      this.storeRev = codeHostStore.rev;
      if (!codeHostStore.loadingList) {
        this.refreshing = false;
      }
    });
    if (codeHostStore.isConfigured() && codeHostStore.activeRepo.length > 0) {
      void codeHostStore.refreshActiveList(this.activeTab, this.stateFilter);
    }
    if (this.initialPrNumber > 0 && this.initialRepo.length > 0) {
      this.openDetail(this.initialRepo, this.initialPrNumber, true);
    }
  }

  aboutToDisappear(): void {
    if (this.unsubStore) {
      this.unsubStore();
      this.unsubStore = null;
    }
  }

  private openDetail(repoFullName: string, number: number, isPr: boolean): void {
    this.detailRepo = repoFullName;
    this.detailNumber = number;
    this.detailIsPr = isPr;
    this.detailOpen = true;
  }

  private refresh(): void {
    void codeHostStore.refreshActiveList(this.activeTab, this.stateFilter);
  }

  private prStateLabel(pr: CodeHostPullRequestSummary): string {
    if (pr.draft) {
      return t('codehost.stateDraft');
    }
    if (pr.state === 'merged') {
      return t('codehost.stateMerged');
    }
    return pr.state === 'closed' ? t('codehost.stateClosed') : t('codehost.stateOpen');
  }

  @Builder
  private headerTrailing() {
    AppIconButton({
      symbol: $r('sys.symbol.gearshape'),
      iconSize: AppIconSize.MD,
      buttonSize: 38,
      a11yLabel: t('codehost.settingsTitle'),
      onTap: () => this.onOpenSettings()
    })
  }

  @Builder
  private detailSheetBuilder() {
    CodeHostDetailSheet({
      shell: this.shell,
      repoFullName: this.detailRepo,
      itemNumber: this.detailNumber,
      isPullRequest: this.detailIsPr,
      onClose: () => {
        this.detailOpen = false;
      }
    })
  }

  build() {
    Column({ space: AppSpacing.SM }) {
      PageHeaderBar({
        title: t('codehost.title'),
        subtitle: this.storeRev >= 0 ? codeHostStore.activeRepo : '',
        showBack: true,
        onBack: () => this.onBack(),
        trailing: () => {
          this.headerTrailing();
        }
      })

      if (this.storeRev >= 0 && !codeHostStore.isConfigured()) {
        Column({ space: AppSpacing.MD }) {
          EmptyStateView({
            symbolIcon: $r('sys.symbol.link'),
            title: t('codehost.emptyTitle'),
            subtitle: t('codehost.emptySubtitle')
          })
          AppPrimaryButton({
            label: t('codehost.openSettings'),
            fullWidth: false,
            onTap: () => this.onOpenSettings()
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        Column({ space: AppSpacing.SM }) {
          if (this.storeRev >= 0 && codeHostStore.config.watchedRepos.length > 0) {
            Scroll() {
              Row({ space: AppSpacing.XS }) {
                ForEach(
                  codeHostStore.config.watchedRepos,
                  (repoName: string) => {
                    AppFilterChip({
                      label: repoName,
                      selected: codeHostStore.activeRepo === repoName,
                      chipHeight: 34,
                      onTap: () => {
                        codeHostStore.setActiveRepo(repoName);
                        this.refresh();
                      }
                    })
                  },
                  (repoName: string) => repoName
                )
              }
              .padding({
                left: horizontalInset(this.effectiveBreakpoint()),
                right: horizontalInset(this.effectiveBreakpoint())
              })
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')
              .edgeEffect(EdgeEffect.Spring)
          }

          Row({ space: AppSpacing.XS }) {
            AppFilterChip({
              label: t('codehost.tabPrs'),
              selected: this.activeTab === 'prs',
              chipHeight: 34,
              onTap: () => {
                this.activeTab = 'prs';
                this.refresh();
              }
            })
            AppFilterChip({
              label: t('codehost.tabIssues'),
              selected: this.activeTab === 'issues',
              chipHeight: 34,
              onTap: () => {
                this.activeTab = 'issues';
                this.refresh();
              }
            })
            Blank()
            AppFilterChip({
              label: this.stateFilter === 'open' ? t('codehost.filterOpen') : t('codehost.filterClosed'),
              selected: true,
              chipHeight: 34,
              onTap: () => {
                this.stateFilter = this.stateFilter === 'open' ? 'closed' : 'open';
                this.refresh();
              }
            })
          }
          .width('100%')
          .padding({
            left: horizontalInset(this.effectiveBreakpoint()),
            right: horizontalInset(this.effectiveBreakpoint())
          })

          if (this.storeRev >= 0 && codeHostStore.authExpired) {
            Column() {
              AppInlineBanner({
                message: t('codehost.authExpired'),
                tone: 'error'
              })
            }
            .width('100%')
            .padding({
              left: horizontalInset(this.effectiveBreakpoint()),
              right: horizontalInset(this.effectiveBreakpoint())
            })
          } else if (this.storeRev >= 0 && codeHostStore.listError.length > 0) {
            Column() {
              AppInlineBanner({
                message: codeHostStore.listError,
                tone: 'warning'
              })
            }
            .width('100%')
            .padding({
              left: horizontalInset(this.effectiveBreakpoint()),
              right: horizontalInset(this.effectiveBreakpoint())
            })
          }

          Refresh({ refreshing: this.refreshing!! }) {
            if (this.storeRev >= 0 && codeHostStore.loadingList &&
              ((this.activeTab === 'prs' && codeHostStore.pullRequests.length === 0) ||
                (this.activeTab === 'issues' && codeHostStore.issues.length === 0))) {
              Column() {
                AppSkeletonCard({ rowCount: 5, showAvatar: false })
              }
              .width('100%')
              .padding({
                left: horizontalInset(this.effectiveBreakpoint()),
                right: horizontalInset(this.effectiveBreakpoint())
              })
            } else if (this.activeTab === 'prs') {
              if (codeHostStore.pullRequests.length === 0) {
                EmptyStateView({
                  symbolIcon: $r('sys.symbol.checkmark_circle'),
                  title: t('codehost.noItemsTitle'),
                  subtitle: t('codehost.noItemsSubtitle')
                })
              } else {
                List({ space: AppSpacing.SM }) {
                  ForEach(
                    codeHostStore.pullRequests,
                    (pr: CodeHostPullRequestSummary) => {
                      ListItem() {
                        AppGroupedCard({ cardRadius: AppRadius.SURFACE, cardPadding: AppSpacing.MD }) {
                          Column({ space: AppSpacing.XS }) {
                            Row({ space: AppSpacing.SM }) {
                              Text(`#${pr.number}`)
                                .fontSize($r('app.float.orca_meta_size'))
                                .fontFamily(AppTypography.MONO_FAMILY)
                                .fontColor($r('app.color.orca_muted'))
                              AppStatusPill({
                                label: this.prStateLabel(pr),
                                tone: pr.state === 'merged' ? 'done' : (pr.draft ? 'muted' : 'working')
                              })
                              Blank()
                              Text(`@${pr.author}`)
                                .fontSize($r('app.float.orca_badge_size'))
                                .fontColor($r('app.color.orca_muted'))
                            }
                            .width('100%')
                            Text(pr.title)
                              .fontSize($r('app.float.orca_rowtitle_size'))
                              .fontWeight(FontWeight.Medium)
                              .fontColor($r('app.color.orca_foreground'))
                              .width('100%')
                              .maxLines(2)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                            Text(`${pr.headRef} → ${pr.baseRef}`)
                              .fontSize($r('app.float.orca_badge_size'))
                              .fontFamily(AppTypography.MONO_FAMILY)
                              .fontColor($r('app.color.orca_muted'))
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                          }
                          .width('100%')
                          .alignItems(HorizontalAlign.Start)
                          .onClick(() => this.openDetail(pr.repoFullName, pr.number, true))
                        }
                      }
                    },
                    (pr: CodeHostPullRequestSummary) => `${pr.repoFullName}#${pr.number}:${pr.updatedAt}`
                  )
                }
                .scrollBar(appScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
                .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
                .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
                .width('100%')
                .height('100%')
                .padding({
                  left: horizontalInset(this.effectiveBreakpoint()),
                  right: horizontalInset(this.effectiveBreakpoint()),
                  bottom: AppSpacing.LG
                })
              }
            } else {
              if (codeHostStore.issues.length === 0) {
                EmptyStateView({
                  symbolIcon: $r('sys.symbol.checkmark_circle'),
                  title: t('codehost.noItemsTitle'),
                  subtitle: t('codehost.noItemsSubtitle')
                })
              } else {
                List({ space: AppSpacing.SM }) {
                  ForEach(
                    codeHostStore.issues,
                    (issue: CodeHostIssueSummary) => {
                      ListItem() {
                        AppGroupedCard({ cardRadius: AppRadius.SURFACE, cardPadding: AppSpacing.MD }) {
                          Column({ space: AppSpacing.XS }) {
                            Row({ space: AppSpacing.SM }) {
                              Text(`#${issue.number}`)
                                .fontSize($r('app.float.orca_meta_size'))
                                .fontFamily(AppTypography.MONO_FAMILY)
                                .fontColor($r('app.color.orca_muted'))
                              AppStatusPill({
                                label: issue.state === 'closed' ? t('codehost.stateClosed') : t('codehost.stateOpen'),
                                tone: issue.state === 'closed' ? 'muted' : 'done'
                              })
                              Blank()
                              Text(`@${issue.author}`)
                                .fontSize($r('app.float.orca_badge_size'))
                                .fontColor($r('app.color.orca_muted'))
                            }
                            .width('100%')
                            Text(issue.title)
                              .fontSize($r('app.float.orca_rowtitle_size'))
                              .fontWeight(FontWeight.Medium)
                              .fontColor($r('app.color.orca_foreground'))
                              .width('100%')
                              .maxLines(2)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                          }
                          .width('100%')
                          .alignItems(HorizontalAlign.Start)
                          .onClick(() => this.openDetail(issue.repoFullName, issue.number, false))
                        }
                      }
                    },
                    (issue: CodeHostIssueSummary) => `${issue.repoFullName}#${issue.number}:${issue.updatedAt}`
                  )
                }
                .scrollBar(appScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
                .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
                .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
                .width('100%')
                .height('100%')
                .padding({
                  left: horizontalInset(this.effectiveBreakpoint()),
                  right: horizontalInset(this.effectiveBreakpoint()),
                  bottom: AppSpacing.LG
                })
              }
            }
          }
          .layoutWeight(1)
          .width('100%')
          .onRefreshing(() => {
            this.refreshing = true;
            this.refresh();
          })
        }
        .layoutWeight(1)
        .width('100%')
        .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
      }

      Column().width(0).height(0)
        .bindSheet(
          this.detailOpen!!,
          this.detailSheetBuilder(),
          appSheetOptions(this.effectiveBreakpoint(), SheetSize.LARGE, () => {
            this.detailOpen = false;
          })
        )
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.orca_grouped'))
  }
}
