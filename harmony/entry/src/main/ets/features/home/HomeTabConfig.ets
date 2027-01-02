import { HarmonyI18nKey, t } from '../../i18n/harmony-i18n';
import { PodPilotIconId } from '../../ui/icons/AppIconRegistry';

export interface HomeTabItem {
  index: number;
  id: string;
  iconId?: PodPilotIconId;
  icon?: Resource;
  selectedIcon?: Resource;
  symbolIcon?: Resource;
  symbolSelectedIcon?: Resource;
  labelKey: HarmonyI18nKey;
  hasSidebar: boolean;
  showFab: boolean;
}

export const HOME_TAB_FEED: number = 0;
export const HOME_TAB_BOTS: number = 1;
export const HOME_TAB_AGENTS: number = 2;
export const HOME_TAB_USAGE: number = 3;
export const HOME_TAB_ME: number = 4;
export const HOME_TAB_WORKSPACES: number = 5;

export const HOME_TABS: HomeTabItem[] = [
  {
    index: HOME_TAB_FEED,
    id: 'feed',
    iconId: 'pulse',
    symbolIcon: $r('sys.symbol.dot_radiowaves_message'),
    symbolSelectedIcon: $r('sys.symbol.dot_radiowaves_message_fill'),
    labelKey: 'home.tabs.feed',
    hasSidebar: false,
    showFab: false
  },
  {
    index: HOME_TAB_BOTS,
    id: 'bots',
    iconId: 'bot_ext',
    symbolIcon: $r('sys.symbol.robots_fill'),
    symbolSelectedIcon: $r('sys.symbol.robots_fill'),
    labelKey: 'home.tabs.bots',
    hasSidebar: true,
    showFab: true
  },
  {
    index: HOME_TAB_AGENTS,
    id: 'agents',
    iconId: 'agent_working',
    symbolIcon: $r('sys.symbol.star_hexagon'),
    symbolSelectedIcon: $r('sys.symbol.star_hexagon_fill'),
    labelKey: 'home.tabs.agents',
    hasSidebar: true,
    showFab: true
  },
  {
    index: HOME_TAB_USAGE,
    id: 'usage',
    symbolIcon: $r('sys.symbol.histogram'),
    symbolSelectedIcon: $r('sys.symbol.histogram_fill'),
    labelKey: 'home.tabs.usage',
    hasSidebar: false,
    showFab: false
  },
  {
    index: HOME_TAB_ME,
    id: 'me',
    iconId: 'devices',
    symbolIcon: $r('sys.symbol.person'),
    symbolSelectedIcon: $r('sys.symbol.person_fill'),
    labelKey: 'home.tabs.me',
    hasSidebar: false,
    showFab: false
  },
  {
    index: HOME_TAB_WORKSPACES,
    id: 'workspaces',
    iconId: 'workspace',
    symbolIcon: $r('sys.symbol.folder'),
    symbolSelectedIcon: $r('sys.symbol.folder_fill'),
    labelKey: 'home.tabs.workspaces',
    hasSidebar: true,
    showFab: true
  }
];

export function getHomeTabConfig(index: number): HomeTabItem {
  const safe = Math.max(0, Math.min(HOME_TABS.length - 1, index));
  return HOME_TABS[safe];
}

export function homeTabLabel(index: number): string {
  return t(getHomeTabConfig(index).labelKey);
}
