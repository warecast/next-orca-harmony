import { HarmonyI18nKey, I18nParams, t } from '../../i18n/harmony-i18n';
import {
  MOBILE_TASKS_CAPABILITY,
  TaskItemEntry,
  TaskSectionGroup
} from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { PairedHost } from '../../persistence/host-store';
import {
  GitHubTaskKind,
  GitHubTaskPreset,
  GitLabTaskFilter,
  GitLabTaskView,
  JiraTaskFilter,
  LinearTaskFilter,
  LinearTaskGroupBy,
  TasksProvider
} from '../../platform/contracts';
import { systemKits } from '../../platform/system-kits-facade';
import { AppStore } from '../../state/AppStore';
import { BasicDataSource } from '../../state/DataSource';
import { showHarmonySnackBar } from '../../ui/Feedback';
import { OrcaInlineBanner, OrcaLoadingBanner } from '../../ui/OrcaFormRows';
import {
  OrcaFilterChip,
  OrcaGroupedCard,
  OrcaSecondaryButton,
  OrcaSkeletonCard
} from '../../ui/OrcaPrimitives';
import { orcaSheetOptions } from '../../ui/OrcaSheet';
import {
  floatingTabBottomClearance,
  gridLanes,
  horizontalInset,
  OrcaRadius,
  OrcaSpacing,
  OrcaTouch,
  safeBottomInset
} from '../../ui/OrcaTheme';
import {
  EmptyStateView,
  OrcaSearchHeader,
  PageHeaderBar,
  SectionHeaderView
} from '../../ui/StatusViews';
import { TaskDetailSheet } from './TaskDetailSheet';
import { TaskRowCard, taskProviderLabel } from './TaskRowCard';
import { TasksFilterSheet } from './TasksFilterSheet';

const DEFAULT_PROVIDERS: TasksProvider[] = ['github', 'gitlab', 'linear', 'jira'];

const GITHUB_PRESET_KEYS: Record<string, HarmonyI18nKey> = {
  'issues': 'tasks.harmony.presets.issues',
  'my_issues': 'tasks.harmony.presets.myIssues',
  'prs': 'tasks.harmony.presets.prs',
  'my_prs': 'tasks.harmony.presets.myPrs',
  'review_requested': 'tasks.harmony.presets.reviewRequested'
};

@Component
export struct TasksScreen {
  store: AppStore = new AppStore();
  @Prop @Watch('syncData') rev: number = 0;
  @Prop breakpoint: BreakpointType = 'sm';
  embeddedInTab: boolean = false;
  @Prop routeHostId: string = '';
  onBack: () => void = () => {};

  private readonly taskSource: BasicDataSource<TaskItemEntry> = new BasicDataSource<TaskItemEntry>();

  @State private connectedHostsList: PairedHost[] = [];
  @State private taskHost: string = '';
  @State private tasksSupported: boolean = true;
  @State private tasksLoading: boolean = false;
  @State private tasksLoadingMore: boolean = false;
  @State private tasksHasMore: boolean = false;
  @State private tasksNotice: string = '';
  @State private tasksError: string = '';

  @State private provider: TasksProvider = 'github';
  @State private githubKind: GitHubTaskKind = 'issues';
  @State private githubPreset: GitHubTaskPreset = 'issues';
  @State private githubRepoIds: string[] = [];
  @State private gitlabView: GitLabTaskView = 'issues';
  @State private gitlabFilter: GitLabTaskFilter = 'opened';
  @State private linearFilter: LinearTaskFilter = 'assigned';
  @State private linearGroupBy: LinearTaskGroupBy = 'status';
  @State private jiraFilter: JiraTaskFilter = 'assigned';
  @State private searchQuery: string = '';
  @State private visibleProviders: TasksProvider[] = DEFAULT_PROVIDERS;
  @State private activeFilterCount: number = 0;

  @State private taskItems: TaskItemEntry[] = [];
  @State private taskSections: TaskSectionGroup[] = [];

