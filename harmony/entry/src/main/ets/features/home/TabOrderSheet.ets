import { ShellStore } from '../../state/ShellStore';
import { t } from '../../i18n/harmony-i18n';
import { systemKits } from '../../platform/system-kits-facade';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { AppGroupedCard, AppIconButton, AppSecondaryButton, AppStatusPill } from '../../ui/AppPrimitives';
import { AppSettingsDivider } from '../../ui/AppSettingsShell';
import { AppSheetHeader } from '../../ui/AppSheet';
import { AppIconSize, AppRadius, AppSpacing, safeBottomInset } from '../../ui/AppTheme';
import { PodPilotGlassIcon } from '../../ui/PodPilotGlassIcon';
import { PodPilotIcon } from '../../ui/icons/PodPilotIcon';
import { HOME_TABS, HomeTabItem } from './HomeTabConfig';
import {
  isDefaultHomeTabOrder,
  isHideableHomeTab,
  LOCKED_HOME_TAB_ID,
  moveHomeTab,
  normalizeHomeTabOrder,
  resolveEffectiveHiddenHomeTabs
} from './home-tab-order';
import { appAccent } from '../../ui/AppAccentTheme';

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
  @Param shell: ShellStore = new ShellStore();
  @Event onClose: () => void = () => {};

  private currentOrder(): string[] {
    return normalizeHomeTabOrder(this.shell.settingsState.homeTabOrder);
  }

  private effectiveHidden(): string[] {
    const _rev = this.shell.rev;
    void _rev;
    return resolveEffectiveHiddenHomeTabs(
      this.shell.settingsState.hiddenHomeTabs,
      this.shell.listHostsForBackend('orca').length,
      this.shell.nonBackendHostCount('orca')
    );
  }

  private isTabVisible(tabId: string): boolean {
    return this.effectiveHidden().indexOf(tabId) < 0;
  }

  private toggleTabVisible(tabId: string, visible: boolean): void {
    systemKits.haptics.impact('selection');
    const current = this.effectiveHidden().slice();
    const idx = current.indexOf(tabId);
    if (visible && idx >= 0) {
      current.splice(idx, 1);
    } else if (!visible && idx < 0) {
      current.push(tabId);
    }
    this.shell.settingsState.setHiddenHomeTabs(current);
  }

  private canReset(): boolean {
    return !isDefaultHomeTabOrder(this.shell.settingsState.homeTabOrder) ||
      this.shell.settingsState.hiddenHomeTabs !== null;
  }

  private moveTab(tabId: string, delta: -1 | 1): void {
    systemKits.haptics.impact('selection');
    const next = moveHomeTab(this.currentOrder(), tabId, delta);
    this.shell.settingsState.setHomeTabOrder(next);
  }

  private tabLabel(tabId: string): string {
    const item = findHomeTabItem(tabId);
    return item ? t(item.labelKey) : tabId;
  }

  private isTabIconActive(tabId: string): boolean {
    return tabId === LOCKED_HOME_TAB_ID || this.isTabVisible(tabId);
  }

  private tabIconColor(tabId: string): ResourceColor {
    return this.isTabIconActive(tabId) ? appAccent.accent : $r('app.color.orca_muted');
  }

  @Builder
  private tabIcon(tabId: string) {
    if (findHomeTabItem(tabId)?.iconId !== undefined) {
      Stack({ alignContent: Alignment.Center }) {
        PodPilotIcon({
          iconId: findHomeTabItem(tabId)!.iconId!,
          iconSize: AppIconSize.MD,
          iconColor: this.tabIconColor(tabId),
          selected: this.isTabIconActive(tabId),
          mode: 'vector'
        })
      }
      .width(28)
      .height(28)
      .borderRadius(8)
      .clip(true)
      .backgroundColor(this.isTabIconActive(tabId) ? appAccent.tokenBg : appAccent.panelBg)
      .border({ width: 0.5, color: appAccent.cardBorder })
    } else if (findHomeTabItem(tabId)?.symbolIcon !== undefined) {
      PodPilotGlassIcon({
        symbol: findHomeTabItem(tabId)!.symbolIcon!,
        badgeSize: 28,
        glyphSize: AppIconSize.MD,
        variant: this.isTabIconActive(tabId) ? 'tinted' : 'muted',
        iconColor: this.tabIconColor(tabId)
      })
    } else if (findHomeTabItem(tabId)?.icon !== undefined) {
      Image(findHomeTabItem(tabId)!.icon!)
        .width(AppIconSize.LG)
        .height(AppIconSize.LG)
    }
  }

  build() {
    Column({ space: AppSpacing.MD }) {
      AppSheetHeader({
        title: t('settings.harmony.appearance.tabOrderTitle'),
        cancelLabel: t('common.done'),
        onCancel: () => this.onClose()
      })

      Scroll() {
        Column({ space: AppSpacing.MD }) {
          AppGroupedCard({ cardRadius: AppRadius.CARD }) {
            // Locked first slot: Feed
            Row({ space: AppSpacing.MD }) {
              this.tabIcon(LOCKED_HOME_TAB_ID)
              Text(this.tabLabel(LOCKED_HOME_TAB_ID))
                .fontSize($r('app.float.orca_rowtitle_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_foreground'))
                .layoutWeight(1)
              AppStatusPill({
                label: t('settings.harmony.appearance.tabOrderLocked'),
                tone: 'muted',
                leadingSymbol: $r('sys.symbol.lock_fill')
              })
            }
            .width('100%')
            .constraintSize({ minHeight: 52 })
            .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 10, bottom: 10 })
            .alignItems(VerticalAlign.Center)

            ForEach(this.currentOrder(), (tabId: string, idx: number) => {
              Column() {
                AppSettingsDivider()
                Row({ space: AppSpacing.SM }) {
                  this.tabIcon(tabId)
                  Text(this.tabLabel(tabId))
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.isTabVisible(tabId) ? $r('app.color.orca_foreground') : $r('app.color.orca_muted'))
                    .layoutWeight(1)

                  if (isHideableHomeTab(tabId)) {
                    Toggle({ type: ToggleType.Switch, isOn: this.isTabVisible(tabId) })
                      .selectedColor(appAccent.accent)
                      .onChange((isOn: boolean) => {
                        if (isOn !== this.isTabVisible(tabId)) {
                          this.toggleTabVisible(tabId, isOn);
                        }
                      })
                  }

                  AppIconButton({
                    symbol: $r('sys.symbol.chevron_up'),
                    iconSize: AppIconSize.MD,
                    buttonSize: 34,
                    isEnabled: idx > 0,
                    a11yLabel: t('settings.harmony.appearance.moveUp'),
                    onTap: () => this.moveTab(tabId, -1)
                  })

                  AppIconButton({
                    symbol: $r('sys.symbol.chevron_down'),
                    iconSize: AppIconSize.MD,
                    buttonSize: 34,
                    isEnabled: idx < this.currentOrder().length - 1,
                    a11yLabel: t('settings.harmony.appearance.moveDown'),
                    onTap: () => this.moveTab(tabId, 1)
                  })
                }
                .width('100%')
                .constraintSize({ minHeight: 52 })
                .padding({ left: AppSpacing.LG, right: AppSpacing.MD, top: 8, bottom: 8 })
                .alignItems(VerticalAlign.Center)
              }
              .width('100%')
            }, (tabId: string, idx: number) => `${idx}:${tabId}`)
          }

          Text(t('herdr.tabs.visibilityHint'))
            .fontSize($r('app.float.orca_meta_size'))
            .lineHeight($r('app.float.orca_meta_line'))
            .fontColor($r('app.color.orca_muted'))
            .width('100%')
            .padding({ left: AppSpacing.XS, right: AppSpacing.XS })

          if (this.canReset()) {
            AppSecondaryButton({
              label: t('settings.harmony.appearance.tabOrderReset'),
              onTap: () => {
                systemKits.haptics.impact('selection');
                this.shell.settingsState.resetHomeTabOrder();
              }
            })
          }
        }
        .width('100%')
        .padding({
          left: AppSpacing.LG,
          right: AppSpacing.LG,
          bottom: safeBottomInset(getWindowMetrics().navIndicatorHeightVp, AppSpacing.LGX)
        })
      }
      .layoutWeight(1)
      .width('100%')
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .height('100%')
  }
}
