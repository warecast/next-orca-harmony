import { t } from '../../i18n/harmony-i18n';
import { HomeRow } from '../../mobile/orca-mobile';
import { PairedHost } from '../../persistence/host-store';
import { ShellStore } from '../../state/ShellStore';
import { AggregateHostStatsSnapshot, OrcaBackendStore } from '../../backends/orca/orca-backend-store';
import { showToastMessage } from '../../ui/Feedback';
import { AppIconSize, AppRadius, AppSpacing, AppTouch } from '../../ui/AppTheme';
import { OfflineBanner } from '../../ui/StatusViews';
import { appAccent } from '../../ui/AppAccentTheme';

export function countUnreadAgentRows(rows: HomeRow[]): number {
  let count = 0;
  const visit = (row: HomeRow): void => {
    if (row.unread && !row.offline) {
      count++;
    }
    if (row.workers && row.workers.length > 0) {
      for (const worker of row.workers) {
        visit(worker);
      }
    }
  };
  for (const row of rows) {
    visit(row);
  }
  return count;
}

export function resolveSelectedHostName(hosts: PairedHost[], catalogHost: string): string {
  if (!catalogHost) {
    return '';
  }
  const found = hosts.find((h: PairedHost) => h.id === catalogHost);
  return found?.name ?? '';
}

@ComponentV2
export struct HomeTabControlStrip {
  @Param store: OrcaBackendStore = new OrcaBackendStore();
  @Param shell: ShellStore | null = null;
  @Param rev: number = 0;
  @Param hostCount: number = 0;
  @Param connectedCount: number = 0;
  @Param catalogHost: string = '';
  @Param selectedHostName: string = '';
  @Event onRetry: () => void = () => {};

  @Local private chipHovered: boolean = false;

  @Computed
  private get aggregateHostStats(): AggregateHostStatsSnapshot {
    if (this.shell) {
      const _rev = this.rev;
      void _rev;
      const stats = this.shell.peekAggregateHostStats();
      return { hostCount: stats.hostCount, onlineHostCount: stats.onlineHostCount };
    }
    const _extRev = this.store.externalStatsRev;
    void _extRev;
    return this.store.getAggregateHostStats();
  }

  private handleReconnectAll(): void {
    this.store.kits?.haptics.impact('light');
    if (this.shell) {
      this.shell.reconnectAll('orca');
      void this.shell.refreshAllExternalHosts('orca');
    } else {
      this.store.triggerExternalReconnectAll();
    }
    void this.store.refreshAllHosts();
    showToastMessage(t('hosts.tab.reconnecting'), 1800, this.getUIContext());
  }

  build() {
    Column() {
      Column() {
        OfflineBanner({
          visible: !this.store.demoModeEnabled &&
            this.aggregateHostStats.hostCount > 0 &&
            this.aggregateHostStats.onlineHostCount === 0,
          message: t('home.harmony.allOfflineReconnecting'),
          retryLabel: t('home.harmony.retry'),
          inset: false,
          onRetry: () => this.handleReconnectAll()
        })
      }
      .padding({ left: AppSpacing.LG, right: AppSpacing.LG })
      .width('100%')

      if (this.catalogHost && this.selectedHostName) {
        Row({ space: AppSpacing.XSM }) {
          SymbolGlyph($r('sys.symbol.desktop'))
            .fontSize(AppIconSize.SM)
            .fontColor([appAccent.accent])
          Text(this.store.displayHostName(this.catalogHost, this.selectedHostName))
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .flexShrink(1)
            .constraintSize({ minWidth: 0 })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(AppIconSize.XS)
            .fontColor([$r('app.color.orca_muted')])
        }
        .constraintSize({ minHeight: 36, maxWidth: '100%' })
        .padding({ left: AppSpacing.MD, right: AppSpacing.MD, top: AppSpacing.XSM, bottom: AppSpacing.XSM })
        .margin({ left: AppSpacing.LG, right: AppSpacing.LG, bottom: AppSpacing.SM })
        .borderRadius(AppRadius.PILL)
        .backgroundColor(this.chipHovered ? $r('app.color.orca_pressed') : appAccent.cardBg)
        .border({ width: 0.5, color: appAccent.cardBorder })
        .responseRegion({ x: 0, y: -4, width: '100%', height: AppTouch.ICON_BUTTON })
        .stateStyles({
          normal: { .backgroundColor(this.chipHovered ? $r('app.color.orca_pressed') : appAccent.cardBg) },
          pressed: { .backgroundColor($r('app.color.orca_pressed')) }
        })
        .hoverEffect(HoverEffect.Highlight)
        .onHover((hovered: boolean) => {
          this.chipHovered = hovered;
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick(() => {
          this.store.kits?.haptics.impact('selection');
          this.store.selectDevice('');
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
