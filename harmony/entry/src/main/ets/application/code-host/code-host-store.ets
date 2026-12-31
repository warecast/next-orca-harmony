import { common } from '@kit.AbilityKit';
import { SingleFlightGenerationGuard } from '../../backends/core/single-flight-guard';
import { codeHostConfigStore } from './code-host-config-store';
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

export type CodeHostTab = 'prs' | 'issues';
export type CodeHostStateFilter = 'open' | 'closed';

export type CodeHostListener = () => void;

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
  loadingList: boolean = false;
  listError: string = '';
  pullRequests: CodeHostPullRequestSummary[] = [];
  issues: CodeHostIssueSummary[] = [];

  private readonly prCacheByKey: Map<string, CodeHostPullRequestSummary[]> = new Map();
  private readonly issueCacheByKey: Map<string, CodeHostIssueSummary[]> = new Map();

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
    return this.config.enabled && this.hasStoredToken;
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
      apiBaseUrl: apiBaseUrl,
      webBaseUrl: this.config.webBaseUrl,
      username: login,
      watchedRepos: this.config.watchedRepos.slice()
    };
    await codeHostConfigStore.saveConfig(nextConfig, context);
    this.config = codeHostConfigStore.loadConfig(context);
    this.emit();
    return login;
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
    const nextConfig: CodeHostConfig = {
      enabled: false,
      provider: 'github',
      apiBaseUrl: this.config.apiBaseUrl,
      webBaseUrl: this.config.webBaseUrl,
      username: '',
      watchedRepos: this.config.watchedRepos.slice()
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
        apiBaseUrl: this.config.apiBaseUrl,
        webBaseUrl: this.config.webBaseUrl,
        username: this.config.username,
        watchedRepos: nextRepos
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
      apiBaseUrl: this.config.apiBaseUrl,
      webBaseUrl: this.config.webBaseUrl,
      username: this.config.username,
      watchedRepos: nextRepos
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
    this.emit();
  }

  async refreshActiveList(tab: CodeHostTab, stateFilter: CodeHostStateFilter): Promise<void> {
    const parsed = parseRepoFullName(this.activeRepo);
    if (!parsed || !this.isConfigured()) {
      return;
    }
    const cacheKey = `${parsed.fullName}:${stateFilter}`;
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

  async loadPullRequestDetail(
    repoFullName: string,
    prNumber: number
  ): Promise<CodeHostPullRequestDetail | null> {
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
    const parsed = parseRepoFullName(repoFullName);
    if (!parsed) {
      return [];
    }
    const client = await this.requireClient();
    return client.listPullRequestFiles(parsed.owner, parsed.repo, prNumber);
  }

  async loadCheckRuns(repoFullName: string, refSha: string): Promise<CodeHostCheckRun[]> {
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
    const parsed = parseRepoFullName(repoFullName);
    if (!parsed) {
      return null;
    }
    const client = await this.requireClient();
    return client.getIssueDetail(parsed.owner, parsed.repo, issueNumber);
  }

  async loadComments(repoFullName: string, number: number): Promise<CodeHostComment[]> {
    const parsed = parseRepoFullName(repoFullName);
    if (!parsed) {
      return [];
    }
    const client = await this.requireClient();
    return client.listComments(parsed.owner, parsed.repo, number);
  }

  async createComment(repoFullName: string, number: number, body: string): Promise<void> {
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
    const parsed = parseRepoFullName(repoFullName);
    if (!parsed) {
      return;
    }
    const client = await this.requireClient();
    await client.submitReview(parsed.owner, parsed.repo, prNumber, event, body);
  }
}

export const codeHostStore: CodeHostStore = new CodeHostStore();
