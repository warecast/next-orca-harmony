import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { AppStore } from '../../state/AppStore';
import { OrcaSearchHeader } from '../../ui/StatusViews';
import {
  HOME_TAB_BOTS,
  HOME_TAB_FEED,
  HOME_TAB_ME,
  HOME_TAB_WORKSPACES
} from './HomeTabConfig';

@Component
export struct HomeTopBar {
  store: AppStore = new AppStore();
  @Watch('syncFromStore') @Prop rev: number = 0;
  @Prop breakpoint: BreakpointType = 'sm';
  @Watch('onTabChanged') @Prop activeTab: number = 0;
  @Prop title: string = '';
  @Prop hostCount: number = 0;
  @Prop connectedCount: number = 0;
  @Prop showSidebarButton: boolean = false;
  @Prop sidebarActive: boolean = false;
  @Prop searchTrigger: number = 0;
  onOpenFilter: () => void = () => {};
  onToggleSidebar: () => void = () => {};

  @State private searchQuery: string = '';
  @State private filterCount: number = 0;
  @State private resetTrigger: number = 0;

  aboutToAppear(): void {
    this.syncFromStore();
  }

  private syncFromStore(): void {
    this.searchQuery = this.store.getSearchQueryForTab(this.activeTab);
    this.filterCount = this.store.activeFilterCountForTab(this.activeTab);
  }

  private onTabChanged(): void {
    this.searchQuery = this.store.getSearchQueryForTab(this.activeTab);
    this.filterCount = this.store.activeFilterCountForTab(this.activeTab);
    this.resetTrigger++;
  }

  private supportsSearchAndFilter(): boolean {
    return this.hostCount > 0 && this.activeTab !== HOME_TAB_ME;
  }

  private searchPlaceholder(): string {
    if (this.activeTab === HOME_TAB_FEED) {
      return t('home.harmony.searchFeed');
    }
    if (this.activeTab === HOME_TAB_BOTS) {
      return t('home.bots.search');
    }
    if (this.activeTab === HOME_TAB_WORKSPACES) {
      return t('home.harmony.searchWorkspaces');
    }
    return t('agents.search.placeholder');
  }

  build() {
    OrcaSearchHeader({
      title: this.title || this.store.tabLabel(this.activeTab),
      breakpoint: this.breakpoint,
      searchQuery: this.searchQuery,
      searchPlaceholder: this.searchPlaceholder(),
      cancelLabel: t('common.cancel'),
      searchA11yLabel: t('home.harmony.search'),
      filterA11yLabel: t('agents.filterSheet.title'),
      showSearch: this.supportsSearchAndFilter(),
      showFilter: this.supportsSearchAndFilter(),
      filterCount: this.filterCount,
      leftPaddingExtra: 0,
      showSidebarButton: this.showSidebarButton,
      sidebarActive: this.sidebarActive,
      sidebarA11yLabel: t('home.harmony.toggleSidebar'),
      includeStatusBarInset: true,
      backgroundColorToken: $r('app.color.orca_grouped'),
      searchInputIdPrefix: `orca_home_top_search_${this.activeTab}`,
      searchTrigger: this.searchTrigger,
      resetTrigger: this.resetTrigger,
      onSearchChange: (q: string) => {
        this.searchQuery = q;
        this.store.setSearchQueryForTab(this.activeTab, q);
      },
      onOpenFilter: () => this.onOpenFilter(),
      onToggleSidebar: () => this.onToggleSidebar()
    })
  }
}
