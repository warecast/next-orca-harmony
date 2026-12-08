import { t } from '../../i18n/harmony-i18n';
import { HomeRow } from '../../mobile/orca-mobile';
import { PairedHost } from '../../persistence/host-store';
import { AppStore } from '../../state/AppStore';
import { buildI18nParams } from '../../state/SettingsState';
import { OrcaIconSize, OrcaRadius, OrcaSpacing, OrcaTypography } from '../../ui/OrcaTheme';
import { OfflineBanner } from '../../ui/StatusViews';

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

@Component
export struct HomeTabControlStrip {
  store: AppStore = new AppStore();
  @Prop hostCount: number = 0;
  @Prop connectedCount: number = 0;
  @Prop catalogHost: string = '';
  @Prop selectedHostName: string = '';
  @Prop unreadCount: number = 0;
  onRetry: () => void = () => {};

  build() {
    Column() {
      Column() {
        OfflineBanner({
          visible: !this.store.demoModeEnabled && this.hostCount > 0 && this.connectedCount === 0,
          message: t('home.harmony.allOfflineReconnecting'),
          retryLabel: t('home.harmony.retry'),
          inset: false,
          onRetry: () => this.onRetry()
        })
      }
      .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
      .width('100%')

      if (this.catalogHost && this.selectedHostName) {
        Row({ space: OrcaSpacing.XSM }) {
          Image($r('app.media.orca_laptop'))
            .width(OrcaIconSize.SM)
            .height(OrcaIconSize.SM)
            .opacity(0.75)
          Text(this.store.displayHostName(this.catalogHost, this.selectedHostName))
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(OrcaIconSize.XS)
            .fontColor([$r('app.color.orca_muted')])
        }
        .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD, top: OrcaSpacing.XSM, bottom: OrcaSpacing.XSM })
        .margin({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, bottom: OrcaSpacing.SM })
        .borderRadius(OrcaRadius.PILL)
        .backgroundColor($r('app.color.orca_card'))
        .border({ width: 0.5, color: $r('app.color.orca_border') })
        .stateStyles({
          normal: { .backgroundColor($r('app.color.orca_card')) },
          pressed: { .backgroundColor($r('app.color.orca_pressed')) }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick(() => {
          this.store.kits?.haptics.impact('selection');
          this.store.selectDevice('');
        })
      }

      if (this.hostCount > 0 && this.unreadCount > 0) {
        Row({ space: OrcaSpacing.SM }) {
          Text(t('home.harmony.unreadCount', buildI18nParams('count', this.unreadCount)))
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_muted'))
            .layoutWeight(1)

          Button({ type: ButtonType.Capsule }) {
            Row({ space: OrcaSpacing.XS }) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(OrcaIconSize.SM)
                .fontColor([$r('app.color.orca_blue')])
              Text(t('home.harmony.markAllRead'))
                .fontSize($r('app.float.orca_meta_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_blue'))
            }
            .alignItems(VerticalAlign.Center)
          }
          .height(30)
          .padding({ left: OrcaSpacing.MD, right: OrcaSpacing.MD })
          .stateEffect(false)
          .backgroundColor($r('app.color.orca_card'))
          .border({ width: 0.5, color: $r('app.color.orca_border') })
          .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
          .stateStyles({
            normal: {
              .backgroundColor($r('app.color.orca_card'))
            },
            pressed: {
              .backgroundColor($r('app.color.orca_pressed'))
            }
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            this.store.kits?.haptics.impact('light');
            void this.store.markAllAgentsRead();
          })
        }
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, bottom: OrcaSpacing.SM })
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
