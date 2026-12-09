import { LengthMetrics } from '@kit.ArkUI';
import { t } from '../../i18n/harmony-i18n';
import { AgentGroupByPreference, AgentsFilterPreference } from '../../platform/contracts';
import { AppStore } from '../../state/AppStore';
import { OrcaSelectRow, OrcaToggleRow } from '../../ui/OrcaFormRows';
import { OrcaFilterChip, OrcaGroupedCard, OrcaSecondaryButton } from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader } from '../../ui/OrcaSheet';
import { OrcaSpacing, safeBottomInset } from '../../ui/OrcaTheme';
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

@Component
export struct AgentsFilterSheet {
  store: AppStore = new AppStore();
  @Prop @Watch('syncFromStore') rev: number = 0;
  onClose: () => void = () => {};

  @State private agentsFilter: AgentsFilterPreference = 'all';
  @State private agentGroupBy: AgentGroupByPreference = 'status';
  @State private agentShowWorkers: boolean = true;
  @State private agentUnreadOnly: boolean = false;
  @State private agentsFilterCount: number = 0;
  @State private unreadAgentCount: number = 0;
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;

  aboutToAppear(): void {
    this.syncFromStore();
  }

  private syncFromStore(): void {
    this.agentsFilter = this.store.agentsFilter;
    this.agentGroupBy = this.store.groupBy;
    this.agentShowWorkers = this.store.showWorkers;
    this.agentUnreadOnly = this.store.unreadOnly;
    this.agentsFilterCount = this.store.activeAgentFilterCount();
    this.unreadAgentCount = countUnreadAgentRows(this.store.agentCatalog(this.store.catalogHost));
  }

  build() {
    Column() {
      OrcaSheetHeader({
        title: t('agents.filterSheet.title'),
        cancelLabel: this.agentsFilterCount > 0 ? t('home.harmony.reset') : '',
        actionLabel: t('home.harmony.done'),
        onCancel: () => {
          this.store.resetAgentFilters();
          this.syncFromStore();
        },
        onAction: () => {
          this.onClose();
        }
      })

      Scroll() {
        Column({ space: 14 }) {
          Text(t('home.agentsFilter.status'))
            .fontSize($r('app.float.orca_sectionheader_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_muted'))
            .width('100%')

          Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(OrcaSpacing.SM), cross: LengthMetrics.vp(OrcaSpacing.SM) } }) {
            ForEach(AGENT_FILTER_IDS, (filterId: AgentsFilterPreference) => {
              OrcaFilterChip({
                label: agentsFilterLabel(filterId),
                selected: this.agentsFilter === filterId,
                onTap: () => {
                  this.agentsFilter = filterId;
                  this.store.setAgentsFilter(filterId);
                }
              })
            }, (filterId: AgentsFilterPreference) => `agent-status-filter:${filterId}`)
          }
          .width('100%')

          Text(t('agents.filterSheet.groupBy'))
            .fontSize($r('app.float.orca_sectionheader_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_muted'))
            .width('100%')

          OrcaGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
            ForEach(AGENT_GROUP_IDS, (groupId: AgentGroupByPreference, idx: number) => {
              OrcaSelectRow({
                title: agentGroupByLabel(groupId),
                selected: this.agentGroupBy === groupId,
                grouped: true,
                showDivider: idx < AGENT_GROUP_IDS.length - 1,
                onTap: () => {
                  this.agentGroupBy = groupId;
                  this.store.setAgentGroupBy(groupId);
                }
              })
            }, (groupId: AgentGroupByPreference) => `agent-group:${groupId}`)
          }

          OrcaGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
            OrcaToggleRow({
              title: t('agents.filterSheet.showWorkers'),
              isOn: this.agentShowWorkers,
              grouped: true,
              showDivider: true,
              onChange: (v: boolean) => {
                this.agentShowWorkers = v;
                this.store.setAgentShowWorkers(v);
              }
            })

            OrcaToggleRow({
              title: t('agents.filterSheet.unreadOnly'),
              isOn: this.agentUnreadOnly,
              grouped: true,
              showDivider: false,
              onChange: (v: boolean) => {
                this.agentUnreadOnly = v;
                this.store.setAgentUnreadOnly(v);
              }
            })
          }

          if (this.unreadAgentCount > 0) {
            OrcaSecondaryButton({
              label: `${t('home.harmony.markAllRead')} (${this.unreadAgentCount})`,
              leadingSymbol: $r('sys.symbol.checkmark'),
              onTap: () => {
                this.onClose();
                void this.store.markAllAgentsRead();
              }
            })
          }

          OrcaSecondaryButton({
            label: t('home.harmony.clearFinishedSessions'),
            destructive: true,
            onTap: () => {
              this.onClose();
              void this.store.clearAllFinishedAgents();
            }
          })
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
