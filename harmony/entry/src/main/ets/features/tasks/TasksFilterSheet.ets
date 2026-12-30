import { HarmonyI18nKey, I18nParams, t } from '../../i18n/harmony-i18n';
import {
  RepoCatalogOption,
  TaskJiraSite,
  TaskLinearWorkspace
} from '../../mobile/orca-mobile';
import {
  GitHubTaskKind,
  GitHubTaskPreset,
  GitLabTaskFilter,
  GitLabTaskView,
  JiraTaskFilter,
  LinearTaskFilter,
  LinearTaskGroupBy,
  LinearTaskOrderBy,
  TasksProvider,
  TasksSortBy
} from '../../platform/contracts';
import { systemKits } from '../../platform/system-kits-facade';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { OrcaInlineBanner, OrcaSelectRow } from '../../ui/OrcaFormRows';
import { OrcaFilterChip, OrcaGroupedCard } from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader } from '../../ui/OrcaSheet';
import { OrcaRadius, OrcaSpacing, orcaScrollBarState, orcaScrollBarWidth, safeBottomInset } from '../../ui/OrcaTheme';
import { taskProviderLabel } from './TaskRowCard';

interface FilterChoiceItem {
  id: string;
  labelKey: HarmonyI18nKey;
  descKey?: HarmonyI18nKey;
}

const ALL_PROVIDERS: TasksProvider[] = ['github', 'gitlab', 'linear', 'jira'];

const GITHUB_KIND_ITEMS: FilterChoiceItem[] = [
  { id: 'issues', labelKey: 'tasks.harmony.presets.ghIssuesKind' },
  { id: 'prs', labelKey: 'tasks.harmony.presets.ghPrsKind' }
];

const GITHUB_ISSUE_PRESETS: FilterChoiceItem[] = [
  { id: 'issues', labelKey: 'tasks.harmony.presets.ghOpenIssuesDesc' },
  { id: 'my_issues', labelKey: 'tasks.harmony.presets.ghAssignedDesc' }
];

const GITHUB_PR_PRESETS: FilterChoiceItem[] = [
  { id: 'prs', labelKey: 'tasks.harmony.presets.ghOpenPrsDesc' },
  { id: 'my_prs', labelKey: 'tasks.harmony.presets.myPrs' },
  { id: 'review_requested', labelKey: 'tasks.harmony.presets.reviewRequested' }
];

const GITLAB_VIEW_ITEMS: FilterChoiceItem[] = [
  { id: 'issues', labelKey: 'tasks.harmony.presets.glIssuesKind' },
  { id: 'mrs', labelKey: 'tasks.harmony.presets.glMrsKind' },
  { id: 'todos', labelKey: 'tasks.harmony.presets.glTodosKind' }
];

const GITLAB_FILTER_ITEMS: FilterChoiceItem[] = [
  { id: 'opened', labelKey: 'tasks.harmony.presets.open' },
  { id: 'merged', labelKey: 'tasks.harmony.presets.merged' },
  { id: 'closed', labelKey: 'tasks.harmony.presets.closed' },
  { id: 'all', labelKey: 'tasks.harmony.presets.all' }
];

const LINEAR_FILTER_ITEMS: FilterChoiceItem[] = [
  { id: 'assigned', labelKey: 'tasks.harmony.presets.linearMyIssues' },
  { id: 'created', labelKey: 'tasks.harmony.presets.linearCreated' },
  { id: 'completed', labelKey: 'tasks.harmony.presets.linearCompleted' },
  { id: 'all', labelKey: 'tasks.harmony.presets.linearAll' }
];

const LINEAR_GROUP_ITEMS: FilterChoiceItem[] = [
  { id: 'status', labelKey: 'tasks.harmony.presets.groupStatus' },
  { id: 'assignee', labelKey: 'tasks.harmony.presets.groupAssignee' },
  { id: 'priority', labelKey: 'tasks.harmony.presets.groupPriority' },
  { id: 'team', labelKey: 'tasks.harmony.presets.groupTeam' },
  { id: 'none', labelKey: 'tasks.harmony.presets.groupNone' }
];

