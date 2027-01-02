import { common } from '@kit.AbilityKit';
import {
  CodeHostStateFilter,
  codeHostStore,
  CodeHostTab
} from '../../application/code-host/code-host-store';
import { GitHubSearchScope } from '../../application/code-host/github-remote-discovery';
import {
  CodeHostIssueSummary,
  CodeHostPullRequestSummary
} from '../../application/code-host/code-host-types';
import { buildWorkspaceRefsFromSnapshots, WorkspaceRef } from '../../application/workspace/workspace-registry';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { isDemoModeEffective } from '../../state/demo-mode-mask';
import { ShellStore } from '../../state/ShellStore';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { appAccent } from '../../ui/AppAccentTheme';
import { AppInlineBanner } from '../../ui/AppFormRows';
import {
  AppFilterChip,
  AppGroupedCard,
  AppIconButton,
  AppPillTone,
  AppPrimaryButton,
  AppSkeletonCard,
  AppStatusPill
} from '../../ui/AppPrimitives';
import { showToastMessage } from '../../ui/Feedback';
import { appSheetOptions } from '../../ui/AppSheet';
import {
  AppIconSize,
  AppRadius,
  appScrollBarState,
  appScrollBarWidth,
  AppSpacing,
  AppTouch,
  contentMaxWidth,
  floatingTabBottomClearance,
  horizontalInset
} from '../../ui/AppTheme';
import { PodPilotIcon } from '../../ui/icons/PodPilotIcon';
import { resolveProtocolIconId } from '../../ui/icons/AppIconRegistry';
import { EmptyStateView } from '../../ui/StatusViews';
import { CodeHostDetailSheet } from './CodeHostDetailSheet';

type WorkbenchSegment = 'prs' | 'issues' | 'changes';

function formatShortAge(iso: string): string {
  if (!iso) {
    return '';
  }
  const ts = Date.parse(iso);
  if (!Number.isFinite(ts) || ts <= 0) {
    return '';
  }
  const diffMin = Math.max(0, Math.floor((Date.now() - ts) / 60000));
  if (diffMin < 1) {
    return '<1m';
  }
  if (diffMin < 60) {
    return `${diffMin}m`;
  }
  const h = Math.floor(diffMin / 60);
  if (h < 24) {
    return `${h}h`;
  }
  return `${Math.floor(h / 24)}d`;
}

/**
 * Heeler / Alma-inspired unified Code Workbench tab.
 * Zero manual repo picking: auto-aggregates GitHub PRs/Issues across
 * `involves:@me` / `review-requested:@me` / `author:@me` plus workspace
 * local Git changes across all paired protocols.
 */
@ComponentV2
export struct CodeWorkbenchTab {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Param inSplitPane: boolean = false;
  @Param showSidebarButton: boolean = false;
  @Param sidebarButtonOverlay: boolean = false;
  @Param scrollToTopTrigger: number = 0;
  @Event onOpenCodeHostSettings: () => void = () => {};
  @Event onOpenWorkspaceSourceControl: (backend: string, hostId: string, targetId: string) => void = () => {};

  @Local private segment: WorkbenchSegment = 'prs';
  @Local private stateFilter: CodeHostStateFilter = 'open';
  @Local private searchScope: GitHubSearchScope = 'all';
  @Local private demoActiveRepo: string = '';
  @Local private storeRev: number = 0;
  @Local private refreshing: boolean = false;
  @Local private detailOpen: boolean = false;
  @Local private detailRepo: string = '';
  @Local private detailNumber: number = 0;
  @Local private detailIsPr: boolean = true;
  @Local private selectedWorkspaceId: string = '';
  @Local private containerWidthVp: number = 0;

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  private readonly scroller: Scroller = new Scroller();
  private unsubStore: (() => void) | null = null;
  private hasAutoLoaded: boolean = false;

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  private usesSplitLayout(): boolean {
    const bp = this.effectiveBreakpoint();
    if (this.windowMetrics.isFloatingWindow || (bp !== 'lg' && bp !== 'xl')) {
      return false;
    }
    if (this.containerWidthVp > 0) {
      return this.containerWidthVp >= 760;
    }
    return true;
  }

  private leftPaneWidth(): number {
    if (this.containerWidthVp > 0 && this.containerWidthVp < 960) {
      return 380;
    }
    return this.effectiveBreakpoint() === 'xl' ? 450 : 420;
  }

  private clearDetailSelection(): void {
    this.detailOpen = false;
    this.detailRepo = '';
    this.detailNumber = 0;
  }

  private isZh(): boolean {
    return this.shell.languagePreference === 'zh-Hans' || this.shell.language.startsWith('zh');
  }

  @Monitor('scrollToTopTrigger')
  onScrollTop(): void {
    if (this.scrollToTopTrigger > 0) {
      try {
        this.scroller.scrollTo({ xOffset: 0, yOffset: 0, animation: { duration: 220, curve: Curve.EaseOut } });
      } catch {
        // Scroller not attached
      }
    }
  }

