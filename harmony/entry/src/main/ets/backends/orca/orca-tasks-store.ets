import { HostConnectionService } from '../../application/host-connection-service';
import {
  addTaskCommentOnClient,
  createWorkspaceFromTaskOnClient,
  defaultTasksFilterState,
  fromAdapterPresetId,
  hydrateTasksForHost,
  loadTaskDetailOnClient,
  loadTasksForHost
} from '../../application/tasks-service';
import { WorkspaceCreateOutcome } from '../../application/workspace-create-service';
import { t } from '../../i18n/harmony-i18n';
import {
  classifyRecordedHostedRepoChange,
  combineHostedSyncAction,
  diffTaskRepoSelection,
  groupLinearTaskItems,
  HomeRow,
  mergeTaskItemsByKey,
  RecordedHostedSnapshotAction,
  RepoCatalogOption,
  RepoOption,
  repoOptions,
  resolveHostedTaskSourceSignature,
  TaskHydrationSettings,
  TaskItemEntry,
  taskRows,
  TaskSectionGroup
} from '../../mobile/orca-mobile';
import { PairedHost } from '../../persistence/host-store';
import {
  GitHubTaskKind,
  GitHubTaskPreset,
  GitLabTaskFilter,
  GitLabTaskView,
  JiraTaskFilter,
  LinearTaskFilter,
  LinearTaskGroupBy,
  LinearTaskOrderBy,
  SetupDecisionMode,
  SystemKitsFacade,
  TaskDetailModel,
  TasksFilterState,
  TasksProvider,
  TasksSortBy
} from '../../platform/contracts';
import { CatalogStore } from './orca-catalog-store';
import { SettingsState, StoreBridge } from '../../state/SettingsState';

export interface TasksFilterPatch {
  provider?: TasksProvider;
  searchQuery?: string;
  githubKind?: GitHubTaskKind;
  githubPreset?: GitHubTaskPreset;
  githubRepoIds?: string[];
  gitlabView?: GitLabTaskView;
  gitlabFilter?: GitLabTaskFilter;
  linearFilter?: LinearTaskFilter;
  linearGroupBy?: LinearTaskGroupBy;
  linearOrderBy?: LinearTaskOrderBy;
  linearWorkspaceId?: string;
  jiraFilter?: JiraTaskFilter;
  jiraSiteId?: string;
  sortBy?: TasksSortBy;
}

@ObservedV2
export class TasksStore {
  @Trace taskHost: string = '';
  @Trace taskRepos: RepoOption[] = [];
  @Trace taskRepo: number = 0;
  @Trace tasks: HomeRow[] = [];
  @Trace tasksFilterState: TasksFilterState = defaultTasksFilterState();
  @Trace tasksSupported: boolean = true;
  @Trace taskHydration: TaskHydrationSettings | null = null;
  @Trace taskRepoCatalog: RepoCatalogOption[] = [];
  @Trace taskItems: TaskItemEntry[] = [];
  @Trace taskSections: TaskSectionGroup[] = [];
  @Trace tasksLoading: boolean = false;
  @Trace tasksLoadingMore: boolean = false;
  @Trace tasksHasMore: boolean = false;
  @Trace tasksPage: number = 0;
  @Trace tasksNotice: string = '';
  @Trace tasksError: string = '';
  @Trace taskDetail: TaskDetailModel | null = null;
  @Trace taskDetailLoading: boolean = false;
  @Trace taskCommentBusy: boolean = false;
  @Trace taskCreateWorkspaceBusy: boolean = false;

  private taskRevision: number = 0;
  private taskDetailRevision: number = 0;
  private recordedHostedSource: string | null = null;
  private inFlightHostedSource: string | null = null;
  private inFlightHostedRevision: number = 0;
  private service: HostConnectionService | null = null;
  private kits: SystemKitsFacade | null = null;
  private readonly settingsState: SettingsState;
  private readonly catalogStore: CatalogStore;
  private readonly bridge: StoreBridge;