const LINEAR_ORDER_ITEMS: FilterChoiceItem[] = [
  { id: 'priority', labelKey: 'tasks.harmony.presets.orderPriority' },
  { id: 'updated', labelKey: 'tasks.harmony.presets.orderUpdated' },
  { id: 'identifier', labelKey: 'tasks.harmony.presets.orderIdentifier' }
];

const JIRA_FILTER_ITEMS: FilterChoiceItem[] = [
  { id: 'assigned', labelKey: 'tasks.harmony.presets.jiraAssigned' },
  { id: 'reported', labelKey: 'tasks.harmony.presets.jiraReported' },
  { id: 'all', labelKey: 'tasks.harmony.presets.jiraAll' }
];

const SORT_ITEMS: FilterChoiceItem[] = [
  {
    id: 'updated',
    labelKey: 'tasks.harmony.presets.sortUpdated',
    descKey: 'tasks.harmony.presets.sortUpdatedDesc'
  },
  {
    id: 'repository',
    labelKey: 'tasks.harmony.presets.sortRepo',
    descKey: 'tasks.harmony.presets.sortRepoDesc'
  }
];

@ComponentV2
export struct TasksFilterSheet {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Event onClose: () => void = () => {};

  private readonly scrollController: Scroller = new Scroller();

  @Computed
  private get provider(): TasksProvider {
    return this.store.tasksFilterState.provider;
  }

  @Computed
  private get githubKind(): GitHubTaskKind {
    return this.store.tasksFilterState.githubKind;
  }

  @Computed
  private get githubPreset(): GitHubTaskPreset {
    return this.store.tasksFilterState.githubPreset;
  }

  @Computed
  private get githubRepoIds(): string[] {
    return this.store.tasksFilterState.githubRepoIds;
  }

  @Computed
  private get gitlabView(): GitLabTaskView {
    return this.store.tasksFilterState.gitlabView;
  }

  @Computed
  private get gitlabFilter(): GitLabTaskFilter {
    return this.store.tasksFilterState.gitlabFilter;
  }

  @Computed
  private get linearFilter(): LinearTaskFilter {
    return this.store.tasksFilterState.linearFilter;
  }

  @Computed
  private get linearGroupBy(): LinearTaskGroupBy {
    return this.store.tasksFilterState.linearGroupBy;
  }

  @Computed
  private get linearOrderBy(): LinearTaskOrderBy {
    return this.store.tasksFilterState.linearOrderBy;
  }

  @Computed
  private get linearWorkspaceId(): string {
    return this.store.tasksFilterState.linearWorkspaceId;
  }

  @Computed
  private get jiraFilter(): JiraTaskFilter {
    return this.store.tasksFilterState.jiraFilter;
  }

  @Computed
  private get jiraSiteId(): string {
    return this.store.tasksFilterState.jiraSiteId || 'all';
  }

  @Computed
  private get sortBy(): TasksSortBy {
    return this.store.tasksFilterState.sortBy;
  }

  @Computed
  private get repoCatalog(): RepoCatalogOption[] {
    return this.store.taskRepoCatalog;
  }

  @Computed
  private get visibleProviders(): TasksProvider[] {
    const hydration = this.store.taskHydration;
    if (!hydration) {
      return ALL_PROVIDERS;
    }
    const nextProviders: TasksProvider[] = [];
    for (const p of hydration.visibleProviders) {
      const cast = p as TasksProvider;
      if (!nextProviders.includes(cast)) {
        nextProviders.push(cast);
      }
    }
    if (!nextProviders.includes(this.provider)) {
      nextProviders.push(this.provider);
    }
    return nextProviders.length > 0 ? nextProviders : ALL_PROVIDERS;
  }

  @Computed
  private get linearWorkspaces(): TaskLinearWorkspace[] {
    return this.store.taskHydration?.linearWorkspaces ?? [];
  }

