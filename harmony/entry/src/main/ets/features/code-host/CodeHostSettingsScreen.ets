import { common } from '@kit.AbilityKit';
import { codeHostStore } from '../../application/code-host/code-host-store';
import { DEFAULT_GITHUB_API_BASE_URL, redactCodeHostSecrets } from '../../application/code-host/code-host-types';
import { t } from '../../i18n/harmony-i18n';
import { BreakpointType } from '../../navigation/Routes';
import { buildI18nParams } from '../../state/SettingsState';
import { appAccent } from '../../ui/AppAccentTheme';
import { AppInlineBanner } from '../../ui/AppFormRows';
import {
  AppGroupedCard,
  AppIconButton,
  AppPrimaryButton,
  AppSecondaryButton,
  AppStatusPill,
  AppTextField
} from '../../ui/AppPrimitives';
import {
  AppSettingsDivider,
  AppSettingsPage,
  AppSettingsSection
} from '../../ui/AppSettingsShell';
import { AppIconSize, AppRadius, AppSpacing, AppTypography } from '../../ui/AppTheme';
import { showToastMessage } from '../../ui/Feedback';

@ComponentV2
export struct CodeHostSettingsScreen {
  @Param breakpoint: BreakpointType = 'sm';
  @Event onBack: () => void = () => {};

  @Local private tokenInput: string = '';
  @Local private apiBaseInput: string = DEFAULT_GITHUB_API_BASE_URL;
  @Local private repoInput: string = '';
  @Local private saving: boolean = false;
  @Local private errorText: string = '';
  @Local private storeRev: number = 0;

  private hostContext: common.UIAbilityContext | undefined = undefined;
  private unsubStore: (() => void) | null = null;

  aboutToAppear(): void {
    try {
      this.hostContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    } catch {
      this.hostContext = undefined;
    }
    codeHostStore.ensureLoaded(this.hostContext);
    this.apiBaseInput = codeHostStore.config.apiBaseUrl || DEFAULT_GITHUB_API_BASE_URL;
    this.storeRev = codeHostStore.rev;
    this.unsubStore = codeHostStore.subscribe(() => {
      this.storeRev = codeHostStore.rev;
    });
  }

  aboutToDisappear(): void {
    if (this.unsubStore) {
      this.unsubStore();
      this.unsubStore = null;
    }
  }

  private async handleVerifyAndSave(): Promise<void> {
    if (!this.hostContext || this.saving) {
      return;
    }
    this.saving = true;
    this.errorText = '';
    try {
      const login = await codeHostStore.saveCredentialsAndVerify(
        this.tokenInput,
        this.apiBaseInput,
        this.hostContext
      );
      this.tokenInput = '';
      showToastMessage(
        t('codehost.verifiedAs', buildI18nParams('user', login)),
        2000,
        this.getUIContext()
      );
    } catch (err) {
      const raw = err instanceof Error ? err.message : String(err);
      this.errorText = redactCodeHostSecrets(raw);
    } finally {
      this.saving = false;
    }
  }

  private async handleClearToken(): Promise<void> {
    if (!this.hostContext) {
      return;
    }
    await codeHostStore.clearCredentials(this.hostContext);
    this.tokenInput = '';
    this.errorText = '';
  }

  private async handleAddRepo(): Promise<void> {
    const added = await codeHostStore.addWatchedRepo(this.repoInput);
    if (!added) {
      this.errorText = t('codehost.invalidRepo');
      return;
    }
    this.repoInput = '';
    this.errorText = '';
  }

