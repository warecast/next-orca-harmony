import { resolveActiveModelEfforts } from '../../application/model-effort-options';
import { I18nParams, t } from '../../i18n/harmony-i18n';
import { resolveAgentIcon } from '../../mobile/agent-icons';
import { AgentBrandIcon } from '../shared/AgentBrandIcon';
import { systemKits } from '../../platform/system-kits-facade';
import { SessionOptionItem, SessionOptionsState } from '../../backends/orca/orca-backend-store';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { AppLoadingBanner, AppSelectRow, AppToggleRow } from '../../ui/AppFormRows';
import { AppIcons } from '../../ui/AppIcons';
import { AppGroupedCard } from '../../ui/AppPrimitives';
import { AppSheetHeader } from '../../ui/AppSheet';
import { PodPilotIconId } from '../../ui/icons/AppIconRegistry';
import { PodPilotIcon } from '../../ui/icons/PodPilotIcon';
import { AppIconSize, AppRadius, AppSpacing, AppTypography, safeBottomInset } from '../../ui/AppTheme';
import { formatEffortMenuLabel } from './model-pill-display';
import { appAccent } from '../../ui/AppAccentTheme';

function formatTokenCount(tokens: number): string {
  if (tokens >= 1000000) {
    return `${(tokens / 1000000).toFixed(1)}M`;
  }
  if (tokens >= 100000) {
    return `${Math.round(tokens / 1000)}k`;
  }
  if (tokens >= 1000) {
    return `${(tokens / 1000).toFixed(1)}k`;
  }
  return `${Math.max(0, Math.round(tokens))}`;
}

@Builder
function addActionRow(
  symbol: Resource | null,
  iconColor: ResourceColor,
  label: string,
  onTap: () => void,
  iconId: PodPilotIconId | null = null
) {
  Row({ space: AppSpacing.MD }) {
    if (iconId !== null) {
      PodPilotIcon({
        iconId: iconId,
        iconSize: AppIconSize.LG,
        iconColor: iconColor
      })
    } else if (symbol !== null) {
      SymbolGlyph(symbol)
        .fontSize(AppIconSize.LG)
        .fontColor([iconColor])
    }
    Text(label)
      .fontSize($r('app.float.orca_rowtitle_size'))
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.orca_foreground'))
      .layoutWeight(1)
    SymbolGlyph(AppIcons.CHEVRON_RIGHT)
      .fontSize(AppIconSize.SM)
      .constraintSize({ minWidth: AppIconSize.MIN_FRAME, minHeight: AppIconSize.MIN_FRAME })
      .fontColor([$r('app.color.orca_text_tertiary')])
  }
  .width('100%')
  .constraintSize({ minHeight: 50 })
  .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: 10, bottom: 10 })
  .backgroundColor($r('app.color.orca_card'))
  .stateStyles({
    normal: { .backgroundColor($r('app.color.orca_card')) },
    pressed: { .backgroundColor($r('app.color.orca_pressed')) }
  })
  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
  .hoverEffect(HoverEffect.Highlight)
  .onClick(() => {
    systemKits.haptics.impact('selection');
    onTap();
  })
}

@ComponentV2
export struct AddToMessageSheet {
  @Param supportsAttachments: boolean = true;
  @Param planFirst: boolean = false;

  @Event onClose: () => void = () => {};
  @Event onPickImage: () => void = () => {};
  @Event onPickFile: () => void = () => {};
  @Event onOpenMentions: () => void = () => {};
  @Event onOpenSlashMenu: () => void = () => {};
  @Event onTogglePlanFirst: (next: boolean) => void = () => {};