  constructor(settingsState: SettingsState, catalogStore: CatalogStore, bridge: StoreBridge) {
    this.settingsState = settingsState;
    this.catalogStore = catalogStore;
    this.bridge = bridge;
  }

  attachRuntime(service: HostConnectionService | null, kits: SystemKitsFacade | null): void {
    this.service = service;
    this.kits = kits;
  }

  onHostRemoved(hostId: string): void {
    if (!hostId || this.taskHost !== hostId) {
      return;
    }
    this.taskRevision++;
    this.taskDetailRevision++;
    this.clearHostedSources();
    this.taskHost = '';
    this.taskRepos = [];
    this.taskRepo = 0;
    this.tasks = [];
    this.taskHydration = null;
    this.taskRepoCatalog = [];
    this.taskItems = [];
    this.taskSections = [];
    this.tasksLoading = false;
    this.tasksLoadingMore = false;
    this.tasksHasMore = false;
    this.tasksPage = 0;
    this.tasksNotice = '';
    this.tasksError = '';
    this.taskDetail = null;
    this.taskDetailLoading = false;
  }

  applySavedProvider(provider: TasksProvider): void {
    const cur = this.tasksFilterState;
    this.tasksFilterState = {
      provider: provider,
      searchQuery: cur.searchQuery,
      githubKind: cur.githubKind,
      githubPreset: cur.githubPreset,
      githubRepoIds: cur.githubRepoIds,
      gitlabView: cur.gitlabView,
      gitlabFilter: cur.gitlabFilter,
      linearFilter: cur.linearFilter,
      linearGroupBy: cur.linearGroupBy,
      linearOrderBy: cur.linearOrderBy,
      linearWorkspaceId: cur.linearWorkspaceId,
      jiraFilter: cur.jiraFilter,
      jiraSiteId: cur.jiraSiteId,
      sortBy: cur.sortBy
    };
  }

  setTasksProvider(provider: TasksProvider): void {
    this.setTasksFilter({ provider: provider });
  }

  setTasksSearchQuery(query: string): void {
    this.setTasksFilter({ searchQuery: query });
  }

  setTasksFilter(patch: TasksFilterPatch, reload: boolean = true): void {
    const cur = this.tasksFilterState;
    this.tasksFilterState = {
      provider: patch.provider !== undefined ? patch.provider : cur.provider,
      searchQuery: patch.searchQuery !== undefined ? patch.searchQuery : cur.searchQuery,
      githubKind: patch.githubKind !== undefined ? patch.githubKind : cur.githubKind,
      githubPreset: patch.githubPreset !== undefined ? patch.githubPreset : cur.githubPreset,
      githubRepoIds: patch.githubRepoIds !== undefined ? patch.githubRepoIds : cur.githubRepoIds,
      gitlabView: patch.gitlabView !== undefined ? patch.gitlabView : cur.gitlabView,
      gitlabFilter: patch.gitlabFilter !== undefined ? patch.gitlabFilter : cur.gitlabFilter,
      linearFilter: patch.linearFilter !== undefined ? patch.linearFilter : cur.linearFilter,
      linearGroupBy: patch.linearGroupBy !== undefined ? patch.linearGroupBy : cur.linearGroupBy,
      linearOrderBy: patch.linearOrderBy !== undefined ? patch.linearOrderBy : cur.linearOrderBy,
      linearWorkspaceId: patch.linearWorkspaceId !== undefined ? patch.linearWorkspaceId : cur.linearWorkspaceId,
      jiraFilter: patch.jiraFilter !== undefined ? patch.jiraFilter : cur.jiraFilter,
      jiraSiteId: patch.jiraSiteId !== undefined ? patch.jiraSiteId : cur.jiraSiteId,
      sortBy: patch.sortBy !== undefined ? patch.sortBy : cur.sortBy
    };
    if (patch.provider !== undefined) {
      if (!this.isHostedProvider(patch.provider)) {
        this.clearHostedSources();
      }
      void this.kits?.settings.patch({ tasksProvider: patch.provider });
    }
    this.bridge.notify();
    if (reload && this.taskHost) {
      void this.loadTasksForCurrentFilter(true);
    }
  }

