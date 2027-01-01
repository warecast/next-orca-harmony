import { CodeHostBranchPrLookup, codeHostStore } from '../../application/code-host/code-host-store';
import { summarizeCheckRuns } from '../../application/code-host/code-host-types';
import { parseGitRemoteOriginUrl } from '../../backends/core/git-cli-parser';
import { SingleFlightGenerationGuard } from '../../backends/core/single-flight-guard';
import {
  GitBranchCompareSnapshot,
  GitChangeEntry,
  GitCommitCompareSnapshot,
  GitComparedFileEntry,
  GitHistoryCommitItem,
  READ_ONLY_SOURCE_CONTROL_CAPABILITIES,
  SourceControlCapabilities
} from '../../backends/core/source-control-port';
import { SourceControlPort } from '../../backends/core/source-control-port-runtime';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import { buildI18nParams } from '../../state/SettingsState';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { AppInlineBanner, AppLoadingBanner } from '../../ui/AppFormRows';
import {
  AppFilterChip,
  AppGroupedCard,
  AppIconButton,
  AppPrimaryButton,
  AppSecondaryButton,
  AppSkeletonCard,
  AppStatusPill,
  AppTextField
} from '../../ui/AppPrimitives';
import { AppSheetHeader, appSheetOptions } from '../../ui/AppSheet';
import {
  contentMaxWidth,
  horizontalInset,
  appScrollBarState,
  appScrollBarWidth,
  AppFeedback,
  AppIconSize,
  AppRadius,
  AppSpacing,
  AppTouch,
  AppTypography,
  safeBottomInset
} from '../../ui/AppTheme';
import { EmptyStateView, PageHeaderBar } from '../../ui/StatusViews';
import { AppSwipeActionButton } from '../../ui/SwipeRows';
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
import { appAccent } from '../../ui/AppAccentTheme';

type SourceControlTab = 'changes' | 'history' | 'compare';

const HISTORY_PAGE_SIZE = 50;