  build() {
    Column({ space: AppSpacing.MD }) {
      AppSheetHeader({
        title: t('session.composer.addToMessage'),
        cancelLabel: t('session.composer.close'),
        onCancel: () => this.onClose()
      })

      Scroll() {
        Column({ space: AppSpacing.MD }) {
          if (this.supportsAttachments) {
            AppGroupedCard({ cardRadius: AppRadius.CARD }) {
              addActionRow(
                $r('sys.symbol.picture'),
                appAccent.accent,
                t('session.composer.photos'),
                () => {
                  this.onClose();
                  this.onPickImage();
                }
              )

              Divider()
                .color($r('app.color.orca_separator'))
                .strokeWidth(0.5)
                .margin({ left: 48 })

              addActionRow(
                AppIcons.FILES,
                appAccent.accent,
                t('session.composer.files'),
                () => {
                  this.onClose();
                  this.onPickFile();
                }
              )
            }
          }

          AppGroupedCard({ cardRadius: AppRadius.CARD }) {
            addActionRow(
              AppIcons.MD_NOTE,
              appAccent.token,
              t('session.composer.workspaceFile'),
              () => {
                this.onClose();
                this.onOpenMentions();
              }
            )

            Divider()
              .color($r('app.color.orca_separator'))
              .strokeWidth(0.5)
              .margin({ left: 48 })

            addActionRow(
              null,
              appAccent.token,
              t('session.composer.skillsAndCommands'),
              () => {
                this.onClose();
                this.onOpenSlashMenu();
              },
              'agent_working'
            )
          }

          AppGroupedCard({ cardRadius: AppRadius.CARD }) {
            AppToggleRow({
              title: t('session.composer.planFirst'),
              subtitle: t('session.composer.planFirstDesc'),
              isOn: this.planFirst,
              grouped: true,
              leadingSymbol: AppIcons.PLAN,
              leadingSymbolColor: appAccent.accent,
              onChange: (isOn: boolean) => {
                this.onTogglePlanFirst(isOn);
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

@ComponentV2
export struct ModelEffortSheet {
  @Param sessionOptions: SessionOptionsState | null = null;
  @Param optionsLoading: boolean = false;
  @Param agentId: string = '';
  @Param currentModelLabel: string = '';

  @Event onClose: () => void = () => {};
  @Event onSelectModel: (modelId: string, effort?: string) => void = () => {};

  build() {
    Column({ space: AppSpacing.MD }) {
      AppSheetHeader({
        title: t('session.composer.model'),
        cancelLabel: t('session.composer.close'),
        onCancel: () => this.onClose()
      })

      Scroll() {
        Column({ space: AppSpacing.MD }) {
          if (this.sessionOptions && this.sessionOptions.models.length > 0) {
            Column({ space: AppSpacing.XS }) {
              if (this.optionsLoading) {
                Row({ space: AppSpacing.SM }) {
                  AppLoadingBanner({
                    message: t('session.composer.loadingModels'),
                    compact: true,
                    inline: true
                  })
                }
                .width('100%')
                .padding({ left: AppSpacing.XS, right: AppSpacing.XS })
                .alignItems(VerticalAlign.Center)
              }

              AppGroupedCard({ cardRadius: AppRadius.CARD }) {
                ForEach(this.sessionOptions.models, (model: SessionOptionItem, idx: number) => {
                  AppSelectRow({
                    title: model.label,
                    selected: model.id === this.sessionOptions?.currentModel,
                    grouped: true,
                    showDivider: idx < (this.sessionOptions?.models.length ?? 0) - 1,
                    onTap: () => {
                      if (model.id !== this.sessionOptions?.currentModel) {
                        this.onSelectModel(model.id, undefined);
                      }
                      this.onClose();
                    }
                  })
                }, (model: SessionOptionItem) => model.id)

                if (this.optionsLoading && this.sessionOptions.models.length <= 1) {
                  Divider()
                    .color($r('app.color.orca_separator'))
                    .strokeWidth(0.5)
                    .margin({ left: AppSpacing.LG })
                  Column() {
                    AppLoadingBanner({
                      message: t('session.composer.fetchingCatalog'),
                      compact: true,
                      inline: true
                    })
                  }
                  .width('100%')
                  .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.XS, bottom: AppSpacing.XS })
                  .alignItems(HorizontalAlign.Start)
                }
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          } else if (this.optionsLoading) {
            AppLoadingBanner({
              message: t('session.composer.loadingModels'),
              cardRadius: AppRadius.CARD
            })
          } else if (this.currentModelLabel) {
            AppGroupedCard({ cardRadius: AppRadius.CARD, cardPadding: AppSpacing.LG }) {
              Row({ space: AppSpacing.MD }) {
                if (this.agentId.length > 0 && resolveAgentIcon(this.agentId) !== undefined) {
                  AgentBrandIcon({
                    agentId: this.agentId,
                    iconSize: AppIconSize.LG,
                    iconRadius: 4
                  })
                } else {
                  SymbolGlyph(AppIcons.MODEL)
                    .fontSize(AppIconSize.LG)
                    .fontColor([appAccent.accent])
                }
                Column({ space: AppSpacing.XXS }) {
                  Text(this.currentModelLabel)
                    .fontSize($r('app.float.orca_rowtitle_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_foreground'))
                  Text(t('session.composer.defaultModelOnly'))
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontColor($r('app.color.orca_muted'))
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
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

@ComponentV2
export struct EffortPickerSheet {
  @Param sessionOptions: SessionOptionsState | null = null;
  @Param optionsLoading: boolean = false;

  @Event onClose: () => void = () => {};
  @Event onSelectEffort: (effort: string) => void = () => {};

  private activeEfforts(): string[] {
    const opts = this.sessionOptions;
    if (!opts) {
      return [];
    }
    return resolveActiveModelEfforts(opts.models, opts.currentModel);
  }

  build() {
    Column({ space: AppSpacing.MD }) {
      AppSheetHeader({
        title: t('session.composer.reasoningEffort'),
        cancelLabel: t('session.composer.close'),
        onCancel: () => this.onClose()
      })

      Scroll() {
        Column({ space: AppSpacing.MD }) {
          if (this.activeEfforts().length > 0) {
            AppGroupedCard({ cardRadius: AppRadius.CARD }) {
              ForEach(this.activeEfforts(), (effort: string, idx: number) => {
                AppSelectRow({
                  title: formatEffortMenuLabel(effort),
                  selected: effort.toLowerCase() === (this.sessionOptions?.currentEffort || '').toLowerCase(),
                  grouped: true,
                  showDivider: idx < this.activeEfforts().length - 1,
                  onTap: () => {
                    this.onSelectEffort(effort);
                    this.onClose();
                  }
                })
              }, (effort: string) => effort)
            }
          } else if (this.optionsLoading) {
            AppLoadingBanner({
              message: t('session.composer.loadingModels'),
              cardRadius: AppRadius.CARD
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

@ComponentV2
export struct PermissionModeSheet {
  @Param sessionOptions: SessionOptionsState | null = null;
  @Param optionsLoading: boolean = false;

  @Event onClose: () => void = () => {};
  @Event onSelectPermission: (modeId: string) => void = () => {};

  build() {
    Column({ space: AppSpacing.MD }) {
      AppSheetHeader({
        title: t('session.composer.permissionMode'),
        cancelLabel: t('session.composer.close'),
        onCancel: () => this.onClose()
      })

      Scroll() {
        Column({ space: AppSpacing.MD }) {
          if (this.sessionOptions && this.sessionOptions.permissionModes.length > 0) {
            AppGroupedCard({ cardRadius: AppRadius.CARD }) {
              ForEach(this.sessionOptions.permissionModes, (mode: SessionOptionItem, idx: number) => {
                AppSelectRow({
                  title: mode.label,
                  selected: mode.id === this.sessionOptions?.currentPermissionMode,
                  grouped: true,
                  showDivider: idx < (this.sessionOptions?.permissionModes.length ?? 0) - 1,
                  leadingSymbol: AppIcons.PERMISSION,
                  leadingSymbolColor: mode.id === this.sessionOptions?.currentPermissionMode
                    ? appAccent.accent
                    : $r('app.color.orca_muted'),
                  onTap: () => {
                    if (mode.id !== this.sessionOptions?.currentPermissionMode) {
                      this.onSelectPermission(mode.id);
                    }
                    this.onClose();
                  }
                })
              }, (mode: SessionOptionItem) => mode.id)
            }
          } else if (this.optionsLoading) {
            AppLoadingBanner({
              message: t('session.composer.loadingPermissions'),
              cardRadius: AppRadius.CARD
            })
          } else {
            AppGroupedCard({ cardRadius: AppRadius.CARD, cardPadding: AppSpacing.LG }) {
              Row({ space: AppSpacing.MD }) {
                SymbolGlyph(AppIcons.PERMISSION)
                  .fontSize(AppIconSize.LG)
                  .fontColor([$r('app.color.orca_muted')])
                Text(t('session.composer.noSwitchablePermissions'))
                  .fontSize($r('app.float.orca_footnote_size'))
                  .fontColor($r('app.color.orca_muted'))
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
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

@ComponentV2
export struct ContextUsageSheet {
  @Param sessionOptions: SessionOptionsState | null = null;

  @Event onClose: () => void = () => {};
  @Event onCompact: () => void = () => {};

  private contextUsedLabel(percent: number): string {
    const params: I18nParams = {};
    params['percent'] = Math.round(percent);
    return t('session.composer.contextUsedDetail', params);
  }

  build() {
    Column({ space: AppSpacing.MD }) {
      AppSheetHeader({
        title: t('session.composer.contextUsageTitle'),
        cancelLabel: t('session.composer.close'),
        onCancel: () => this.onClose()
      })

      Scroll() {
        Column({ space: AppSpacing.MD }) {
          if (this.sessionOptions?.contextUsage) {
            AppGroupedCard({ cardRadius: AppRadius.CARD, cardPadding: AppSpacing.LG }) {
              Column({ space: AppSpacing.MD }) {
                Row({ space: AppSpacing.MD }) {
                  Progress({
                    value: Math.max(2, Math.min(100, Math.round(this.sessionOptions.contextUsage.percent))),
                    total: 100,
                    type: ProgressType.Ring
                  })
                    .width(28)
                    .height(28)
                    .color(
                      this.sessionOptions.contextUsage.percent >= 80
                        ? $r('app.color.orca_question')
                        : appAccent.accent
                    )
                    .backgroundColor($r('app.color.orca_separator'))
                    .style({ strokeWidth: 3.5 })
                  Column({ space: AppSpacing.XXS }) {
                    Text(this.contextUsedLabel(this.sessionOptions.contextUsage.percent))
                      .fontSize($r('app.float.orca_rowtitle_size'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.orca_foreground'))
                    if (this.sessionOptions.contextUsage.maxTokens > 0) {
                      Text(`${formatTokenCount(this.sessionOptions.contextUsage.usedTokens)} / ${formatTokenCount(this.sessionOptions.contextUsage.maxTokens)} tokens`)
                        .fontSize($r('app.float.orca_meta_size'))
                        .fontColor($r('app.color.orca_muted'))
                    } else {
                      Text(t('session.composer.compactHint'))
                        .fontSize($r('app.float.orca_meta_size'))
                        .fontColor($r('app.color.orca_muted'))
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Button(t('session.composer.compact'), { type: ButtonType.Capsule })
                    .height(34)
                    .padding({ left: 14, right: 14 })
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.orca_button_primary_fg'))
                    .backgroundColor(appAccent.primaryBg)
                    .maxFontScale(AppTypography.MAX_CHROME_SCALE)
                    .stateEffect(false)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      systemKits.haptics.impact('light');
                      this.onClose();
                      this.onCompact();
                    })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                if (this.sessionOptions.contextUsage.maxTokens > 0) {
                  Text(t('session.composer.compactDetailHint'))
                    .fontSize($r('app.float.orca_meta_size'))
                    .fontColor($r('app.color.orca_muted'))
                    .width('100%')
                }
              }
              .width('100%')
            }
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