  @State private refreshing: boolean = false;
  @State private filterSheetOpen: boolean = false;
  @State private detailOpen: boolean = false;
  @State private selectedTask: TaskItemEntry | null = null;
  @State private searchResetTrigger: number = 0;
  @State private localWidthVp: number = 0;
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;
  private lastAutoHydratedHost: string = '';
  private lastSnackError: string = '';
  private uiAttached: boolean = false;

  aboutToAppear(): void {
    this.uiAttached = true;
    this.syncData();
    if (this.routeHostId && this.store.taskHost !== this.routeHostId) {
      this.taskHost = this.routeHostId;
      void this.store.loadTasks(this.routeHostId, false);
    }
    this.ensureHydrated();
  }

  aboutToDisappear(): void {
    this.uiAttached = false;
  }

  private syncData(): void {
    this.connectedHostsList = this.store.hosts.filter(
      (host: PairedHost) => this.store.connectedIds.includes(host.id)
    );
    this.taskHost = this.store.taskHost;
    this.tasksSupported = this.store.tasksSupported;
    this.tasksLoading = this.store.tasksLoading;
    this.tasksLoadingMore = this.store.tasksLoadingMore;
    this.tasksHasMore = this.store.tasksHasMore;
    this.tasksNotice = this.store.tasksNotice;
    this.tasksError = this.store.tasksError;

    const f = this.store.tasksFilterState;
    this.provider = f.provider;
    this.githubKind = f.githubKind;
    this.githubPreset = f.githubPreset;
    this.githubRepoIds = f.githubRepoIds.slice();
    this.gitlabView = f.gitlabView;
    this.gitlabFilter = f.gitlabFilter;
    this.linearFilter = f.linearFilter;
    this.linearGroupBy = f.linearGroupBy;
    this.jiraFilter = f.jiraFilter;
    if (this.searchQuery !== f.searchQuery && f.searchQuery === '') {
      this.searchResetTrigger++;
    }
    this.searchQuery = f.searchQuery;
    this.activeFilterCount = this.store.activeTasksFilterCount();

    const hydration = this.store.taskHydration;
    if (hydration && hydration.visibleProviders.length > 0) {
      const next: TasksProvider[] = [];
      for (const p of hydration.visibleProviders) {
        const cast = p as TasksProvider;
        if (!next.includes(cast)) {
          next.push(cast);
        }
      }
      if (!next.includes(f.provider)) {
        next.push(f.provider);
      }
      this.visibleProviders = next;
    } else {
      this.visibleProviders = DEFAULT_PROVIDERS;
    }

    this.taskItems = this.store.taskItems.slice();
    this.taskSections = this.store.taskSections.slice();
    this.taskSource.setItems(this.taskItems);

    if (this.uiAttached && this.tasksError && this.taskItems.length > 0 && this.tasksError !== this.lastSnackError) {
      this.lastSnackError = this.tasksError;
      try {
        showHarmonySnackBar(
          this.getUIContext(),
          this.tasksError,
          true,
          t('common.retry'),
          () => {
            void this.store.loadTasksForCurrentFilter(true);
          }
        );
      } catch {
        // Ignore if UIContext is unavailable
      }
    } else if (!this.tasksError) {
      this.lastSnackError = '';
    }

    this.ensureHydrated();
  }

  private ensureHydrated(): void {
    if (this.connectedHostsList.length === 0) {
      return;
    }
    const preferredHost = this.store.taskHost
      || (this.connectedHostsList.some((h: PairedHost) => h.id === this.store.catalogHost)
        ? this.store.catalogHost
        : '')
      || this.connectedHostsList[0]?.id
      || '';
    if (!preferredHost) {
      return;
    }
    const needsHydration = !this.store.taskHost || !this.store.taskHydration;
    if (needsHydration && !this.store.tasksLoading && this.lastAutoHydratedHost !== preferredHost) {
      this.lastAutoHydratedHost = preferredHost;
      void this.store.hydrateTasksForHost(preferredHost);
    }
  }

  private currentHostName(): string {
    const found = this.store.hosts.find((h: PairedHost) => h.id === this.taskHost);
    return found?.name ?? this.connectedHostsList[0]?.name ?? '';
  }

