import { LengthMetrics } from '@kit.ArkUI';
import {
  ALL_PROTOCOL_KINDS,
  isProtocolVisible,
  ProtocolFilterKind
} from '../../application/protocol-filter';
import { t } from '../../i18n/harmony-i18n';
import { AgentGroupByPreference, AgentsFilterPreference } from '../../platform/contracts';
import { OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { AppSelectRow, AppToggleRow } from '../../ui/AppFormRows';
import { AppFilterChip, AppGroupedCard, AppSecondaryButton } from '../../ui/AppPrimitives';
import { resolveProtocolVisualMeta } from '../../ui/AppProtocolMeta';
import { filterSheetPadding, AppSheetHeader } from '../../ui/AppSheet';
import {
  AppSpacing,
  appScrollBarState,
  appScrollBarWidth
} from '../../ui/AppTheme';
import { countUnreadAgentRows } from './HomeTabControlStrip';

const AGENT_GROUP_IDS: AgentGroupByPreference[] = ['status', 'workspace', 'project', 'agent', 'desktop'];
const AGENT_FILTER_IDS: AgentsFilterPreference[] = ['all', 'needs-you', 'running', 'unread'];

function agentsFilterLabel(filter: AgentsFilterPreference): string {
  if (filter === 'needs-you') {
    return t('home.agentsFilter.needsYou');
  }
  if (filter === 'running') {
    return t('home.agentsFilter.running');
  }
  if (filter === 'unread') {
    return t('home.agentsFilter.unread');
  }
  return t('home.agentsFilter.all');
}

function agentGroupByLabel(id: AgentGroupByPreference): string {
  if (id === 'workspace') {
    return t('home.agentsFilter.groupWorkspace');
  }
  if (id === 'project') {
    return t('home.agentsFilter.groupProject');
  }
  if (id === 'agent') {
    return t('home.agentsFilter.groupAgent');
  }
  if (id === 'desktop') {
    return t('home.agentsFilter.groupDevice');
  }
  return t('home.agentsFilter.groupStatus');
}

@ComponentV2
export struct AgentsFilterSheet {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param rev: number = 0;
  @Event onClose: () => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();

  @Computed
  private get unreadAgentCount(): number {
    return countUnreadAgentRows(this.store.agentCatalog(this.store.catalogHost));
  }

  build() {
    Column() {
      AppSheetHeader({
        title: t('agents.filterSheet.title'),
        cancelLabel: this.store.activeAgentFilterCount() > 0 ? t('home.harmony.reset') : '',
        actionLabel: t('home.harmony.done'),
        onCancel: () => {
          this.store.resetAgentFilters();
        },
        onAction: () => {
          this.onClose();
        }
      })

      Scroll() {
        Column({ space: this.metrics.windowBreakpoint === 'sm' ? AppSpacing.SM : 14 }) {
          Text(t('home.agentsFilter.status'))
            .fontSize($r('app.float.orca_sectionheader_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_muted'))
            .width('100%')

          Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(AppSpacing.SM), cross: LengthMetrics.vp(AppSpacing.SM) } }) {
            ForEach(AGENT_FILTER_IDS, (filterId: AgentsFilterPreference) => {
              AppFilterChip({
                label: agentsFilterLabel(filterId),
                selected: this.store.agentsFilter === filterId,
                onTap: () => {
                  this.store.setAgentsFilter(filterId);
                }
              })
            }, (filterId: AgentsFilterPreference) => `agent-status-filter:${filterId}`)
          }
          .width('100%')

          Text(t('home.agentsFilter.protocols'))
            .fontSize($r('app.float.orca_sectionheader_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_muted'))
            .width('100%')

          Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(AppSpacing.SM), cross: LengthMetrics.vp(AppSpacing.SM) } }) {
            ForEach(ALL_PROTOCOL_KINDS, (kind: ProtocolFilterKind) => {
              AppFilterChip({
                label: resolveProtocolVisualMeta(kind).label,
                leadingSymbol: resolveProtocolVisualMeta(kind).symbol,
                selected: isProtocolVisible(kind, this.store.settingsState.hiddenAgentProtocols),
                onTap: () => {
                  this.store.settingsState.toggleAgentProtocol(kind);
                }
              })
            }, (kind: ProtocolFilterKind) => `agent-protocol-filter:${kind}`)
          }
          .width('100%')

          Text(t('agents.filterSheet.groupBy'))
            .fontSize($r('app.float.orca_sectionheader_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_muted'))
            .width('100%')

          if (this.metrics.windowBreakpoint === 'sm') {
            Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(AppSpacing.SM), cross: LengthMetrics.vp(AppSpacing.SM) } }) {
              ForEach(AGENT_GROUP_IDS, (groupId: AgentGroupByPreference) => {
                AppFilterChip({
                  label: agentGroupByLabel(groupId),
                  selected: this.store.groupBy === groupId,
                  onTap: () => {
                    this.store.setAgentGroupBy(groupId);
                  }
                })
              }, (groupId: AgentGroupByPreference) => `agent-group:${groupId}`)
            }
            .width('100%')
          } else {
            AppGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
              ForEach(AGENT_GROUP_IDS, (groupId: AgentGroupByPreference, idx: number) => {
                AppSelectRow({
                  title: agentGroupByLabel(groupId),
                  selected: this.store.groupBy === groupId,
                  grouped: true,
                  showDivider: idx < AGENT_GROUP_IDS.length - 1,
                  onTap: () => {
                    this.store.setAgentGroupBy(groupId);
                  }
                })
              }, (groupId: AgentGroupByPreference) => `agent-group:${groupId}`)
            }
          }

          AppGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
            AppToggleRow({
              title: t('agents.filterSheet.showWorkers'),
              isOn: this.store.showWorkers,
              grouped: true,
              showDivider: true,
              onChange: (v: boolean) => {
                this.store.setAgentShowWorkers(v);
              }
            })

            AppToggleRow({
              title: t('agents.filterSheet.unreadOnly'),
              isOn: this.store.unreadOnly,
              grouped: true,
              showDivider: false,
              onChange: (v: boolean) => {
                this.store.setAgentUnreadOnly(v);
              }
            })
          }

          if (this.unreadAgentCount > 0) {
            AppSecondaryButton({
              label: `${t('home.harmony.markAllRead')} (${this.unreadAgentCount})`,
              leadingSymbol: $r('sys.symbol.checkmark'),
              onTap: () => {
                this.onClose();
                void this.store.markAllAgentsRead();
              }
            })
          }

          AppSecondaryButton({
            label: t('home.harmony.clearFinishedSessions'),
            destructive: true,
            onTap: () => {
              this.onClose();
              void this.store.clearAllFinishedAgents();
            }
          })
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
