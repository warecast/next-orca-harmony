import { HarmonyI18nKey, t } from '../../i18n/harmony-i18n';
import { WorkspacesGroupBy } from '../../platform/contracts';
import { AppStore } from '../../state/AppStore';
import { OrcaSelectRow, OrcaToggleRow } from '../../ui/OrcaFormRows';
import { OrcaGroupedCard } from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader } from '../../ui/OrcaSheet';
import { OrcaSpacing, safeBottomInset } from '../../ui/OrcaTheme';

interface GroupByOption {
  id: WorkspacesGroupBy;
  labelKey: HarmonyI18nKey;
  descKey: HarmonyI18nKey;
}

const GROUP_BY_OPTIONS: GroupByOption[] = [
  {
    id: 'desktop',
    labelKey: 'home.workspaces.byDevice',
    descKey: 'home.workspaces.byDeviceDesc'
  },
  {
    id: 'recent',
    labelKey: 'home.workspaces.recent',
    descKey: 'home.workspaces.recentDesc'
  }
];

@Component
export struct WorkspacesFilterSheet {
  store: AppStore = new AppStore();
  @Prop @Watch('syncFromStore') rev: number = 0;
  onClose: () => void = () => {};

  @State private groupBy: WorkspacesGroupBy = 'desktop';
  @State private onlyActive: boolean = false;
  @State private hideFolders: boolean = false;
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;

  aboutToAppear(): void {
    this.syncFromStore();
  }

  private syncFromStore(): void {
    const state = this.store.workspacesFilterState;
    this.groupBy = state.groupBy;
    this.onlyActive = state.onlyActive;
    this.hideFolders = state.hideFolders;
  }

  private hasCustomFilters(): boolean {
    return this.groupBy !== 'desktop' || this.onlyActive || this.hideFolders;
  }

  build() {
    Column() {
      OrcaSheetHeader({
        title: t('home.workspaces.filterTitle'),
        cancelLabel: this.hasCustomFilters() ? t('home.harmony.reset') : '',
        actionLabel: t('home.harmony.done'),
        onCancel: () => {
          this.store.resetWorkspacesFilters();
          this.syncFromStore();
        },
        onAction: () => {
          this.onClose();
        }
      })

      Scroll() {
        Column({ space: 14 }) {
          Text(t('home.workspaces.groupBy'))
            .fontSize($r('app.float.orca_sectionheader_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_muted'))
            .width('100%')

          OrcaGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
            ForEach(GROUP_BY_OPTIONS, (opt: GroupByOption, idx: number) => {
              OrcaSelectRow({
                title: t(opt.labelKey),
                subtitle: t(opt.descKey),
                selected: this.groupBy === opt.id,
                grouped: true,
                showDivider: idx < GROUP_BY_OPTIONS.length - 1,
                onTap: () => {
                  this.groupBy = opt.id;
                  this.store.setWorkspacesGroupBy(opt.id);
                }
              })
            }, (opt: GroupByOption) => opt.id)
          }

          Text(t('home.workspaces.display'))
            .fontSize($r('app.float.orca_sectionheader_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_muted'))
            .width('100%')

          OrcaGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
            OrcaToggleRow({
              title: t('home.workspaces.activeOnly'),
              subtitle: t('home.workspaces.activeOnlyDesc'),
              isOn: this.onlyActive,
              grouped: true,
              showDivider: true,
              onChange: (value: boolean) => {
                this.onlyActive = value;
                this.store.setWorkspacesOnlyActive(value);
              }
            })

            OrcaToggleRow({
              title: t('home.workspaces.hideFolders'),
              subtitle: t('home.workspaces.hideFoldersDesc'),
              isOn: this.hideFolders,
              grouped: true,
              showDivider: false,
              onChange: (value: boolean) => {
                this.hideFolders = value;
                this.store.setWorkspacesHideFolders(value);
              }
            })
          }
        }
        .padding({
          left: OrcaSpacing.LGX,
          right: OrcaSpacing.LGX,
          top: OrcaSpacing.LG,
          bottom: safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.LGX)
        })
        .width('100%')
      }
      .align(Alignment.TopStart)
      .width('100%')
      .scrollBar(BarState.Auto)
      .scrollBarWidth(3)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
  }
}