  private isHostedProvider(provider: TasksProvider): boolean {
    return provider === 'github' || provider === 'gitlab';
  }

  private clearHostedSources(): void {
    this.recordedHostedSource = null;
    this.inFlightHostedSource = null;
    this.inFlightHostedRevision = 0;
  }

  private settleInFlightHostedSource(revision: number): void {
    if (this.inFlightHostedRevision === revision) {
      this.inFlightHostedSource = null;
      this.inFlightHostedRevision = 0;
    }
  }

  resetTasksFilters(): void {
    const def = defaultTasksFilterState();
    const provider = this.taskHydration?.defaultProvider ?? def.provider;
    this.clearHostedSources();
    this.tasksFilterState = {
      provider: provider,
      searchQuery: '',
      githubKind: def.githubKind,
      githubPreset: def.githubPreset,
      githubRepoIds: this.taskHydration?.defaultRepoSelection ?? [],
      gitlabView: def.gitlabView,
      gitlabFilter: def.gitlabFilter,
      linearFilter: def.linearFilter,
      linearGroupBy: def.linearGroupBy,
      linearOrderBy: def.linearOrderBy,
      linearWorkspaceId: this.taskHydration?.selectedLinearWorkspaceId ?? '',
      jiraFilter: def.jiraFilter,
      jiraSiteId: this.taskHydration?.selectedJiraSiteId ?? 'all',
      sortBy: def.sortBy
    };
    void this.kits?.settings.patch({ tasksProvider: provider });
    this.bridge.notify();
    if (this.taskHost) {
      void this.loadTasksForCurrentFilter(true);
    }
  }

  activeTasksFilterCount(): number {
    const f = this.tasksFilterState;
    let count = 0;
    if (f.sortBy !== 'updated') {
      count++;
    }
    if (f.provider === 'github') {
      if (f.githubKind !== 'issues' || f.githubPreset !== 'issues') {
        count++;
      }
      if (f.githubRepoIds.length > 0) {
        count++;
      }
    } else if (f.provider === 'gitlab') {
      if (f.gitlabView !== 'issues' || f.gitlabFilter !== 'opened') {
        count++;
      }
    } else if (f.provider === 'linear') {
      if (f.linearFilter !== 'assigned' || f.linearGroupBy !== 'status' || f.linearOrderBy !== 'priority') {
        count++;
      }
    } else if (f.provider === 'jira') {
      if (f.jiraFilter !== 'assigned' || (f.jiraSiteId && f.jiraSiteId !== 'all')) {
        count++;
      }
    }
    return count;
  }

  private mapTasksToHomeRows(items: TaskItemEntry[]): HomeRow[] {
    return items.map((item: TaskItemEntry): HomeRow => ({
      key: item.key,
      title: item.title,
      detail: item.subtitle,
      workspace: item.workspaceId,
      pane: item.identifier,
      age: item.age,
      state: item.state,
      place: item.repoName
    }));
  }

  reprojectOnLocaleChange(): void {
    if (this.taskHost && this.catalogStore.connectedIds.includes(this.taskHost) && this.taskItems.length > 0) {
      void this.loadTasksForCurrentFilter(true);
    } else if (this.taskItems.length > 0) {
      this.tasks = this.mapTasksToHomeRows(this.taskItems);
    }
  }

