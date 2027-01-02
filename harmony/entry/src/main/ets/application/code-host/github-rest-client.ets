import { http } from '@kit.NetworkKit';
import {
  CodeHostChangedFile,
  CodeHostCheckRun,
  CodeHostComment,
  CodeHostIssueDetail,
  CodeHostIssueSummary,
  CodeHostPullRequestDetail,
  CodeHostPullRequestSummary,
  CodeHostReviewEvent,
  normalizeGitHubApiBaseUrl,
  redactCodeHostSecrets
} from './code-host-types';
import {
  parseGitHubChangedFiles,
  parseGitHubCheckRuns,
  parseGitHubComments,
  parseGitHubIssueDetail,
  parseGitHubIssueList,
  parseGitHubPullRequestDetail,
  parseGitHubPullRequestSummary,
  parseGitHubRepoList,
  parseGitHubSearchIssues,
  parseGitHubSearchPullRequests,
  parseGitHubUserLogin
} from './github-rest-parsers';

const CONNECT_TIMEOUT_MS = 12000;
const READ_TIMEOUT_MS = 20000;

export class CodeHostHttpError extends Error {
  readonly statusCode: number;
  readonly isAuthError: boolean;

  constructor(statusCode: number, message: string) {
    super(redactCodeHostSecrets(message));
    this.statusCode = statusCode;
    this.isAuthError = statusCode === 401 || statusCode === 403;
  }
}

function encodePathSegment(segment: string): string {
  return encodeURIComponent(segment.trim());
}

function parseErrorMessage(body: string, statusCode: number): string {
  try {
    const rec = JSON.parse(body) as Record<string, Object>;
    const msg = rec['message'];
    if (typeof msg === 'string' && msg.trim().length > 0) {
      return `HTTP ${statusCode}: ${redactCodeHostSecrets(msg.trim())}`;
    }
  } catch {
    // Ignore non-JSON error body
  }
  return `HTTP ${statusCode}`;
}

export class GitHubRestClient {
  private readonly apiBaseUrl: string;
  private readonly token: string;

  constructor(apiBaseUrl: string, token: string) {
    this.apiBaseUrl = normalizeGitHubApiBaseUrl(apiBaseUrl);
    this.token = token.trim();
  }

  private async requestJson(
    method: http.RequestMethod,
    path: string,
    body?: Record<string, Object>
  ): Promise<Object> {
    const url = `${this.apiBaseUrl}${path}`;
    const headers: Record<string, string> = {
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      'User-Agent': 'PodPilot-HarmonyOS',
      'Authorization': `Bearer ${this.token}`
    };
    const client = http.createHttp();
    try {
      let response: http.HttpResponse;
      if (method === http.RequestMethod.POST || method === http.RequestMethod.PUT) {
        headers['Content-Type'] = 'application/json';
        response = await client.request(url, {
          method: method,
          header: headers as Object,
          extraData: body ? JSON.stringify(body) : '{}',
          connectTimeout: CONNECT_TIMEOUT_MS,
          readTimeout: READ_TIMEOUT_MS,
          expectDataType: http.HttpDataType.STRING
        });
      } else {
        response = await client.request(url, {
          method: method,
          header: headers as Object,
          connectTimeout: CONNECT_TIMEOUT_MS,
          readTimeout: READ_TIMEOUT_MS,
          expectDataType: http.HttpDataType.STRING
        });
      }
      const rawText = typeof response.result === 'string' ? response.result : '';
      if (response.responseCode < 200 || response.responseCode >= 300) {
        throw new CodeHostHttpError(
          response.responseCode,
          parseErrorMessage(rawText, response.responseCode)
        );
      }
      if (!rawText.trim()) {
        return new Object();
      }
      return JSON.parse(rawText) as Object;
    } catch (err) {
      if (err instanceof CodeHostHttpError) {
        throw err;
      }
      const msg = err instanceof Error ? err.message : String(err);
      throw new Error(redactCodeHostSecrets(msg || 'Network error'));
    } finally {
      client.destroy();
    }
  }

  async verifyToken(): Promise<string> {
    const data = await this.requestJson(http.RequestMethod.GET, '/user');
    const login = parseGitHubUserLogin(data);
    if (!login) {
      throw new Error('GitHub user response missing login');
    }
    return login;
  }

  async listPullRequests(
    owner: string,
    repo: string,
    state: 'open' | 'closed' | 'all' = 'open'
  ): Promise<CodeHostPullRequestSummary[]> {
    const fullName = `${owner}/${repo}`;
    const data = await this.requestJson(
      http.RequestMethod.GET,
      `/repos/${encodePathSegment(owner)}/${encodePathSegment(repo)}/pulls?state=${state}&per_page=30&sort=updated&direction=desc`
    );
    if (!Array.isArray(data)) {
      return [];
    }
    const out: CodeHostPullRequestSummary[] = [];
    const items = data as Object[];
    for (let i = 0; i < items.length; i++) {
      const parsed = parseGitHubPullRequestSummary(items[i], fullName);
      if (parsed) {
        out.push(parsed);
      }
    }
    return out;
  }

