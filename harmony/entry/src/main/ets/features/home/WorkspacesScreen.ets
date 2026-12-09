import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { AppStore } from '../../state/AppStore';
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

@Component
export struct WorkspacesScreen {
  store: AppStore = new AppStore();
  @Prop @Watch('syncFromStore') rev: number = 0;
  @Prop breakpoint: BreakpointType = 'sm';
  onBack: () => void = () => {};

  @State private connectedCount: number = 0;
  @State private hostCount: number = 0;
  @State private filterCount: number = 0;
  @State private searchQuery: string = '';
  @State private searchOpen: boolean = false;
  @State private showFilterSheet: boolean = false;
  @State private showNewWorkspaceSheet: boolean = false;
  @State private createTargetHostId: string = '';

  aboutToAppear(): void {
    this.store.refreshWorkspacesTab();
    for (const hostId of this.store.connectedIds) {
      if (!this.store.hostUiMap.has(hostId)) {
        void this.store.loadHostMetadata(hostId);
      }
    }
    this.syncFromStore();
    this.searchOpen = this.searchQuery.trim().length > 0;
  }

  private syncFromStore(): void {
    this.hostCount = this.store.hosts.length;
    this.connectedCount = this.store.connectedIds.length;
    this.searchQuery = this.store.workspacesFilterState.searchQuery;
    this.filterCount = this.store.activeWorkspacesFilterCount();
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
    if (this.connectedCount === 0) {
      this.store.setBanner(t('home.harmony.connectComputerFirst'), false);
      return;
    }
    this.createTargetHostId = this.resolveCreateTargetHostId();
    this.showNewWorkspaceSheet = true;
  }

  @Builder
  private headerTrailing() {
    Row({ space: OrcaSpacing.XS }) {
      if (this.hostCount > 0) {
        OrcaIconButton({
          symbol: $r('sys.symbol.magnifyingglass'),
          iconSize: OrcaIconSize.LG,
          buttonSize: OrcaTouch.ICON_BUTTON,
          glass: true,
          active: this.searchOpen || this.searchQuery.trim().length > 0,
          iconColor: $r('app.color.orca_button_secondary_fg'),
          a11yLabel: t('home.harmony.search'),
          onTap: () => {
            this.searchOpen = !this.searchOpen;
            if (!this.searchOpen && this.searchQuery) {
              this.searchQuery = '';
              this.store.setWorkspacesSearchQuery('');
            }
          }
        })

        OrcaBadgeIconButton({
          symbol: $r('sys.symbol.slider_horizontal_2'),
          iconSize: OrcaIconSize.LG,
          buttonSize: OrcaTouch.ICON_BUTTON,
          glass: true,
          badgeCount: this.filterCount,
          a11yLabel: t('agents.filterSheet.title'),
          onTap: () => {
            this.showFilterSheet = true;
          }
        })
      }

      if (this.connectedCount > 0) {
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
            value: this.searchQuery,
            placeholder: t('home.harmony.searchWorkspaces'),
            showClearButton: true,
            fieldHeight: 40,
            onChange: (q: string) => {
              this.searchQuery = q;
              this.store.setWorkspacesSearchQuery(q);
            }
          })
        }
        .width('100%')
        .constraintSize({ maxWidth: contentMaxWidth(this.breakpoint) })
        .padding({
          left: horizontalInset(this.breakpoint),
          right: horizontalInset(this.breakpoint),
          bottom: OrcaSpacing.SM
        })
      }

      WorkspacesTabView({
        store: this.store,
        rev: this.rev,
        breakpoint: this.breakpoint,
        inSplitPane: false,
        embeddedInTab: false,
        onOpenNewWorkspace: () => this.openNewWorkspace()
      })
        .layoutWeight(1)
        .width('100%')

      Column().width(0).height(0)
        .bindSheet(
          $$this.showFilterSheet,
          this.filterSheetBuilder(),
          orcaSheetOptions(this.breakpoint, SheetSize.FIT_CONTENT)
        )
      Column().width(0).height(0)
        .bindSheet(
          $$this.showNewWorkspaceSheet,
          this.newWorkspaceSheetBuilder(),
          orcaSheetOptions(this.breakpoint, SheetSize.LARGE)
        )
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