  async hydrateTasksForHost(hostId: string): Promise<void> {
    if (!this.service || !hostId) {
      return;
    }
    const revision = ++this.taskRevision;
    this.clearHostedSources();
    this.taskHost = hostId;
    this.tasksLoading = true;
    this.tasksError = '';
    this.tasksNotice = '';
    this.taskItems = [];
    this.taskSections = [];
    this.tasksHasMore = false;
    this.tasksPage = 0;
    this.bridge.notify();
    try {
      const host = this.catalogStore.hosts.find((item: PairedHost) => item.id === hostId);
      if (host && !this.catalogStore.connectedIds.includes(hostId)) {
        await this.service.openHost(host);
      }
      const res = await hydrateTasksForHost(this.service.client(hostId));
      if (revision !== this.taskRevision) {
        return;
      }
      this.tasksSupported = res.supported;
      this.taskHydration = res.hydration;
      this.taskRepoCatalog = res.repos;
      this.taskRepos = res.repos.map((r: RepoCatalogOption): RepoOption => ({ id: r.id, value: r.value }));
      this.taskRepo = 0;

      const def = res.hydration;
      const cur = this.tasksFilterState;
      const provider: TasksProvider = def.visibleProviders.includes(cur.provider)
        ? cur.provider
        : (def.defaultProvider as TasksProvider);
      const preset = fromAdapterPresetId(def.defaultPreset);
      const kind: GitHubTaskKind = preset === 'prs' || preset === 'my_prs' || preset === 'review_requested'
        ? 'prs'
        : 'issues';
      this.tasksFilterState = {
        provider: provider,
        searchQuery: cur.searchQuery || def.githubQuery,
        githubKind: kind,
        githubPreset: preset,
        githubRepoIds: def.defaultRepoSelection,
        gitlabView: cur.gitlabView,
        gitlabFilter: cur.gitlabFilter,
        linearFilter: cur.linearFilter,
        linearGroupBy: cur.linearGroupBy,
        linearOrderBy: cur.linearOrderBy,
        linearWorkspaceId: def.selectedLinearWorkspaceId,
        jiraFilter: cur.jiraFilter,
        jiraSiteId: def.selectedJiraSiteId || 'all',
        sortBy: cur.sortBy
      };
      this.bridge.notify();

      if (res.supported) {
        await this.loadTasksForCurrentFilter(true);
      }
    } catch (error) {
      if (revision === this.taskRevision) {
        this.tasksError = (error as Error).message;
        this.bridge.setBanner(this.tasksError, true);
      }
    } finally {
      if (revision === this.taskRevision) {
        this.tasksLoading = false;
        this.bridge.notify();
      }
    }
  }

  private cloneTaskItemWithWorkspaceId(item: TaskItemEntry, workspaceId: string): TaskItemEntry {
    return {
      key: item.key,
      provider: item.provider,
      itemId: item.itemId,
      itemType: item.itemType,
      number: item.number,
      identifier: item.identifier,
      title: item.title,
      subtitle: item.subtitle,
      status: item.status,
      statusColor: item.statusColor,
      state: item.state,
      repoId: item.repoId,
      repoName: item.repoName,
      url: item.url,
      labels: item.labels,
      priority: item.priority,
      assigneeName: item.assigneeName,
      branchName: item.branchName,
      workspaceId: workspaceId,
      updatedAt: item.updatedAt,
      age: item.age
    };
  }

  syncHostRepos(hostId: string, repos: RepoCatalogOption[]): void {
    if (!this.service || !hostId || hostId !== this.taskHost || !this.taskHydration || !this.tasksSupported) {
      return;
    }
    const nextGitRepos = repos.filter((r: RepoCatalogOption) => r.isGit);
    const selectedRepoIds = this.tasksFilterState.githubRepoIds;
    const diff = diffTaskRepoSelection(
      this.taskRepoCatalog,
      nextGitRepos,
      selectedRepoIds
    );
    // Keep explicit repo selection intact when a transient list drops all selected ids.
    if (diff.widenedFromSelection) {
      return;
    }
    const provider = this.tasksFilterState.provider;
    const hosted = this.isHostedProvider(provider);
    let action: RecordedHostedSnapshotAction = 'keep';
    if (hosted) {
      const recordedAction: RecordedHostedSnapshotAction = this.recordedHostedSource !== null
        ? classifyRecordedHostedRepoChange(this.recordedHostedSource, nextGitRepos, selectedRepoIds)
        : (!diff.reposChanged ? 'keep' : (diff.droppedRepos ? 'reset' : 'invalidate'));
      const inFlightAction: RecordedHostedSnapshotAction = this.inFlightHostedSource !== null
        ? classifyRecordedHostedRepoChange(this.inFlightHostedSource, nextGitRepos, selectedRepoIds)
        : 'keep';
      action = combineHostedSyncAction(recordedAction, inFlightAction);
    }
    if (!diff.catalogChanged && action === 'keep') {
      return;
    }
    this.taskRepoCatalog = nextGitRepos;
    this.taskRepos = nextGitRepos.map((r: RepoCatalogOption): RepoOption => ({ id: r.id, value: r.value }));
    if (hosted && action !== 'keep') {
      void this.loadTasksForCurrentFilter(true, action !== 'reset');
    } else {
      this.bridge.notify();
    }
  }