  @Computed
  private get jiraSites(): TaskJiraSite[] {
    return this.store.taskHydration?.jiraSites ?? [];
  }

  @Computed
  private get linearConnected(): boolean {
    return this.store.taskHydration?.linearConnected ?? false;
  }

  @Computed
  private get jiraConnected(): boolean {
    return this.store.taskHydration?.jiraConnected ?? false;
  }

  @Computed
  private get activeCount(): number {
    return this.store.activeTasksFilterCount();
  }

  private githubPresetList(): FilterChoiceItem[] {
    return this.githubKind === 'prs' ? GITHUB_PR_PRESETS : GITHUB_ISSUE_PRESETS;
  }

  private selectGitHubKind(kind: GitHubTaskKind): void {
    let nextPreset: GitHubTaskPreset = this.githubPreset;
    if (kind === 'issues' && (nextPreset === 'prs' || nextPreset === 'my_prs' || nextPreset === 'review_requested')) {
      nextPreset = 'issues';
    } else if (kind === 'prs' && (nextPreset === 'issues' || nextPreset === 'my_issues')) {
      nextPreset = 'prs';
    }
    this.store.setTasksFilter({
      githubKind: kind,
      githubPreset: nextPreset
    });
  }

  private selectGitHubPreset(preset: GitHubTaskPreset): void {
    const kind: GitHubTaskKind =
      preset === 'prs' || preset === 'my_prs' || preset === 'review_requested' ? 'prs' : 'issues';
    this.store.setTasksFilter({
      githubKind: kind,
      githubPreset: preset
    });
  }

  private isRepoSelected(repoId: string): boolean {
    return this.githubRepoIds.includes(repoId);
  }

  private toggleRepoId(repoId: string): void {
    const next: string[] = [];
    let removed = false;
    for (const id of this.githubRepoIds) {
      if (id === repoId) {
        removed = true;
      } else {
        next.push(id);
      }
    }
    if (!removed) {
      next.push(repoId);
    }
    this.store.setTasksFilter({ githubRepoIds: next });
  }

  private clearRepoSelection(): void {
    this.store.setTasksFilter({ githubRepoIds: [] });
  }

  private repoCountSubtitle(): string {
    const p: I18nParams = {};
    p['count'] = this.repoCatalog.length;
    return t('tasks.harmony.gitReposCount', p);
  }

  @Builder
  private sectionTitle(title: string) {
    Text(title)
      .fontSize($r('app.float.orca_sectionheader_size'))
      .lineHeight($r('app.float.orca_sectionheader_line'))
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.orca_muted'))
      .width('100%')
      .padding({ left: OrcaSpacing.XS, top: OrcaSpacing.XS })
  }

