import { LengthMetrics } from '@kit.ArkUI';
import {
  ALL_PROTOCOL_KINDS,
  isProtocolVisible,
  ProtocolFilterKind
} from '../../application/protocol-filter';
import { HarmonyI18nKey, t } from '../../i18n/harmony-i18n';
import { WorkspacesGroupBy } from '../../platform/contracts';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { AppSelectRow, AppToggleRow } from '../../ui/AppFormRows';
import { AppFilterChip, AppGroupedCard } from '../../ui/AppPrimitives';
import { resolveProtocolVisualMeta } from '../../ui/AppProtocolMeta';
import { filterSheetPadding, AppSheetHeader } from '../../ui/AppSheet';
import {
  AppSpacing,
  appScrollBarState,
  appScrollBarWidth
} from '../../ui/AppTheme';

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

@ComponentV2
export struct WorkspacesFilterSheet {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Event onClose: () => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();

  private hasCustomFilters(): boolean {
    const state = this.store.workspacesFilterState;
    return state.groupBy !== 'desktop' ||
      state.onlyActive ||
      state.hideFolders ||
      this.store.settingsState.hiddenWorkspaceProtocols.length > 0;
  }

  build() {
    Column() {
      AppSheetHeader({
        title: t('home.workspaces.filterTitle'),
        cancelLabel: this.hasCustomFilters() ? t('home.harmony.reset') : '',
        actionLabel: t('home.harmony.done'),
        onCancel: () => {
          this.store.resetWorkspacesFilters();
        },
        onAction: () => {
          this.onClose();
        }
      })

      Scroll() {
        Column({ space: this.metrics.windowBreakpoint === 'sm' ? AppSpacing.SM : 14 }) {
          Text(t('home.workspaces.groupBy'))
            .fontSize($r('app.float.orca_sectionheader_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_muted'))
            .width('100%')

          AppGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
            ForEach(GROUP_BY_OPTIONS, (opt: GroupByOption, idx: number) => {
              AppSelectRow({
                title: t(opt.labelKey),
                subtitle: t(opt.descKey),
                selected: this.store.workspacesFilterState.groupBy === opt.id,
                grouped: true,
                showDivider: idx < GROUP_BY_OPTIONS.length - 1,
                onTap: () => {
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

          AppGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
            AppToggleRow({
              title: t('home.workspaces.activeOnly'),
              subtitle: t('home.workspaces.activeOnlyDesc'),
              isOn: this.store.workspacesFilterState.onlyActive,
              grouped: true,
              showDivider: true,
              onChange: (value: boolean) => {
                this.store.setWorkspacesOnlyActive(value);
              }
            })

            AppToggleRow({
              title: t('home.workspaces.hideFolders'),
              subtitle: t('home.workspaces.hideFoldersDesc'),
              isOn: this.store.workspacesFilterState.hideFolders,
              grouped: true,
              showDivider: false,
              onChange: (value: boolean) => {
                this.store.setWorkspacesHideFolders(value);
              }
            })
          }

          Text(t('home.workspaces.protocols'))
            .fontSize($r('app.float.orca_sectionheader_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_muted'))
            .width('100%')

          Flex({
            wrap: FlexWrap.Wrap,
            space: { main: LengthMetrics.vp(AppSpacing.SM), cross: LengthMetrics.vp(AppSpacing.SM) }
          }) {
            ForEach(ALL_PROTOCOL_KINDS, (kind: ProtocolFilterKind) => {
              AppFilterChip({
                label: resolveProtocolVisualMeta(kind).label,
                leadingIconId: resolveProtocolVisualMeta(kind).iconId,
                selected: isProtocolVisible(kind, this.store.settingsState.hiddenWorkspaceProtocols),
                onTap: () => {
                  this.store.settingsState.toggleWorkspaceProtocol(kind);
                }
              })
            }, (kind: ProtocolFilterKind) => `ws-protocol:${kind}`)
          }
          .width('100%')
        }
        .padding(filterSheetPadding(this.metrics))
        .width('100%')
      }
      .align(Alignment.TopStart)
      .width('100%')
      .scrollBar(appScrollBarState(this.metrics.windowBreakpoint, this.metrics.is2in1))
      .scrollBarWidth(appScrollBarWidth(this.metrics.windowBreakpoint, this.metrics.is2in1))
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
  }
}