  async loadTasksForCurrentFilter(resetPage: boolean = true, silent: boolean = false): Promise<void> {
    if (!this.service || !this.taskHost) {
      return;
    }
    const revision = ++this.taskRevision;
    const provider = this.tasksFilterState.provider;
    const hosted = this.isHostedProvider(provider);
    const requestHostedSource = hosted
      ? resolveHostedTaskSourceSignature(this.taskRepoCatalog, this.tasksFilterState.githubRepoIds)
      : '';
    if (resetPage) {
      this.tasksPage = 0;
      if (!silent) {
        this.recordedHostedSource = null;
        this.taskItems = [];
        this.taskSections = [];
        this.tasksHasMore = false;
      }
    }
    if (hosted) {
      this.inFlightHostedSource = requestHostedSource;
      this.inFlightHostedRevision = revision;
    } else {
      this.clearHostedSources();
    }
    this.tasksLoading = resetPage && !silent;
    this.tasksLoadingMore = !resetPage;
    this.tasksError = '';
    if (!silent) {
      this.tasksNotice = '';
    }
    this.bridge.notify();
    try {
      const client = this.service.client(this.taskHost);
      const pageIdx = resetPage ? 0 : this.tasksPage;
      const res = await loadTasksForHost(client, this.taskRepoCatalog, this.tasksFilterState, pageIdx);
      if (revision !== this.taskRevision) {
        return;
      }
      if (hosted && resetPage) {
        this.recordedHostedSource = requestHostedSource;
      }
      if (resetPage) {
        this.taskItems = res.items;
        this.taskSections = res.sections;
      } else {
        const merged = mergeTaskItemsByKey(this.taskItems, res.items);
        this.taskItems = merged;
        if (this.tasksFilterState.provider === 'linear') {
          const f = this.tasksFilterState;
          this.taskSections = groupLinearTaskItems(merged, f.linearGroupBy, f.linearOrderBy);
        } else {
          this.taskSections = res.sections;
        }
      }
      this.tasksHasMore = res.hasMore;
      this.tasksNotice = res.notice;
      this.tasks = this.mapTasksToHomeRows(this.taskItems);
    } catch (error) {
      if (revision === this.taskRevision) {
        this.tasksError = (error as Error).message;
        this.bridge.setBanner(this.tasksError, true);
      }
    } finally {
      this.settleInFlightHostedSource(revision);
      if (revision === this.taskRevision) {
        this.tasksLoading = false;
        this.tasksLoadingMore = false;
        this.bridge.notify();
      }
    }
  }

  async loadMoreTasks(): Promise<void> {
    if (this.tasksLoading || this.tasksLoadingMore || !this.tasksHasMore || this.tasksFilterState.provider !== 'github') {
      return;
    }
    this.tasksPage++;
    await this.loadTasksForCurrentFilter(false);
  }

  async loadTaskDetail(item: TaskItemEntry): Promise<TaskDetailModel | null> {
    if (!this.service || !this.taskHost) {
      return null;
    }
    const revision = ++this.taskDetailRevision;
    this.taskDetailLoading = true;
    this.taskDetail = null;
    this.bridge.notify();
    try {
      const detail = await loadTaskDetailOnClient(this.service.client(this.taskHost), item);
      if (revision !== this.taskDetailRevision) {
        return null;
      }
      this.taskDetail = detail;
      return detail;
    } catch (error) {
      if (revision === this.taskDetailRevision) {
        this.bridge.setBanner((error as Error).message, true);
      }
      return null;
    } finally {
      if (revision === this.taskDetailRevision) {
        this.taskDetailLoading = false;
        this.bridge.notify();
      }
    }
  }