  private repoScopeText(): string {
    if (this.githubRepoIds.length > 0) {
      const p: I18nParams = {};
      p['count'] = this.githubRepoIds.length;
      return t('tasks.harmony.summaryReposCount', p);
    }
    return t('tasks.harmony.summaryAllRepos');
  }

  private linearGroupByLabel(): string {
    if (this.linearGroupBy === 'status') {
      return t('tasks.harmony.presets.groupStatus');
    }
    if (this.linearGroupBy === 'assignee') {
      return t('tasks.harmony.presets.groupAssignee');
    }
    if (this.linearGroupBy === 'priority') {
      return t('tasks.harmony.presets.groupPriority');
    }
    if (this.linearGroupBy === 'team') {
      return t('tasks.harmony.presets.groupTeam');
    }
    return t('tasks.harmony.presets.groupNone');
  }

  private filterSummaryText(): string {
    if (this.provider === 'github') {
      const presetKey = GITHUB_PRESET_KEYS[this.githubPreset];
      const presetText = presetKey ? t(presetKey) : this.githubKind;
      return `${presetText} · ${this.repoScopeText()}`;
    }
    if (this.provider === 'gitlab') {
      if (this.gitlabView === 'todos') {
        return t('tasks.harmony.presets.glTodos');
      }
      const viewText = this.gitlabView === 'mrs'
        ? t('tasks.harmony.presets.glMrs')
        : t('tasks.harmony.presets.glIssues');
      const stateText = this.gitlabFilter === 'merged'
        ? t('tasks.harmony.presets.merged')
        : this.gitlabFilter === 'closed'
          ? t('tasks.harmony.presets.closed')
          : this.gitlabFilter === 'all'
            ? t('tasks.harmony.presets.all')
            : t('tasks.harmony.presets.open');
      return `${viewText} · ${stateText} · ${this.repoScopeText()}`;
    }
    if (this.provider === 'linear') {
      const filterText = this.linearFilter === 'assigned'
        ? t('tasks.harmony.presets.linearMyIssues')
        : this.linearFilter === 'created'
          ? t('tasks.harmony.presets.linearCreated')
          : this.linearFilter === 'completed'
            ? t('tasks.harmony.presets.linearCompleted')
            : t('tasks.harmony.presets.linearAll');
      let groupText: string;
      if (this.linearGroupBy === 'none') {
        groupText = t('tasks.harmony.presets.groupFlat');
      } else {
        const gp: I18nParams = {};
        gp['group'] = this.linearGroupByLabel();
        groupText = t('tasks.harmony.summaryByGroup', gp);
      }
      return `${filterText} · ${groupText}`;
    }
    return this.jiraFilter === 'assigned'
      ? t('tasks.harmony.presets.jiraAssigned')
      : this.jiraFilter === 'reported'
        ? t('tasks.harmony.presets.jiraReported')
        : t('tasks.harmony.presets.jiraAll');
  }

  private unsupportedCapabilitySubtitle(): string {
    const p: I18nParams = {};
    p['capability'] = MOBILE_TASKS_CAPABILITY;
    return t('tasks.harmony.unsupportedSubtitle', p);
  }

  private isInSplitPane(): boolean {
    if (this.localWidthVp > 0) {
      return this.localWidthVp < 560;
    }
    return this.embeddedInTab && this.breakpoint === 'lg';
  }

  private taskLanes(): number {
    if (this.taskItems.length === 0) {
      return 1;
    }
    return gridLanes(this.breakpoint, this.isInSplitPane());
  }

  private shouldShowGroupedSections(): boolean {
    return this.provider === 'linear'
      && this.linearGroupBy !== 'none'
      && this.taskSections.length > 0;
  }

  private async handleRefresh(): Promise<void> {
    this.refreshing = true;
    const hostId = this.taskHost || this.connectedHostsList[0]?.id || '';
    if (hostId) {
      if (!this.store.taskHydration || this.store.taskHost !== hostId) {
        await this.store.hydrateTasksForHost(hostId);
      } else {
        await this.store.loadTasksForCurrentFilter(true);
      }
    }
    this.refreshing = false;
  }

