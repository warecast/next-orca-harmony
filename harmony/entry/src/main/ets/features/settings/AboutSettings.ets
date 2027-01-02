import { common } from '@kit.AbilityKit';
import { getHarmonyLocale, t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { systemKits } from '../../platform/system-kits-facade';
import {
  APP_BUNDLE_NAME,
  APP_ICP_FILING,
  APP_VERSION,
  APP_VERSION_CODE,
  HARMONY_API_VERSION,
  MOBILE_PROTOCOL,
  ORCA_BASELINE
} from '../../protocol/build-info';
import {
  RELEASE_NOTES_EN,
  RELEASE_NOTES_VERSION,
  RELEASE_NOTES_ZH
} from '../../protocol/release-notes.generated';
import { buildI18nParams } from '../../state/SettingsState';
import { ShellStore } from '../../state/ShellStore';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { AppSecondaryButton } from '../../ui/AppPrimitives';
import {
  AppSettingsDivider,
  AppSettingsPage,
  AppSettingsSection,
  SETTINGS_DIVIDER_INSET_ICON
} from '../../ui/AppSettingsShell';
import { appSheetOptions } from '../../ui/AppSheet';
import { SettingsRowItem } from '../../ui/SwipeRows';
import { getAboutLegalCopy, LegalDocumentKind } from '../legal/legal-content';
import { LegalDocumentSheet } from '../legal/LegalDocumentSheet';
import {
  AppSpacing,
  AppTouch,
  AppTypography
} from '../../ui/AppTheme';
import { appAccent } from '../../ui/AppAccentTheme';
import { PodPilotBrandEmblem } from '../../ui/PodPilotGlassIcon';

@ComponentV2
export struct AboutSettings {
  @Param shell: ShellStore = new ShellStore();
  @Param rev: number = 0;
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};
  @Event onOpenOnboarding: () => void = () => {};

  @Local private legalSheetOpen: boolean = false;
  @Local private legalDocKind: LegalDocumentKind = 'privacy';
  @Local private updateCheckBusy: boolean = false;
  @Local private updateStatusText: string = '';
  @Local private rateAppBusy: boolean = false;
  @Local private rateAppStatusText: string = '';

  private readonly windowMetrics: WindowMetricsState = getWindowMetrics();
  private unregisterKnockShare: (() => void) | null = null;

  aboutToAppear(): void {
    this.unregisterKnockShare = systemKits.knockShare.registerContext('about-settings', 'about', () => ({
      title: 'PodPilot (HarmonyOS)',
      description: 'PodPilot — Remote Terminal & Agent Manager',
      hyperlinkUri: 'https://github.com/warecast/next-orca-harmony'
    }));
  }

  aboutToDisappear(): void {
    if (this.unregisterKnockShare) {
      this.unregisterKnockShare();
      this.unregisterKnockShare = null;
    }
    if (this.shell.settingsState.hasUnseenWhatsNew) {
      this.shell.settingsState.markWhatsNewSeen();
    }
  }

  private effectiveBreakpoint(): BreakpointType {
    return this.windowMetrics.windowBreakpoint || this.breakpoint;
  }

  private summaryText(): string {
    const params = buildI18nParams('version', APP_VERSION, 'api', HARMONY_API_VERSION);
    params['protocol'] = MOBILE_PROTOCOL;
    return t('settings.harmony.about.summaryLine', params);
  }

  private whatsNewBody(): string {
    const locale = getHarmonyLocale().toLowerCase();
    const preferred = locale.startsWith('zh') ? RELEASE_NOTES_ZH : RELEASE_NOTES_EN;
    const text = preferred.trim() || RELEASE_NOTES_ZH.trim() || RELEASE_NOTES_EN.trim();
    return text.length > 0 ? text : t('settings.harmony.about.whatsNewEmpty');
  }

  private openLegalDocument(kind: LegalDocumentKind): void {
    this.legalDocKind = kind;
    this.legalSheetOpen = true;
  }

  private openOfficialWebsite(): void {
    const url = 'https://podpilot.cn';
    const hostContext = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!hostContext) {
      return;
    }
    hostContext.openLink(url, { appLinkingOnly: false }).catch(() => {
      hostContext.startAbility({
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: url
      }).catch(() => {});
    });
  }

  private effectiveUpdateTrailing(): string {
    if (this.updateStatusText.length > 0) {
      return this.updateStatusText;
    }
    if (this.shell.settingsState.hasAvailableUpdate) {
      return t('settings.harmony.about.checkUpdateAvailable');
    }
    return '';
  }

  private async checkForUpdates(): Promise<void> {
    if (this.updateCheckBusy) {
      return;
    }
    this.updateCheckBusy = true;
    this.updateStatusText = t('settings.harmony.about.checkUpdateChecking');
    try {
      const status = await systemKits.checkForAppGalleryUpdate();
      this.shell.settingsState.recordManualUpdateCheckResult(status);
      if (status === 'update_available') {
        this.updateStatusText = t('settings.harmony.about.checkUpdateAvailable');
      } else if (status === 'up_to_date') {
        this.updateStatusText = t('settings.harmony.about.checkUpdateUpToDate');
      } else {
        this.updateStatusText = t('settings.harmony.about.checkUpdateUnavailable');
      }
    } catch {
      this.shell.settingsState.recordManualUpdateCheckResult('unavailable');
      this.updateStatusText = t('settings.harmony.about.checkUpdateUnavailable');
    } finally {
      this.updateCheckBusy = false;
    }
  }

  private async requestRateApp(): Promise<void> {
    if (this.rateAppBusy) {
      return;
    }
    this.rateAppBusy = true;
    try {
      const status = await systemKits.requestAppGalleryComment();
      if (status === 'shown') {
        this.rateAppStatusText = t('settings.harmony.about.rateAppOpened');
      } else if (status === 'already_commented') {
        this.rateAppStatusText = t('settings.harmony.about.rateAppAlreadyRated');
      } else if (status === 'limit_reached') {
        this.rateAppStatusText = t('settings.harmony.about.rateAppLimitReached');
      } else if (status === 'not_signed_in') {
        this.rateAppStatusText = t('settings.harmony.about.rateAppSignInRequired');
      } else {
        this.rateAppStatusText = t('settings.harmony.about.rateAppUnavailable');
      }
    } catch {
      this.rateAppStatusText = t('settings.harmony.about.rateAppUnavailable');
    } finally {
      this.rateAppBusy = false;
    }
  }

  @Builder
  private legalDocumentSheetBuilder() {
    LegalDocumentSheet({
      kind: this.legalDocKind,
      language: this.shell.language,
      breakpoint: this.effectiveBreakpoint(),
      onClose: () => {
        this.legalSheetOpen = false;
      }
    })
  }

  build() {
    Column() {
      AppSettingsPage({
        title: t('settings.menuItems.about'),
        breakpoint: this.breakpoint,
        onBack: () => this.onBack()
      }) {
        AppSettingsSection({ cardPadding: AppSpacing.XL }) {
          Column({ space: 10 }) {
            PodPilotBrandEmblem({ emblemSize: 72 })
              .margin({ bottom: AppSpacing.XS })

            Text(t('settings.harmony.about.appName'))
              .fontWeight(FontWeight.Bold)
              .fontSize($r('app.float.orca_pagetitle_size'))
              .fontColor($r('app.color.orca_foreground'))
            Text(t('settings.harmony.about.subtitle'))
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontColor($r('app.color.orca_muted'))
              .textAlign(TextAlign.Center)
            Text(this.summaryText())
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontColor($r('app.color.orca_muted'))
            Text(t('settings.harmony.about.baseline', buildI18nParams('baseline', ORCA_BASELINE.slice(0, 8))))
              .fontSize($r('app.float.orca_meta_size'))
              .fontFamily(AppTypography.MONO_FAMILY)
              .fontColor($r('app.color.orca_text_tertiary'))

            Column() {
              AppSecondaryButton({
                label: t('settings.harmony.about.replayOnboarding'),
                fullWidth: false,
                buttonHeight: AppTouch.ICON_BUTTON,
                onTap: () => this.onOpenOnboarding()
              })
            }
            .margin({ top: AppSpacing.SM })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }

        AppSettingsSection({
          title: t('settings.harmony.about.versionDetails')
        }) {
          Row() {
            Text(t('settings.harmony.about.versionLabel'))
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .layoutWeight(1)
            Text(t('settings.harmony.about.version', buildI18nParams('version', `${APP_VERSION} (${APP_VERSION_CODE})`)))
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontColor($r('app.color.orca_muted'))
          }
          .width('100%')
          .constraintSize({ minHeight: 52 })
          .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 10, bottom: 10 })
          .accessibilityGroup(true)

          AppSettingsDivider()

          Row() {
            Text(t('settings.harmony.about.sdkLabel'))
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .layoutWeight(1)
            Text(`API ${HARMONY_API_VERSION}`)
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontColor($r('app.color.orca_muted'))
          }
          .width('100%')
          .constraintSize({ minHeight: 52 })
          .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 10, bottom: 10 })
          .accessibilityGroup(true)

          AppSettingsDivider()

          Row() {
            Text(t('settings.harmony.about.mobileProtocol'))
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .layoutWeight(1)
            Text(`v${MOBILE_PROTOCOL}`)
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontColor($r('app.color.orca_muted'))
          }
          .width('100%')
          .constraintSize({ minHeight: 52 })
          .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 10, bottom: 10 })
          .accessibilityGroup(true)

          AppSettingsDivider()

          Row({ space: AppSpacing.SM }) {
            Text(t('settings.harmony.about.bundleNameLabel'))
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .layoutWeight(1)
            Text(APP_BUNDLE_NAME)
              .fontSize($r('app.float.orca_meta_size'))
              .fontFamily(AppTypography.MONO_FAMILY)
              .fontColor($r('app.color.orca_muted'))
              .constraintSize({ maxWidth: '55%' })
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .constraintSize({ minHeight: 52 })
          .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 10, bottom: 10 })
          .accessibilityGroup(true)

          AppSettingsDivider()

          SettingsRowItem({
            title: t('settings.harmony.about.checkUpdateLabel'),
            trailingValue: this.effectiveUpdateTrailing(),
            trailingDotColor: this.shell.settingsState.hasAvailableUpdate ? $r('app.color.orca_accent') : null,
            grouped: true,
            onTap: () => {
              void this.checkForUpdates();
            }
          })
            .id('podpilot_about_check_update')

          AppSettingsDivider()

          SettingsRowItem({
            title: t('settings.harmony.about.rateAppLabel'),
            trailingValue: this.rateAppStatusText,
            grouped: true,
            onTap: () => {
              void this.requestRateApp();
            }
          })
            .id('podpilot_about_rate_app')
        }

        AppSettingsSection({
          title: t('settings.harmony.about.whatsNewTitle', buildI18nParams('version', RELEASE_NOTES_VERSION || APP_VERSION)),
          cardPadding: AppSpacing.LG
        }) {
          Column({ space: AppSpacing.SM }) {
            if (this.shell.settingsState.hasUnseenWhatsNew) {
              Row({ space: AppSpacing.XSM }) {
                Row()
                  .width(7)
                  .height(7)
                  .borderRadius(99)
                  .backgroundColor($r('app.color.orca_accent'))
                  .accessibilityLevel('no')
                Text(t('settings.harmony.about.whatsNewBadge'))
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(appAccent.accent)
                  .maxFontScale(AppTypography.MAX_CHROME_SCALE)
              }
              .accessibilityText(t('settings.harmony.about.whatsNewBadgeA11y'))
            }
            Text(this.whatsNewBody())
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .lineHeight(20)
              .fontColor($r('app.color.orca_foreground'))
              .width('100%')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .id('podpilot_about_whats_new')
          .onClick(() => {
            this.shell.settingsState.markWhatsNewSeen();
          })
        }

        AppSettingsSection({
          title: getAboutLegalCopy(this.shell.language).sectionTitle
        }) {
          SettingsRowItem({
            title: getAboutLegalCopy(this.shell.language).privacyTitle,
            subtitle: getAboutLegalCopy(this.shell.language).privacySubtitle,
            leadingSymbol: $r('sys.symbol.checkmark_shield_fill'),
            leadingSymbolColor: appAccent.accent,
            grouped: true,
            onTap: () => this.openLegalDocument('privacy')
          })

          AppSettingsDivider({ insetLeft: SETTINGS_DIVIDER_INSET_ICON })

          SettingsRowItem({
            title: getAboutLegalCopy(this.shell.language).termsTitle,
            subtitle: getAboutLegalCopy(this.shell.language).termsSubtitle,
            leadingSymbol: $r('sys.symbol.doc_text'),
            leadingSymbolColor: $r('app.color.orca_foreground'),
            grouped: true,
            onTap: () => this.openLegalDocument('terms')
          })
        }

        AppSettingsSection({
          title: t('settings.harmony.about.projectInfo'),
          footer: t('settings.harmony.about.communityNotice')
        }) {
          SettingsRowItem({
            title: t('settings.harmony.about.officialWebsiteLabel'),
            trailingValue: 'podpilot.cn',
            externalLink: true,
            grouped: true,
            onTap: () => {
              this.openOfficialWebsite();
            }
          })
            .id('podpilot_about_official_website')

          AppSettingsDivider()

          SettingsRowItem({
            title: t('settings.harmony.about.repositoryLabel'),
            trailingValue: 'warecast/next-orca-harmony',
            externalLink: true,
            grouped: true,
            onTap: () => {
              this.shell.openRoute({
                kind: 'browser',
                initialUrl: 'https://github.com/warecast/next-orca-harmony',
                title: 'PodPilot Repository'
              });
            }
          })

          AppSettingsDivider()

          Row() {
            Text(t('settings.harmony.about.licenseLabel'))
              .fontSize($r('app.float.orca_rowtitle_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_foreground'))
              .layoutWeight(1)
            Text('Apache-2.0 / MIT')
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontColor($r('app.color.orca_muted'))
          }
          .width('100%')
          .constraintSize({ minHeight: 52 })
          .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 10, bottom: 10 })
          .accessibilityGroup(true)

          AppSettingsDivider()

          SettingsRowItem({
            title: t('settings.harmony.about.upstreamLabel'),
            trailingValue: 'stablyai/orca',
            externalLink: true,
            grouped: true,
            onTap: () => {
              this.shell.openRoute({
                kind: 'browser',
                initialUrl: 'https://github.com/stablyai/orca',
                title: 'stablyai/orca'
              });
            }
          })

          if (APP_ICP_FILING.length > 0) {
            AppSettingsDivider()

            Row({ space: AppSpacing.SM }) {
              Text(t('settings.harmony.about.icpFilingLabel'))
                .fontSize($r('app.float.orca_rowtitle_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_foreground'))
                .layoutWeight(1)
              Text(APP_ICP_FILING)
                .fontSize($r('app.float.orca_meta_size'))
                .fontFamily(AppTypography.MONO_FAMILY)
                .fontColor($r('app.color.orca_muted'))
                .constraintSize({ maxWidth: '58%' })
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('100%')
            .constraintSize({ minHeight: 52 })
            .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 10, bottom: 10 })
            .accessibilityGroup(true)
          }
        }
      }
    }
    .width('100%')
    .height('100%')
    .bindSheet(
      this.legalSheetOpen!!,
      this.legalDocumentSheetBuilder(),
      appSheetOptions(this.effectiveBreakpoint(), SheetSize.LARGE, () => {
        this.legalSheetOpen = false;
      })
    )
  }
}
