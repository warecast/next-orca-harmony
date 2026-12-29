import { I18nParams, t } from '../../i18n/harmony-i18n';
import { resolveAgentIcon } from '../../mobile/agent-icons';
import { systemKits } from '../../platform/system-kits-facade';
import { SessionOptionItem, SessionOptionsState } from '../../state/AppStore';
import { getWindowMetrics } from '../../state/WindowMetricsState';
import { OrcaLoadingBanner, OrcaSelectRow, OrcaToggleRow } from '../../ui/OrcaFormRows';
import { OrcaIcons } from '../../ui/OrcaIcons';
import { OrcaGroupedCard } from '../../ui/OrcaPrimitives';
import { OrcaSheetHeader } from '../../ui/OrcaSheet';
import { OrcaIconSize, OrcaRadius, OrcaSpacing, OrcaTypography, safeBottomInset } from '../../ui/OrcaTheme';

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
function addActionRow(symbol: Resource, iconColor: Resource, label: string, onTap: () => void) {
  Row({ space: OrcaSpacing.MD }) {
    SymbolGlyph(symbol)
      .fontSize(OrcaIconSize.LG)
      .fontColor([iconColor])
    Text(label)
      .fontSize($r('app.float.orca_rowtitle_size'))
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.orca_foreground'))
      .layoutWeight(1)
    SymbolGlyph(OrcaIcons.CHEVRON_RIGHT)
      .fontSize(OrcaIconSize.SM)
      .fontColor([$r('app.color.orca_text_tertiary')])
  }
  .width('100%')
  .constraintSize({ minHeight: 50 })
  .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: 10, bottom: 10 })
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
    Column({ space: OrcaSpacing.MD }) {
      OrcaSheetHeader({
        title: t('session.composer.addToMessage'),
        cancelLabel: t('session.composer.close'),
        onCancel: () => this.onClose()
      })

      Scroll() {
        Column({ space: OrcaSpacing.MD }) {
          if (this.supportsAttachments) {
            OrcaGroupedCard({ cardRadius: OrcaRadius.CARD }) {
              addActionRow(
                $r('sys.symbol.picture'),
                $r('app.color.orca_blue'),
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
                OrcaIcons.FILES,
                $r('app.color.orca_blue'),
                t('session.composer.files'),
                () => {
                  this.onClose();
                  this.onPickFile();
                }
              )
            }
          }

          OrcaGroupedCard({ cardRadius: OrcaRadius.CARD }) {
            addActionRow(
              OrcaIcons.MD_NOTE,
              $r('app.color.orca_skill_token'),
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
              OrcaIcons.AGENT,
              $r('app.color.orca_skill_token'),
              t('session.composer.skillsAndCommands'),
              () => {
                this.onClose();
                this.onOpenSlashMenu();
              }
            )
          }

          OrcaGroupedCard({ cardRadius: OrcaRadius.CARD }) {
            OrcaToggleRow({
              title: t('session.composer.planFirst'),
              subtitle: t('session.composer.planFirstDesc'),
              isOn: this.planFirst,
              grouped: true,
              leadingSymbol: OrcaIcons.PLAN,
              leadingSymbolColor: $r('app.color.orca_blue'),
              onChange: (isOn: boolean) => {
                this.onTogglePlanFirst(isOn);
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

@ComponentV2
export struct ModelEffortSheet {
  @Param sessionOptions: SessionOptionsState | null = null;
  @Param optionsLoading: boolean = false;
  @Param agentId: string = '';
  @Param currentModelLabel: string = '';
  @Param activeEfforts: string[] = [];

  @Event onClose: () => void = () => {};
  @Event onSelectModel: (modelId: string, effort?: string) => void = () => {};

  @Builder
  private effortSegmentButton(effort: string, expand: boolean) {
    Button({ type: ButtonType.Normal }) {
      Text(effort)
        .fontSize($r('app.float.orca_meta_size'))
        .fontWeight(effort === this.sessionOptions?.currentEffort ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(
          effort === this.sessionOptions?.currentEffort
            ? $r('app.color.orca_button_primary_fg')
            : $r('app.color.orca_foreground')
        )
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .height(34)
    .layoutWeight(expand ? 1 : 0)
    .constraintSize(expand ? { minWidth: 0 } : { minWidth: 56 })
    .padding({ left: OrcaSpacing.SM, right: OrcaSpacing.SM })
    .borderRadius(9)
    .backgroundColor(
      effort === this.sessionOptions?.currentEffort
        ? $r('app.color.orca_blue')
        : Color.Transparent
    )
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .onClick(() => {
      systemKits.haptics.impact('selection');
      this.onSelectModel(this.sessionOptions?.currentModel || '', effort);
    })
  }

  build() {
    Column({ space: OrcaSpacing.MD }) {
      OrcaSheetHeader({
        title: t('session.composer.modelAndEffort'),
        cancelLabel: t('session.composer.close'),
        onCancel: () => this.onClose()
      })

      if (this.activeEfforts.length > 0) {
        Column({ space: OrcaSpacing.XS }) {
          Text(t('session.composer.reasoningEffort'))
            .fontSize($r('app.float.orca_meta_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_text_tertiary'))
            .padding({ left: OrcaSpacing.XS })

          if (this.activeEfforts.length <= 5) {
            Row({ space: 2 }) {
              ForEach(this.activeEfforts, (effort: string) => {
                this.effortSegmentButton(effort, true)
              }, (effort: string) => effort)
            }
            .width('100%')
            .padding(3)
            .borderRadius(OrcaRadius.CONTROL)
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_border') })
          } else {
            Scroll() {
              Row({ space: 2 }) {
                ForEach(this.activeEfforts, (effort: string) => {
                  this.effortSegmentButton(effort, false)
                }, (effort: string) => effort)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')
            .padding(3)
            .borderRadius(OrcaRadius.CONTROL)
            .backgroundColor($r('app.color.orca_composer_control'))
            .border({ width: 0.5, color: $r('app.color.orca_border') })
          }
        }
        .width('100%')
        .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG })
        .alignItems(HorizontalAlign.Start)
      }

      Scroll() {
        Column({ space: OrcaSpacing.MD }) {
          if (this.sessionOptions && this.sessionOptions.models.length > 0) {
            Column({ space: OrcaSpacing.XS }) {
              Row({ space: OrcaSpacing.SM }) {
                Text(t('session.composer.model'))
                  .fontSize($r('app.float.orca_meta_size'))
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.orca_text_tertiary'))
                  .layoutWeight(1)
                if (this.optionsLoading) {
                  OrcaLoadingBanner({
                    message: t('session.composer.loadingModels'),
                    compact: true,
                    inline: true
                  })
                }
              }
              .width('100%')
              .padding({ left: OrcaSpacing.XS, right: OrcaSpacing.XS })
              .alignItems(VerticalAlign.Center)

              OrcaGroupedCard({ cardRadius: OrcaRadius.CARD }) {
                ForEach(this.sessionOptions.models, (model: SessionOptionItem, idx: number) => {
                  OrcaSelectRow({
                    title: model.label,
                    selected: model.id === this.sessionOptions?.currentModel,
                    grouped: true,
                    showDivider: idx < (this.sessionOptions?.models.length ?? 0) - 1,
                    onTap: () => {
                      if (model.id !== this.sessionOptions?.currentModel) {
                        this.onSelectModel(model.id, undefined);
                      }
                      if (model.effortsKnown !== false && (!model.efforts || model.efforts.length === 0)) {
                        this.onClose();
                      }
                    }
                  })
                }, (model: SessionOptionItem) => model.id)

                if (this.optionsLoading && this.sessionOptions.models.length <= 1) {
                  Divider()
                    .color($r('app.color.orca_separator'))
                    .strokeWidth(0.5)
                    .margin({ left: OrcaSpacing.LG })
                  Column() {
                    OrcaLoadingBanner({
                      message: t('session.composer.fetchingCatalog'),
                      compact: true,
                      inline: true
                    })
                  }
                  .width('100%')
                  .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.XS, bottom: OrcaSpacing.XS })
                  .alignItems(HorizontalAlign.Start)
                }
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          } else if (this.optionsLoading) {
            OrcaLoadingBanner({
              message: t('session.composer.loadingModels'),
              cardRadius: OrcaRadius.CARD
            })
          } else if (this.currentModelLabel) {
            OrcaGroupedCard({ cardRadius: OrcaRadius.CARD, cardPadding: OrcaSpacing.LG }) {
              Row({ space: OrcaSpacing.MD }) {
                if (this.agentId.length > 0 && resolveAgentIcon(this.agentId) !== undefined) {
                  Image(resolveAgentIcon(this.agentId) as Resource)
                    .width(OrcaIconSize.LG)
                    .height(OrcaIconSize.LG)
                    .objectFit(ImageFit.Contain)
                    .borderRadius(4)
                } else {
                  SymbolGlyph(OrcaIcons.MODEL)
                    .fontSize(OrcaIconSize.LG)
                    .fontColor([$r('app.color.orca_blue')])
                }
                Column({ space: OrcaSpacing.XXS }) {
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

@ComponentV2
export struct PermissionModeSheet {
  @Param sessionOptions: SessionOptionsState | null = null;
  @Param optionsLoading: boolean = false;

  @Event onClose: () => void = () => {};
  @Event onSelectPermission: (modeId: string) => void = () => {};

  build() {
    Column({ space: OrcaSpacing.MD }) {
      OrcaSheetHeader({
        title: t('session.composer.permissionMode'),
        cancelLabel: t('session.composer.close'),
        onCancel: () => this.onClose()
      })

      Scroll() {
        Column({ space: OrcaSpacing.MD }) {
          if (this.sessionOptions && this.sessionOptions.permissionModes.length > 0) {
            OrcaGroupedCard({ cardRadius: OrcaRadius.CARD }) {
              ForEach(this.sessionOptions.permissionModes, (mode: SessionOptionItem, idx: number) => {
                OrcaSelectRow({
                  title: mode.label,
                  selected: mode.id === this.sessionOptions?.currentPermissionMode,
                  grouped: true,
                  showDivider: idx < (this.sessionOptions?.permissionModes.length ?? 0) - 1,
                  leadingSymbol: OrcaIcons.PERMISSION,
                  leadingSymbolColor: mode.id === this.sessionOptions?.currentPermissionMode
                    ? $r('app.color.orca_blue')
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
            OrcaLoadingBanner({
              message: t('session.composer.loadingPermissions'),
              cardRadius: OrcaRadius.CARD
            })
          } else {
            OrcaGroupedCard({ cardRadius: OrcaRadius.CARD, cardPadding: OrcaSpacing.LG }) {
              Row({ space: OrcaSpacing.MD }) {
                SymbolGlyph(OrcaIcons.PERMISSION)
                  .fontSize(OrcaIconSize.LG)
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
    Column({ space: OrcaSpacing.MD }) {
      OrcaSheetHeader({
        title: t('session.composer.contextUsageTitle'),
        cancelLabel: t('session.composer.close'),
        onCancel: () => this.onClose()
      })

      Scroll() {
        Column({ space: OrcaSpacing.MD }) {
          if (this.sessionOptions?.contextUsage) {
            OrcaGroupedCard({ cardRadius: OrcaRadius.CARD, cardPadding: OrcaSpacing.LG }) {
              Column({ space: OrcaSpacing.MD }) {
                Row({ space: OrcaSpacing.MD }) {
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
                        : $r('app.color.orca_blue')
                    )
                    .backgroundColor($r('app.color.orca_separator'))
                    .style({ strokeWidth: 3.5 })
                  Column({ space: OrcaSpacing.XXS }) {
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
                    .backgroundColor($r('app.color.orca_button_primary_bg'))
                    .maxFontScale(OrcaTypography.MAX_CHROME_SCALE)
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