  async findOpenPullRequestForBranch(
    owner: string,
    repo: string,
    branch: string
  ): Promise<CodeHostPullRequestSummary | null> {
    const cleanBranch = branch.trim();
    if (!cleanBranch || cleanBranch === 'HEAD') {
      return null;
    }
    const fullName = `${owner}/${repo}`;
    const data = await this.requestJson(
      http.RequestMethod.GET,
      `/repos/${encodePathSegment(owner)}/${encodePathSegment(repo)}/pulls?state=open&head=${encodeURIComponent(`${owner}:${cleanBranch}`)}&per_page=1`
    );
    if (!Array.isArray(data) || (data as Object[]).length === 0) {
      return null;
    }
    return parseGitHubPullRequestSummary((data as Object[])[0], fullName);
  }

  async getPullRequestDetail(
    owner: string,
    repo: string,
    prNumber: number
  ): Promise<CodeHostPullRequestDetail | null> {
    const data = await this.requestJson(
      http.RequestMethod.GET,
      `/repos/${encodePathSegment(owner)}/${encodePathSegment(repo)}/pulls/${Math.floor(prNumber)}`
    );
    return parseGitHubPullRequestDetail(data, `${owner}/${repo}`);
  }

  async listPullRequestFiles(
    owner: string,
    repo: string,
    prNumber: number
  ): Promise<CodeHostChangedFile[]> {
    const data = await this.requestJson(
      http.RequestMethod.GET,
      `/repos/${encodePathSegment(owner)}/${encodePathSegment(repo)}/pulls/${Math.floor(prNumber)}/files?per_page=50`
    );
    return parseGitHubChangedFiles(data);
  }

  async listCheckRuns(owner: string, repo: string, refSha: string): Promise<CodeHostCheckRun[]> {
    const cleanRef = refSha.trim();
    if (!cleanRef) {
      return [];
    }
    const data = await this.requestJson(
      http.RequestMethod.GET,
      `/repos/${encodePathSegment(owner)}/${encodePathSegment(repo)}/commits/${encodePathSegment(cleanRef)}/check-runs?per_page=50`
    );
    return parseGitHubCheckRuns(data);
  }

  async listComments(
    owner: string,
    repo: string,
    issueNumber: number
  ): Promise<CodeHostComment[]> {
    const data = await this.requestJson(
      http.RequestMethod.GET,
      `/repos/${encodePathSegment(owner)}/${encodePathSegment(repo)}/issues/${Math.floor(issueNumber)}/comments?per_page=50`
    );
    return parseGitHubComments(data);
  }

  async createComment(
    owner: string,
    repo: string,
    issueNumber: number,
    bodyText: string
  ): Promise<void> {
    const payload: Record<string, Object> = { 'body': bodyText.trim() };
    await this.requestJson(
      http.RequestMethod.POST,
      `/repos/${encodePathSegment(owner)}/${encodePathSegment(repo)}/issues/${Math.floor(issueNumber)}/comments`,
      payload
    );
  }

  async submitReview(
    owner: string,
    repo: string,
    prNumber: number,
    event: CodeHostReviewEvent,
    bodyText: string
  ): Promise<void> {
    const payload: Record<string, Object> = { 'event': event };
    if (bodyText.trim().length > 0) {
      payload['body'] = bodyText.trim();
    }
    await this.requestJson(
      http.RequestMethod.POST,
      `/repos/${encodePathSegment(owner)}/${encodePathSegment(repo)}/pulls/${Math.floor(prNumber)}/reviews`,
      payload
    );
  }

  async listIssues(
    owner: string,
    repo: string,
    state: 'open' | 'closed' | 'all' = 'open'
  ): Promise<CodeHostIssueSummary[]> {
    const data = await this.requestJson(
      http.RequestMethod.GET,
      `/repos/${encodePathSegment(owner)}/${encodePathSegment(repo)}/issues?state=${state}&per_page=30&sort=updated&direction=desc`
    );
    return parseGitHubIssueList(data, `${owner}/${repo}`);
  }

  async getIssueDetail(
    owner: string,
    repo: string,
    issueNumber: number
  ): Promise<CodeHostIssueDetail | null> {
    const data = await this.requestJson(
      http.RequestMethod.GET,
      `/repos/${encodePathSegment(owner)}/${encodePathSegment(repo)}/issues/${Math.floor(issueNumber)}`
    );
    return parseGitHubIssueDetail(data, `${owner}/${repo}`);
  }

  async searchPullRequests(query: string): Promise<CodeHostPullRequestSummary[]> {
    const data = await this.requestJson(
      http.RequestMethod.GET,
      `/search/issues?q=${encodeURIComponent(query)}&sort=updated&order=desc&per_page=30`
    );
    return parseGitHubSearchPullRequests(data);
  }

  async searchIssues(query: string): Promise<CodeHostIssueSummary[]> {
    const data = await this.requestJson(
      http.RequestMethod.GET,
      `/search/issues?q=${encodeURIComponent(query)}&sort=updated&order=desc&per_page=30`
    );
    return parseGitHubSearchIssues(data);
  }

  async listUserRepos(): Promise<string[]> {
    const data = await this.requestJson(
      http.RequestMethod.GET,
      '/user/repos?sort=pushed&direction=desc&per_page=20&affiliation=owner,collaborator,organization_member'
    );
    return parseGitHubRepoList(data);
  }
}
