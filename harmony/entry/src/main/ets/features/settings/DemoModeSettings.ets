import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { DEMO_MODE_AVAILABLE } from '../../protocol/build-info';
import { ShellStore } from '../../state/ShellStore';
import { AppToggleRow } from '../../ui/AppFormRows';
import { AppFilterChip, AppTextField } from '../../ui/AppPrimitives';
import { AppSettingsPage, AppSettingsSection } from '../../ui/AppSettingsShell';
import { AppIconSize, AppSpacing } from '../../ui/AppTheme';
import { appAccent } from '../../ui/AppAccentTheme';

@ComponentV2
export struct DemoModeSettings {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  @Local private filterInput: string = '';

  @Computed
  get storeFilter(): string {
    return this.shell.demoSessionFilter;
  }

  @Monitor('storeFilter')
  onStoreFilterChanged(): void {
    if (this.filterInput.trim() !== this.storeFilter) {
      this.filterInput = this.storeFilter;
    }
  }

  aboutToAppear(): void {
    if (!DEMO_MODE_AVAILABLE) {
      if (this.shell.demoModeEnabled) {
        this.shell.setDemoModeEnabled(false);
      }
      this.onBack();
      return;
    }
    this.filterInput = this.shell.demoSessionFilter;
  }

  private applyFilter(value: string): void {
    if (!DEMO_MODE_AVAILABLE) {
      return;
    }
    this.filterInput = value;
    this.shell.setDemoSessionFilter(value);
  }

  build() {
    AppSettingsPage({
      title: t('settings.harmony.demoMode.title'),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      AppSettingsSection({
        title: t('settings.harmony.demoMode.sectionTitle'),
        footer: t('settings.harmony.demoMode.enableToggleDesc')
      }) {
        AppToggleRow({
          title: t('settings.harmony.demoMode.enableToggle'),
          isOn: DEMO_MODE_AVAILABLE && this.shell.demoModeEnabled,
          grouped: true,
          showDivider: false,
          onChange: (enabled: boolean) => {
            if (!DEMO_MODE_AVAILABLE) {
              return;
            }
            this.shell.setDemoModeEnabled(enabled);
          }
        })
          .id('podpilot_demo_mode_toggle')
      }

      AppSettingsSection({
        title: t('settings.harmony.demoMode.filterSection'),
        footer: t('settings.harmony.demoMode.filterDesc'),
        cardPadding: AppSpacing.LG
      }) {
        Column({ space: AppSpacing.MD }) {
          AppTextField({
            label: t('settings.harmony.demoMode.filterLabel'),
            value: this.filterInput,
            placeholder: t('settings.harmony.demoMode.filterPlaceholder'),
            showClearButton: true,
            onChange: (value: string) => {
              this.applyFilter(value);
            },
            onSubmit: () => {
              this.shell.setDemoSessionFilter(this.filterInput);
            }
          })

          Row({ space: AppSpacing.SM }) {
            AppFilterChip({
              label: 'demo',
              selected: this.filterInput.trim().toLowerCase() === 'demo',
              onTap: () => {
                this.shell.kits?.haptics.impact('selection');
                this.applyFilter('demo');
              }
            })
            if (this.filterInput.trim().length > 0) {
              AppFilterChip({
                label: t('settings.harmony.demoMode.clearFilter'),
                selected: false,
                onTap: () => {
                  this.shell.kits?.haptics.impact('selection');
                  this.applyFilter('');
                }
              })
            }
          }
          .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }

      AppSettingsSection({
        title: t('settings.harmony.demoMode.effectsSection'),
        cardPadding: AppSpacing.LG
      }) {
        Column({ space: AppSpacing.SM }) {
          Row({ space: AppSpacing.SM }) {
            SymbolGlyph($r('sys.symbol.eye_slash'))
              .fontSize(AppIconSize.LG)
              .fontColor([appAccent.accent])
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
  }
}
