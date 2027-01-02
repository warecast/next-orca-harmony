import { common } from '@kit.AbilityKit';
import { SingleFlightGenerationGuard } from '../../backends/core/single-flight-guard';
import { codeHostConfigStore } from './code-host-config-store';
import {
  buildGhAuthStatusArgv,
  buildGhIssueListArgv,
  buildGhIssueViewArgv,
  buildGhPrListArgv,
  buildGhPrViewArgv,
  buildGhSearchIssuesArgv,
  buildGhSearchPrsArgv,
  GhIssueViewBundle,
  GhPrViewBundle,
  parseGhIssueList,
  parseGhIssueView,
  parseGhPrList,
  parseGhPrView,
  parseGhSearchIssueList,
  parseGhSearchPrList
} from './gh-cli-codehost-parser';
import {
  CodeHostChangedFile,
  CodeHostCheckRun,
  CodeHostComment,
  CodeHostConfig,
  CodeHostIssueDetail,
  CodeHostIssueSummary,
  CodeHostPullRequestDetail,
  CodeHostPullRequestSummary,
  CodeHostReviewEvent,
  defaultCodeHostConfig,
  normalizeGitHubApiBaseUrl,
  parseRepoFullName,
  redactCodeHostSecrets
} from './code-host-types';
import { CodeHostHttpError, GitHubRestClient } from './github-rest-client';
import { buildGitHubAutoSearchQuery, GitHubSearchScope } from './github-remote-discovery';

export type CodeHostTab = 'prs' | 'issues';
export type CodeHostStateFilter = 'open' | 'closed';

export type CodeHostListener = () => void;

export interface CodeHostExecResult {
  exitCode: number;
  stdout: string;
  stderr: string;
}

export type CodeHostHostExecFn = (
  backend: string,
  hostId: string,
  argv: string[],
  cwd: string,
  timeoutMs?: number
) => Promise<CodeHostExecResult>;

export interface CodeHostBranchPrLookup {
  repoFullName: string;
  pr: CodeHostPullRequestSummary;
  checks: CodeHostCheckRun[];
}

export class CodeHostStore {
  private context: common.Context | null = null;
  private loaded: boolean = false;
  private cachedToken: string = '';
  private readonly listGuard: SingleFlightGenerationGuard = new SingleFlightGenerationGuard();
  private readonly listeners: Set<CodeHostListener> = new Set();

  rev: number = 0;
  config: CodeHostConfig = defaultCodeHostConfig();
  hasStoredToken: boolean = false;
  authExpired: boolean = false;
  activeRepo: string = '';
  searchScope: GitHubSearchScope = 'all';
  discoveredRepos: string[] = [];
  loadingList: boolean = false;
  listError: string = '';
  pullRequests: CodeHostPullRequestSummary[] = [];
  issues: CodeHostIssueSummary[] = [];

  private readonly prCacheByKey: Map<string, CodeHostPullRequestSummary[]> = new Map();
  private readonly issueCacheByKey: Map<string, CodeHostIssueSummary[]> = new Map();
  private readonly ghPrViewCache: Map<string, GhPrViewBundle> = new Map();
  private readonly ghIssueViewCache: Map<string, GhIssueViewBundle> = new Map();
  private hostExecBridge: CodeHostHostExecFn | null = null;

  setHostExecBridge(bridge: CodeHostHostExecFn | null): void {
    this.hostExecBridge = bridge;
  }

  private async runHostGh(argv: string[], backend?: string, hostId?: string): Promise<string> {
    if (!this.hostExecBridge) {
      throw new Error('Host command bridge unavailable');
    }
    const targetBackend = backend ?? this.config.ghBackend;
    const targetHostId = hostId ?? this.config.ghHostId;
    if (!targetBackend || !targetHostId) {
      throw new Error('No host selected for gh CLI');
    }
    const res = await this.hostExecBridge(targetBackend, targetHostId, argv, '/', 20000);
    if (res.exitCode !== 0) {
      const msg = res.stderr.trim() || res.stdout.trim() || `gh exited with status ${res.exitCode}`;
      throw new Error(redactCodeHostSecrets(msg));
    }
    return res.stdout;
  }