  private openTaskDetail(item: TaskItemEntry): void {
    systemKits.haptics.impact('selection');
    this.selectedTask = item;
    this.detailOpen = true;
    void this.store.loadTaskDetail(item);
  }

  @Builder
  private hostPickerLeadingSlot() {
    Select(this.connectedHostsList.map((host: PairedHost): SelectOption => ({ value: this.store.displayHostName(host.id, host.name) })))
      .selected(Math.max(0, this.connectedHostsList.findIndex((h: PairedHost) => h.id === this.taskHost)))
      .value(this.currentHostName())
      .layoutWeight(this.breakpoint === 'lg' ? 0 : 1)
      .constraintSize({ minWidth: 110, maxWidth: 180 })
      .onSelect((i: number) => {
        const host = this.connectedHostsList[i];
        if (host) {
          systemKits.haptics.impact('selection');
          void this.store.hydrateTasksForHost(host.id);
        }
      })
  }

  @Builder
  private standaloneHeader() {
    Column() {
      PageHeaderBar({
        title: t('tasks.harmony.title'),
        subtitle: this.currentHostName(),
        showBack: true,
        onBack: () => this.onBack()
      })

      if (this.connectedHostsList.length > 0) {
        OrcaSearchHeader({
          breakpoint: this.breakpoint,
          searchQuery: this.searchQuery,
          searchPlaceholder: t('tasks.harmony.searchPlaceholder'),
          cancelLabel: t('common.cancel'),
          searchA11yLabel: t('tasks.harmony.searchPlaceholder'),
          filterA11yLabel: t('tasks.harmony.filterA11y'),
          showSearch: true,
          showFilter: true,
          filterCount: this.activeFilterCount,
          glassButtons: true,
          inlineSearchWidth: 0,
          searchInputIdPrefix: 'tasks_search_header',
          resetTrigger: this.searchResetTrigger,
          leadingSlot: () => {
            this.hostPickerLeadingSlot();
          },
          onSearchChange: (q: string) => {
            this.searchQuery = q;
            this.store.setTasksSearchQuery(q);
          },
          onSearchSubmit: (q: string) => {
            this.store.setTasksSearchQuery(q);
          },
          onOpenFilter: () => {
            this.filterSheetOpen = true;
          }
        })
      }
    }
    .width('100%')
  }

