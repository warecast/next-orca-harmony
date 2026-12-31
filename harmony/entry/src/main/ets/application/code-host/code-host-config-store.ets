import { common } from '@kit.AbilityKit';
import { SerializedPreferencesStore } from '../../persistence/serialized-preferences';
import { HuksSecretVault } from '../../security/huks-secret-vault';
import {
  CodeHostConfig,
  DEFAULT_GITHUB_API_BASE_URL,
  defaultCodeHostConfig,
  deriveWebBaseUrlFromApi,
  normalizeGitHubApiBaseUrl,
  parseRepoFullName
} from './code-host-types';

const PREFS_STORE_NAME = 'podpilot-codehost-config';
const KEY_CONFIG = 'codehost_config_v1';
const KEY_PAT_ENC = 'codehost_pat_enc_v1';
const HUKS_KEY_ALIAS = 'podpilot.codehost.tokens.v1';
const HUKS_AAD_PAT = 'podpilot.codehost.pat.v1:github';

const vault = new HuksSecretVault(HUKS_KEY_ALIAS, 'dot', {
  keyGenFailed: 'Failed to create encrypted token key.',
  encryptFailed: 'Failed to encrypt Code Host token.',
  decryptFailed: 'Failed to decrypt Code Host token.'
});

function sanitizeConfig(raw: Record<string, Object> | null): CodeHostConfig {
  const fallback = defaultCodeHostConfig();
  if (!raw) {
    return fallback;
  }
  let apiBaseUrl = DEFAULT_GITHUB_API_BASE_URL;
  if (typeof raw['apiBaseUrl'] === 'string') {
    try {
      apiBaseUrl = normalizeGitHubApiBaseUrl(raw['apiBaseUrl'] as string);
    } catch {
      apiBaseUrl = DEFAULT_GITHUB_API_BASE_URL;
    }
  }
  const watchedRepos: string[] = [];
  const rawRepos = raw['watchedRepos'];
  if (Array.isArray(rawRepos)) {
    const items = rawRepos as Object[];
    for (let i = 0; i < items.length; i++) {
      if (typeof items[i] === 'string') {
        const parsed = parseRepoFullName(items[i] as string);
        if (parsed && !watchedRepos.includes(parsed.fullName)) {
          watchedRepos.push(parsed.fullName);
        }
      }
    }
  }
  const config: CodeHostConfig = {
    enabled: raw['enabled'] === true,
    provider: 'github',
    authMode: raw['authMode'] === 'host_gh' ? 'host_gh' : 'pat',
    apiBaseUrl: apiBaseUrl,
    webBaseUrl: deriveWebBaseUrlFromApi(apiBaseUrl),
    username: typeof raw['username'] === 'string' ? (raw['username'] as string) : '',
    watchedRepos: watchedRepos,
    ghBackend: typeof raw['ghBackend'] === 'string' ? (raw['ghBackend'] as string) : '',
    ghHostId: typeof raw['ghHostId'] === 'string' ? (raw['ghHostId'] as string) : '',
    ghHostLabel: typeof raw['ghHostLabel'] === 'string' ? (raw['ghHostLabel'] as string) : ''
  };
  return config;
}

export class CodeHostConfigStore {
  private prefs: SerializedPreferencesStore | null = null;

  private ensurePrefs(context: common.Context): SerializedPreferencesStore {
    if (!this.prefs) {
      this.prefs = new SerializedPreferencesStore(context, PREFS_STORE_NAME);
    }
    return this.prefs;
  }

  loadConfig(context: common.Context): CodeHostConfig {
    const store = this.ensurePrefs(context);
    const rawText = store.getStringSync(KEY_CONFIG, '');
    if (!rawText) {
      return defaultCodeHostConfig();
    }
    try {
      const parsed = JSON.parse(rawText) as Record<string, Object>;
      return sanitizeConfig(parsed);
    } catch {
      return defaultCodeHostConfig();
    }
  }

  async saveConfig(config: CodeHostConfig, context: common.Context): Promise<void> {
    const store = this.ensurePrefs(context);
    const safeApi = normalizeGitHubApiBaseUrl(config.apiBaseUrl);
    const normalized: CodeHostConfig = {
      enabled: config.enabled,
      provider: 'github',
      authMode: config.authMode === 'host_gh' ? 'host_gh' : 'pat',
      apiBaseUrl: safeApi,
      webBaseUrl: deriveWebBaseUrlFromApi(safeApi),
      username: config.username.trim(),
      watchedRepos: config.watchedRepos,
      ghBackend: config.ghBackend.trim(),
      ghHostId: config.ghHostId.trim(),
      ghHostLabel: config.ghHostLabel.trim()
    };
    await store.enqueueWrite(async () => {
      store.putStringSync(KEY_CONFIG, JSON.stringify(normalized));
      await store.flush();
    });
  }

  hasToken(context: common.Context): boolean {
    const store = this.ensurePrefs(context);
    return store.getStringSync(KEY_PAT_ENC, '').length > 0;
  }

  async readToken(context: common.Context): Promise<string> {
    const store = this.ensurePrefs(context);
    const encoded = store.getStringSync(KEY_PAT_ENC, '');
    if (!encoded) {
      return '';
    }
    return vault.decryptString(HUKS_AAD_PAT, encoded);
  }

  async saveToken(token: string, context: common.Context): Promise<void> {
    const trimmed = token.trim();
    if (!trimmed) {
      throw new Error('Token must not be empty');
    }
    const store = this.ensurePrefs(context);
    const encoded = await vault.encryptString(HUKS_AAD_PAT, trimmed);
    await store.enqueueWrite(async () => {
      store.putStringSync(KEY_PAT_ENC, encoded);
      await store.flush();
    });
  }

  async clearToken(context: common.Context): Promise<void> {
    const store = this.ensurePrefs(context);
    await store.enqueueWrite(async () => {
      store.deleteSyncSafe(KEY_PAT_ENC);
      await store.flush();
    });
  }
}

export const codeHostConfigStore: CodeHostConfigStore = new CodeHostConfigStore();
