import { t } from '../../i18n/harmony-i18n';
import { BotsFilterPreference } from '../../platform/contracts';
import { AppStore } from '../../state/AppStore';
import { OrcaSelectRow } from '../../ui/OrcaFormRows';
import { OrcaGroupedCard } from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader } from '../../ui/OrcaSheet';
import { OrcaSpacing, safeBottomInset } from '../../ui/OrcaTheme';

const BOTS_FILTER_IDS: BotsFilterPreference[] = ['all', 'needs-you', 'active', 'paused'];

function botsFilterLabel(filter: BotsFilterPreference): string {
  if (filter === 'needs-you') {
    return t('home.botsFilter.needsYou');
  }
  if (filter === 'active') {
    return t('home.botsFilter.activeOnly');
  }
  if (filter === 'paused') {
    return t('home.botsFilter.pausedOnly');
  }
  return t('home.botsFilter.allBots');
}

@Component
export struct BotsFilterSheet {
  store: AppStore = new AppStore();
  @Prop @Watch('syncFromStore') rev: number = 0;
  onClose: () => void = () => {};

  @State private botsFilter: BotsFilterPreference = 'all';
  @State private botsFilterCount: number = 0;
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;

  aboutToAppear(): void {
    this.syncFromStore();
  }

  private syncFromStore(): void {
    this.botsFilter = this.store.botsFilter;
    this.botsFilterCount = this.store.activeBotsFilterCount();
  }

  build() {
    Column() {
      OrcaSheetHeader({
        title: t('agents.filterSheet.title'),
        cancelLabel: this.botsFilterCount > 0 ? t('home.harmony.reset') : '',
        actionLabel: t('home.harmony.done'),
        onCancel: () => {
          this.store.resetBotFilters();
          this.syncFromStore();
        },
        onAction: () => {
          this.onClose();
        }
      })

      Column() {
        OrcaGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
          ForEach(BOTS_FILTER_IDS, (filterId: BotsFilterPreference, idx: number) => {
            OrcaSelectRow({
              title: botsFilterLabel(filterId),
              selected: this.botsFilter === filterId,
              grouped: true,
              showDivider: idx < BOTS_FILTER_IDS.length - 1,
              onTap: () => {
                this.botsFilter = filterId;
                this.store.setBotsFilter(filterId);
              }
            })
          }, (filterId: BotsFilterPreference) => `bot-filter:${filterId}`)
        }
      }
      .width('100%')
      .padding({
        left: OrcaSpacing.LGX,
        right: OrcaSpacing.LGX,
        top: OrcaSpacing.LG,
        bottom: safeBottomInset(this.navIndicatorHeightVp, OrcaSpacing.LGX)
      })
    }
    .width('100%')
  }
}