  @Builder
  private providerQuickStrip() {
    Column({ space: OrcaSpacing.SM }) {
      if (this.visibleProviders.length > 1) {
        Scroll() {
          Row({ space: OrcaSpacing.SM }) {
            ForEach(this.visibleProviders, (p: TasksProvider) => {
              OrcaFilterChip({
                label: taskProviderLabel(p),
                selected: this.provider === p,
                onTap: () => {
                  if (this.provider !== p) {
                    this.store.setTasksProvider(p);
                  }
                }
              })
            }, (p: TasksProvider) => `strip:${p}`)

            OrcaFilterChip({
              label: this.filterSummaryText(),
              selected: this.activeFilterCount > 0,
              leadingSymbol: $r('sys.symbol.slider_horizontal_2'),
              onTap: () => {
                this.filterSheetOpen = true;
              }
            })
          }
          .padding({
            left: horizontalInset(this.breakpoint),
            right: horizontalInset(this.breakpoint),
            top: OrcaSpacing.XS,
            bottom: OrcaSpacing.XS
          })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .fadingEdge(true)
        .width('100%')
      } else {
        Row({ space: OrcaSpacing.SM }) {
          OrcaFilterChip({
            label: taskProviderLabel(this.provider),
            selected: true,
            onTap: () => {}
          })

          OrcaFilterChip({
            label: this.filterSummaryText(),
            selected: this.activeFilterCount > 0,
            leadingSymbol: $r('sys.symbol.slider_horizontal_2'),
            onTap: () => {
              this.filterSheetOpen = true;
            }
          })
          Blank()
        }
        .width('100%')
        .padding({
          left: horizontalInset(this.breakpoint),
          right: horizontalInset(this.breakpoint),
          top: OrcaSpacing.XS,
          bottom: OrcaSpacing.XS
        })
      }
    }
    .width('100%')
    .padding({ top: OrcaSpacing.XS, bottom: OrcaSpacing.XS })
  }

  @Builder
  private taskDetailSheetBuilder() {
    TaskDetailSheet({
      store: this.store,
      rev: this.rev,
      item: this.selectedTask,
      onClose: () => {
        this.detailOpen = false;
      }
    })
  }

  @Builder
  private filterSheetBuilder() {
    TasksFilterSheet({
      store: this.store,
      rev: this.rev,
      onClose: () => {
        this.filterSheetOpen = false;
      }
    })
  }

  build() {
    Column() {
      if (!this.embeddedInTab) {
        this.standaloneHeader()
      }

      if (this.connectedHostsList.length === 0) {
        Column() {
          EmptyStateView({
            title: t('tasks.harmony.noHostTitle'),
            subtitle: t('tasks.harmony.noHostSubtitle'),
            icon: $r('app.media.orca_laptop')
          })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (!this.tasksSupported) {
        Column() {
          EmptyStateView({
            title: t('tasks.harmony.unsupportedTitle'),
            subtitle: this.unsupportedCapabilitySubtitle(),
            icon: $r('app.media.orca_tasks'),
            actionLabel: t('common.retry'),
            onAction: () => {
              if (this.taskHost) {
                void this.store.hydrateTasksForHost(this.taskHost);
              }
            }
          })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        this.providerQuickStrip()

        if (this.tasksNotice) {
          Column() {
            OrcaInlineBanner({
              message: this.tasksNotice,
              tone: 'warning',
              cardRadius: OrcaRadius.SURFACE
            })
          }
          .width('100%')
          .padding({
            left: horizontalInset(this.breakpoint),
            right: horizontalInset(this.breakpoint),
            bottom: OrcaSpacing.XS
          })
        }

        if (this.tasksLoading && this.taskItems.length === 0) {
          Column({ space: OrcaSpacing.MD }) {
            OrcaSkeletonCard({ rowCount: 5, showAvatar: false })
          }
          .width('100%')
          .layoutWeight(1)
          .padding({
            left: horizontalInset(this.breakpoint),
            right: horizontalInset(this.breakpoint),
            top: OrcaSpacing.SM
          })
        } else {
          Refresh({ refreshing: $$this.refreshing }) {
            if (this.tasksError && this.taskItems.length === 0) {
              List() {
                ListItem() {
                  EmptyStateView({
                    title: t('tasks.harmony.loadFailedTitle'),
                    subtitle: this.tasksError,
                    icon: $r('app.media.orca_tasks'),
                    actionLabel: t('common.retry'),
                    onAction: () => {
                      void this.store.loadTasksForCurrentFilter(true);
                    }
                  })
                }
              }
              .width('100%')
              .height('100%')
            } else if (this.taskItems.length === 0) {
              List() {
                ListItem() {
                  EmptyStateView({
                    title: t('tasks.harmony.emptyTitle'),
                    subtitle: this.searchQuery.trim().length > 0
                      ? t('tasks.harmony.emptySearchSubtitle')
                      : t('tasks.harmony.emptyFilterSubtitle'),
                    icon: $r('app.media.orca_tasks'),
                    actionLabel: this.activeFilterCount > 0 || this.searchQuery.trim().length > 0
                      ? t('tasks.harmony.resetFilters')
                      : t('common.refresh'),
                    onAction: () => {
                      if (this.activeFilterCount > 0 || this.searchQuery.trim().length > 0) {
                        this.store.resetTasksFilters();
                      } else {
                        void this.store.loadTasksForCurrentFilter(true);
                      }
                    }
                  })
                }
              }
              .width('100%')
              .height('100%')
            } else if (this.shouldShowGroupedSections()) {
              List({ space: 0 }) {
                ForEach(this.taskSections, (section: TaskSectionGroup) => {
                  ListItem() {
                    SectionHeaderView({
                      title: section.label,
                      countText: `${section.items.length}`
                    })
                  }
                  ListItem() {
                    OrcaGroupedCard({ cardRadius: OrcaRadius.CARD }) {
                      ForEach(section.items, (item: TaskItemEntry, idx: number) => {
                        if (idx > 0) {
                          Divider()
                            .color($r('app.color.orca_border'))
                            .strokeWidth(0.5)
                            .margin({ left: 14 })
                        }
                        TaskRowCard({
                          item: item,
                          embedded: true,
                          onTap: () => this.openTaskDetail(item)
                        })
                      }, (item: TaskItemEntry) => item.key)
                    }
                  }
                }, (section: TaskSectionGroup) => `sec:${section.key}:${section.items.length}`)
              }
              .cachedCount(6)
              .chainAnimation(true)
              .fadingEdge(true)
              .width('100%')
              .height('100%')
              .padding({
                left: horizontalInset(this.breakpoint),
                right: horizontalInset(this.breakpoint),
                bottom: this.embeddedInTab
                  ? floatingTabBottomClearance(this.navIndicatorHeightVp)
                  : safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.XL)
              })
              .scrollBar(BarState.Auto)
              .edgeEffect(EdgeEffect.Spring)
            } else {
              List({ space: OrcaSpacing.SM }) {
                LazyForEach(this.taskSource, (item: TaskItemEntry) => {
                  ListItem() {
                    TaskRowCard({
                      item: item,
                      embedded: false,
                      onTap: () => this.openTaskDetail(item)
                    })
                  }
                }, (item: TaskItemEntry) => item.key)

                if (this.tasksHasMore || this.tasksLoadingMore) {
                  ListItem() {
                    Row() {
                      if (this.tasksLoadingMore) {
                        OrcaLoadingBanner({
                          message: t('tasks.harmony.loadingMore'),
                          compact: true,
                          inline: true
                        })
                      } else {
                        OrcaSecondaryButton({
                          label: t('tasks.harmony.loadMore'),
                          fullWidth: false,
                          buttonHeight: OrcaTouch.COMPACT_CHIP,
                          onTap: () => {
                            void this.store.loadMoreTasks();
                          }
                        })
                      }
                    }
                    .width('100%')
                    .padding({ top: OrcaSpacing.SM, bottom: OrcaSpacing.LG })
                    .justifyContent(FlexAlign.Center)
                  }
                }
              }
              .lanes(this.taskLanes(), OrcaSpacing.MD)
              .cachedCount(6)
              .chainAnimation(true)
              .fadingEdge(true)
              .width('100%')
              .height('100%')
              .padding({
                left: horizontalInset(this.breakpoint),
                right: horizontalInset(this.breakpoint),
                top: OrcaSpacing.XS,
                bottom: this.embeddedInTab
                  ? floatingTabBottomClearance(this.navIndicatorHeightVp)
                  : safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.XL)
              })
              .scrollBar(BarState.Auto)
              .edgeEffect(EdgeEffect.Spring)
              .onReachEnd(() => {
                if (this.tasksHasMore && !this.tasksLoadingMore && !this.tasksLoading) {
                  void this.store.loadMoreTasks();
                }
              })
            }
          }
          .layoutWeight(1)
          .width('100%')
          .onRefreshing(() => void this.handleRefresh())
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
    .onAreaChange((_old: Area, area: Area) => {
      const nextWidth = Number(area.width);
      if (nextWidth > 0 && nextWidth !== this.localWidthVp) {
        this.localWidthVp = nextWidth;
      }
    })
    .bindSheet(
      $$this.detailOpen,
      this.taskDetailSheetBuilder(),
      orcaSheetOptions(this.breakpoint, SheetSize.LARGE, () => {
        this.detailOpen = false;
      })
    )
    .bindSheet(
      $$this.filterSheetOpen,
      this.filterSheetBuilder(),
      orcaSheetOptions(this.breakpoint, SheetSize.LARGE, () => {
        this.filterSheetOpen = false;
      })
    )
  }
}
