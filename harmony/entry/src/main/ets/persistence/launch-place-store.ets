import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

const STORE_NAME = 'orca-harmony-settings';
const LAUNCH_PLACE_KEY = 'launch_place_v1';
const MAX_HOME_TAB_INDEX = 4;
const RESTORABLE_ROUTE_KINDS: ReadonlyArray<string> = [
  'host',
  'session',
  'tasks',
  'bot-detail',
  'bot-group'
];

export interface LaunchPlaceRecord {
  activeTab: number;
  routeKind: string;
  hostId: string;
  worktreeId: string;
  sessionKey: string;
  botId: string;
  groupId: string;
  executionHostId: string;
  threadId: string;
  savedAt: number;
}

function readString(rec: Record<string, Object>, key: string): string {
  const value = rec[key];
  return typeof value === 'string' ? value : '';
}

function isRestorableRouteKind(kind: string): boolean {
  return RESTORABLE_ROUTE_KINDS.includes(kind);
}

export function createEmptyLaunchPlace(activeTab: number = 0): LaunchPlaceRecord {
  return {
    activeTab: activeTab >= 0 && activeTab <= MAX_HOME_TAB_INDEX ? activeTab : 0,
    routeKind: '',
    hostId: '',
    worktreeId: '',
    sessionKey: '',
    botId: '',
    groupId: '',
    executionHostId: '',
    threadId: '',
    savedAt: Date.now()
  };
}

export function loadLaunchPlace(context?: common.Context): LaunchPlaceRecord | null {
  if (!context) {
    return null;
  }
  try {
    const store = preferences.getPreferencesSync(context, { name: STORE_NAME });
    const raw = store.getSync(LAUNCH_PLACE_KEY, '') as Object;
    if (typeof raw !== 'string' || raw.length === 0) {
      return null;
    }
    const parsed = JSON.parse(raw) as Object;
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
      return null;
    }
    const rec = parsed as Record<string, Object>;
    const rawTab = rec['activeTab'];
    const activeTab =
      typeof rawTab === 'number' && rawTab >= 0 && rawTab <= MAX_HOME_TAB_INDEX ? Math.floor(rawTab) : 0;
    const rawKind = readString(rec, 'routeKind');
    const routeKind = isRestorableRouteKind(rawKind) ? rawKind : '';
    const rawSavedAt = rec['savedAt'];
    return {
      activeTab,
      routeKind,
      hostId: readString(rec, 'hostId'),
      worktreeId: readString(rec, 'worktreeId'),
      sessionKey: readString(rec, 'sessionKey'),
      botId: readString(rec, 'botId'),
      groupId: readString(rec, 'groupId'),
      executionHostId: readString(rec, 'executionHostId'),
      threadId: readString(rec, 'threadId'),
      savedAt: typeof rawSavedAt === 'number' && Number.isFinite(rawSavedAt) ? rawSavedAt : 0
    };
  } catch {
    return null;
  }
}

export function saveLaunchPlace(record: LaunchPlaceRecord, context?: common.Context): void {
  if (!context) {
    return;
  }
  try {
    const safeKind = isRestorableRouteKind(record.routeKind) ? record.routeKind : '';
    const payload: LaunchPlaceRecord = {
      activeTab:
        record.activeTab >= 0 && record.activeTab <= MAX_HOME_TAB_INDEX ? Math.floor(record.activeTab) : 0,
      routeKind: safeKind,
      hostId: safeKind ? record.hostId : '',
      worktreeId: safeKind === 'session' ? record.worktreeId : '',
      sessionKey: safeKind === 'session' ? record.sessionKey : '',
      botId: safeKind === 'bot-detail' ? record.botId : '',
      groupId: safeKind === 'bot-group' ? record.groupId : '',
      executionHostId: safeKind === 'bot-group' ? record.executionHostId : '',
      threadId: safeKind === 'bot-group' ? record.threadId : '',
      savedAt: record.savedAt > 0 ? record.savedAt : Date.now()
    };
    const store = preferences.getPreferencesSync(context, { name: STORE_NAME });
    store.putSync(LAUNCH_PLACE_KEY, JSON.stringify(payload));
    void store.flush().catch(() => {});
  } catch {
    // Best-effort persistence for last screen restoration
  }
}

export function clearLaunchPlace(context?: common.Context): void {
  if (!context) {
    return;
  }
  try {
    const store = preferences.getPreferencesSync(context, { name: STORE_NAME });
    store.deleteSync(LAUNCH_PLACE_KEY);
    void store.flush().catch(() => {});
  } catch {
    // Best-effort cleanup
  }
}

export function clearLaunchPlaceForHost(hostId: string, context?: common.Context): void {
  if (!hostId || !context) {
    return;
  }
  const saved = loadLaunchPlace(context);
  if (saved && saved.hostId === hostId) {
    clearLaunchPlace(context);
  }
}