  @Builder
  private choiceGroup(
    items: FilterChoiceItem[],
    selectedId: string,
    keyPrefix: string,
    onPick: (id: string) => void
  ) {
    OrcaGroupedCard({ cardRadius: OrcaRadius.CARD }) {
      ForEach(items, (opt: FilterChoiceItem, idx: number) => {
        if (idx > 0) {
          Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG })
        }
        OrcaSelectRow({
          title: t(opt.labelKey),
          subtitle: opt.descKey ? t(opt.descKey) : '',
          selected: selectedId === opt.id,
          grouped: true,
          onTap: () => onPick(opt.id)
        })
      }, (opt: FilterChoiceItem) => `${keyPrefix}:${opt.id}`)
    }
  }

  @Builder
  private repoScopeSection() {
    if (this.repoCatalog.length > 0) {
      Column({ space: OrcaSpacing.SM }) {
        this.sectionTitle(t('tasks.harmony.repositories'))
        OrcaGroupedCard({ cardRadius: OrcaRadius.CARD }) {
          OrcaSelectRow({
            title: t('tasks.harmony.allRepositories'),
            subtitle: this.repoCountSubtitle(),
            selected: this.githubRepoIds.length === 0,
            grouped: true,
            onTap: () => this.clearRepoSelection()
          })

          ForEach(this.repoCatalog, (repo: RepoCatalogOption) => {
            Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG })
            OrcaSelectRow({
              title: repo.value,
              subtitle: repo.path ?? '',
              selected: this.isRepoSelected(repo.id),
              grouped: true,
              onTap: () => this.toggleRepoId(repo.id)
            })
          }, (repo: RepoCatalogOption) => `repo:${repo.id}`)
        }
      }
      .width('100%')
    }
  }

  build() {
    Column() {
      OrcaSheetHeader({
        title: t('tasks.harmony.filtersTitle'),
        cancelLabel: this.activeCount > 0 ? t('tasks.harmony.reset') : '',
        actionLabel: t('common.done'),
        onCancel: () => {
          this.store.resetTasksFilters();
        },
        onAction: () => {
          this.onClose();
        }
      })

      Scroll(this.scrollController) {
        Column({ space: OrcaSpacing.LG }) {
          if (this.visibleProviders.length > 1) {
            Column({ space: OrcaSpacing.SM }) {
              this.sectionTitle(t('tasks.harmony.source'))
              Row({ space: OrcaSpacing.XSM }) {
                ForEach(this.visibleProviders, (p: TasksProvider) => {
                  Column() {
                    OrcaFilterChip({
                      label: taskProviderLabel(p),
                      selected: this.provider === p,
                      fullWidth: true,
                      onTap: () => {
                        if (this.provider !== p) {
                          this.store.setTasksProvider(p);
                        }
                      }
                    })
                  }
                  .layoutWeight(1)
                }, (p: TasksProvider) => `provider:${p}`)
              }
              .width('100%')
            }
            .width('100%')
          }

          if (this.provider === 'github') {
            Column({ space: OrcaSpacing.SM }) {
              this.sectionTitle(t('tasks.harmony.show'))
              this.choiceGroup(GITHUB_KIND_ITEMS, this.githubKind, 'gh-kind', (id: string) => {
                this.selectGitHubKind(id as GitHubTaskKind);
              })
            }
            .width('100%')

            Column({ space: OrcaSpacing.SM }) {
              this.sectionTitle(t('tasks.harmony.which'))
              this.choiceGroup(this.githubPresetList(), this.githubPreset, 'gh-preset', (id: string) => {
                this.selectGitHubPreset(id as GitHubTaskPreset);
              })
            }
            .width('100%')

            this.repoScopeSection()
          }

          if (this.provider === 'gitlab') {
            Column({ space: OrcaSpacing.SM }) {
              this.sectionTitle(t('tasks.harmony.show'))
              this.choiceGroup(GITLAB_VIEW_ITEMS, this.gitlabView, 'gl-view', (id: string) => {
                this.store.setTasksFilter({ gitlabView: id as GitLabTaskView });
              })
            }
            .width('100%')

            if (this.gitlabView !== 'todos') {
              Column({ space: OrcaSpacing.SM }) {
                this.sectionTitle(t('tasks.harmony.which'))
                this.choiceGroup(GITLAB_FILTER_ITEMS, this.gitlabFilter, 'gl-filter', (id: string) => {
                  this.store.setTasksFilter({ gitlabFilter: id as GitLabTaskFilter });
                })
              }
              .width('100%')

              this.repoScopeSection()
            }
          }

          if (this.provider === 'linear') {
            if (!this.linearConnected) {
              OrcaInlineBanner({
                message: t('tasks.harmony.linearNotConnected'),
                tone: 'warning'
              })
            }

            Column({ space: OrcaSpacing.SM }) {
              this.sectionTitle(t('tasks.harmony.which'))
              this.choiceGroup(LINEAR_FILTER_ITEMS, this.linearFilter, 'lin-filter', (id: string) => {
                this.store.setTasksFilter({ linearFilter: id as LinearTaskFilter });
              })
            }
            .width('100%')

            if (this.linearWorkspaces.length > 0) {
              Column({ space: OrcaSpacing.SM }) {
                this.sectionTitle(t('tasks.harmony.linearWorkspace'))
                OrcaGroupedCard({ cardRadius: OrcaRadius.CARD }) {
                  ForEach(this.linearWorkspaces, (ws: TaskLinearWorkspace, idx: number) => {
                    if (idx > 0) {
                      Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG })
                    }
                    OrcaSelectRow({
                      title: ws.name,
                      selected: this.linearWorkspaceId === ws.id,
                      grouped: true,
                      onTap: () => {
                        this.store.setTasksFilter({ linearWorkspaceId: ws.id });
                      }
                    })
                  }, (ws: TaskLinearWorkspace) => `lin-ws:${ws.id}`)
                }
              }
              .width('100%')
            }

            Column({ space: OrcaSpacing.SM }) {
              this.sectionTitle(t('tasks.harmony.groupBy'))
              this.choiceGroup(LINEAR_GROUP_ITEMS, this.linearGroupBy, 'lin-group', (id: string) => {
                this.store.setTasksFilter({ linearGroupBy: id as LinearTaskGroupBy });
              })
            }
            .width('100%')

            Column({ space: OrcaSpacing.SM }) {
              this.sectionTitle(t('tasks.harmony.orderBy'))
              this.choiceGroup(LINEAR_ORDER_ITEMS, this.linearOrderBy, 'lin-order', (id: string) => {
                this.store.setTasksFilter({ linearOrderBy: id as LinearTaskOrderBy });
              })
            }
            .width('100%')
          }

          if (this.provider === 'jira') {
            if (!this.jiraConnected) {
              OrcaInlineBanner({
                message: t('tasks.harmony.jiraNotConnected'),
                tone: 'warning'
              })
            }

            Column({ space: OrcaSpacing.SM }) {
              this.sectionTitle(t('tasks.harmony.which'))
              this.choiceGroup(JIRA_FILTER_ITEMS, this.jiraFilter, 'jira-filter', (id: string) => {
                this.store.setTasksFilter({ jiraFilter: id as JiraTaskFilter });
              })
            }
            .width('100%')

            if (this.jiraSites.length > 0) {
              Column({ space: OrcaSpacing.SM }) {
                this.sectionTitle(t('tasks.harmony.jiraSite'))
                OrcaGroupedCard({ cardRadius: OrcaRadius.CARD }) {
                  OrcaSelectRow({
                    title: t('tasks.harmony.allSites'),
                    selected: this.jiraSiteId === 'all',
                    grouped: true,
                    onTap: () => {
                      this.store.setTasksFilter({ jiraSiteId: 'all' });
                    }
                  })

                  ForEach(this.jiraSites, (site: TaskJiraSite) => {
                    Divider().color($r('app.color.orca_separator')).strokeWidth(0.5).margin({ left: OrcaSpacing.LG })
                    OrcaSelectRow({
                      title: site.name || site.siteUrl,
                      subtitle: site.siteUrl && site.name ? site.siteUrl : '',
                      selected: this.jiraSiteId === site.id,
                      grouped: true,
                      onTap: () => {
                        this.store.setTasksFilter({ jiraSiteId: site.id });
                      }
                    })
                  }, (site: TaskJiraSite) => `jira-site:${site.id}`)
                }
              }
              .width('100%')
            }
          }

          if (this.provider !== 'linear') {
            Column({ space: OrcaSpacing.SM }) {
              this.sectionTitle(t('tasks.harmony.sort'))
              this.choiceGroup(SORT_ITEMS, this.sortBy, 'sort', (id: string) => {
                this.store.setTasksFilter({ sortBy: id as TasksSortBy });
              })
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding({
          left: OrcaSpacing.LG,
          right: OrcaSpacing.LG,
          top: 14,
          bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, OrcaSpacing.XL)
        })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(orcaScrollBarState(getWindowMetrics().windowBreakpoint, getWindowMetrics().is2in1))
      .scrollBarWidth(orcaScrollBarWidth(getWindowMetrics().windowBreakpoint, getWindowMetrics().is2in1))
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_sheet_surface'))
  }
}