  subscribe(listener: CodeHostListener): () => void {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  private emit(): void {
    this.rev += 1;
    this.listeners.forEach((listener: CodeHostListener) => {
      try {
        listener();
      } catch {
        // Isolate subscriber errors
      }
    });
  }

  ensureLoaded(context: common.Context | undefined): void {
    if (!context) {
      return;
    }
    this.context = context;
    if (this.loaded) {
      return;
    }
    this.config = codeHostConfigStore.loadConfig(context);
    this.hasStoredToken = codeHostConfigStore.hasToken(context);
    if (!this.activeRepo && this.config.watchedRepos.length > 0) {
      this.activeRepo = this.config.watchedRepos[0];
    }
    this.loaded = true;
    this.emit();
  }

  isConfigured(): boolean {
    if (!this.config.enabled) {
      return false;
    }
    if (this.config.authMode === 'host_gh') {
      return this.config.ghBackend.length > 0 && this.config.ghHostId.length > 0;
    }
    return this.hasStoredToken;
  }

  isReadOnlyMode(): boolean {
    return this.config.authMode === 'host_gh';
  }

  private async requireClient(): Promise<GitHubRestClient> {
    if (!this.context) {
      throw new Error('Code Host context unavailable');
    }
    if (!this.cachedToken) {
      this.cachedToken = await codeHostConfigStore.readToken(this.context);
    }
    if (!this.cachedToken) {
      this.hasStoredToken = false;
      this.authExpired = true;
      this.emit();
      throw new Error('Missing GitHub token');
    }
    return new GitHubRestClient(this.config.apiBaseUrl, this.cachedToken);
  }

  async saveCredentialsAndVerify(
    rawToken: string,
    rawApiBaseUrl: string,
    context: common.Context
  ): Promise<string> {
    this.context = context;
    const token = rawToken.trim();
    const apiBaseUrl = normalizeGitHubApiBaseUrl(rawApiBaseUrl);
    if (!token) {
      throw new Error('Token must not be empty');
    }
    const client = new GitHubRestClient(apiBaseUrl, token);
    const login = await client.verifyToken();
    await codeHostConfigStore.saveToken(token, context);
    this.cachedToken = token;
    this.hasStoredToken = true;
    this.authExpired = false;
    const nextConfig: CodeHostConfig = {
      enabled: true,
      provider: 'github',
      authMode: 'pat',
      apiBaseUrl: apiBaseUrl,
      webBaseUrl: this.config.webBaseUrl,
      username: login,
      watchedRepos: this.config.watchedRepos.slice(),
      ghBackend: this.config.ghBackend,
      ghHostId: this.config.ghHostId,
      ghHostLabel: this.config.ghHostLabel
    };
    await codeHostConfigStore.saveConfig(nextConfig, context);
    this.config = codeHostConfigStore.loadConfig(context);
    this.emit();
    return login;
  }

  async saveHostGhFallback(
    backend: string,
    hostId: string,
    hostLabel: string,
    context: common.Context
  ): Promise<void> {
    this.context = context;
    await this.runHostGh(buildGhAuthStatusArgv(), backend, hostId);
    this.authExpired = false;
    this.ghPrViewCache.clear();
    this.ghIssueViewCache.clear();
    const nextConfig: CodeHostConfig = {
      enabled: true,
      provider: 'github',
      authMode: 'host_gh',
      apiBaseUrl: this.config.apiBaseUrl,
      webBaseUrl: this.config.webBaseUrl,
      username: this.config.username,
      watchedRepos: this.config.watchedRepos.slice(),
      ghBackend: backend,
      ghHostId: hostId,
      ghHostLabel: hostLabel
    };
    await codeHostConfigStore.saveConfig(nextConfig, context);
    this.config = codeHostConfigStore.loadConfig(context);
    this.emit();
  }

  async clearCredentials(context: common.Context): Promise<void> {
    this.context = context;
    await codeHostConfigStore.clearToken(context);
    this.cachedToken = '';
    this.hasStoredToken = false;
    this.authExpired = false;
    this.pullRequests = [];
    this.issues = [];
    this.prCacheByKey.clear();
    this.issueCacheByKey.clear();
    this.ghPrViewCache.clear();
    this.ghIssueViewCache.clear();
    const nextConfig: CodeHostConfig = {
      enabled: false,
      provider: 'github',
      authMode: 'pat',
      apiBaseUrl: this.config.apiBaseUrl,
      webBaseUrl: this.config.webBaseUrl,
      username: '',
      watchedRepos: this.config.watchedRepos.slice(),
      ghBackend: '',
      ghHostId: '',
      ghHostLabel: ''
    };
    await codeHostConfigStore.saveConfig(nextConfig, context);
    this.config = codeHostConfigStore.loadConfig(context);
    this.emit();
  }

  async addWatchedRepo(raw: string): Promise<string | null> {
    const parsed = parseRepoFullName(raw);
    if (!parsed || !this.context) {
      return null;
    }
    if (!this.config.watchedRepos.includes(parsed.fullName)) {
      const nextRepos = this.config.watchedRepos.slice();
      nextRepos.push(parsed.fullName);
      const nextConfig: CodeHostConfig = {
        enabled: this.config.enabled,
        provider: 'github',
        authMode: this.config.authMode,
        apiBaseUrl: this.config.apiBaseUrl,
        webBaseUrl: this.config.webBaseUrl,
        username: this.config.username,
        watchedRepos: nextRepos,
        ghBackend: this.config.ghBackend,
        ghHostId: this.config.ghHostId,
        ghHostLabel: this.config.ghHostLabel
      };
      await codeHostConfigStore.saveConfig(nextConfig, this.context);
      this.config = codeHostConfigStore.loadConfig(this.context);
    }
    this.activeRepo = parsed.fullName;
    this.emit();
    return parsed.fullName;
  }

  async removeWatchedRepo(fullName: string): Promise<void> {
    if (!this.context) {
      return;
    }
    const nextRepos = this.config.watchedRepos.filter((item: string) => item !== fullName);
    const nextConfig: CodeHostConfig = {
      enabled: this.config.enabled,
      provider: 'github',
      authMode: this.config.authMode,
      apiBaseUrl: this.config.apiBaseUrl,
      webBaseUrl: this.config.webBaseUrl,
      username: this.config.username,
      watchedRepos: nextRepos,
      ghBackend: this.config.ghBackend,
      ghHostId: this.config.ghHostId,
      ghHostLabel: this.config.ghHostLabel
    };
    await codeHostConfigStore.saveConfig(nextConfig, this.context);
    this.config = codeHostConfigStore.loadConfig(this.context);
    if (this.activeRepo === fullName) {
      this.activeRepo = nextRepos.length > 0 ? nextRepos[0] : '';
    }
    this.emit();
  }

  setActiveRepo(fullName: string): void {
    this.activeRepo = fullName;
    if (fullName.trim().length > 0) {
      this.searchScope = 'repo';
    } else if (this.searchScope === 'repo') {
      this.searchScope = 'all';
    }
    this.emit();
  }

  setSearchScope(scope: GitHubSearchScope): void {
    this.searchScope = scope;
    if (scope !== 'repo') {
      this.activeRepo = '';
    }
    this.emit();
  }

  syncDiscoveredRepos(repos: string[]): void {
    const seen = new Set<string>();
    const merged: string[] = [];
    const sources: string[][] = [repos, this.config.watchedRepos, this.discoveredRepos];
    for (let s = 0; s < sources.length; s++) {
      for (let i = 0; i < sources[s].length; i++) {
        const name = sources[s][i].trim();
        const key = name.toLowerCase();
        if (name.length > 0 && name.includes('/') && !seen.has(key)) {
          seen.add(key);
          merged.push(name);
        }
      }
    }
    if (merged.length !== this.discoveredRepos.length) {
      this.discoveredRepos = merged;
      this.emit();
    }
  }

  async refreshActiveList(tab: CodeHostTab, stateFilter: CodeHostStateFilter): Promise<void> {
    if (!this.isConfigured()) {
      return;
    }
    const parsed = parseRepoFullName(this.activeRepo);
    const useAutoSearch = !parsed || this.searchScope !== 'repo';
    const cacheKey = useAutoSearch
      ? `__auto__:${this.searchScope}:${stateFilter}`
      : `${parsed.fullName}:${stateFilter}`;
    if (tab === 'prs') {
      const cached = this.prCacheByKey.get(cacheKey);
      if (cached) {
        this.pullRequests = cached;
      }
    } else {
      const cached = this.issueCacheByKey.get(cacheKey);
      if (cached) {
        this.issues = cached;
      }
    }
    const gen = this.listGuard.next();
    this.loadingList = true;
    this.listError = '';
    this.emit();
    try {
      if (useAutoSearch && this.config.authMode === 'pat') {
        const client = await this.requireClient();
        const query = buildGitHubAutoSearchQuery(
          tab === 'prs' ? 'pr' : 'issue',
          stateFilter,
          this.searchScope === 'repo' ? 'all' : this.searchScope,
          this.activeRepo
        );
        if (tab === 'prs') {
          const items = await client.searchPullRequests(query);
          if (!this.listGuard.isCurrent(gen)) {
            return;
          }
          this.pullRequests = items;
          this.prCacheByKey.set(cacheKey, items);
          const foundRepos: string[] = [];
          for (let i = 0; i < items.length; i++) {
            if (items[i].repoFullName) {
              foundRepos.push(items[i].repoFullName);
            }
          }
          if (foundRepos.length > 0) {
            this.syncDiscoveredRepos(foundRepos);
          }
        } else {
          const items = await client.searchIssues(query);
          if (!this.listGuard.isCurrent(gen)) {
            return;
          }
          this.issues = items;
          this.issueCacheByKey.set(cacheKey, items);
        }
        if (this.discoveredRepos.length === 0) {
          try {
            const repos = await client.listUserRepos();
            if (repos.length > 0) {
              this.syncDiscoveredRepos(repos);
            }
          } catch {
            // Non-fatal fallback
          }
        }
        this.authExpired = false;
      } else if (useAutoSearch && this.config.authMode === 'host_gh') {
        const effectiveScope: GitHubSearchScope =
          this.searchScope === 'repo' ? 'all' : this.searchScope;
        if (tab === 'prs') {
          const out = await this.runHostGh(buildGhSearchPrsArgv(effectiveScope, stateFilter));
          const items = parseGhSearchPrList(out);
          if (!this.listGuard.isCurrent(gen)) {
            return;
          }
          this.pullRequests = items;
          this.prCacheByKey.set(cacheKey, items);
          const foundRepos: string[] = [];
          for (let i = 0; i < items.length; i++) {
            if (items[i].repoFullName) {
              foundRepos.push(items[i].repoFullName);
            }
          }
          if (foundRepos.length > 0) {
            this.syncDiscoveredRepos(foundRepos);
          }
        } else {
          const out = await this.runHostGh(buildGhSearchIssuesArgv(effectiveScope, stateFilter));
          const items = parseGhSearchIssueList(out);
          if (!this.listGuard.isCurrent(gen)) {
            return;
          }
          this.issues = items;
          this.issueCacheByKey.set(cacheKey, items);
          const foundRepos: string[] = [];
          for (let i = 0; i < items.length; i++) {
            if (items[i].repoFullName) {
              foundRepos.push(items[i].repoFullName);
            }
          }
          if (foundRepos.length > 0) {
            this.syncDiscoveredRepos(foundRepos);
          }
        }
        this.authExpired = false;
      } else if (parsed && this.config.authMode === 'host_gh') {
        if (tab === 'prs') {
          const out = await this.runHostGh(buildGhPrListArgv(parsed.fullName, stateFilter));
          const items = parseGhPrList(out, parsed.fullName);
          if (!this.listGuard.isCurrent(gen)) {
            return;
          }
          this.pullRequests = items;
          this.prCacheByKey.set(cacheKey, items);
        } else {
          const out = await this.runHostGh(buildGhIssueListArgv(parsed.fullName, stateFilter));
          const items = parseGhIssueList(out, parsed.fullName);
          if (!this.listGuard.isCurrent(gen)) {
            return;
          }
          this.issues = items;
          this.issueCacheByKey.set(cacheKey, items);
        }
        this.authExpired = false;
      } else if (parsed) {
        const client = await this.requireClient();
        if (tab === 'prs') {
          const items = await client.listPullRequests(parsed.owner, parsed.repo, stateFilter);
          if (!this.listGuard.isCurrent(gen)) {
            return;
          }
          this.pullRequests = items;
          this.prCacheByKey.set(cacheKey, items);
        } else {
          const items = await client.listIssues(parsed.owner, parsed.repo, stateFilter);
          if (!this.listGuard.isCurrent(gen)) {
            return;
          }
          this.issues = items;
          this.issueCacheByKey.set(cacheKey, items);
        }
        this.authExpired = false;
      } else {
        this.listError = 'No repository or search mode available';
      }
    } catch (err) {
      if (!this.listGuard.isCurrent(gen)) {
        return;
      }
      if (err instanceof CodeHostHttpError && err.isAuthError) {
        this.authExpired = true;
      }
      const msg = err instanceof Error ? err.message : String(err);
      this.listError = redactCodeHostSecrets(msg);
    } finally {
      if (this.listGuard.isCurrent(gen)) {
        this.loadingList = false;
        this.emit();
      }
    }
  }

  async lookupBranchPullRequest(
    owner: string,
    repo: string,
    branch: string
  ): Promise<CodeHostBranchPrLookup | null> {
    if (!this.isConfigured()) {
      return null;
    }
    if (this.config.authMode === 'host_gh') {
      return null;
    }
    try {
      const client = await this.requireClient();
      const pr = await client.findOpenPullRequestForBranch(owner, repo, branch);
      if (!pr) {
        return null;
      }
      let checks: CodeHostCheckRun[] = [];
      try {
        checks = await client.listCheckRuns(owner, repo, pr.headSha);
      } catch {
        checks = [];
      }
      const result: CodeHostBranchPrLookup = {
        repoFullName: `${owner}/${repo}`,
        pr: pr,
        checks: checks
      };
      return result;
    } catch (err) {
      if (err instanceof CodeHostHttpError && err.isAuthError) {
        this.authExpired = true;
        this.emit();
      }
      return null;
    }
  }

  private async fetchGhPrBundle(repoFullName: string, prNumber: number): Promise<GhPrViewBundle | null> {
    const key = `${repoFullName}#${prNumber}`;
    const out = await this.runHostGh(buildGhPrViewArgv(repoFullName, prNumber));
    const bundle = parseGhPrView(out, repoFullName);
    if (bundle) {
      this.ghPrViewCache.set(key, bundle);
    }
    return bundle;
  }

  private async fetchGhIssueBundle(
    repoFullName: string,
    issueNumber: number
  ): Promise<GhIssueViewBundle | null> {
    const key = `${repoFullName}#${issueNumber}`;
    const out = await this.runHostGh(buildGhIssueViewArgv(repoFullName, issueNumber));
    const bundle = parseGhIssueView(out, repoFullName);
    if (bundle) {
      this.ghIssueViewCache.set(key, bundle);
    }
    return bundle;
  }

  async loadPullRequestDetail(
    repoFullName: string,
    prNumber: number
  ): Promise<CodeHostPullRequestDetail | null> {
    if (this.config.authMode === 'host_gh') {
      const bundle = await this.fetchGhPrBundle(repoFullName, prNumber);
      return bundle ? bundle.detail : null;
    }
    const parsed = parseRepoFullName(repoFullName);
    if (!parsed) {
      return null;
    }
    const client = await this.requireClient();
    return client.getPullRequestDetail(parsed.owner, parsed.repo, prNumber);
  }

  async loadPullRequestFiles(
    repoFullName: string,
    prNumber: number
  ): Promise<CodeHostChangedFile[]> {
    if (this.config.authMode === 'host_gh') {
      const key = `${repoFullName}#${prNumber}`;
      const cached = this.ghPrViewCache.get(key);
      if (cached) {
        return cached.files;
      }
      const bundle = await this.fetchGhPrBundle(repoFullName, prNumber);
      return bundle ? bundle.files : [];
    }
    const parsed = parseRepoFullName(repoFullName);
    if (!parsed) {
      return [];
    }
    const client = await this.requireClient();
    return client.listPullRequestFiles(parsed.owner, parsed.repo, prNumber);
  }

  async loadCheckRuns(repoFullName: string, refSha: string, prNumber?: number): Promise<CodeHostCheckRun[]> {
    if (this.config.authMode === 'host_gh') {
      if (prNumber && prNumber > 0) {
        const key = `${repoFullName}#${prNumber}`;
        const cached = this.ghPrViewCache.get(key);
        if (cached) {
          return cached.checks;
        }
        const bundle = await this.fetchGhPrBundle(repoFullName, prNumber);
        return bundle ? bundle.checks : [];
      }
      return [];
    }
    const parsed = parseRepoFullName(repoFullName);
    if (!parsed) {
      return [];
    }
    const client = await this.requireClient();
    return client.listCheckRuns(parsed.owner, parsed.repo, refSha);
  }

  async loadIssueDetail(
    repoFullName: string,
    issueNumber: number
  ): Promise<CodeHostIssueDetail | null> {
    if (this.config.authMode === 'host_gh') {
      const bundle = await this.fetchGhIssueBundle(repoFullName, issueNumber);
      return bundle ? bundle.detail : null;
    }
    const parsed = parseRepoFullName(repoFullName);
    if (!parsed) {
      return null;
    }
    const client = await this.requireClient();
    return client.getIssueDetail(parsed.owner, parsed.repo, issueNumber);
  }

  async loadComments(repoFullName: string, number: number): Promise<CodeHostComment[]> {
    if (this.config.authMode === 'host_gh') {
      const key = `${repoFullName}#${number}`;
      const prCached = this.ghPrViewCache.get(key);
      if (prCached) {
        return prCached.comments;
      }
      const issueCached = this.ghIssueViewCache.get(key);
      if (issueCached) {
        return issueCached.comments;
      }
      return [];
    }
    const parsed = parseRepoFullName(repoFullName);
    if (!parsed) {
      return [];
    }
    const client = await this.requireClient();
    return client.listComments(parsed.owner, parsed.repo, number);
  }

  async createComment(repoFullName: string, number: number, body: string): Promise<void> {
    if (this.config.authMode === 'host_gh') {
      throw new Error('Read-only host gh CLI mode');
    }
    const parsed = parseRepoFullName(repoFullName);
    if (!parsed || !body.trim()) {
      return;
    }
    const client = await this.requireClient();
    await client.createComment(parsed.owner, parsed.repo, number, body);
  }

  async submitReview(
    repoFullName: string,
    prNumber: number,
    event: CodeHostReviewEvent,
    body: string
  ): Promise<void> {
    if (this.config.authMode === 'host_gh') {
      throw new Error('Read-only host gh CLI mode');
    }
    const parsed = parseRepoFullName(repoFullName);
    if (!parsed) {
      return;
    }
    const client = await this.requireClient();
    await client.submitReview(parsed.owner, parsed.repo, prNumber, event, body);
  }
}

export const codeHostStore: CodeHostStore = new CodeHostStore();
