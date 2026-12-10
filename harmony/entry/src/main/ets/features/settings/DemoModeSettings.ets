import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { DEMO_MODE_AVAILABLE } from '../../protocol/build-info';
import { AppStore } from '../../state/AppStore';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { OrcaToggleRow } from '../../ui/OrcaFormRows';
import { OrcaFilterChip, OrcaGroupedCard, OrcaTextField } from '../../ui/OrcaPrimitives';
import {
  OrcaIconSize,
  OrcaSpacing,
  contentMaxWidth,
  horizontalInset,
  orcaScrollBarState,
  orcaScrollBarWidth,
  safeBottomInset
} from '../../ui/OrcaTheme';
import { PageHeaderBar } from '../../ui/StatusViews';

@ComponentV2
export struct DemoModeSettings {
  @Param store: AppStore = new AppStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  @Local private filterInput: string = '';

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  @Computed
  get storeFilter(): string {
    return this.store.demoSessionFilter;
  }

  @Monitor('storeFilter')
  onStoreFilterChanged(): void {
    if (this.filterInput.trim() !== this.storeFilter) {
      this.filterInput = this.storeFilter;
    }
  }

  aboutToAppear(): void {
    if (!DEMO_MODE_AVAILABLE) {
      if (this.store.demoModeEnabled) {
        this.store.setDemoModeEnabled(false);
      }
      this.onBack();
      return;
    }
    this.filterInput = this.store.demoSessionFilter;
  }

  private applyFilter(value: string): void {
    if (!DEMO_MODE_AVAILABLE) {
      return;
    }
    this.filterInput = value;
    this.store.setDemoSessionFilter(value);
  }

  build() {
    Column({ space: 0 }) {
      PageHeaderBar({
        title: t('settings.harmony.demoMode.title'),
        subtitle: t('settings.harmony.demoMode.subtitle'),
        onBack: () => this.onBack()
      })

      Scroll() {
        Column() {
          Column({ space: OrcaSpacing.LG }) {
            // Main toggle
            Column() {
              Text(t('settings.harmony.demoMode.sectionTitle'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard() {
                OrcaToggleRow({
                  title: t('settings.harmony.demoMode.enableToggle'),
                  subtitle: t('settings.harmony.demoMode.enableToggleDesc'),
                  isOn: DEMO_MODE_AVAILABLE && this.store.demoModeEnabled,
                  grouped: true,
                  showDivider: false,
                  onChange: (enabled: boolean) => {
                    if (!DEMO_MODE_AVAILABLE) {
                      return;
                    }
                    this.store.setDemoModeEnabled(enabled);
                  }
                })
              }
            }
            .width('100%')

            // Session & workspace filter
            Column() {
              Text(t('settings.harmony.demoMode.filterSection'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard({ cardPadding: OrcaSpacing.LG }) {
                Column({ space: OrcaSpacing.MD }) {
                  OrcaTextField({
                    label: t('settings.harmony.demoMode.filterLabel'),
                    value: this.filterInput,
                    placeholder: t('settings.harmony.demoMode.filterPlaceholder'),
                    showClearButton: true,
                    onChange: (value: string) => {
                      this.applyFilter(value);
                    },
                    onSubmit: () => {
                      this.store.setDemoSessionFilter(this.filterInput);
                    }
                  })

                  Row({ space: OrcaSpacing.SM }) {
                    OrcaFilterChip({
                      label: 'demo',
                      selected: this.filterInput.trim().toLowerCase() === 'demo',
                      onTap: () => {
                        this.store.kits?.haptics.impact('selection');
                        this.applyFilter('demo');
                      }
                    })
                    if (this.filterInput.trim().length > 0) {
                      OrcaFilterChip({
                        label: t('settings.harmony.demoMode.clearFilter'),
                        selected: false,
                        onTap: () => {
                          this.store.kits?.haptics.impact('selection');
                          this.applyFilter('');
                        }
                      })
                    }
                  }
                  .width('100%')

                  Text(t('settings.harmony.demoMode.filterDesc'))
                    .fontSize($r('app.float.orca_rowsubtitle_size'))
                    .lineHeight(19)
                    .fontColor($r('app.color.orca_muted'))
                    .width('100%')
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
            }
            .width('100%')

            // What Demo Mode hides / masks
            Column() {
              Text(t('settings.harmony.demoMode.effectsSection'))
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))
                .width('100%')
                .padding({ left: OrcaSpacing.XS, bottom: OrcaSpacing.XSM })

              OrcaGroupedCard({ cardPadding: OrcaSpacing.LG }) {
                Column({ space: OrcaSpacing.SM }) {
                  Row({ space: OrcaSpacing.SM }) {
                    SymbolGlyph($r('sys.symbol.eye_slash'))
                      .fontSize(OrcaIconSize.LG)
                      .fontColor([$r('app.color.orca_blue')])
                    Text(t('settings.harmony.demoMode.maskingHeadline'))
                      .fontSize($r('app.float.orca_rowtitle_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.orca_foreground'))
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Text(t('settings.harmony.demoMode.maskingBody'))
                    .fontSize($r('app.float.orca_rowsubtitle_size'))
                    .lineHeight(19)
                    .fontColor($r('app.color.orca_muted'))
                    .width('100%')

                  Text(t('settings.harmony.demoMode.bannersBody'))
                    .fontSize($r('app.float.orca_rowsubtitle_size'))
                    .lineHeight(19)
                    .fontColor($r('app.color.orca_muted'))
                    .width('100%')
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxWidth: contentMaxWidth(this.effectiveBreakpoint()) })
          .padding({
            left: horizontalInset(this.effectiveBreakpoint()),
            right: horizontalInset(this.effectiveBreakpoint()),
            top: OrcaSpacing.SM,
            bottom: safeBottomInset(this.windowMetrics.navIndicatorHeightVp, OrcaSpacing.XL)
          })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
      .scrollBar(orcaScrollBarState(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .scrollBarWidth(orcaScrollBarWidth(this.effectiveBreakpoint(), this.windowMetrics.is2in1))
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.orca_grouped'))
  }
}
