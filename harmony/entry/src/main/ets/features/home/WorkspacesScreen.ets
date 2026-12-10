import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { AppStore } from '../../state/AppStore';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import {
  OrcaBadgeIconButton,
  OrcaIconButton,
  OrcaTextField
} from '../../ui/OrcaPrimitives';
import { orcaSheetOptions } from '../../ui/OrcaSheet';
import {
  OrcaIconSize,
  OrcaSpacing,
  OrcaTouch,
  contentMaxWidth,
  horizontalInset
} from '../../ui/OrcaTheme';
import { PageHeaderBar } from '../../ui/StatusViews';
import { NewWorkspaceSheet } from './NewWorkspaceSheet';
import { WorkspacesFilterSheet } from './WorkspacesFilterSheet';
import { WorkspacesTabView } from './WorkspacesTabView';

@ComponentV2
export struct WorkspacesScreen {
  @Param store: AppStore = new AppStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();
  @Local private searchOpen: boolean = false;
  @Local private showFilterSheet: boolean = false;
  @Local private showNewWorkspaceSheet: boolean = false;
  @Local private createTargetHostId: string = '';

  aboutToAppear(): void {
    this.store.refreshWorkspacesTab();
    for (const hostId of this.store.connectedIds) {
      if (!this.store.hostUiMap.has(hostId)) {
        void this.store.loadHostMetadata(hostId);
      }
    }
    this.searchOpen = this.store.workspacesFilterState.searchQuery.trim().length > 0;
  }

  private resolveCreateTargetHostId(): string {
    if (this.store.catalogHost && this.store.connectedIds.includes(this.store.catalogHost)) {
      return this.store.catalogHost;
    }
    if (this.store.connectedIds.length > 0) {
      return this.store.connectedIds[0];
    }
    return this.store.hosts[0]?.id ?? '';
  }

  private openNewWorkspace(): void {
    this.store.kits?.haptics.impact('selection');
    if (this.store.connectedIds.length === 0) {
      this.store.setBanner(t('home.harmony.connectComputerFirst'), false);
      return;
    }
    this.createTargetHostId = this.resolveCreateTargetHostId();
    this.showNewWorkspaceSheet = true;
  }

  @Builder
  private headerTrailing() {
    Row({ space: OrcaSpacing.XS }) {
      if (this.store.hosts.length > 0) {
        OrcaIconButton({
          symbol: $r('sys.symbol.magnifyingglass'),
          iconSize: OrcaIconSize.LG,
          buttonSize: OrcaTouch.ICON_BUTTON,
          glass: true,
          active: this.searchOpen || this.store.workspacesFilterState.searchQuery.trim().length > 0,
          iconColor: $r('app.color.orca_button_secondary_fg'),
          a11yLabel: t('home.harmony.search'),
          onTap: () => {
            this.searchOpen = !this.searchOpen;
            if (!this.searchOpen && this.store.workspacesFilterState.searchQuery) {
              this.store.setWorkspacesSearchQuery('');
            }
          }
        })

        OrcaBadgeIconButton({
          symbol: $r('sys.symbol.slider_horizontal_2'),
          iconSize: OrcaIconSize.LG,
          buttonSize: OrcaTouch.ICON_BUTTON,
          glass: true,
          badgeCount: this.store.activeWorkspacesFilterCount(),
          a11yLabel: t('agents.filterSheet.title'),
          onTap: () => {
            this.showFilterSheet = true;
          }
        })
      }

      if (this.store.connectedIds.length > 0) {
        OrcaIconButton({
          symbol: $r('sys.symbol.plus'),
          iconSize: OrcaIconSize.LG,
          buttonSize: OrcaTouch.ICON_BUTTON,
          glass: true,
          iconColor: $r('app.color.orca_blue'),
          a11yLabel: t('home.harmony.newWorkspace'),
          onTap: () => this.openNewWorkspace()
        })
      }
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private filterSheetBuilder() {
    WorkspacesFilterSheet({
      store: this.store,
      rev: this.rev,
      onClose: () => {
        this.showFilterSheet = false;
      }
    })
  }

  @Builder
  private newWorkspaceSheetBuilder() {
    NewWorkspaceSheet({
      store: this.store,
      rev: this.rev,
      initialHostId: this.createTargetHostId || this.resolveCreateTargetHostId(),
      onClose: () => {
        this.showNewWorkspaceSheet = false;
      }
    })
  }

  build() {
    Column() {
      PageHeaderBar({
        title: t('home.tabs.workspaces'),
        showBack: true,
        trailing: () => {
          this.headerTrailing();
        },
        onBack: () => this.onBack()
      })

      if (this.searchOpen) {
        Column() {
          OrcaTextField({
            value: this.store.workspacesFilterState.searchQuery,
            placeholder: t('home.harmony.searchWorkspaces'),
            showClearButton: true,
            fieldHeight: 40,
            onChange: (q: string) => {
              this.store.setWorkspacesSearchQuery(q);
            }
          })
        }
        .width('100%')
        .constraintSize({ maxWidth: contentMaxWidth(this.metrics.windowBreakpoint) })
        .padding({
          left: horizontalInset(this.metrics.windowBreakpoint),
          right: horizontalInset(this.metrics.windowBreakpoint),
          bottom: OrcaSpacing.SM
        })
      }

      WorkspacesTabView({
        store: this.store,
        rev: this.rev,
        breakpoint: this.metrics.windowBreakpoint,
        inSplitPane: false,
        embeddedInTab: false,
        onOpenNewWorkspace: () => this.openNewWorkspace()
      })
        .layoutWeight(1)
        .width('100%')

      Column().width(0).height(0)
        .bindSheet(
          this.showFilterSheet!!,
          this.filterSheetBuilder(),
          orcaSheetOptions(this.metrics.windowBreakpoint, SheetSize.FIT_CONTENT)
        )
      Column().width(0).height(0)
        .bindSheet(
          this.showNewWorkspaceSheet!!,
          this.newWorkspaceSheetBuilder(),
          orcaSheetOptions(this.metrics.windowBreakpoint, SheetSize.LARGE)
        )
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
