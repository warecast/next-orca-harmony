import { HarmonyI18nKey, t } from '../../i18n/harmony-i18n';
import { FeedFilterPreference } from '../../platform/contracts';
import { AppStore } from '../../state/AppStore';
import { OrcaSelectRow } from '../../ui/OrcaFormRows';
import { OrcaGroupedCard } from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader } from '../../ui/OrcaSheet';
import { OrcaSpacing, safeBottomInset } from '../../ui/OrcaTheme';

interface FeedFilterOption {
  id: FeedFilterPreference;
  labelKey: HarmonyI18nKey;
  descKey: HarmonyI18nKey;
}

const FEED_FILTER_OPTIONS: FeedFilterOption[] = [
  {
    id: 'all',
    labelKey: 'home.feed.allActivity',
    descKey: 'home.feed.allActivityDesc'
  },
  {
    id: 'needs-you',
    labelKey: 'home.feed.needsYourAction',
    descKey: 'home.feed.needsYourActionDesc'
  },
  {
    id: 'running',
    labelKey: 'home.feed.running',
    descKey: 'home.feed.runningDesc'
  }
];

@Component
export struct FeedFilterSheet {
  store: AppStore = new AppStore();
  @Prop @Watch('syncFromStore') rev: number = 0;
  onClose: () => void = () => {};

  @State private activeFilter: FeedFilterPreference = 'all';
  @StorageProp('navIndicatorHeightVp') private navIndicatorHeightVp: number = 0;

  aboutToAppear(): void {
    this.syncFromStore();
  }

  private syncFromStore(): void {
    this.activeFilter = this.store.feedFilterState.filter;
  }

  build() {
    Column() {
      OrcaSheetHeader({
        title: t('agents.filterSheet.title'),
        cancelLabel: this.activeFilter !== 'all' ? t('home.harmony.reset') : '',
        actionLabel: t('home.harmony.done'),
        onCancel: () => {
          this.store.resetFeedFilters();
          this.activeFilter = 'all';
        },
        onAction: () => {
          this.onClose();
        }
      })

      Column() {
        OrcaGroupedCard({ cardColor: $r('app.color.orca_sheet_group') }) {
          ForEach(FEED_FILTER_OPTIONS, (option: FeedFilterOption, idx: number) => {
            OrcaSelectRow({
              title: t(option.labelKey),
              subtitle: t(option.descKey),
              selected: this.activeFilter === option.id,
              grouped: true,
              showDivider: idx < FEED_FILTER_OPTIONS.length - 1,
              onTap: () => {
                this.activeFilter = option.id;
                this.store.setFeedFilter(option.id);
              }
            })
          }, (option: FeedFilterOption) => `feed-filter:${option.id}`)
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
