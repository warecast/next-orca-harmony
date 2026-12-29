import { t } from '../../i18n/harmony-i18n';
import { systemKits } from '../../platform/system-kits-facade';
import { AppStore } from '../../state/AppStore';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { OrcaGroupedCard, OrcaIconButton, OrcaSecondaryButton, OrcaStatusPill } from '../../ui/OrcaPrimitives';
import { OrcaSettingsDivider } from '../../ui/OrcaSettingsShell';
import { OrcaSheetHeader } from '../../ui/OrcaSheet';
import { OrcaIconSize, OrcaRadius, OrcaSpacing, safeBottomInset } from '../../ui/OrcaTheme';
import { HOME_TABS, HomeTabItem } from './HomeTabConfig';
import {
  isDefaultHomeTabOrder,
  LOCKED_HOME_TAB_ID,
  moveHomeTab,
  normalizeHomeTabOrder
} from './home-tab-order';

function findHomeTabItem(tabId: string): HomeTabItem | undefined {
  for (let i = 0; i < HOME_TABS.length; i++) {
    if (HOME_TABS[i].id === tabId) {
      return HOME_TABS[i];
    }
  }
  return undefined;
}

@ComponentV2
export struct TabOrderSheet {
  @Param store: AppStore = new AppStore();
  @Event onClose: () => void = () => {};

  private currentOrder(): string[] {
    return normalizeHomeTabOrder(this.store.settingsState.homeTabOrder);
  }

  private moveTab(tabId: string, delta: -1 | 1): void {
    systemKits.haptics.impact('selection');
    const next = moveHomeTab(this.currentOrder(), tabId, delta);
    this.store.settingsState.setHomeTabOrder(next);
  }

  private tabLabel(tabId: string): string {
    const item = findHomeTabItem(tabId);
    return item ? t(item.labelKey) : tabId;
  }

  @Builder
  private tabIcon(tabId: string) {
    if (findHomeTabItem(tabId)?.symbolIcon !== undefined) {
      SymbolGlyph(findHomeTabItem(tabId)!.symbolIcon!)
        .fontSize(OrcaIconSize.LG)
        .fontColor([$r('app.color.orca_foreground')])
    } else if (findHomeTabItem(tabId)?.icon !== undefined) {
      Image(findHomeTabItem(tabId)!.icon!)
        .width(OrcaIconSize.LG)
        .height(OrcaIconSize.LG)
    }
  }

  build() {
    Column({ space: OrcaSpacing.MD }) {
      OrcaSheetHeader({
        title: t('settings.harmony.appearance.tabOrderTitle'),
        cancelLabel: t('common.done'),
        onCancel: () => this.onClose()
      })

      Scroll() {
        Column({ space: OrcaSpacing.MD }) {
          OrcaGroupedCard({ cardRadius: OrcaRadius.CARD }) {
            // Locked first slot: Feed
            Row({ space: OrcaSpacing.MD }) {
              this.tabIcon(LOCKED_HOME_TAB_ID)
              Text(this.tabLabel(LOCKED_HOME_TAB_ID))
                .fontSize($r('app.float.orca_rowtitle_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_foreground'))
                .layoutWeight(1)
              OrcaStatusPill({
                label: t('settings.harmony.appearance.tabOrderLocked'),
                tone: 'muted',
                leadingSymbol: $r('sys.symbol.lock_fill')
              })
            }
            .width('100%')
            .constraintSize({ minHeight: 52 })
            .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: 10, bottom: 10 })
            .alignItems(VerticalAlign.Center)

            ForEach(this.currentOrder(), (tabId: string, idx: number) => {
              Column() {
                OrcaSettingsDivider()
                Row({ space: OrcaSpacing.SM }) {
                  this.tabIcon(tabId)
                  Text(this.tabLabel(tabId))
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                    .layoutWeight(1)

                  OrcaIconButton({
                    symbol: $r('sys.symbol.chevron_up'),
                    iconSize: OrcaIconSize.MD,
                    buttonSize: 34,
                    isEnabled: idx > 0,
                    a11yLabel: t('settings.harmony.appearance.moveUp'),
                    onTap: () => this.moveTab(tabId, -1)
                  })

                  OrcaIconButton({
                    symbol: $r('sys.symbol.chevron_down'),
                    iconSize: OrcaIconSize.MD,
                    buttonSize: 34,
                    isEnabled: idx < this.currentOrder().length - 1,
                    a11yLabel: t('settings.harmony.appearance.moveDown'),
                    onTap: () => this.moveTab(tabId, 1)
                  })
                }
                .width('100%')
                .constraintSize({ minHeight: 52 })
                .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.MD, top: 8, bottom: 8 })
                .alignItems(VerticalAlign.Center)
              }
              .width('100%')
            }, (tabId: string, idx: number) => `${idx}:${tabId}`)
          }

          Text(t('settings.harmony.appearance.tabOrderFooter'))
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_muted'))
            .width('100%')
            .padding({ left: OrcaSpacing.XS, right: OrcaSpacing.XS })

          if (!isDefaultHomeTabOrder(this.store.settingsState.homeTabOrder)) {
            OrcaSecondaryButton({
              label: t('settings.harmony.appearance.tabOrderReset'),
              onTap: () => {
                systemKits.haptics.impact('selection');
                this.store.settingsState.resetHomeTabOrder();
              }
            })
          }
        }
        .width('100%')
        .padding({
          left: OrcaSpacing.LG,
          right: OrcaSpacing.LG,
          bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, OrcaSpacing.LGX)
        })
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
  }
}
