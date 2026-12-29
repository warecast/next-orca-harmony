import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { AppStore } from '../../state/AppStore';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { OrcaMotion } from '../../ui/OrcaMotion';
import { OrcaIconButton } from '../../ui/OrcaPrimitives';
import { OrcaIconSize, OrcaSpacing, OrcaTouch } from '../../ui/OrcaTheme';
import { OrcaSearchHeader } from '../../ui/StatusViews';
import {
  HOME_TAB_BOTS,
  HOME_TAB_FEED,
  HOME_TAB_ME,
  HOME_TAB_USAGE
} from './HomeTabConfig';

@ComponentV2
export struct HomeTopBar {
  @Param store: AppStore = new AppStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Param activeTab: number = 0;
  @Param title: string = '';
  @Param hostCount: number = 0;
  @Param connectedCount: number = 0;
  @Param showSidebarButton: boolean = false;
  @Param sidebarButtonOverlay: boolean = false;
  @Param sidebarActive: boolean = false;
  @Param showCollapseSplitSidebar: boolean = false;
  @Param searchTrigger: number = 0;
  @Param compactThumbBarActive: boolean = false;
  @Event onOpenFilter: () => void = () => {};
  @Event onToggleSidebar: () => void = () => {};
  @Event onCollapseSplitSidebar: () => void = () => {};
  @Event onOpenPairSheet: () => void = () => {};
  @Event onOpenFeedStart: () => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();
  @Local private resetTrigger: number = 0;
  @Local private addDeviceBounce: number = 0;
  @Local private feedStartBounce: number = 0;
  @Local private collapseSidebarBounce: number = 0;

  @Monitor('activeTab')
  onTabChanged(): void {
    this.resetTrigger++;
  }

  private supportsSearchAndFilter(): boolean {
    if (this.compactThumbBarActive) {
      return false;
    }
    return this.hostCount > 0 && this.activeTab !== HOME_TAB_ME && this.activeTab !== HOME_TAB_USAGE;
  }

  private showAddDeviceAction(): boolean {
    return this.activeTab === HOME_TAB_ME && this.hostCount > 0;
  }

  private showFeedStartAction(): boolean {
    if (this.compactThumbBarActive) {
      return false;
    }
    return this.activeTab === HOME_TAB_FEED && this.hostCount > 0;
  }

  private searchPlaceholder(): string {
    if (this.activeTab === HOME_TAB_FEED) {
      return t('home.harmony.searchFeed');
    }
    if (this.activeTab === HOME_TAB_BOTS) {
      return t('home.bots.search');
    }
    return t('agents.search.placeholder');
  }

  @Builder
  private trailingActions() {
    Row({ space: OrcaSpacing.XXS }) {
      if (this.showAddDeviceAction()) {
        OrcaIconButton({
          symbol: $r('sys.symbol.plus'),
          iconSize: OrcaIconSize.XL,
          buttonSize: OrcaTouch.ICON_BUTTON,
          bounceTrigger: this.addDeviceBounce,
          a11yLabel: t('hosts.tab.addDevice'),
          onTap: () => {
            this.addDeviceBounce++;
            this.onOpenPairSheet();
          }
        })
      } else if (this.showFeedStartAction()) {
        OrcaIconButton({
          symbol: $r('sys.symbol.plus'),
          iconSize: OrcaIconSize.XL,
          buttonSize: OrcaTouch.ICON_BUTTON,
          bounceTrigger: this.feedStartBounce,
          a11yLabel: t('home.feed.startAction'),
          onTap: () => {
            this.feedStartBounce++;
            this.onOpenFeedStart();
          }
        })
      }
      if (this.showCollapseSplitSidebar) {
        OrcaIconButton({
          symbol: $r('sys.symbol.open_sidebar'),
          iconSize: OrcaIconSize.XL,
          buttonSize: OrcaTouch.ICON_BUTTON,
          active: true,
          glass: true,
          bounceTrigger: this.collapseSidebarBounce,
          a11yLabel: t('home.sidebar.closeSidebar'),
          onTap: () => {
            this.collapseSidebarBounce++;
            this.onCollapseSplitSidebar();
          }
        })
          .transition(OrcaMotion.CONTROL_SWAP_TRANSITION)
      }
    }
    .alignItems(VerticalAlign.Center)
  }

  build() {
    OrcaSearchHeader({
      title: this.title || this.store.tabLabel(this.activeTab),
      breakpoint: this.metrics.windowBreakpoint,
      searchQuery: this.store.getSearchQueryForTab(this.activeTab),
      searchPlaceholder: this.searchPlaceholder(),
      cancelLabel: t('common.cancel'),
      searchA11yLabel: t('home.harmony.search'),
      filterA11yLabel: t('agents.filterSheet.title'),
      showSearch: this.supportsSearchAndFilter(),
      showFilter: this.supportsSearchAndFilter(),
      filterCount: this.store.activeFilterCountForTab(this.activeTab),
      leftPaddingExtra: 0,
      showSidebarButton: this.showSidebarButton,
      sidebarButtonOverlay: this.sidebarButtonOverlay,
      sidebarActive: this.sidebarActive,
      sidebarA11yLabel: t('home.harmony.toggleSidebar'),
      includeStatusBarInset: true,
      backgroundColorToken: $r('app.color.orca_grouped'),
      searchInputIdPrefix: `orca_home_top_search_${this.activeTab}`,
      searchTrigger: this.searchTrigger,
      resetTrigger: this.resetTrigger,
      trailingSlot: () => {
        this.trailingActions();
      },
      onSearchChange: (q: string) => {
        this.store.setSearchQueryForTab(this.activeTab, q);
      },
      onOpenFilter: () => this.onOpenFilter(),
      onToggleSidebar: () => this.onToggleSidebar()
    })
  }
}