@ComponentV2
export struct SourceControlScreen {
  @Param port: SourceControlPort | undefined = undefined;
  @Param rev: number = 0;
  @Param workspaceName: string = '';
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};
  @Event onBanner: (message: string, isError: boolean) => void = () => {};
  @Event onOpenCodeHostPr: (repoFullName: string, prNumber: number) => void = () => {};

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
  @Local private linkedPr: CodeHostBranchPrLookup | null = null;

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  private readonly listScroller: Scroller = new Scroller();
  private readonly prLookupGuard: SingleFlightGenerationGuard = new SingleFlightGenerationGuard();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  aboutToAppear(): void {
    void this.loadStatus();
  }

  private capabilities(): SourceControlCapabilities {
    return this.port ? this.port.getCapabilities() : READ_ONLY_SOURCE_CONTROL_CAPABILITIES;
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
    if (tab === 'history' && !this.capabilities().canHistory) {
      return;
    }
    if (tab === 'compare' && !this.capabilities().canCompare) {
      return;
    }
    this.activeTab = tab;
    if (tab === 'history' && !this.historyLoaded && !this.historyLoading) {
      void this.loadHistory(true);
    } else if (tab === 'compare' && !this.compareLoaded && !this.compareLoading) {
      void this.initCompare();
    }
  }

  private async loadStatus(): Promise<void> {
    const port = this.port;
    if (!port || !port.isConnected()) {
      this.refreshing = false;
      return;
    }
    this.loading = true;
    this.errorText = '';
    try {
      const snapshot = await port.loadStatus();
      this.branch = snapshot.branch;
      this.ahead = snapshot.ahead;
      this.behind = snapshot.behind;
      this.hasUpstreamKnown = snapshot.hasUpstream !== undefined;
      this.hasUpstream = snapshot.hasUpstream === true;
      this.upstreamName = snapshot.upstreamName ?? '';
      this.didHitLimit = snapshot.didHitLimit === true;
      this.statusReadError = snapshot.readError ?? '';
      this.changes = snapshot.changes;
      void this.lookupLinkedPr(port, snapshot.branch);
    } catch (err) {
      this.errorText = formatErrorText(err);
    } finally {
      this.loading = false;
      this.refreshing = false;
    }
  }

  private async lookupLinkedPr(port: SourceControlPort, branchName: string): Promise<void> {
    const CODE_HOST_ENABLED = false;
    if (!CODE_HOST_ENABLED || !port.loadRemoteOriginUrl || !codeHostStore.isConfigured() || !branchName || branchName === 'HEAD') {
      this.linkedPr = null;
      return;
    }
    const gen = this.prLookupGuard.next();
    try {
      const rawUrl = await port.loadRemoteOriginUrl();
      if (!rawUrl || !this.prLookupGuard.isCurrent(gen)) {
        return;
      }
      const parsed = parseGitRemoteOriginUrl(rawUrl);
      if (!parsed) {
        return;
      }
      const lookup = await codeHostStore.lookupBranchPullRequest(parsed.owner, parsed.repo, branchName);
      if (this.prLookupGuard.isCurrent(gen)) {
        this.linkedPr = lookup;
      }
    } catch {
      if (this.prLookupGuard.isCurrent(gen)) {
        this.linkedPr = null;
      }
    }
  }

  private async runRemoteAction(
    actionId: string,
    successText: string,
    runner: (port: SourceControlPort) => Promise<void>,
    refreshHistory: boolean = false
  ): Promise<void> {
    const port = this.port;
    if (!port || !port.isConnected() || this.busyAction.length > 0 || this.committing) {
      return;
    }
    this.busyAction = actionId;
    this.errorText = '';
    try {
      await runner(port);
      systemKits.haptics.notify('success');
      this.onBanner(successText, false);
      await this.loadStatus();
      if (refreshHistory && this.historyLoaded) {
        await this.loadHistory(true);
      }
    } catch (err) {
      const message = formatErrorText(err);
      this.errorText = message;
      this.onBanner(message, true);
    } finally {
      this.busyAction = '';
    }
  }

  private runFetch(): void {
    void this.runRemoteAction(
      'fetch',
      scText('sourceControl.harmony.fetched', 'Fetched remote updates', '已获取远端更新'),
      async (port: SourceControlPort) => {
        await port.fetchRemote();
      }
    );
  }

  private runPull(): void {
    void this.runRemoteAction(
      'pull',
      scText('sourceControl.harmony.pulled', 'Pulled remote changes', '已拉取远端变更'),
      async (port: SourceControlPort) => {
        await port.pullBranch();
      },
      true
    );
  }

  private runFastForward(): void {
    void this.runRemoteAction(
      'fast-forward',
      scText('sourceControl.harmony.fastForwarded', 'Branch fast-forwarded', '分支已快进'),
      async (port: SourceControlPort) => {
        await port.fastForwardBranch();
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
      async (port: SourceControlPort) => {
        await port.pushBranch(publish);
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
      async (port: SourceControlPort) => {
        await port.bulkStage(paths, useScopeAll);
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
      async (port: SourceControlPort) => {
        await port.bulkUnstage(paths);
      }
    );
  }

  private async openDiff(entry: GitChangeEntry): Promise<void> {
    const port = this.port;
    if (!port || !port.isConnected()) {
      return;
    }
    this.diffPath = entry.path;
    this.diffContent = '';
    this.diffLoading = true;
    this.diffSheetOpen = true;
    try {
      const diff = await port.loadDiff(entry.path, entry.staged);
      this.diffContent = diff.trim().length > 0 ? diff : t('sourceControl.harmony.noDiff');
    } catch (err) {
      this.diffContent = formatErrorText(err);
    } finally {
      this.diffLoading = false;
    }
  }

  private async openBranchCompareDiff(entry: GitComparedFileEntry): Promise<void> {
    const port = this.port;
    const snap = this.compareSnapshot;
    if (!port || !port.isConnected() || !snap) {
      return;
    }
    this.diffPath = entry.path;
    this.diffContent = '';
    this.diffLoading = true;
    this.diffSheetOpen = true;
    try {
      const diff = await port.loadBranchDiff(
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
    const port = this.port;
    if (!port || !port.isConnected() || !this.capabilities().canStage) {
      return;
    }
    try {
      await port.setFileStaged(entry.path, !entry.staged);
      systemKits.haptics.impact('light');
      await this.loadStatus();
    } catch (err) {
      this.onBanner(formatErrorText(err), true);
    }
  }

  private async runCommit(): Promise<void> {
    const port = this.port;
    if (!port || !port.isConnected() || !this.capabilities().canCommit || !this.commitMessage.trim() || this.committing) {
      return;
    }
    this.committing = true;
    try {
      await port.commitChanges(this.commitMessage);
      this.commitMessage = '';
      systemKits.haptics.notify('success');
      this.onBanner(t('sourceControl.harmony.committed'), false);
      await this.loadStatus();
      if (this.historyLoaded) {
        await this.loadHistory(true);
      }
    } catch (err) {
      this.onBanner(formatErrorText(err), true);
    } finally {
      this.committing = false;
    }
  }

  private async loadHistory(reset: boolean): Promise<void> {
    const port = this.port;
    if (!port || !port.isConnected()) {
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
      const page = await port.loadHistory(HISTORY_PAGE_SIZE, skip);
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
    const port = this.port;
    if (!port || !port.isConnected()) {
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
      this.commitCompare = await port.loadCommitCompare(item.id);
    } catch (err) {
      this.commitCompareError = formatErrorText(err);
    } finally {
      this.commitCompareLoading = false;
    }
  }

  private async openCommitFileDiff(entry: GitComparedFileEntry): Promise<void> {
    const port = this.port;
    const commit = this.selectedCommit;
    if (!port || !port.isConnected() || !commit) {
      return;
    }
    const parentOid = this.commitCompare?.parentOid || (commit.parentIds.length > 0 ? commit.parentIds[0] : '');
    this.commitDiffFilePath = entry.path;
    this.commitDiffContent = '';
    this.commitDiffLoading = true;
    try {
      const diff = await port.loadCommitDiff(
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
    const port = this.port;
    if (!port || !port.isConnected()) {
      this.compareRefreshing = false;
      return;
    }
    this.compareLoading = true;
    this.compareError = '';
    this.compareUnsupported = false;
    const branches = await port.loadLocalBranches();
    this.localBranches = branches;
    const chosen = this.compareBaseRef.trim().length > 0
      ? this.compareBaseRef.trim()
      : pickDefaultCompareBaseRef(this.branch, this.historyBaseRef, branches);
    this.compareBaseRef = chosen;
    this.compareLoaded = true;
    await this.runBranchCompare(chosen);
  }

  private async runBranchCompare(targetBaseRef: string): Promise<void> {
    const port = this.port;
    const trimmed = targetBaseRef.trim();
    if (!port || !port.isConnected() || !trimmed) {
      this.compareLoading = false;
      this.compareRefreshing = false;
      return;
    }
    this.compareLoading = true;
    this.compareError = '';
    this.compareUnsupported = false;
    try {
      this.compareSnapshot = await port.loadBranchCompare(trimmed);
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
            .fontFamily(AppTypography.MONO_FAMILY)
            .fontColor(this.diffLineColor(line))
            .backgroundColor(this.diffLineBackground(line))
            .padding({ left: AppSpacing.SM, right: AppSpacing.SM, top: 1, bottom: 1 })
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
    .padding({ top: AppSpacing.SM, bottom: AppSpacing.SM })
    .margin({
      left: AppSpacing.LG,
      right: AppSpacing.LG,
      bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, AppSpacing.LG)
    })
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    .backgroundColor($r('app.color.orca_chat_panel'))
    .borderRadius(AppRadius.SURFACE)
    .border({ width: 0.5, color: $r('app.color.orca_border') })
  }

  @Builder
  diffViewerSheet() {
    Column({ space: AppSpacing.MD }) {
      AppSheetHeader({
        title: this.diffPath,
        cancelLabel: t('common.close'),
        actionLabel: this.diffContent ? t('common.share') : '',
        actionEnabled: !this.diffLoading && this.diffContent.length > 0,
        onCancel: () => {
          this.diffSheetOpen = false;
        },
        onAction: () => {
          void systemKits.share.shareText({
            title: `Diff: ${this.diffPath}`,
            text: this.diffContent
          });
        }
      })

      if (this.diffLoading) {
        Column() {
          AppSkeletonCard({ rowCount: 4, showAvatar: false })
        }
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG })
      } else {
        this.diffLinesPanel(this.diffContent)
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  commitDetailSheet() {
    Column({ space: AppSpacing.MD }) {
      if (this.commitDiffFilePath.length > 0) {
        AppSheetHeader({
          title: this.commitDiffFilePath,
          cancelLabel: t('common.back'),
          actionLabel: this.commitDiffContent ? t('common.share') : '',
          actionEnabled: !this.commitDiffLoading && this.commitDiffContent.length > 0,
          onCancel: () => {
            this.commitDiffFilePath = '';
            this.commitDiffContent = '';
          },
          onAction: () => {
            void systemKits.share.shareText({
              title: `${this.selectedCommit?.shortId ?? 'Commit'}: ${this.commitDiffFilePath}`,
              text: this.commitDiffContent
            });
          }
        })

        if (this.commitDiffLoading) {
          Column() {
            AppSkeletonCard({ rowCount: 4, showAvatar: false })
          }
          .width('100%')
          .padding({ left: AppSpacing.LG, right: AppSpacing.LG })
        } else {
          this.diffLinesPanel(this.commitDiffContent)
        }
      } else {
        AppSheetHeader({
          title: this.selectedCommit?.shortId || scText('sourceControl.harmony.commitDetailTitle', 'Commit', '提交详情'),
          cancelLabel: t('common.close'),
          onCancel: () => {
            this.commitDetailSheetOpen = false;
          }
        })

        Scroll() {
          Column({ space: AppSpacing.MD }) {
            if (this.selectedCommit !== null) {
              AppGroupedCard({
                cardRadius: AppRadius.SURFACE,
                cardPadding: AppSpacing.MD
              }) {
                Column({ space: AppSpacing.XS }) {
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

                  Row({ space: AppSpacing.SM }) {
                    Text(this.selectedCommit?.shortId ?? '')
                      .fontSize($r('app.float.orca_meta_size'))
                      .fontFamily(AppTypography.MONO_FAMILY)
                      .fontColor(appAccent.accent)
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
              AppInlineBanner({
                message: this.commitCompareError,
                tone: isGitMethodUnsupportedMessage(this.commitCompareError) ? 'warning' : 'error'
              })
            }

            if (this.commitCompareLoading) {
              AppSkeletonCard({ rowCount: 4, showAvatar: true })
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

              AppGroupedCard({ cardRadius: AppRadius.SURFACE }) {
                Column() {
                  ForEach(this.commitCompareEntries(), (entry: GitComparedFileEntry, idx: number) => {
                    if (idx > 0) {
                      Divider()
                        .color($r('app.color.orca_separator'))
                        .strokeWidth(0.5)
                        .margin({ left: 52 })
                    }
                    Row({ space: AppSpacing.MD }) {
                      Text(entry.status)
                        .fontSize($r('app.float.orca_meta_size'))
                        .fontFamily(AppTypography.MONO_FAMILY)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.gitStatusColor(entry.status))
                        .width(24)
                        .height(24)
                        .textAlign(TextAlign.Center)
                        .borderRadius(AppRadius.TILE)
                        .backgroundColor($r('app.color.orca_composer_control'))

                      Column({ space: AppSpacing.XXS }) {
                        Text(entry.path)
                          .fontSize($r('app.float.orca_rowtitle_size'))
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('app.color.orca_foreground'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        if (buildGitFileStatsLabel(entry.added, entry.removed).length > 0) {
                          Text(buildGitFileStatsLabel(entry.added, entry.removed))
                            .fontSize($r('app.float.orca_meta_size'))
                            .fontFamily(AppTypography.MONO_FAMILY)
                            .fontColor($r('app.color.orca_muted'))
                        }
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      SymbolGlyph($r('sys.symbol.chevron_right'))
                        .fontSize(AppIconSize.MD)
                        .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
                        .fontColor([$r('app.color.orca_muted')])
                    }
                    .width('100%')
                    .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: 10, bottom: 10 })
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
            left: AppSpacing.LG,
            right: AppSpacing.LG,
            bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, AppSpacing.LG)
          })
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .width('100%')
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private stageSwipeBuilder(entry: GitChangeEntry) {
    Row() {
      AppSwipeActionButton({
        symbol: $r(entry.staged ? 'sys.symbol.minus' : 'sys.symbol.plus'),
        label: entry.staged
          ? t('sourceControl.harmony.unstage')
          : t('sourceControl.harmony.stage'),
        bgColor: entry.staged ? $r('app.color.orca_question') : appAccent.accent,
        fgColor: entry.staged ? $r('app.color.orca_on_question') : $r('app.color.orca_button_primary_fg'),
        a11yLabel: entry.staged
          ? t('sourceControl.harmony.unstageFile')
          : t('sourceControl.harmony.stageFile'),
        onTap: () => void this.toggleStage(entry)
      })
    }
    .height('100%')
    .padding({ right: AppSpacing.XS })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private remoteActionStrip() {
    Scroll() {
      Row({ space: AppSpacing.XS }) {
        Column() {
          AppFilterChip({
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
        .opacity(this.actionState().canFetch || this.busyAction === 'fetch' ? 1 : AppFeedback.DISABLED_OPACITY)

        Column() {
          AppFilterChip({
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
        .opacity(this.actionState().canPull || this.busyAction === 'pull' ? 1 : AppFeedback.DISABLED_OPACITY)

        if (this.behind > 0) {
          Column() {
            AppFilterChip({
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
          .opacity(this.actionState().canFastForward || this.busyAction === 'fast-forward' ? 1 : AppFeedback.DISABLED_OPACITY)
        }

        Column() {
          AppFilterChip({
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
        .opacity(this.actionState().canPush || this.busyAction === 'push' ? 1 : AppFeedback.DISABLED_OPACITY)
      }
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
      .edgeEffect(EdgeEffect.Spring)
  }

  build() {
    Column({ space: AppSpacing.SM }) {
      PageHeaderBar({
        title: t('sourceControl.harmony.title'),
        subtitle: this.workspaceName || this.branch,
        onBack: () => this.onBack()
      })

      Column({ space: AppSpacing.SM }) {
        Row({ space: AppSpacing.XS }) {
          AppFilterChip({
            label: scText('sourceControl.harmony.tabChanges', 'Changes', '变更'),
            badgeText: this.changes.length > 0 ? String(this.changes.length) : '',
            selected: this.activeTab === 'changes',
            fullWidth: false,
            chipHeight: 36,
            onTap: () => this.selectTab('changes')
          })
          if (this.capabilities().canHistory) {
            AppFilterChip({
              label: scText('sourceControl.harmony.tabHistory', 'History', '历史'),
              leadingSymbol: $r('sys.symbol.clock'),
              selected: this.activeTab === 'history',
              fullWidth: false,
              chipHeight: 36,
              onTap: () => this.selectTab('history')
            })
          }
          if (this.capabilities().canCompare) {
            AppFilterChip({
              label: scText('sourceControl.harmony.tabCompare', 'Compare', '对比'),
              leadingSymbol: $r('sys.symbol.arrow_triangle_merge'),
              selected: this.activeTab === 'compare',
              fullWidth: false,
              chipHeight: 36,
              onTap: () => this.selectTab('compare')
            })
          }
        }
        .width('100%')
        .padding({
          left: horizontalInset(this.effectiveBreakpoint()),
          right: horizontalInset(this.effectiveBreakpoint())
        })

        if (this.activeTab === 'changes' && this.capabilities().canCommit) {
          if (this.branch) {
            Column() {
              AppGroupedCard({
                cardRadius: AppRadius.SURFACE,
                cardPadding: AppSpacing.MD
              }) {
                Column({ space: AppSpacing.SM }) {
                  Row({ space: AppSpacing.SM }) {
                    SymbolGlyph($r('sys.symbol.arrow_triangle_merge'))
                      .fontSize(AppIconSize.LG)
                      .fontColor([appAccent.accent])
                    Column({ space: AppSpacing.XXS }) {
                      Text(this.branch)
                        .fontSize($r('app.float.orca_rowtitle_size'))
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('app.color.orca_foreground'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (this.upstreamName) {
                        Text(this.upstreamName)
                          .fontSize($r('app.float.orca_meta_size'))
                          .fontFamily(AppTypography.MONO_FAMILY)
                          .fontColor($r('app.color.orca_muted'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    if (this.ahead > 0) {
                      AppStatusPill({ label: `↑${this.ahead}`, tone: 'done' })
                    }
                    if (this.behind > 0) {
                      AppStatusPill({ label: `↓${this.behind}`, tone: 'question' })
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (this.linkedPr) {
                    Row({ space: AppSpacing.XS }) {
                      AppFilterChip({
                        label: t('codehost.linkedPrLabel', buildI18nParams('number', this.linkedPr.pr.number)),
                        leadingSymbol: $r('sys.symbol.link'),
                        selected: true,
                        chipHeight: 30,
                        onTap: () => {
                          if (this.linkedPr) {
                            this.onOpenCodeHostPr(this.linkedPr.repoFullName, this.linkedPr.pr.number);
                          }
                        }
                      })
                      if (this.linkedPr.checks.length > 0) {
                        AppStatusPill({
                          label: t(
                            'codehost.checksPassed',
                            buildI18nParams('passed', summarizeCheckRuns(this.linkedPr.checks).passed)
                          ).replace('{{total}}', String(summarizeCheckRuns(this.linkedPr.checks).total)),
                          tone: summarizeCheckRuns(this.linkedPr.checks).overall === 'pass'
                            ? 'done'
                            : (summarizeCheckRuns(this.linkedPr.checks).overall === 'fail' ? 'destructive' : 'working')
                        })
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                  }

                  if (this.capabilities().canSync) {
                    this.remoteActionStrip()
                  }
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
              AppLoadingBanner({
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
              AppInlineBanner({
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
              AppInlineBanner({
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
            Row({ space: AppSpacing.SM }) {
              Text(
                `${this.stagedPaths().length} ${t('sourceControl.harmony.staged')} · ${this.unstagedPaths().length} ${t('sourceControl.harmony.unstaged')}`
              )
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })

              if (this.capabilities().canStage && (this.unstagedPaths().length > 0 || this.didHitLimit)) {
                AppSecondaryButton({
                  label: scText('sourceControl.harmony.stageAll', 'Stage all', '全部暂存'),
                  fullWidth: false,
                  buttonHeight: 32,
                  horizontalPadding: AppSpacing.MD,
                  isEnabled: this.actionState().canStageAll,
                  onTap: () => this.runStageAll()
                })
              }
              if (this.capabilities().canStage && this.stagedPaths().length > 0) {
                AppSecondaryButton({
                  label: scText('sourceControl.harmony.unstageAll', 'Unstage all', '全部取消暂存'),
                  fullWidth: false,
                  buttonHeight: 32,
                  horizontalPadding: AppSpacing.MD,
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
                  AppSkeletonCard({ rowCount: 5, showAvatar: true })
                }
                .width('100%')
                .padding({
                  left: horizontalInset(this.effectiveBreakpoint()),
                  right: horizontalInset(this.effectiveBreakpoint()),
                  top: AppSpacing.SM,
                  bottom: AppSpacing.LG
                })
              }
              .width('100%')
              .height('100%')
                .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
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
              List({ space: AppSpacing.SM, scroller: this.listScroller }) {
                Repeat(this.changes)
                  .each((entryWrap: RepeatItem<GitChangeEntry>) => {
                    ListItem() {
                      AppGroupedCard({ cardRadius: AppRadius.SURFACE }) {
                        Row({ space: AppSpacing.MD }) {
                          Text(entryWrap.item.status)
                            .fontSize($r('app.float.orca_meta_size'))
                            .fontFamily(AppTypography.MONO_FAMILY)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(this.gitStatusColor(entryWrap.item.status))
                            .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                            .width(26)
                            .height(26)
                            .textAlign(TextAlign.Center)
                            .borderRadius(AppRadius.TILE)
                            .backgroundColor($r('app.color.orca_composer_control'))

                          Column({ space: AppSpacing.XS }) {
                            Text(entryWrap.item.path)
                              .fontSize($r('app.float.orca_rowtitle_size'))
                              .fontWeight(FontWeight.Medium)
                              .fontColor($r('app.color.orca_foreground'))
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                            AppStatusPill({
                              label: entryWrap.item.staged
                                ? t('sourceControl.harmony.staged')
                                : t('sourceControl.harmony.unstaged'),
                              tone: entryWrap.item.staged ? 'done' : 'muted'
                            })
                          }
                          .layoutWeight(1)
                          .alignItems(HorizontalAlign.Start)

                          if (this.capabilities().canStage) {
                            AppIconButton({
                              symbol: $r(entryWrap.item.staged ? 'sys.symbol.minus' : 'sys.symbol.plus'),
                              iconSize: AppIconSize.LG,
                              buttonSize: 40,
                              glass: true,
                              a11yLabel: entryWrap.item.staged
                                ? t('sourceControl.harmony.unstageFile')
                                : t('sourceControl.harmony.stageFile'),
                              onTap: () => void this.toggleStage(entryWrap.item)
                            })
                          }
                        }
                        .width('100%')
                        .padding({ left: 14, right: AppSpacing.MD, top: 10, bottom: 10 })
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
                  .virtualScroll()
              }
              .cachedCount(6)
              .scrollBar(appScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
              .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
              .width('100%')
              .height('100%')
              .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
              .padding({
                left: horizontalInset(this.effectiveBreakpoint()),
                right: horizontalInset(this.effectiveBreakpoint()),
                top: AppSpacing.XS,
                bottom: AppSpacing.LG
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

      if (this.activeTab === 'changes' && this.capabilities().canCommit) {
        Column() {
          Row({ space: AppSpacing.SM }) {
            Column() {
              AppTextField({
                value: this.commitMessage,
                placeholder: t('sourceControl.harmony.commitPlaceholder'),
                fieldHeight: AppTouch.ICON_BUTTON,
                fieldRadius: AppRadius.SURFACE,
                onChange: (v: string) => {
                  this.commitMessage = v;
                }
              })
            }
            .layoutWeight(1)

            AppPrimaryButton({
              label: this.committing ? t('sourceControl.harmony.committing') : t('sourceControl.harmony.commit'),
              fullWidth: false,
              buttonHeight: AppTouch.ICON_BUTTON,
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
          bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, AppSpacing.MD)
        })
        .backgroundColor($r('app.color.orca_composer_surface'))
        .border({ width: { top: 0.5 }, color: $r('app.color.orca_separator') })
      }

      Column().width(0).height(0)
        .bindSheet(
          this.diffSheetOpen!!,
          this.diffViewerSheet(),
          appSheetOptions(this.effectiveBreakpoint(), SheetSize.LARGE, () => {
            this.diffSheetOpen = false;
          })
        )

      Column().width(0).height(0)
        .bindSheet(
          this.commitDetailSheetOpen!!,
          this.commitDetailSheet(),
          appSheetOptions(this.effectiveBreakpoint(), SheetSize.LARGE, () => {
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