  async addTaskComment(item: TaskItemEntry, body: string): Promise<boolean> {
    if (!this.service || !this.taskHost || !body.trim() || this.taskCommentBusy) {
      return false;
    }
    this.taskCommentBusy = true;
    this.bridge.notify();
    try {
      await addTaskCommentOnClient(this.service.client(this.taskHost), item, body);
      this.kits?.haptics.notify('success');
      await this.loadTaskDetail(item);
      return true;
    } catch (error) {
      this.bridge.setBanner((error as Error).message, true);
      return false;
    } finally {
      this.taskCommentBusy = false;
      this.bridge.notify();
    }
  }

  async createWorkspaceFromTask(
    item: TaskItemEntry,
    hostId: string,
    targetRepoId: string = '',
    setupDecision: SetupDecisionMode = 'inherit',
    agent: string = 'claude',
    workspaceName: string = ''
  ): Promise<WorkspaceCreateOutcome | null> {
    if (!this.service || !hostId || this.taskCreateWorkspaceBusy) {
      return null;
    }
    const resolvedRepoId = targetRepoId || item.repoId || this.taskRepoCatalog[0]?.id || '';
    if (!resolvedRepoId) {
      this.bridge.setBanner(t('platform.state.selectTargetRepo'), true);
      return null;
    }
    this.taskCreateWorkspaceBusy = true;
    this.bridge.notify();
    try {
      const client = this.service.client(hostId);
      const caps = this.service.capabilities.get(hostId) ?? [];
      const outcome = await createWorkspaceFromTaskOnClient(
        client,
        caps,
        item,
        resolvedRepoId,
        setupDecision,
        agent,
        workspaceName,
        this.settingsState.language
      );
      this.kits?.haptics.notify('success');
      if (outcome.warning) {
        this.bridge.setBanner(outcome.warning, false);
      }
      const patched = this.cloneTaskItemWithWorkspaceId(item, outcome.worktreeId);
      const mergedItems = mergeTaskItemsByKey(this.taskItems, [patched]);
      this.taskItems = mergedItems;
      if (this.tasksFilterState.provider === 'linear') {
        const f = this.tasksFilterState;
        this.taskSections = groupLinearTaskItems(mergedItems, f.linearGroupBy, f.linearOrderBy);
      }
      this.tasks = this.mapTasksToHomeRows(mergedItems);
      await this.service.refresh(hostId);
      const host = this.catalogStore.hosts.find((h: PairedHost) => h.id === hostId);
      if (host) {
        this.catalogStore.currentHost = host;
        this.catalogStore.setCurrentHostConnectionState(
          this.catalogStore.connectedIds.includes(host.id) ? 'connected' : this.catalogStore.connectionState
        );
        this.catalogStore.workspaces = this.catalogStore.hostCatalogs.get(host.id) ?? [];
        this.catalogStore.selectedWorkspace = outcome.worktreeId;
        this.catalogStore.selectedExecutionHost =
          this.catalogStore.resolveExecutionHostForWorkspace(host.id, outcome.worktreeId);
      }
      this.catalogStore.refreshWorkspacesTab();
      this.bridge.notify();
      return outcome;
    } catch (error) {
      this.kits?.haptics.notify('error');
      this.bridge.setBanner((error as Error).message, true);
      return null;
    } finally {
      this.taskCreateWorkspaceBusy = false;
      this.bridge.notify();
    }
  }

  async loadTasks(hostId: string, reloadRepos: boolean): Promise<void> {
    if (!this.service || !hostId) {
      return;
    }
    if (reloadRepos || this.taskHost !== hostId || !this.taskHydration) {
      await this.hydrateTasksForHost(hostId);
      return;
    }
    const selectedRepo = this.taskRepos[this.taskRepo];
    if (selectedRepo) {
      this.setTasksFilter({ githubRepoIds: [selectedRepo.id] }, false);
    }
    await this.loadTasksForCurrentFilter(true);
    void taskRows;
    void repoOptions;
  }
}
