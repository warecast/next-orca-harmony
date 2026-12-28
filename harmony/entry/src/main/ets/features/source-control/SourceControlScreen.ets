import {
  bulkStageGitFiles,
  bulkUnstageGitFiles,
  commitGitChanges,
  fastForwardGitBranch,
  fetchGitRemote,
  GitBranchCompareSnapshot,
  GitChangeEntry,
  GitCommitCompareSnapshot,
  GitComparedFileEntry,
  GitHistoryCommitItem,
  loadGitBranchCompare,
  loadGitBranchDiff,
  loadGitCommitCompare,
  loadGitCommitDiff,
  loadGitDiff,
  loadGitHistory,
  loadGitLocalBranches,
  loadGitStatus,
  pullGitBranch,
  pushGitBranch,
  setGitFileStaged
} from '../../application/workspace-tools-service';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { AppStore } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { DirectTransport } from '../../transport/direct-transport';
import { OrcaInlineBanner, OrcaLoadingBanner } from '../../ui/OrcaFormRows';
import {
  OrcaFilterChip,
  OrcaGroupedCard,
  OrcaIconButton,
  OrcaPrimaryButton,
  OrcaSecondaryButton,
  OrcaSkeletonCard,
  OrcaStatusPill,
  OrcaTextField
} from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader, orcaSheetOptions } from '../../ui/OrcaSheet';
import {
  contentMaxWidth,
  horizontalInset,
  orcaScrollBarState,
  orcaScrollBarWidth,
  OrcaFeedback,
  OrcaIconSize,
  OrcaRadius,
  OrcaSpacing,
  OrcaTouch,
  OrcaTypography,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { EmptyStateView, PageHeaderBar } from '../../ui/StatusViews';
import { OrcaSwipeActionButton } from '../../ui/SwipeRows';
import {
  buildGitFileStatsLabel,
  classifyGitActionAvailability,
  formatErrorText,
  formatRelativeCommitTime,
  GitActionAvailability,
  isGitMethodUnsupportedMessage,
  mergeHistoryPageItems,
  pickDefaultCompareBaseRef,
  resolveUnifiedDiffLineKind
} from './source-control-model';
import { SourceControlCompareView } from './SourceControlCompareView';
import { SourceControlHistoryView } from './SourceControlHistoryView';
import { scText } from './source-control-labels';

type SourceControlTab = 'changes' | 'history' | 'compare';

const HISTORY_PAGE_SIZE = 50;

@ComponentV2
export struct SourceControlScreen {
  @Param store: AppStore = new AppStore();
  @Param rev: number = 0;
  @Param hostId: string = '';
  @Param workspaceId: string = '';
  @Param workspaceName: string = '';
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  @Local private activeTab: SourceControlTab = 'changes';

  @Local private branch: string = '';
  @Local private ahead: number = 0;
  @Local private behind: number = 0;
  @Local private hasUpstreamKnown: boolean = false;
  @Local private hasUpstream: boolean = false;
  @Local private upstreamName: string = '';
  @Local private didHitLimit: boolean = false;
  @Local private statusReadError: string = '';
  @Local private changes: GitChangeEntry[] = [];
  @Local private loading: boolean = false;
  @Local private refreshing: boolean = false;
  @Local private errorText: string = '';
  @Local private busyAction: string = '';
  @Local private commitMessage: string = '';
  @Local private committing: boolean = false;

  @Local private diffSheetOpen: boolean = false;
  @Local private diffPath: string = '';
  @Local private diffContent: string = '';
  @Local private diffLoading: boolean = false;

  @Local private historyItems: GitHistoryCommitItem[] = [];
  @Local private historyLoaded: boolean = false;
  @Local private historyLoading: boolean = false;
  @Local private historyLoadingMore: boolean = false;
  @Local private historyRefreshing: boolean = false;
  @Local private historyHasMore: boolean = false;
  @Local private historyCanPage: boolean = false;
  @Local private historyNextSkip: number = 0;
  @Local private historyBaseRef: string = '';
  @Local private historyError: string = '';
  @Local private historyUnsupported: boolean = false;

  @Local private commitDetailSheetOpen: boolean = false;
  @Local private selectedCommit: GitHistoryCommitItem | null = null;
  @Local private commitCompare: GitCommitCompareSnapshot | null = null;
  @Local private commitCompareLoading: boolean = false;
  @Local private commitCompareError: string = '';
  @Local private commitDiffFilePath: string = '';
  @Local private commitDiffContent: string = '';
  @Local private commitDiffLoading: boolean = false;

  @Local private compareLoaded: boolean = false;
  @Local private compareBaseRef: string = '';
  @Local private localBranches: string[] = [];
  @Local private compareSnapshot: GitBranchCompareSnapshot | null = null;
  @Local private compareLoading: boolean = false;
  @Local private compareRefreshing: boolean = false;
  @Local private compareError: string = '';
  @Local private compareUnsupported: boolean = false;

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  private readonly listScroller: Scroller = new Scroller();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  aboutToAppear(): void {
    void this.loadStatus();
  }

  private effectiveHostId(): string {
    return this.hostId || this.store.currentHost?.id || '';
  }

  private effectiveWorkspaceId(): string {
    return this.workspaceId || this.store.selectedWorkspace || this.store.workspaces[0]?.id || '';
  }

  private gitClient(hId: string, wId: string): DirectTransport {
    const execHost = this.store.catalogStore.effectiveExecutionHostForWorkspace(hId, wId);
    return this.store.service!.scopedClient(hId, execHost);
  }

  private stagedPaths(): string[] {
    const out: string[] = [];
    for (let i = 0; i < this.changes.length; i++) {
      if (this.changes[i].staged) {
        out.push(this.changes[i].path);
      }
    }
    return out;
  }

  private unstagedPaths(): string[] {
    const out: string[] = [];
    for (let i = 0; i < this.changes.length; i++) {
      if (!this.changes[i].staged) {
        out.push(this.changes[i].path);
      }
    }
    return out;
  }

  private actionState(): GitActionAvailability {
    const stagedCount = this.stagedPaths().length;
    const unstagedCount = this.changes.length - stagedCount;
    const busy = this.busyAction.length > 0 || this.committing;
    return classifyGitActionAvailability(
      this.branch,
      this.ahead,
      this.behind,
      this.hasUpstreamKnown,
      this.hasUpstream,
      stagedCount,
      unstagedCount,
      this.didHitLimit,
      busy
    );
  }

  private busyActionLabel(): string {
    if (this.busyAction === 'fetch') {
      return scText('sourceControl.harmony.fetching', 'Fetching from remote…', '正在从远端获取…');
    }
    if (this.busyAction === 'pull') {
      return scText('sourceControl.harmony.pulling', 'Pulling remote changes…', '正在拉取远端变更…');
    }
    if (this.busyAction === 'fast-forward') {
      return scText('sourceControl.harmony.fastForwarding', 'Fast-forwarding branch…', '正在快进分支…');
    }
    if (this.busyAction === 'push') {
      return scText('sourceControl.harmony.pushing', 'Pushing commits…', '正在推送提交…');
    }
    if (this.busyAction === 'stage-all') {
      return scText('sourceControl.harmony.stagingAll', 'Staging all changes…', '正在暂存全部变更…');
    }
    if (this.busyAction === 'unstage-all') {
      return scText('sourceControl.harmony.unstagingAll', 'Unstaging all changes…', '正在取消暂存全部变更…');
    }
    return '';
  }

  private selectTab(tab: SourceControlTab): void {
    this.activeTab = tab;
    if (tab === 'history' && !this.historyLoaded && !this.historyLoading) {
      void this.loadHistory(true);
    } else if (tab === 'compare' && !this.compareLoaded && !this.compareLoading) {
      void this.initCompare();
    }
  }

  private async loadStatus(): Promise<void> {
    const hId = this.effectiveHostId();
    const wId = this.effectiveWorkspaceId();
    if (!hId || !wId || !this.store.service) {
      this.refreshing = false;
      return;
    }
    this.loading = true;
    this.errorText = '';
    try {
      const snapshot = await loadGitStatus(this.gitClient(hId, wId), wId);
      this.branch = snapshot.branch;
      this.ahead = snapshot.ahead;
      this.behind = snapshot.behind;
      this.hasUpstreamKnown = snapshot.hasUpstream !== undefined;
      this.hasUpstream = snapshot.hasUpstream === true;
      this.upstreamName = snapshot.upstreamName ?? '';
      this.didHitLimit = snapshot.didHitLimit === true;
      this.statusReadError = snapshot.readError ?? '';
      this.changes = snapshot.changes;
    } catch (err) {
      this.errorText = formatErrorText(err);
    } finally {
      this.loading = false;
      this.refreshing = false;
    }
  }

  private async runRemoteAction(
    actionId: string,
    successText: string,
    runner: (client: DirectTransport, wId: string) => Promise<void>,
    refreshHistory: boolean = false
  ): Promise<void> {
    const hId = this.effectiveHostId();
    const wId = this.effectiveWorkspaceId();
    if (!hId || !wId || !this.store.service || this.busyAction.length > 0 || this.committing) {
      return;
    }
    this.busyAction = actionId;
    this.errorText = '';
    try {
      await runner(this.gitClient(hId, wId), wId);
      this.store.kits?.haptics.notify('success');
      this.store.setBanner(successText, false);
      await this.loadStatus();
      if (refreshHistory && this.historyLoaded) {
        await this.loadHistory(true);
      }
    } catch (err) {
      const message = formatErrorText(err);
      this.errorText = message;
      this.store.setBanner(message, true);
    } finally {
      this.busyAction = '';
    }
  }

  private runFetch(): void {
    void this.runRemoteAction(
      'fetch',
      scText('sourceControl.harmony.fetched', 'Fetched remote updates', '已获取远端更新'),
      async (client: DirectTransport, wId: string) => {
        await fetchGitRemote(client, wId);
      }
    );
  }

  private runPull(): void {
    void this.runRemoteAction(
      'pull',
      scText('sourceControl.harmony.pulled', 'Pulled remote changes', '已拉取远端变更'),
      async (client: DirectTransport, wId: string) => {
        await pullGitBranch(client, wId);
      },
      true
    );
  }

  private runFastForward(): void {
    void this.runRemoteAction(
      'fast-forward',
      scText('sourceControl.harmony.fastForwarded', 'Branch fast-forwarded', '分支已快进'),
      async (client: DirectTransport, wId: string) => {
        await fastForwardGitBranch(client, wId);
      },
      true
    );
  }

  private runPush(publish: boolean): void {
    const label = publish
      ? scText('sourceControl.harmony.published', 'Branch published', '分支已发布')
      : scText('sourceControl.harmony.pushed', 'Commits pushed', '提交已推送');
    void this.runRemoteAction(
      'push',
      label,
      async (client: DirectTransport, wId: string) => {
        await pushGitBranch(client, wId, publish);
      },
      true
    );
  }

  private runStageAll(): void {
    const paths = this.unstagedPaths();
    const useScopeAll = this.didHitLimit;
    if (!useScopeAll && paths.length === 0) {
      return;
    }
    void this.runRemoteAction(
      'stage-all',
      scText('sourceControl.harmony.stagedAll', 'All changes staged', '已暂存全部变更'),
      async (client: DirectTransport, wId: string) => {
        await bulkStageGitFiles(client, wId, paths, useScopeAll);
      }
    );
  }

  private runUnstageAll(): void {
    const paths = this.stagedPaths();
    if (paths.length === 0) {
      return;
    }
    void this.runRemoteAction(
      'unstage-all',
      scText('sourceControl.harmony.unstagedAll', 'All changes unstaged', '已取消暂存全部变更'),
      async (client: DirectTransport, wId: string) => {
        await bulkUnstageGitFiles(client, wId, paths);
      }
    );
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
      const diff = await loadGitDiff(this.gitClient(hId, wId), wId, entry.path, entry.staged);
      this.diffContent = diff.trim().length > 0 ? diff : t('sourceControl.harmony.noDiff');
    } catch (err) {
      this.diffContent = formatErrorText(err);
    } finally {
      this.diffLoading = false;
    }
  }

  private async openBranchCompareDiff(entry: GitComparedFileEntry): Promise<void> {
    const hId = this.effectiveHostId();
    const wId = this.effectiveWorkspaceId();
    const snap = this.compareSnapshot;
    if (!hId || !wId || !this.store.service || !snap) {
      return;
    }
    this.diffPath = entry.path;
    this.diffContent = '';
    this.diffLoading = true;
    this.diffSheetOpen = true;
    try {
      const diff = await loadGitBranchDiff(
        this.gitClient(hId, wId),
        wId,
        snap.mergeBase,
        snap.headOid,
        entry.path,
        entry.oldPath,
        snap.baseRef,
        snap.baseOid
      );
      this.diffContent = diff.trim().length > 0 ? diff : t('sourceControl.harmony.noDiff');
    } catch (err) {
      this.diffContent = formatErrorText(err);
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
      await setGitFileStaged(this.gitClient(hId, wId), wId, entry.path, !entry.staged);
      this.store.kits?.haptics.impact('light');
      await this.loadStatus();
    } catch (err) {
      this.store.setBanner(formatErrorText(err), true);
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
      await commitGitChanges(this.gitClient(hId, wId), wId, this.commitMessage);
      this.commitMessage = '';
      this.store.kits?.haptics.notify('success');
      this.store.setBanner(t('sourceControl.harmony.committed'), false);
      await this.loadStatus();
      if (this.historyLoaded) {
        await this.loadHistory(true);
      }
    } catch (err) {
      this.store.setBanner(formatErrorText(err), true);
    } finally {
      this.committing = false;
    }
  }

  private async loadHistory(reset: boolean): Promise<void> {
    const hId = this.effectiveHostId();
    const wId = this.effectiveWorkspaceId();
    if (!hId || !wId || !this.store.service) {
      this.historyRefreshing = false;
      return;
    }
    if (reset) {
      this.historyLoading = true;
      this.historyError = '';
      this.historyUnsupported = false;
    } else {
      if (this.historyLoadingMore || !this.historyHasMore || !this.historyCanPage) {
        return;
      }
      this.historyLoadingMore = true;
    }
    try {
      const skip = reset ? 0 : this.historyNextSkip;
      const page = await loadGitHistory(this.gitClient(hId, wId), wId, HISTORY_PAGE_SIZE, skip);
      this.historyItems = reset ? page.items : mergeHistoryPageItems(this.historyItems, page.items);
      this.historyHasMore = page.hasMore;
      this.historyCanPage = page.canPage;
      this.historyNextSkip = page.nextSkip;
      if (page.baseRefName) {
        this.historyBaseRef = page.baseRefName;
      }
      this.historyLoaded = true;
    } catch (err) {
      const message = formatErrorText(err);
      this.historyUnsupported = isGitMethodUnsupportedMessage(message);
      this.historyError = message;
      this.historyLoaded = true;
    } finally {
      this.historyLoading = false;
      this.historyLoadingMore = false;
      this.historyRefreshing = false;
    }
  }

  private async openCommitDetail(item: GitHistoryCommitItem): Promise<void> {
    const hId = this.effectiveHostId();
    const wId = this.effectiveWorkspaceId();
    if (!hId || !wId || !this.store.service) {
      return;
    }
    this.selectedCommit = item;
    this.commitCompare = null;
    this.commitCompareError = '';
    this.commitCompareLoading = true;
    this.commitDiffFilePath = '';
    this.commitDiffContent = '';
    this.commitDiffLoading = false;
    this.commitDetailSheetOpen = true;
    try {
      this.commitCompare = await loadGitCommitCompare(this.gitClient(hId, wId), wId, item.id);
    } catch (err) {
      this.commitCompareError = formatErrorText(err);
    } finally {
      this.commitCompareLoading = false;
    }
  }

  private async openCommitFileDiff(entry: GitComparedFileEntry): Promise<void> {
    const hId = this.effectiveHostId();
    const wId = this.effectiveWorkspaceId();
    const commit = this.selectedCommit;
    if (!hId || !wId || !this.store.service || !commit) {
      return;
    }
    const parentOid = this.commitCompare?.parentOid || (commit.parentIds.length > 0 ? commit.parentIds[0] : '');
    this.commitDiffFilePath = entry.path;
    this.commitDiffContent = '';
    this.commitDiffLoading = true;
    try {
      const diff = await loadGitCommitDiff(
        this.gitClient(hId, wId),
        wId,
        commit.id,
        parentOid,
        entry.path,
        entry.oldPath
      );
      this.commitDiffContent = diff.trim().length > 0 ? diff : t('sourceControl.harmony.noDiff');
    } catch (err) {
      this.commitDiffContent = formatErrorText(err);
    } finally {
      this.commitDiffLoading = false;
    }
  }

  private async initCompare(): Promise<void> {
    const hId = this.effectiveHostId();
    const wId = this.effectiveWorkspaceId();
    if (!hId || !wId || !this.store.service) {
      this.compareRefreshing = false;
      return;
    }
    this.compareLoading = true;
    this.compareError = '';
    this.compareUnsupported = false;
    const branches = await loadGitLocalBranches(this.gitClient(hId, wId), wId);
    this.localBranches = branches;
    const chosen = this.compareBaseRef.trim().length > 0
      ? this.compareBaseRef.trim()
      : pickDefaultCompareBaseRef(this.branch, this.historyBaseRef, branches);
    this.compareBaseRef = chosen;
    this.compareLoaded = true;
    await this.runBranchCompare(chosen);
  }

  private async runBranchCompare(targetBaseRef: string): Promise<void> {
    const hId = this.effectiveHostId();
    const wId = this.effectiveWorkspaceId();
    const trimmed = targetBaseRef.trim();
    if (!hId || !wId || !this.store.service || !trimmed) {
      this.compareLoading = false;
      this.compareRefreshing = false;
      return;
    }
    this.compareLoading = true;
    this.compareError = '';
    this.compareUnsupported = false;
    try {
      this.compareSnapshot = await loadGitBranchCompare(this.gitClient(hId, wId), wId, trimmed);
    } catch (err) {
      const message = formatErrorText(err);
      this.compareUnsupported = isGitMethodUnsupportedMessage(message);
      this.compareError = message;
      this.compareSnapshot = null;
    } finally {
      this.compareLoading = false;
      this.compareRefreshing = false;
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

  private commitCompareEntries(): GitComparedFileEntry[] {
    return this.commitCompare ? this.commitCompare.entries : [];
  }

  private selectedCommitRelativeTime(): string {
    if (!this.selectedCommit) {
      return '';
    }
    return formatRelativeCommitTime(this.selectedCommit.timestamp, Date.now());
  }

  private diffLineColor(line: string): Resource {
    const kind = resolveUnifiedDiffLineKind(line);
    if (kind === 'add') {
      return $r('app.color.orca_diff_added_sign');
    }
    if (kind === 'del') {
      return $r('app.color.orca_diff_deleted_sign');
    }
    if (kind === 'hunk') {
      return $r('app.color.orca_diff_fold_text');
    }
    return $r('app.color.orca_foreground');
  }

  private diffLineBackground(line: string): ResourceColor {
    const kind = resolveUnifiedDiffLineKind(line);
    if (kind === 'add') {
      return $r('app.color.orca_diff_added_bg');
    }
    if (kind === 'del') {
      return $r('app.color.orca_diff_deleted_bg');
    }
    if (kind === 'hunk') {
      return $r('app.color.orca_diff_fold_bg');
    }
    return Color.Transparent;
  }

  @Builder
  private diffLinesPanel(content: string) {
    Scroll() {
      Column({ space: 1 }) {
        ForEach(content.split('\n').slice(0, 400), (line: string, idx: number) => {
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
      bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, OrcaSpacing.LG)
    })
    .backgroundColor($r('app.color.orca_chat_panel'))
    .borderRadius(OrcaRadius.SURFACE)
    .border({ width: 0.5, color: $r('app.color.orca_border') })
  }

  private openFullFilePreview(relativePath: string): void {
    const hId = this.effectiveHostId();
    const wId = this.effectiveWorkspaceId();
    if (!hId || !wId || !relativePath) {
      return;
    }
    const selector = wId.startsWith('id:') ? wId : `id:${wId}`;
    const parts = relativePath.replace(/\\/g, '/').split('/');
    const displayName = parts[parts.length - 1] || relativePath;
    this.diffSheetOpen = false;
    this.commitDetailSheetOpen = false;
    this.store.openRoute({
      kind: 'file-preview',
      hostId: hId,
      worktreeSelector: selector,
      filePath: relativePath,
      fileName: displayName,
      sourceKind: 'worktree'
    });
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

      if (this.diffPath.length > 0) {
        Row() {
          Blank()
          Button({ type: ButtonType.Capsule }) {
            Row({ space: OrcaSpacing.XS }) {
              SymbolGlyph($r('sys.symbol.doc_text'))
                .fontSize(OrcaIconSize.SM)
                .fontColor([$r('app.color.orca_blue')])
              Text(t('files.harmony.viewFullFile'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_blue'))
            }
          }
          .height(30)
          .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
          .backgroundColor($r('app.color.orca_accent'))
          .onClick(() => {
            systemKits.haptics.impact('selection');
            this.openFullFilePreview(this.diffPath);
          })
        }
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
      }

      if (this.diffLoading) {
        Column() {
          OrcaSkeletonCard({ rowCount: 4, showAvatar: false })
        }
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
      } else {
        this.diffLinesPanel(this.diffContent)
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  commitDetailSheet() {
    Column({ space: OrcaSpacing.MD }) {
      if (this.commitDiffFilePath.length > 0) {
        OrcaSheetHeader({
          title: this.commitDiffFilePath,
          cancelLabel: t('common.back'),
          actionLabel: this.store.kits && this.commitDiffContent ? t('common.share') : '',
          actionEnabled: !this.commitDiffLoading && this.commitDiffContent.length > 0,
          onCancel: () => {
            this.commitDiffFilePath = '';
            this.commitDiffContent = '';
          },
          onAction: () => {
            void this.store.kits?.share.shareText({
              title: `${this.selectedCommit?.shortId ?? 'Commit'}: ${this.commitDiffFilePath}`,
              text: this.commitDiffContent
            });
          }
        })

        Row() {
          Blank()
          Button({ type: ButtonType.Capsule }) {
            Row({ space: OrcaSpacing.XS }) {
              SymbolGlyph($r('sys.symbol.doc_text'))
                .fontSize(OrcaIconSize.SM)
                .fontColor([$r('app.color.orca_blue')])
              Text(t('files.harmony.viewFullFile'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_blue'))
            }
          }
          .height(30)
          .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
          .backgroundColor($r('app.color.orca_accent'))
          .onClick(() => {
            systemKits.haptics.impact('selection');
            this.openFullFilePreview(this.commitDiffFilePath);
          })
        }
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })

        if (this.commitDiffLoading) {
          Column() {
            OrcaSkeletonCard({ rowCount: 4, showAvatar: false })
          }
          .width('100%')
          .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
        } else {
          this.diffLinesPanel(this.commitDiffContent)
        }
      } else {
        OrcaSheetHeader({
          title: this.selectedCommit?.shortId || scText('sourceControl.harmony.commitDetailTitle', 'Commit', '提交详情'),
          cancelLabel: t('common.close'),
          onCancel: () => {
            this.commitDetailSheetOpen = false;
          }
        })

        Scroll() {
          Column({ space: OrcaSpacing.MD }) {
            if (this.selectedCommit !== null) {
              OrcaGroupedCard({
                cardRadius: OrcaRadius.SURFACE,
                cardPadding: OrcaSpacing.MD
              }) {
                Column({ space: OrcaSpacing.XS }) {
                  Text(
                    this.selectedCommit?.subject ||
                      scText('sourceControl.harmony.noCommitMessage', '(no commit message)', '（无提交说明）')
                  )
                    .fontSize($r('app.float.orca_navtitle_size'))
                    .lineHeight($r('app.float.orca_navtitle_line'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .copyOption(CopyOptions.LocalDevice)

                  if (this.selectedCommit?.message && this.selectedCommit?.message !== this.selectedCommit?.subject) {
                    Text(this.selectedCommit?.message ?? '')
                      .fontSize($r('app.float.orca_body_size'))
                      .lineHeight($r('app.float.orca_body_line'))
                      .fontColor($r('app.color.orca_muted'))
                      .copyOption(CopyOptions.LocalDevice)
                  }

                  Row({ space: OrcaSpacing.SM }) {
                    Text(this.selectedCommit?.shortId ?? '')
                      .fontSize($r('app.float.orca_meta_size'))
                      .fontFamily(OrcaTypography.MONO_FAMILY)
                      .fontColor($r('app.color.orca_blue'))
                    if (this.selectedCommit?.author) {
                      Text(this.selectedCommit?.author ?? '')
                        .fontSize($r('app.float.orca_meta_size'))
                        .fontColor($r('app.color.orca_muted'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                    }
                    if (this.selectedCommitRelativeTime().length > 0) {
                      Text(this.selectedCommitRelativeTime())
                        .fontSize($r('app.float.orca_meta_size'))
                        .fontColor($r('app.color.orca_muted'))
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
            }

            if (this.commitCompareError) {
              OrcaInlineBanner({
                message: this.commitCompareError,
                tone: isGitMethodUnsupportedMessage(this.commitCompareError) ? 'warning' : 'error'
              })
            }

            if (this.commitCompareLoading) {
              OrcaSkeletonCard({ rowCount: 4, showAvatar: true })
            } else if (this.commitCompareEntries().length > 0) {
              Text(
                scText(
                  'sourceControl.harmony.changedFilesCount',
                  `${this.commitCompareEntries().length} files changed`,
                  `${this.commitCompareEntries().length} 个文件变更`,
                  buildI18nParams('count', this.commitCompareEntries().length)
                )
              )
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')

              OrcaGroupedCard({ cardRadius: OrcaRadius.SURFACE }) {
                Column() {
                  ForEach(this.commitCompareEntries(), (entry: GitComparedFileEntry, idx: number) => {
                    if (idx > 0) {
                      Divider()
                        .color($r('app.color.orca_separator'))
                        .strokeWidth(0.5)
                        .margin({ left: 52 })
                    }
                    Row({ space: OrcaSpacing.MD }) {
                      Text(entry.status)
                        .fontSize($r('app.float.orca_meta_size'))
                        .fontFamily(OrcaTypography.MONO_FAMILY)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.gitStatusColor(entry.status))
                        .width(24)
                        .height(24)
                        .textAlign(TextAlign.Center)
                        .borderRadius(OrcaRadius.TILE)
                        .backgroundColor($r('app.color.orca_composer_control'))

                      Column({ space: OrcaSpacing.XXS }) {
                        Text(entry.path)
                          .fontSize($r('app.float.orca_rowtitle_size'))
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('app.color.orca_foreground'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        if (buildGitFileStatsLabel(entry.added, entry.removed).length > 0) {
                          Text(buildGitFileStatsLabel(entry.added, entry.removed))
                            .fontSize($r('app.float.orca_meta_size'))
                            .fontFamily(OrcaTypography.MONO_FAMILY)
                            .fontColor($r('app.color.orca_muted'))
                        }
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      SymbolGlyph($r('sys.symbol.chevron_right'))
                        .fontSize(OrcaIconSize.MD)
                        .fontColor([$r('app.color.orca_muted')])
                    }
                    .width('100%')
                    .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: 10, bottom: 10 })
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
                      void this.openCommitFileDiff(entry);
                    })
                  }, (entry: GitComparedFileEntry) => `${entry.status}:${entry.path}`)
                }
                .width('100%')
              }
            } else if (!this.commitCompareError) {
              EmptyStateView({
                symbolIcon: $r('sys.symbol.doc_text'),
                title: scText('sourceControl.harmony.commitNoFilesTitle', 'No file changes', '无文件变更'),
                subtitle: scText('sourceControl.harmony.commitNoFilesSubtitle', 'This commit has no diffable file entries.', '该提交没有可对比的文件项。')
              })
            }
          }
          .width('100%')
          .padding({
            left: OrcaSpacing.LG,
            right: OrcaSpacing.LG,
            bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, OrcaSpacing.LG)
          })
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .width('100%')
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

  @Builder
  private remoteActionStrip() {
    Scroll() {
      Row({ space: OrcaSpacing.XS }) {
        Column() {
          OrcaFilterChip({
            label: scText('sourceControl.harmony.fetch', 'Fetch', '获取'),
            leadingSymbol: $r('sys.symbol.arrow_clockwise'),
            chipHeight: 34,
            selected: this.busyAction === 'fetch',
            onTap: () => {
              if (this.actionState().canFetch) {
                this.runFetch();
              }
            }
          })
        }
        .opacity(this.actionState().canFetch || this.busyAction === 'fetch' ? 1 : OrcaFeedback.DISABLED_OPACITY)

        Column() {
          OrcaFilterChip({
            label: scText('sourceControl.harmony.pull', 'Pull', '拉取'),
            leadingSymbol: $r('sys.symbol.arrow_down'),
            badgeText: this.behind > 0 ? String(this.behind) : '',
            chipHeight: 34,
            selected: this.busyAction === 'pull',
            onTap: () => {
              if (this.actionState().canPull) {
                this.runPull();
              }
            }
          })
        }
        .opacity(this.actionState().canPull || this.busyAction === 'pull' ? 1 : OrcaFeedback.DISABLED_OPACITY)

        if (this.behind > 0) {
          Column() {
            OrcaFilterChip({
              label: scText('sourceControl.harmony.fastForward', 'Fast-forward', '快进'),
              leadingSymbol: $r('sys.symbol.arrow_triangle_merge'),
              chipHeight: 34,
              selected: this.busyAction === 'fast-forward',
              onTap: () => {
                if (this.actionState().canFastForward) {
                  this.runFastForward();
                }
              }
            })
          }
          .opacity(this.actionState().canFastForward || this.busyAction === 'fast-forward' ? 1 : OrcaFeedback.DISABLED_OPACITY)
        }

        Column() {
          OrcaFilterChip({
            label: this.actionState().shouldPublish
              ? scText('sourceControl.harmony.publish', 'Publish', '发布')
              : scText('sourceControl.harmony.push', 'Push', '推送'),
            leadingSymbol: $r('sys.symbol.arrow_up'),
            badgeText: this.ahead > 0 ? String(this.ahead) : '',
            chipHeight: 34,
            selected: this.busyAction === 'push',
            onTap: () => {
              if (this.actionState().canPush) {
                this.runPush(this.actionState().shouldPublish);
              }
            }
          })
        }
        .opacity(this.actionState().canPush || this.busyAction === 'push' ? 1 : OrcaFeedback.DISABLED_OPACITY)
      }
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
  }

  build() {
    Column({ space: OrcaSpacing.SM }) {
      PageHeaderBar({
        title: t('sourceControl.harmony.title'),
        subtitle: this.workspaceName || this.branch,
        onBack: () => this.onBack()
      })

      Column({ space: OrcaSpacing.SM }) {
        Row({ space: OrcaSpacing.XS }) {
          OrcaFilterChip({
            label: scText('sourceControl.harmony.tabChanges', 'Changes', '变更'),
            badgeText: this.changes.length > 0 ? String(this.changes.length) : '',
            selected: this.activeTab === 'changes',
            fullWidth: false,
            chipHeight: 36,
            onTap: () => this.selectTab('changes')
          })
          OrcaFilterChip({
            label: scText('sourceControl.harmony.tabHistory', 'History', '历史'),
            leadingSymbol: $r('sys.symbol.clock'),
            selected: this.activeTab === 'history',
            fullWidth: false,
            chipHeight: 36,
            onTap: () => this.selectTab('history')
          })
          OrcaFilterChip({
            label: scText('sourceControl.harmony.tabCompare', 'Compare', '对比'),
            leadingSymbol: $r('sys.symbol.arrow_triangle_merge'),
            selected: this.activeTab === 'compare',
            fullWidth: false,
            chipHeight: 36,
            onTap: () => this.selectTab('compare')
          })
        }
        .width('100%')
        .padding({
          left: horizontalInset(this.effectiveBreakpoint()),
          right: horizontalInset(this.effectiveBreakpoint())
        })

        if (this.activeTab === 'changes') {
          if (this.branch) {
            Column() {
              OrcaGroupedCard({
                cardRadius: OrcaRadius.SURFACE,
                cardPadding: OrcaSpacing.MD
              }) {
                Column({ space: OrcaSpacing.SM }) {
                  Row({ space: OrcaSpacing.SM }) {
                    SymbolGlyph($r('sys.symbol.arrow_triangle_merge'))
                      .fontSize(OrcaIconSize.LG)
                      .fontColor([$r('app.color.orca_blue')])
                    Column({ space: OrcaSpacing.XXS }) {
                      Text(this.branch)
                        .fontSize($r('app.float.orca_rowtitle_size'))
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('app.color.orca_foreground'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (this.upstreamName) {
                        Text(this.upstreamName)
                          .fontSize($r('app.float.orca_meta_size'))
                          .fontFamily(OrcaTypography.MONO_FAMILY)
                          .fontColor($r('app.color.orca_muted'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    if (this.ahead > 0) {
                      OrcaStatusPill({ label: `↑${this.ahead}`, tone: 'done' })
                    }
                    if (this.behind > 0) {
                      OrcaStatusPill({ label: `↓${this.behind}`, tone: 'question' })
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  this.remoteActionStrip()
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding({
              left: horizontalInset(this.effectiveBreakpoint()),
              right: horizontalInset(this.effectiveBreakpoint())
            })
          }

          if (this.busyActionLabel().length > 0) {
            Column() {
              OrcaLoadingBanner({
                message: this.busyActionLabel(),
                compact: true
              })
            }
            .width('100%')
            .padding({
              left: horizontalInset(this.effectiveBreakpoint()),
              right: horizontalInset(this.effectiveBreakpoint())
            })
          }

          if (this.statusReadError) {
            Column() {
              OrcaInlineBanner({
                message: this.statusReadError,
                tone: 'warning'
              })
            }
            .width('100%')
            .padding({
              left: horizontalInset(this.effectiveBreakpoint()),
              right: horizontalInset(this.effectiveBreakpoint())
            })
          }

          if (this.errorText) {
            Column() {
              OrcaInlineBanner({
                message: this.errorText,
                tone: 'error',
                dismissible: true,
                onDismiss: () => {
                  this.errorText = '';
                }
              })
            }
            .width('100%')
            .padding({
              left: horizontalInset(this.effectiveBreakpoint()),
              right: horizontalInset(this.effectiveBreakpoint())
            })
          }

          if (this.changes.length > 0 || this.didHitLimit) {
            Row({ space: OrcaSpacing.SM }) {
              Text(
                `${this.stagedPaths().length} ${t('sourceControl.harmony.staged')} · ${this.unstagedPaths().length} ${t('sourceControl.harmony.unstaged')}`
              )
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })

              if (this.unstagedPaths().length > 0 || this.didHitLimit) {
                OrcaSecondaryButton({
                  label: scText('sourceControl.harmony.stageAll', 'Stage all', '全部暂存'),
                  fullWidth: false,
                  buttonHeight: 32,
                  horizontalPadding: OrcaSpacing.MD,
                  isEnabled: this.actionState().canStageAll,
                  onTap: () => this.runStageAll()
                })
              }
              if (this.stagedPaths().length > 0) {
                OrcaSecondaryButton({
                  label: scText('sourceControl.harmony.unstageAll', 'Unstage all', '全部取消暂存'),
                  fullWidth: false,
                  buttonHeight: 32,
                  horizontalPadding: OrcaSpacing.MD,
                  isEnabled: this.actionState().canUnstageAll,
                  onTap: () => this.runUnstageAll()
                })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .padding({
              left: horizontalInset(this.effectiveBreakpoint()),
              right: horizontalInset(this.effectiveBreakpoint())
            })
          }

          Refresh({ refreshing: this.refreshing!! }) {
            if (this.loading && this.changes.length === 0) {
              Scroll() {
                Column() {
                  OrcaSkeletonCard({ rowCount: 5, showAvatar: true })
                }
                .width('100%')
                .padding({
                  left: horizontalInset(this.effectiveBreakpoint()),
                  right: horizontalInset(this.effectiveBreakpoint()),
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
              List({ space: OrcaSpacing.SM, scroller: this.listScroller }) {
                Repeat(this.changes)
                  .each((entryWrap: RepeatItem<GitChangeEntry>) => {
                    ListItem() {
                      OrcaGroupedCard({ cardRadius: OrcaRadius.SURFACE }) {
                        Row({ space: OrcaSpacing.MD }) {
                          Text(entryWrap.item.status)
                            .fontSize($r('app.float.orca_meta_size'))
                            .fontFamily(OrcaTypography.MONO_FAMILY)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(this.gitStatusColor(entryWrap.item.status))
                            .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
                            .width(26)
                            .height(26)
                            .textAlign(TextAlign.Center)
                            .borderRadius(OrcaRadius.TILE)
                            .backgroundColor($r('app.color.orca_composer_control'))

                          Column({ space: OrcaSpacing.XS }) {
                            Text(entryWrap.item.path)
                              .fontSize($r('app.float.orca_rowtitle_size'))
                              .fontWeight(FontWeight.Medium)
                              .fontColor($r('app.color.orca_foreground'))
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                            OrcaStatusPill({
                              label: entryWrap.item.staged
                                ? t('sourceControl.harmony.staged')
                                : t('sourceControl.harmony.unstaged'),
                              tone: entryWrap.item.staged ? 'done' : 'muted'
                            })
                          }
                          .layoutWeight(1)
                          .alignItems(HorizontalAlign.Start)

                          OrcaIconButton({
                            symbol: $r(entryWrap.item.staged ? 'sys.symbol.minus' : 'sys.symbol.plus'),
                            iconSize: OrcaIconSize.LG,
                            buttonSize: 40,
                            glass: true,
                            a11yLabel: entryWrap.item.staged
                              ? t('sourceControl.harmony.unstageFile')
                              : t('sourceControl.harmony.stageFile'),
                            onTap: () => void this.toggleStage(entryWrap.item)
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
                          void this.openDiff(entryWrap.item);
                        })
                      }
                    }
                    .swipeAction({
                      start: {
                        builder: () => {
                          this.stageSwipeBuilder(entryWrap.item);
                        }
                      },
                      edgeEffect: SwipeEdgeEffect.Spring
                    })
                  })
                  .key((entry: GitChangeEntry) => `${entry.staged ? 'S' : 'U'}:${entry.path}`)
              }
              .cachedCount(6)
              .scrollBar(orcaScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
              .scrollBarWidth(orcaScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
              .width('100%')
              .height('100%')
              .edgeEffect(EdgeEffect.Spring)
              .padding({
                left: horizontalInset(this.effectiveBreakpoint()),
                right: horizontalInset(this.effectiveBreakpoint()),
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
        } else if (this.activeTab === 'history') {
          Column() {
            SourceControlHistoryView({
              items: this.historyItems,
              loading: this.historyLoading,
              loadingMore: this.historyLoadingMore,
              refreshing: this.historyRefreshing,
              hasMore: this.historyHasMore && this.historyCanPage,
              errorText: this.historyError,
              unsupported: this.historyUnsupported,
              breakpoint: this.effectiveBreakpoint(),
              onRefresh: () => {
                this.historyRefreshing = true;
                void this.loadHistory(true);
              },
              onLoadMore: () => {
                void this.loadHistory(false);
              },
              onSelectCommit: (item: GitHistoryCommitItem) => {
                void this.openCommitDetail(item);
              }
            })
          }
          .layoutWeight(1)
          .width('100%')
        } else {
          Column() {
            SourceControlCompareView({
              baseRef: this.compareBaseRef,
              currentBranch: this.branch,
              localBranches: this.localBranches,
              snapshot: this.compareSnapshot,
              loading: this.compareLoading,
              refreshing: this.compareRefreshing,
              errorText: this.compareError,
              unsupported: this.compareUnsupported,
              breakpoint: this.effectiveBreakpoint(),
              onBaseRefChange: (next: string) => {
                this.compareBaseRef = next;
              },
              onRunCompare: (targetBaseRef: string) => {
                void this.runBranchCompare(targetBaseRef);
              },
              onRefresh: () => {
                this.compareRefreshing = true;
                void this.runBranchCompare(this.compareBaseRef);
              },
              onSelectFile: (entry: GitComparedFileEntry) => {
                void this.openBranchCompareDiff(entry);
              }
            })
          }
          .layoutWeight(1)
          .width('100%')
        }
      }
      .layoutWeight(1)
      .width('100%')
      .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })

      if (this.activeTab === 'changes') {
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
              isEnabled: !this.committing && this.busyAction.length === 0 && this.commitMessage.trim().length > 0 && this.changes.length > 0,
              onTap: () => void this.runCommit()
            })
          }
          .width('100%')
          .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        .padding({
          left: horizontalInset(this.effectiveBreakpoint()),
          right: horizontalInset(this.effectiveBreakpoint()),
          top: 10,
          bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, OrcaSpacing.MD)
        })
        .backgroundColor($r('app.color.orca_composer_surface'))
        .border({ width: { top: 0.5 }, color: $r('app.color.orca_separator') })
      }

      Column().width(0).height(0)
        .bindSheet(
          this.diffSheetOpen!!,
          this.diffViewerSheet(),
          orcaSheetOptions(this.effectiveBreakpoint(), SheetSize.LARGE, () => {
            this.diffSheetOpen = false;
          })
        )

      Column().width(0).height(0)
        .bindSheet(
          this.commitDetailSheetOpen!!,
          this.commitDetailSheet(),
          orcaSheetOptions(this.effectiveBreakpoint(), SheetSize.LARGE, () => {
            this.commitDetailSheetOpen = false;
            this.commitDiffFilePath = '';
            this.commitDiffContent = '';
          })
        )
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.orca_grouped'))
  }
}