  build() {
    AppSettingsPage({
      title: t('codehost.settingsTitle'),
      breakpoint: this.breakpoint,
      onBack: () => this.onBack()
    }) {
      AppSettingsSection({
        title: t('codehost.tokenSection'),
        footer: t('codehost.tokenFooter')
      }) {
        Column({ space: AppSpacing.MD }) {
          if (this.storeRev >= 0 && codeHostStore.isConfigured()) {
            Row({ space: AppSpacing.SM }) {
              AppStatusPill({
                label: t('codehost.verifiedAs', buildI18nParams('user', codeHostStore.config.username || 'github')),
                tone: codeHostStore.authExpired ? 'destructive' : 'done'
              })
              Blank()
              AppSecondaryButton({
                label: t('codehost.clearToken'),
                fullWidth: false,
                buttonHeight: 32,
                onTap: () => void this.handleClearToken()
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }

          AppTextField({
            label: t('codehost.tokenLabel'),
            value: this.tokenInput,
            placeholder: t('codehost.tokenPlaceholder'),
            inputType: InputType.Password,
            monospace: true,
            showClearButton: true,
            onChange: (val: string) => {
              this.tokenInput = val;
            }
          })

          AppTextField({
            label: t('codehost.apiBaseLabel'),
            value: this.apiBaseInput,
            placeholder: t('codehost.apiBasePlaceholder'),
            monospace: true,
            onChange: (val: string) => {
              this.apiBaseInput = val;
            }
          })

          if (this.errorText.length > 0) {
            AppInlineBanner({
              message: this.errorText,
              tone: 'error',
              dismissible: true,
              onDismiss: () => {
                this.errorText = '';
              }
            })
          }

          AppPrimaryButton({
            label: t('codehost.verifyAndSave'),
            loading: this.saving,
            isEnabled: !this.saving && this.tokenInput.trim().length > 0,
            onTap: () => void this.handleVerifyAndSave()
          })
        }
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })
      }

      AppSettingsSection({
        title: t('codehost.reposSection')
      }) {
        Column({ space: AppSpacing.SM }) {
          Row({ space: AppSpacing.SM }) {
            Column() {
              AppTextField({
                value: this.repoInput,
                placeholder: t('codehost.repoPlaceholder'),
                monospace: true,
                fieldHeight: 42,
                onChange: (val: string) => {
                  this.repoInput = val;
                },
                onSubmit: () => {
                  void this.handleAddRepo();
                }
              })
            }
            .layoutWeight(1)

            AppPrimaryButton({
              label: t('codehost.addRepo'),
              fullWidth: false,
              buttonHeight: 42,
              horizontalPadding: AppSpacing.LG,
              isEnabled: this.repoInput.trim().length > 0,
              onTap: () => void this.handleAddRepo()
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.storeRev >= 0 && codeHostStore.config.watchedRepos.length > 0) {
            AppSettingsDivider()
            Column({ space: AppSpacing.XS }) {
              ForEach(
                codeHostStore.config.watchedRepos,
                (repoName: string) => {
                  AppGroupedCard({ cardRadius: AppRadius.CONTROL }) {
                    Row({ space: AppSpacing.SM }) {
                      SymbolGlyph($r('sys.symbol.folder'))
                        .fontSize(AppIconSize.MD)
                        .fontColor([appAccent.accent])
                      Text(repoName)
                        .fontSize($r('app.float.orca_rowtitle_size'))
                        .fontFamily(AppTypography.MONO_FAMILY)
                        .fontColor($r('app.color.orca_foreground'))
                        .layoutWeight(1)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      AppIconButton({
                        symbol: $r('sys.symbol.trash'),
                        iconSize: AppIconSize.SM,
                        buttonSize: 36,
                        iconColor: $r('app.color.orca_destructive'),
                        a11yLabel: t('common.delete'),
                        onTap: () => void codeHostStore.removeWatchedRepo(repoName)
                      })
                    }
                    .width('100%')
                    .padding({ left: AppSpacing.MD, right: AppSpacing.XS, top: AppSpacing.XS, bottom: AppSpacing.XS })
                    .alignItems(VerticalAlign.Center)
                  }
                },
                (repoName: string) => repoName
              )
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.MD })
      }
    }
  }
}