  aboutToAppear(): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      codeHostStore.ensureLoaded(ctx);
    } catch {
      // Optional context
    }
    this.storeRev = codeHostStore.rev;
    this.searchScope = codeHostStore.searchScope;
    this.unsubStore = codeHostStore.subscribe(() => {
      this.storeRev = codeHostStore.rev;
      this.searchScope = codeHostStore.searchScope;
      if (!codeHostStore.loadingList) {
        this.refreshing = false;
      }
    });
    if (!this.hasAutoLoaded && codeHostStore.isConfigured()) {
      this.hasAutoLoaded = true;
      void codeHostStore.refreshActiveList('prs', this.stateFilter);
    }
  }

  aboutToDisappear(): void {
    if (this.unsubStore) {
      this.unsubStore();
      this.unsubStore = null;
    }
  }

  private isDemoShowcaseActive(): boolean {
    return isDemoModeEffective(this.shell.demoModeEnabled);
  }

  private hasFeedSource(): boolean {
    return this.isDemoShowcaseActive() || codeHostStore.isConfigured();
  }

  private demoPullRequestsRaw(): CodeHostPullRequestSummary[] {
    const now = Date.now();
    return [
      {
        number: 148,
        title: this.isZh() ? '优化平板双栏 Code 工作台 diff 折行与间距' : 'Polish tablet split diff wrapping and card spacing',
        state: 'open',
        draft: false,
        author: 'alex',
        headRef: 'feat/code-workbench-ui',
        headSha: 'a1b2c3d',
        baseRef: 'main',
        htmlUrl: 'https://github.com/podpilot/core/pull/148',
        updatedAt: new Date(now - 18 * 60000).toISOString(),
        commentsCount: 4,
        labels: ['harmony', 'ui'],
        repoFullName: 'podpilot/core'
      },
      {
        number: 147,
        title: this.isZh() ? '在终端底部接入 AgentTuiActionBar 快捷动作条' : 'Mount AgentTuiActionBar above terminal key dock',
        state: 'open',
        draft: true,
        author: 'maya',
        headRef: 'feat/tui-action-bar',
        headSha: 'e4f5a6b',
        baseRef: 'main',
        htmlUrl: 'https://github.com/podpilot/core/pull/147',
        updatedAt: new Date(now - 125 * 60000).toISOString(),
        commentsCount: 1,
        labels: ['terminal'],
        repoFullName: 'podpilot/core'
      },
      {
        number: 29,
        title: this.isZh() ? '修复推送网关并发重试时的重复提醒窗口' : 'Deduplicate push gateway retry notification window',
        state: 'open',
        draft: false,
        author: 'sam',
        headRef: 'fix/push-dedup',
        headSha: 'c7d8e9f',
        baseRef: 'main',
        htmlUrl: 'https://github.com/podpilot/push-gateway/pull/29',
        updatedAt: new Date(now - 240 * 60000).toISOString(),
        commentsCount: 3,
        labels: ['ci'],
        repoFullName: 'podpilot/push-gateway'
      },
      {
        number: 63,
        title: this.isZh() ? '新增受限只读 SSH git 桥接与 ref 注入校验' : 'Add read-only SSH git bridge with ref injection guard',
        state: 'merged',
        draft: false,
        author: 'li',
        headRef: 'feat/git-ssh-read',
        headSha: '1122334',
        baseRef: 'main',
        htmlUrl: 'https://github.com/podpilot/tsnet-go/pull/63',
        updatedAt: new Date(now - 26 * 3600000).toISOString(),
        commentsCount: 6,
        labels: ['security'],
        repoFullName: 'podpilot/tsnet-go'
      }
    ];
  }

  private demoIssuesRaw(): CodeHostIssueSummary[] {
    const now = Date.now();
    return [
      {
        number: 152,
        title: this.isZh() ? '平板横屏下支持 diff hunk 折叠与一键定位' : 'Support diff hunk folding on tablet landscape',
        state: 'open',
        author: 'alex',
        htmlUrl: 'https://github.com/podpilot/core/issues/152',
        updatedAt: new Date(now - 45 * 60000).toISOString(),
        commentsCount: 2,
        labels: ['enhancement'],
        repoFullName: 'podpilot/core'
      },
      {
        number: 149,
        title: this.isZh() ? 'Ghostty 渲染表面复制完成后给出轻量提示' : 'Show toast after Ghostty surface write-only copy',
        state: 'open',
        author: 'maya',
        htmlUrl: 'https://github.com/podpilot/core/issues/149',
        updatedAt: new Date(now - 5 * 3600000).toISOString(),
        commentsCount: 1,
        labels: ['terminal'],
        repoFullName: 'podpilot/core'
      },
      {
        number: 58,
        title: this.isZh() ? '限制 SSH git read 输出缓冲区上限为 512 KiB' : 'Cap SSH git read output buffer at 512 KiB',
        state: 'closed',
        author: 'li',
        htmlUrl: 'https://github.com/podpilot/tsnet-go/issues/58',
        updatedAt: new Date(now - 48 * 3600000).toISOString(),
        commentsCount: 3,
        labels: ['security'],
        repoFullName: 'podpilot/tsnet-go'
      }
    ];
  }

  private demoCiStatus(repoFullName: string, number: number): 'pass' | 'pending' | 'fail' | 'none' {
    if (!this.isDemoShowcaseActive()) {
      return 'none';
    }
    const key = `${repoFullName}#${number}`;
    if (key === 'podpilot/core#148' || key === 'podpilot/tsnet-go#63') {
      return 'pass';
    }
    if (key === 'podpilot/core#147') {
      return 'pending';
    }
    if (key === 'podpilot/push-gateway#29') {
      return 'fail';
    }
    return 'none';
  }

  private demoCiLabel(status: 'pass' | 'pending' | 'fail' | 'none'): string {
    if (status === 'pass') {
      return this.isZh() ? 'CI 通过' : 'CI pass';
    }
    if (status === 'pending') {
      return this.isZh() ? 'CI 运行中' : 'CI pending';
    }
    if (status === 'fail') {
      return this.isZh() ? 'CI 失败' : 'CI fail';
    }
    return '';
  }

  private demoCiTone(status: 'pass' | 'pending' | 'fail' | 'none'): AppPillTone {
    if (status === 'pass') {
      return 'done';
    }
    if (status === 'pending') {
      return 'working';
    }
    if (status === 'fail') {
      return 'destructive';
    }
    return 'muted';
  }

  private filteredDemoPullRequests(): CodeHostPullRequestSummary[] {
    const all = this.demoPullRequestsRaw();
    const out: CodeHostPullRequestSummary[] = [];
    for (let i = 0; i < all.length; i++) {
      const pr = all[i];
      if (this.stateFilter === 'open' && pr.state !== 'open') {
        continue;
      }
      if (this.stateFilter === 'closed' && pr.state === 'open') {
        continue;
      }
      if (this.searchScope === 'review_requested' && pr.draft) {
        continue;
      }
      if (this.searchScope === 'authored' && pr.author !== 'alex') {
        continue;
      }
      if (this.searchScope === 'repo' && this.demoActiveRepo.length > 0 && pr.repoFullName !== this.demoActiveRepo) {
        continue;
      }
      out.push(pr);
    }
    return out;
  }

  private filteredDemoIssues(): CodeHostIssueSummary[] {
    const all = this.demoIssuesRaw();
    const out: CodeHostIssueSummary[] = [];
    for (let i = 0; i < all.length; i++) {
      const issue = all[i];
      if (this.stateFilter === 'open' && issue.state !== 'open') {
        continue;
      }
      if (this.stateFilter === 'closed' && issue.state !== 'closed') {
        continue;
      }
      if (this.searchScope === 'authored' && issue.author !== 'alex') {
        continue;
      }
      if (this.searchScope === 'repo' && this.demoActiveRepo.length > 0 && issue.repoFullName !== this.demoActiveRepo) {
        continue;
      }
      out.push(issue);
    }
    return out;
  }

  private demoWorkspaces(): WorkspaceRef[] {
    const now = Date.now();
    return [
      {
        id: 'demo-ws:orca:podpilot-arch-v2',
        hostId: 'demo-showcase-host-1',
        hostName: 'Demo Workstation',
        backend: 'orca',
        path: '/home/demo/projects/podpilot-arch-v2',
        normalizedPath: '/home/demo/projects/podpilot-arch-v2',
        displayName: 'podpilot-arch-v2',
        repoName: 'core',
        branch: 'refactor/arch-v2',
        isWorktree: true,
        originRemoteUrl: 'https://github.com/podpilot/core.git',
        agentCount: 2,
        needsYouCount: 1,
        workingCount: 1,
        errorCount: 0,
        lastActivityAt: now - 10 * 60000,
        sessionKeys: []
      },
      {
        id: 'demo-ws:tmux:tsnet-bridge',
        hostId: 'demo-showcase-host-2',
        hostName: 'Dev Host #2',
        backend: 'tmux',
        path: '/home/demo/projects/tsnet-go',
        normalizedPath: '/home/demo/projects/tsnet-go',
        displayName: 'tsnet-go',
        repoName: 'tsnet-go',
        branch: 'feat/git-ssh-read',
        isWorktree: false,
        originRemoteUrl: 'https://github.com/podpilot/tsnet-go.git',
        agentCount: 1,
        needsYouCount: 0,
        workingCount: 1,
        errorCount: 0,
        lastActivityAt: now - 35 * 60000,
        sessionKeys: []
      }
    ];
  }

  private displayedWorkspaces(): WorkspaceRef[] {
    const real = this.collectWorkspaces();
    if (real.length > 0) {
      return real;
    }
    return this.isDemoShowcaseActive() ? this.demoWorkspaces() : [];
  }

  private refreshList(): void {
    if (this.segment === 'changes') {
      void this.shell.refreshAllHosts();
      this.refreshing = false;
      return;
    }
    if (this.isDemoShowcaseActive()) {
      this.refreshing = false;
      return;
    }
    const tab: CodeHostTab = this.segment === 'issues' ? 'issues' : 'prs';
    void codeHostStore.refreshActiveList(tab, this.stateFilter);
  }

  private switchSegment(next: WorkbenchSegment): void {
    if (this.segment === next) {
      return;
    }
    this.segment = next;
    if (next === 'issues' && this.searchScope === 'review_requested') {
      if (this.isDemoShowcaseActive()) {
        this.searchScope = 'all';
      } else {
        codeHostStore.setSearchScope('all');
      }
    }
    if (next !== 'changes' && this.detailNumber > 0) {
      const wantPr = next === 'prs';
      if (this.detailIsPr !== wantPr) {
        this.clearDetailSelection();
      }
    }
    if (next !== 'changes' && !this.isDemoShowcaseActive() && codeHostStore.isConfigured()) {
      void codeHostStore.refreshActiveList(next === 'issues' ? 'issues' : 'prs', this.stateFilter);
    }
  }

  private selectScope(scope: GitHubSearchScope, repo: string = ''): void {
    if (this.isDemoShowcaseActive()) {
      this.searchScope = scope;
      this.demoActiveRepo = scope === 'repo' ? repo : '';
      return;
    }
    if (scope === 'repo') {
      codeHostStore.setActiveRepo(repo);
    } else {
      codeHostStore.setSearchScope(scope);
    }
    if (this.segment !== 'changes' && codeHostStore.isConfigured()) {
      void codeHostStore.refreshActiveList(this.segment === 'issues' ? 'issues' : 'prs', this.stateFilter);
    }
  }

  private toggleStateFilter(next: CodeHostStateFilter): void {
    if (this.stateFilter === next) {
      return;
    }
    this.stateFilter = next;
    if (this.segment !== 'changes' && !this.isDemoShowcaseActive() && codeHostStore.isConfigured()) {
      void codeHostStore.refreshActiveList(this.segment === 'issues' ? 'issues' : 'prs', next);
    }
  }

  private openDetail(repoFullName: string, itemNumber: number, isPr: boolean): void {
    if (this.usesSplitLayout()) {
      this.detailRepo = repoFullName;
      this.detailNumber = itemNumber;
      this.detailIsPr = isPr;
      this.detailOpen = false;
      return;
    }
    if (this.isDemoShowcaseActive()) {
      showToastMessage(
        this.isZh() ? `演示示例：${repoFullName}#${itemNumber}` : `Demo sample: ${repoFullName}#${itemNumber}`,
        1800,
        this.getUIContext()
      );
      return;
    }
    this.detailRepo = repoFullName;
    this.detailNumber = itemNumber;
    this.detailIsPr = isPr;
    this.detailOpen = true;
  }

  private isDetailSelected(repoFullName: string, itemNumber: number, isPr: boolean): boolean {
    return this.usesSplitLayout() &&
      this.detailIsPr === isPr &&
      this.detailNumber === itemNumber &&
      this.detailRepo === repoFullName;
  }

  private findSelectedWorkspace(): WorkspaceRef | null {
    if (!this.selectedWorkspaceId) {
      return null;
    }
    const list = this.displayedWorkspaces();
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === this.selectedWorkspaceId) {
        return list[i];
      }
    }
    return null;
  }

  private findSelectedDemoPr(): CodeHostPullRequestSummary | null {
    if (!this.detailIsPr || this.detailNumber <= 0) {
      return null;
    }
    const list = this.demoPullRequestsRaw();
    for (let i = 0; i < list.length; i++) {
      if (list[i].repoFullName === this.detailRepo && list[i].number === this.detailNumber) {
        return list[i];
      }
    }
    return null;
  }

  private findSelectedDemoIssue(): CodeHostIssueSummary | null {
    if (this.detailIsPr || this.detailNumber <= 0) {
      return null;
    }
    const list = this.demoIssuesRaw();
    for (let i = 0; i < list.length; i++) {
      if (list[i].repoFullName === this.detailRepo && list[i].number === this.detailNumber) {
        return list[i];
      }
    }
    return null;
  }

  private openWorkspaceDetail(ws: WorkspaceRef): void {
    if (this.isDemoShowcaseActive() && ws.sessionKeys.length === 0) {
      showToastMessage(
        this.isZh() ? `演示工作区：${ws.displayName}` : `Demo workspace: ${ws.displayName}`,
        1800,
        this.getUIContext()
      );
      return;
    }
    if (ws.sessionKeys.length > 0) {
      const snap = this.shell.peekCollectAgentSnapshots().find((s) => s.key === ws.sessionKeys[0]);
      this.onOpenWorkspaceSourceControl(ws.backend, ws.hostId, snap?.targetId || ws.path);
    }
  }

  private collectWorkspaces(): WorkspaceRef[] {
    const _rev = this.rev;
    void _rev;
    return buildWorkspaceRefsFromSnapshots(this.shell.peekCollectAgentSnapshots());
  }

  private discoveredRepoChips(): string[] {
    if (this.isDemoShowcaseActive()) {
      return ['podpilot/core', 'podpilot/tsnet-go', 'podpilot/push-gateway'];
    }
    const _rev = this.storeRev;
    void _rev;
    const out: string[] = [];
    const seen = new Set<string>();
    const lists: string[][] = [codeHostStore.config.watchedRepos, codeHostStore.discoveredRepos];
    for (let l = 0; l < lists.length; l++) {
      for (let i = 0; i < lists[l].length && out.length < 8; i++) {
        const name = lists[l][i];
        const key = name.toLowerCase();
        if (!seen.has(key)) {
          seen.add(key);
          out.push(name);
        }
      }
    }
    return out;
  }

  private isRepoChipSelected(repo: string): boolean {
    if (this.searchScope !== 'repo') {
      return false;
    }
    return this.isDemoShowcaseActive() ? this.demoActiveRepo === repo : codeHostStore.activeRepo === repo;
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

  @Builder
  private segmentButton(target: WorkbenchSegment, label: string, iconId: 'git_pr' | 'git_issue' | 'git_diff') {
    Row({ space: AppSpacing.XSM }) {
      PodPilotIcon({
        iconId: iconId,
        iconSize: 15,
        iconColor: this.segment === target ? appAccent.accent : $r('app.color.orca_muted'),
        selected: this.segment === target
      })
      Text(label)
        .fontSize($r('app.float.orca_footnote_size'))
        .fontWeight(this.segment === target ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.segment === target ? appAccent.accent : $r('app.color.orca_muted'))
        .maxLines(1)
    }
    .layoutWeight(1)
    .height(34)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .borderRadius(10)
    .backgroundColor(this.segment === target ? appAccent.cardBg : Color.Transparent)
    .border(this.segment === target ? { width: 0.5, color: appAccent.cardBorder } : { width: 0 })
    .animation({ duration: 180, curve: Curve.EaseOut })
    .onClick(() => this.switchSegment(target))
  }

  @Builder
  private stateFilterOption(target: CodeHostStateFilter, label: string) {
    Text(label)
      .fontSize($r('app.float.orca_badge_size'))
      .fontWeight(this.stateFilter === target ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.stateFilter === target ? appAccent.accent : $r('app.color.orca_muted'))
      .maxLines(1)
      .padding({ left: AppSpacing.SM, right: AppSpacing.SM })
      .height(28)
      .textAlign(TextAlign.Center)
      .borderRadius(8)
      .backgroundColor(this.stateFilter === target ? appAccent.cardBg : Color.Transparent)
      .border(this.stateFilter === target ? { width: 0.5, color: appAccent.cardBorder } : { width: 0 })
      .animation({ duration: 150, curve: Curve.EaseOut })
      .onClick(() => this.toggleStateFilter(target))
  }

  @Builder
  private topControls() {
    Column() {
      Column({ space: AppSpacing.SM }) {
        Row({ space: AppSpacing.XSM }) {
          if (this.showSidebarButton && this.sidebarButtonOverlay) {
            Row().width(AppTouch.ICON_BUTTON).height(AppTouch.ICON_BUTTON)
          }
          Column({ space: 2 }) {
            Text(this.isZh() ? '代码' : 'Code')
              .fontSize(24)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
            if (this.isDemoShowcaseActive()) {
              Text(this.isZh() ? '演示模式 · 自动聚合' : 'Demo · Auto feed')
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            } else if (this.storeRev >= 0 && codeHostStore.isConfigured()) {
              Text(codeHostStore.isReadOnlyMode()
                ? `gh · ${codeHostStore.config.ghHostLabel || codeHostStore.config.ghHostId}`
                : `@${codeHostStore.config.username || 'GitHub'} · ${this.isZh() ? '自动聚合' : 'Auto feed'}`)
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.segment !== 'changes' && this.hasFeedSource()) {
            Row({ space: 2 }) {
              this.stateFilterOption('open', this.isZh() ? '进行中' : 'Open')
              this.stateFilterOption('closed', this.isZh() ? '已关闭' : 'Closed')
            }
            .padding(2)
            .borderRadius(10)
            .backgroundColor(appAccent.panelBg)
            .border({ width: 0.5, color: appAccent.cardBorder })
          }

          AppIconButton({
            symbol: $r('sys.symbol.arrow_clockwise'),
            iconSize: AppIconSize.MD,
            buttonSize: 34,
            a11yLabel: t('common.refresh'),
            onTap: () => {
              this.refreshing = true;
              this.refreshList();
            }
          })
          AppIconButton({
            symbol: $r('sys.symbol.gearshape'),
            iconSize: AppIconSize.MD,
            buttonSize: 34,
            a11yLabel: t('codehost.settingsTitle'),
            onTap: () => this.onOpenCodeHostSettings()
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // Glassy segmented switcher: PRs | Issues | Changes
        Row({ space: 4 }) {
          this.segmentButton('prs', 'PR', 'git_pr')
          this.segmentButton('issues', 'Issues', 'git_issue')
          this.segmentButton('changes', this.isZh() ? '变更' : 'Changes', 'git_diff')
        }
        .width('100%')
        .padding(3)
        .borderRadius(12)
        .backgroundColor(appAccent.panelBg)
        .border({ width: 0.5, color: appAccent.cardBorder })

        if (this.segment !== 'changes' && this.hasFeedSource()) {
          Scroll() {
            Row({ space: AppSpacing.XSM }) {
              AppFilterChip({
                label: this.isZh() ? '全部' : 'All',
                selected: this.searchScope === 'all',
                onTap: () => this.selectScope('all')
              })
              if (this.segment === 'prs') {
                AppFilterChip({
                  label: this.isZh() ? '待我审' : 'Review',
                  selected: this.searchScope === 'review_requested',
                  onTap: () => this.selectScope('review_requested')
                })
              }
              AppFilterChip({
                label: this.isZh() ? '我发起的' : 'Mine',
                selected: this.searchScope === 'authored',
                onTap: () => this.selectScope('authored')
              })
              ForEach(this.discoveredRepoChips(), (repo: string) => {
                AppFilterChip({
                  label: repo.split('/')[1] || repo,
                  selected: this.isRepoChipSelected(repo),
                  onTap: () => this.selectScope('repo', repo)
                })
              }, (repo: string) => `ch-repo:${repo}`)
            }
            .padding({ right: AppSpacing.MD })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .width('100%')
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: this.usesSplitLayout() ? '100%' : contentMaxWidth(this.effectiveBreakpoint()) })
      .padding({
        top: this.windowMetrics.statusBarHeightVp + AppSpacing.SM,
        left: this.usesSplitLayout()
          ? (this.showSidebarButton && this.sidebarButtonOverlay
            ? AppSpacing.MD + this.windowMetrics.cutoutLeftVp
            : AppSpacing.LG)
          : (this.showSidebarButton && this.sidebarButtonOverlay
            ? AppSpacing.MD + this.windowMetrics.cutoutLeftVp
            : horizontalInset(this.effectiveBreakpoint(), this.inSplitPane)),
        right: this.usesSplitLayout()
          ? AppSpacing.LG
          : horizontalInset(this.effectiveBreakpoint(), this.inSplitPane),
        bottom: AppSpacing.SM
      })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private prCard(pr: CodeHostPullRequestSummary) {
    Column() {
      AppGroupedCard({
        cardPadding: AppSpacing.MD,
        cardColor: this.isDetailSelected(pr.repoFullName, pr.number, true) ? appAccent.panelBg : null,
        showBorder: !this.isDetailSelected(pr.repoFullName, pr.number, true)
      }) {
        Column({ space: 6 }) {
          Row({ space: AppSpacing.XSM }) {
            PodPilotIcon({
              iconId: 'git_pr',
              iconSize: 15,
              iconColor: pr.state === 'merged'
                ? appAccent.accent
                : pr.draft
                  ? $r('app.color.orca_muted')
                  : pr.state === 'closed'
                    ? $r('app.color.orca_destructive')
                    : $r('app.color.orca_done')
            })
          Text(pr.repoFullName || '')
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(`#${pr.number}`)
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
          if (this.demoCiStatus(pr.repoFullName, pr.number) !== 'none') {
            AppStatusPill({
              label: this.demoCiLabel(this.demoCiStatus(pr.repoFullName, pr.number)),
              tone: this.demoCiTone(this.demoCiStatus(pr.repoFullName, pr.number))
            })
          }
          AppStatusPill({
            label: this.prStateLabel(pr),
            tone: pr.state === 'merged' ? 'accent' : pr.draft ? 'muted' : pr.state === 'closed' ? 'destructive' : 'done'
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(pr.title)
          .fontSize($r('app.float.orca_rowtitle_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Row({ space: AppSpacing.SM }) {
          Text(pr.author)
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
          if (pr.updatedAt) {
            Text(formatShortAge(pr.updatedAt))
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_muted'))
          }
          if (pr.commentsCount > 0) {
            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.ellipsis_bubble'))
                .fontSize(AppIconSize.XS)
                .fontColor([$r('app.color.orca_muted')])
              Text(`${pr.commentsCount}`)
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
            }
            .alignItems(VerticalAlign.Center)
          }
          Blank()
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(AppIconSize.SM)
            .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
            .fontColor([$r('app.color.orca_muted')])
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      }
    }
    .width('100%')
    .borderRadius(AppRadius.CARD)
    .border(this.isDetailSelected(pr.repoFullName, pr.number, true)
      ? { width: 1, color: appAccent.accent }
      : { width: 0 })
    .onClick(() => this.openDetail(pr.repoFullName, pr.number, true))
  }

  @Builder
  private issueCard(issue: CodeHostIssueSummary) {
    Column() {
      AppGroupedCard({
        cardPadding: AppSpacing.MD,
        cardColor: this.isDetailSelected(issue.repoFullName, issue.number, false) ? appAccent.panelBg : null,
        showBorder: !this.isDetailSelected(issue.repoFullName, issue.number, false)
      }) {
      Column({ space: 6 }) {
        Row({ space: AppSpacing.XSM }) {
          PodPilotIcon({
            iconId: 'git_issue',
            iconSize: 15,
            iconColor: issue.state === 'closed' ? $r('app.color.orca_muted') : $r('app.color.orca_done')
          })
          Text(issue.repoFullName || '')
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(`#${issue.number}`)
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
          AppStatusPill({
            label: issue.state === 'closed' ? t('codehost.stateClosed') : t('codehost.stateOpen'),
            tone: issue.state === 'closed' ? 'muted' : 'done'
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(issue.title)
          .fontSize($r('app.float.orca_rowtitle_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.orca_foreground'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Row({ space: AppSpacing.SM }) {
          Text(issue.author)
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
          if (issue.updatedAt) {
            Text(formatShortAge(issue.updatedAt))
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_muted'))
          }
          if (issue.commentsCount > 0) {
            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.ellipsis_bubble'))
                .fontSize(AppIconSize.XS)
                .fontColor([$r('app.color.orca_muted')])
              Text(`${issue.commentsCount}`)
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
            }
            .alignItems(VerticalAlign.Center)
          }
          Blank()
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(AppIconSize.SM)
            .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
            .fontColor([$r('app.color.orca_muted')])
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      }
    }
    .width('100%')
    .borderRadius(AppRadius.CARD)
    .border(this.isDetailSelected(issue.repoFullName, issue.number, false)
      ? { width: 1, color: appAccent.accent }
      : { width: 0 })
    .onClick(() => this.openDetail(issue.repoFullName, issue.number, false))
  }

  @Builder
  private workspaceChangeRow(ws: WorkspaceRef) {
    Column() {
      AppGroupedCard({
        cardPadding: AppSpacing.MD,
        cardColor: this.usesSplitLayout() && this.selectedWorkspaceId === ws.id ? appAccent.panelBg : null,
        showBorder: !(this.usesSplitLayout() && this.selectedWorkspaceId === ws.id)
      }) {
      Row({ space: AppSpacing.MD }) {
        PodPilotIcon({
          iconId: resolveProtocolIconId(ws.backend),
          iconSize: 22,
          iconColor: appAccent.accent
        })
        Column({ space: 2 }) {
          Row({ space: AppSpacing.XSM }) {
            Text(ws.displayName)
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (ws.isWorktree) {
              AppStatusPill({ label: 'worktree', tone: 'accent' })
            }
          }
          .alignItems(VerticalAlign.Center)
          Text(`${ws.hostName}${ws.branch ? ' · ' + ws.branch : ''}`)
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(AppIconSize.SM)
          .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
          .fontColor([$r('app.color.orca_muted')])
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .borderRadius(AppRadius.CARD)
    .border(this.usesSplitLayout() && this.selectedWorkspaceId === ws.id
      ? { width: 1, color: appAccent.accent }
      : { width: 0 })
    .onClick(() => {
      if (this.usesSplitLayout()) {
        this.selectedWorkspaceId = ws.id;
        return;
      }
      this.openWorkspaceDetail(ws);
    })
  }

  @Builder
  private listScrollPane() {
    Refresh({ refreshing: $$this.refreshing }) {
      Scroll(this.scroller) {
        Column() {
          Column({ space: AppSpacing.SM }) {
            if (this.segment === 'changes') {
              if (this.displayedWorkspaces().length === 0) {
                EmptyStateView({
                  iconId: 'workspace',
                  title: this.isZh() ? '暂无活跃工作区' : 'No active workspaces',
                  subtitle: this.isZh()
                    ? '连接 Orca、Herdr、tmux 或 Rex 主机后，这里会汇总各工作区的本地 Git 变更。'
                    : 'Pair an Orca, Herdr, tmux, or Rex host to inspect local Git changes here.'
                })
              } else {
                ForEach(this.displayedWorkspaces(), (ws: WorkspaceRef) => {
                  this.workspaceChangeRow(ws)
                }, (ws: WorkspaceRef) => ws.id)
              }
            } else if (this.isDemoShowcaseActive()) {
              if (this.segment === 'prs') {
                if (this.filteredDemoPullRequests().length === 0) {
                  EmptyStateView({
                    symbolIcon: $r('sys.symbol.checkmark_circle'),
                    title: this.isZh() ? '暂无匹配的 Pull Request' : 'No matching Pull Requests',
                    subtitle: this.isZh() ? '切换上方筛选条件查看其他示例。' : 'Switch scope filters above to view samples.'
                  })
                } else {
                  ForEach(this.filteredDemoPullRequests(), (pr: CodeHostPullRequestSummary) => {
                    this.prCard(pr)
                  }, (pr: CodeHostPullRequestSummary) => `demo-pr:${pr.repoFullName}#${pr.number}`)
                }
              } else {
                if (this.filteredDemoIssues().length === 0) {
                  EmptyStateView({
                    symbolIcon: $r('sys.symbol.checkmark_circle'),
                    title: this.isZh() ? '暂无匹配的 Issue' : 'No matching Issues',
                    subtitle: this.isZh() ? '切换上方筛选条件查看其他示例。' : 'Switch scope filters above to view samples.'
                  })
                } else {
                  ForEach(this.filteredDemoIssues(), (issue: CodeHostIssueSummary) => {
                    this.issueCard(issue)
                  }, (issue: CodeHostIssueSummary) => `demo-issue:${issue.repoFullName}#${issue.number}`)
                }
              }
            } else if (!codeHostStore.isConfigured()) {
              AppGroupedCard({ cardPadding: AppSpacing.LG }) {
                Column({ space: AppSpacing.MD }) {
                  Row({ space: AppSpacing.SM }) {
                    PodPilotIcon({ iconId: 'git_pr', iconSize: 28, iconColor: appAccent.accent })
                    Column({ space: 2 }) {
                      Text(this.isZh() ? '连接 GitHub，自动汇总 PR 与 Issue' : 'Connect GitHub for Auto PR & Issue Feed')
                        .fontSize($r('app.float.orca_rowtitle_size'))
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('app.color.orca_foreground'))
                      Text(this.isZh()
                        ? '无需手动选择仓库，连接后自动拉取你参与与待审的 PR、Issues。'
                        : 'No manual repo selection required. Auto-loads your PRs, reviews, and issues.')
                        .fontSize($r('app.float.orca_meta_size'))
                        .fontColor($r('app.color.orca_muted'))
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  AppPrimaryButton({
                    label: this.isZh() ? '连接 GitHub' : 'Connect GitHub',
                    fullWidth: true,
                    onTap: () => this.onOpenCodeHostSettings()
                  })
                }
                .width('100%')
              }
            } else {
              if (codeHostStore.listError.length > 0) {
                AppInlineBanner({
                  message: codeHostStore.listError,
                  tone: codeHostStore.authExpired ? 'warning' : 'error',
                  actionLabel: t('common.retry'),
                  onAction: () => this.refreshList()
                })
              }
              if (codeHostStore.loadingList &&
                ((this.segment === 'prs' && codeHostStore.pullRequests.length === 0) ||
                  (this.segment === 'issues' && codeHostStore.issues.length === 0))) {
                AppSkeletonCard()
                AppSkeletonCard()
                AppSkeletonCard()
              } else if (this.segment === 'prs') {
                if (codeHostStore.pullRequests.length === 0) {
                  EmptyStateView({
                    symbolIcon: $r('sys.symbol.checkmark_circle'),
                    title: this.isZh() ? '暂无匹配的 Pull Request' : 'No matching Pull Requests',
                    subtitle: this.isZh() ? '切换上方筛选条件或下拉刷新。' : 'Switch scope filters above or pull to refresh.'
                  })
                } else {
                  ForEach(codeHostStore.pullRequests, (pr: CodeHostPullRequestSummary) => {
                    this.prCard(pr)
                  }, (pr: CodeHostPullRequestSummary) => `wb-pr:${pr.repoFullName}#${pr.number}`)
                }
              } else {
                if (codeHostStore.issues.length === 0) {
                  EmptyStateView({
                    symbolIcon: $r('sys.symbol.checkmark_circle'),
                    title: this.isZh() ? '暂无匹配的 Issue' : 'No matching Issues',
                    subtitle: this.isZh() ? '切换上方筛选条件或下拉刷新。' : 'Switch scope filters above or pull to refresh.'
                  })
                } else {
                  ForEach(codeHostStore.issues, (issue: CodeHostIssueSummary) => {
                    this.issueCard(issue)
                  }, (issue: CodeHostIssueSummary) => `wb-issue:${issue.repoFullName}#${issue.number}`)
                }
              }
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: this.usesSplitLayout() ? '100%' : contentMaxWidth(this.effectiveBreakpoint()) })
          .padding({
            left: this.usesSplitLayout() ? AppSpacing.LG : horizontalInset(this.effectiveBreakpoint(), this.inSplitPane),
            right: this.usesSplitLayout() ? AppSpacing.LG : horizontalInset(this.effectiveBreakpoint(), this.inSplitPane),
            top: AppSpacing.XS,
            bottom: floatingTabBottomClearance(this.windowMetrics.navIndicatorHeightVp)
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .align(Alignment.TopStart)
      .width('100%')
      .height('100%')
      .scrollBar(appScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .scrollBarWidth(appScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .onRefreshing(() => {
      this.refreshing = true;
      this.refreshList();
    })
    .layoutWeight(1)
    .width('100%')
  }

  @Builder
  private demoDetailPreview() {
    Column({ space: AppSpacing.MD }) {
      if (this.detailIsPr && this.findSelectedDemoPr() !== null) {
        this.demoPrPreview(this.findSelectedDemoPr() as CodeHostPullRequestSummary)
      } else if (!this.detailIsPr && this.findSelectedDemoIssue() !== null) {
        this.demoIssuePreview(this.findSelectedDemoIssue() as CodeHostIssueSummary)
      } else {
        EmptyStateView({
          symbolIcon: $r('sys.symbol.doc_text'),
          title: this.isZh() ? '选择一条记录查看详情' : 'Select an item to inspect',
          subtitle: this.isZh() ? '从左侧列表中点选 PR 或 Issue。' : 'Pick a PR or Issue from the list on the left.'
        })
      }
    }
    .width('100%')
    .height('100%')
    .padding({
      top: this.windowMetrics.statusBarHeightVp + AppSpacing.LG,
      left: AppSpacing.XL,
      right: AppSpacing.XL,
      bottom: AppSpacing.XL
    })
    .justifyContent(FlexAlign.Start)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private demoPrPreview(pr: CodeHostPullRequestSummary) {
    AppGroupedCard({ cardRadius: AppRadius.SURFACE, cardPadding: AppSpacing.LG }) {
      Column({ space: AppSpacing.SM }) {
        Row({ space: AppSpacing.XSM }) {
          PodPilotIcon({ iconId: 'git_pr', iconSize: 16, iconColor: appAccent.accent })
          Text(`${pr.repoFullName} #${pr.number}`)
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
            .layoutWeight(1)
          if (this.demoCiStatus(pr.repoFullName, pr.number) !== 'none') {
            AppStatusPill({
              label: this.demoCiLabel(this.demoCiStatus(pr.repoFullName, pr.number)),
              tone: this.demoCiTone(this.demoCiStatus(pr.repoFullName, pr.number))
            })
          }
          AppStatusPill({
            label: this.prStateLabel(pr),
            tone: pr.state === 'merged' ? 'accent' : pr.draft ? 'muted' : pr.state === 'closed' ? 'destructive' : 'done'
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(pr.title)
          .fontSize($r('app.float.orca_detailtitle_size'))
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.orca_foreground'))
          .width('100%')

        Text(`${pr.headRef} → ${pr.baseRef}  ·  @${pr.author}  ·  ${formatShortAge(pr.updatedAt)}`)
          .fontSize($r('app.float.orca_meta_size'))
          .fontColor($r('app.color.orca_muted'))
          .width('100%')

        AppInlineBanner({
          message: this.isZh()
            ? '连接 GitHub 后可在此直接查看完整 diff、CI 检查与评论。'
            : 'Connect GitHub to inspect live diffs, CI checks, and comments here.',
          tone: 'info',
          actionLabel: this.isZh() ? '连接 GitHub' : 'Connect GitHub',
          onAction: () => this.onOpenCodeHostSettings()
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  private demoIssuePreview(issue: CodeHostIssueSummary) {
    AppGroupedCard({ cardRadius: AppRadius.SURFACE, cardPadding: AppSpacing.LG }) {
      Column({ space: AppSpacing.SM }) {
        Row({ space: AppSpacing.XSM }) {
          PodPilotIcon({ iconId: 'git_issue', iconSize: 16, iconColor: appAccent.accent })
          Text(`${issue.repoFullName} #${issue.number}`)
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
            .layoutWeight(1)
          AppStatusPill({
            label: issue.state === 'closed' ? t('codehost.stateClosed') : t('codehost.stateOpen'),
            tone: issue.state === 'closed' ? 'muted' : 'done'
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(issue.title)
          .fontSize($r('app.float.orca_detailtitle_size'))
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.orca_foreground'))
          .width('100%')

        Text(`@${issue.author}  ·  ${formatShortAge(issue.updatedAt)}  ·  ${issue.commentsCount} ${this.isZh() ? '条评论' : 'comments'}`)
          .fontSize($r('app.float.orca_meta_size'))
          .fontColor($r('app.color.orca_muted'))
          .width('100%')

        AppInlineBanner({
          message: this.isZh()
            ? '连接 GitHub 后可在此查看正文与参与评论。'
            : 'Connect GitHub to read the full description and comments here.',
          tone: 'info',
          actionLabel: this.isZh() ? '连接 GitHub' : 'Connect GitHub',
          onAction: () => this.onOpenCodeHostSettings()
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  private workspaceDetailPreview(ws: WorkspaceRef) {
    Column({ space: AppSpacing.MD }) {
      AppGroupedCard({ cardRadius: AppRadius.SURFACE, cardPadding: AppSpacing.LG }) {
        Column({ space: AppSpacing.MD }) {
          Row({ space: AppSpacing.SM }) {
            PodPilotIcon({
              iconId: resolveProtocolIconId(ws.backend),
              iconSize: 24,
              iconColor: appAccent.accent
            })
            Column({ space: 2 }) {
              Row({ space: AppSpacing.XSM }) {
                Text(ws.displayName)
                  .fontSize($r('app.float.orca_detailtitle_size'))
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.orca_foreground'))
                if (ws.isWorktree) {
                  AppStatusPill({ label: 'worktree', tone: 'accent' })
                }
              }
              .alignItems(VerticalAlign.Center)
              Text(`${ws.hostName}${ws.branch ? ' · ' + ws.branch : ''}`)
                .fontSize($r('app.float.orca_meta_size'))
                .fontColor($r('app.color.orca_muted'))
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (ws.path) {
            Text(ws.path)
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_muted'))
              .width('100%')
              .copyOption(CopyOptions.LocalDevice)
          }

          Row({ space: AppSpacing.SM }) {
            AppStatusPill({
              label: `${this.isZh() ? '运行中' : 'Working'} ${ws.workingCount}`,
              tone: ws.workingCount > 0 ? 'working' : 'muted'
            })
            AppStatusPill({
              label: `${this.isZh() ? '待处理' : 'Needs you'} ${ws.needsYouCount}`,
              tone: ws.needsYouCount > 0 ? 'question' : 'muted'
            })
            if (ws.errorCount > 0) {
              AppStatusPill({
                label: `${this.isZh() ? '异常' : 'Error'} ${ws.errorCount}`,
                tone: 'destructive'
              })
            }
          }

          AppPrimaryButton({
            label: this.isZh() ? '打开源码变更' : 'Open Source Control',
            fullWidth: false,
            buttonHeight: 38,
            onTap: () => this.openWorkspaceDetail(ws)
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .height('100%')
    .padding({
      top: this.windowMetrics.statusBarHeightVp + AppSpacing.LG,
      left: AppSpacing.XL,
      right: AppSpacing.XL,
      bottom: AppSpacing.XL
    })
    .justifyContent(FlexAlign.Start)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private splitDetailPane() {
    Column() {
      if (this.segment === 'changes') {
        if (this.findSelectedWorkspace() !== null) {
          this.workspaceDetailPreview(this.findSelectedWorkspace() as WorkspaceRef)
        } else {
          Column() {
            EmptyStateView({
              iconId: 'workspace',
              title: this.isZh() ? '选择一个工作区查看详情' : 'Select a workspace to inspect',
              subtitle: this.isZh()
                ? '从左侧列表中点选任意工作区以查看分支与本地 Git 变更入口。'
                : 'Pick a workspace from the left list to inspect its branch and Source Control.'
            })
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .padding(AppSpacing.XL)
        }
      } else if (this.detailNumber > 0 && this.detailRepo.length > 0) {
        if (this.isDemoShowcaseActive()) {
          this.demoDetailPreview()
        } else {
          CodeHostDetailSheet({
            shell: this.shell,
            repoFullName: this.detailRepo,
            itemNumber: this.detailNumber,
            isPullRequest: this.detailIsPr,
            embedded: true,
            onClose: () => {
              this.clearDetailSelection();
            }
          })
        }
      } else {
        Column() {
          EmptyStateView({
            symbolIcon: $r('sys.symbol.doc_text'),
            title: this.segment === 'issues'
              ? (this.isZh() ? '选择一个 Issue 查看详情' : 'Select an Issue to inspect')
              : (this.isZh() ? '选择一个 PR 查看详情' : 'Select a PR to inspect'),
            subtitle: this.isZh()
              ? '从左侧列表点选条目，可在此直接浏览正文、检查与评论。'
              : 'Pick an item from the list to inspect its description, checks, and comments.'
          })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .padding(AppSpacing.XL)
      }
    }
    .layoutWeight(1)
    .height('100%')
    .backgroundColor(appAccent.pageBg)
  }

  build() {
    Column() {
      if (this.usesSplitLayout()) {
        Row() {
          Column() {
            this.topControls()
            this.listScrollPane()
          }
          .width(this.leftPaneWidth())
          .height('100%')

          Divider()
            .vertical(true)
            .strokeWidth(0.5)
            .color($r('app.color.orca_separator'))
            .height('100%')

          this.splitDetailPane()
        }
        .width('100%')
        .height('100%')
      } else {
        this.topControls()
        this.listScrollPane()

        Column().width(0).height(0)
          .bindSheet(
            this.detailOpen!!,
            this.detailSheetBuilder(),
            appSheetOptions(this.effectiveBreakpoint(), SheetSize.LARGE)
          )
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(appAccent.pageBg)
    .onAreaChange((_oldValue: Area, newValue: Area) => {
      const nextWidth = Number(newValue.width);
      if (Number.isFinite(nextWidth) && nextWidth > 0 && Math.abs(nextWidth - this.containerWidthVp) >= 1) {
        this.containerWidthVp = nextWidth;
      }
    })
  }
}
