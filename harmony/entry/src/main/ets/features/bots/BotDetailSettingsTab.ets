import { LengthMetrics } from '@kit.ArkUI';
import { BotNotificationsPatchBase } from '../../backends/orca/services/bot-management-service';
import { I18nParams, t, tDynamic } from '../../i18n/harmony-i18n';
import { resolveAgentIcon } from '../../mobile/agent-icons';
import { AgentBrandIcon } from '../shared/AgentBrandIcon';
import {
  ChatAgent,
  ChatAppConnectorSummary,
  ChatAppMemberEntry,
  ChatAppPersonCandidate
} from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { AppToggleRow } from '../../ui/AppFormRows';
import {
  AppFilterChip,
  AppGroupedCard,
  AppPrimaryButton,
  AppSecondaryButton,
  AppTextField
} from '../../ui/AppPrimitives';
import { AppSheetHeader } from '../../ui/AppSheet';
import {
  horizontalInset,
  AppIconSize,
  AppRadius,
  AppSpacing,
  appScrollBarState,
  appScrollBarWidth,
  safeBottomInset
} from '../../ui/AppTheme';

const AGENT_SLOT: string = '\uFFFC';

function splitAgentSlotTemplate(template: string): string[] {
  const index = template.indexOf(AGENT_SLOT);
  if (index < 0) {
    return [template, ''];
  }
  return [template.slice(0, index), template.slice(index + AGENT_SLOT.length)];
}

@ComponentV2
export struct BotAgentSwitchConfirmSheet {
  @Param botName: string = '';
  @Param targetAgentId: string = '';
  @Param targetAgentLabel: string = '';
  @Param targetModel: string = '';
  @Param actionBusy: boolean = false;
  @Event onCancel: () => void = () => {};
  @Event onConfirm: () => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();

  private displayAgentLabel(): string {
    const label = this.targetAgentLabel.trim();
    if (label.length > 0) {
      return label;
    }
    return this.targetAgentId;
  }

  private displayAgentWithModel(): string {
    const label = this.displayAgentLabel();
    const model = this.targetModel.trim();
    if (model.length > 0 && model.toLowerCase() !== label.toLowerCase()) {
      return `${label} · ${model}`;
    }
    return label;
  }

  private targetAgentIcon(): Resource | undefined {
    if (!this.targetAgentId) {
      return undefined;
    }
    return resolveAgentIcon(this.targetAgentId);
  }

  private titleText(): string {
    const params: I18nParams = {};
    params['name'] = this.botName;
    params['agent'] = this.displayAgentLabel();
    return tDynamic('bots.agentSwitch.title', params, 'Switch {{name}} to {{agent}}?');
  }

  private actionText(): string {
    const params: I18nParams = {};
    params['agent'] = this.displayAgentLabel();
    return tDynamic('bots.agentSwitch.action', params, 'Switch to {{agent}}');
  }

  private newChatsUseText(): string {
    const params: I18nParams = {};
    params['agent'] = this.displayAgentLabel();
    return tDynamic(
      'bots.agentSwitch.newChatsUse',
      params,
      'New chats and automations use {{agent}}'
    );
  }

  private homeChatTemplate(): string {
    const params: I18nParams = {};
    params['agent'] = AGENT_SLOT;
    return tDynamic(
      'bots.agentSwitch.homeChatContinuesOn',
      params,
      'Home Chat continues in place on {{agent}}'
    );
  }

  private homeChatBefore(): string {
    const parts = splitAgentSlotTemplate(this.homeChatTemplate());
    return parts[0].trim();
  }

  private homeChatAfter(): string {
    const parts = splitAgentSlotTemplate(this.homeChatTemplate());
    return parts[1].trim();
  }

  @Builder
  private sectionHeading(label: string) {
    Text(label)
      .width('100%')
      .fontSize($r('app.float.orca_sectionheader_size'))
      .lineHeight($r('app.float.orca_sectionheader_line'))
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.orca_muted'))
  }

  @Builder
  private bulletRow(text: string) {
    Row({ space: AppSpacing.SM }) {
      Row()
        .width(5)
        .height(5)
        .borderRadius(AppRadius.PILL)
        .backgroundColor($r('app.color.orca_muted'))
        .margin({ top: 7 })
      Text(text)
        .layoutWeight(1)
        .fontSize($r('app.float.orca_rowsubtitle_size'))
        .lineHeight($r('app.float.orca_rowsubtitle_line'))
        .fontColor($r('app.color.orca_foreground'))
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  private homeChatContinuesBullet() {
    Row({ space: AppSpacing.SM }) {
      Row()
        .width(5)
        .height(5)
        .borderRadius(AppRadius.PILL)
        .backgroundColor($r('app.color.orca_muted'))
        .margin({ top: 7 })
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        if (this.homeChatBefore().length > 0) {
          Text(this.homeChatBefore())
            .fontSize($r('app.float.orca_rowsubtitle_size'))
            .lineHeight($r('app.float.orca_rowsubtitle_line'))
            .fontColor($r('app.color.orca_foreground'))
        }
        Row({ space: AppSpacing.XS }) {
          if (this.targetAgentIcon() !== undefined) {
            AgentBrandIcon({
              agentId: this.targetAgentId,
              iconSize: AppIconSize.SM,
              iconRadius: AppRadius.MARK
            })
          }
          Text(this.displayAgentWithModel())
            .fontSize($r('app.float.orca_rowsubtitle_size'))
            .lineHeight($r('app.float.orca_rowsubtitle_line'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_foreground'))
        }
        .alignItems(VerticalAlign.Center)
        .margin({
          left: this.homeChatBefore().length > 0 ? AppSpacing.XS : 0,
          right: this.homeChatAfter().length > 0 ? AppSpacing.XS : 0
        })
        if (this.homeChatAfter().length > 0) {
          Text(this.homeChatAfter())
            .fontSize($r('app.float.orca_rowsubtitle_size'))
            .lineHeight($r('app.float.orca_rowsubtitle_line'))
            .fontColor($r('app.color.orca_foreground'))
        }
      }
      .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  build() {
    Column() {
      AppSheetHeader({
        title: this.titleText()
      })

      Column({ space: AppSpacing.LG }) {
        AppGroupedCard({
          cardRadius: AppRadius.CARD,
          cardColor: $r('app.color.orca_sheet_group'),
          cardPadding: AppSpacing.LG
        }) {
          Column({ space: AppSpacing.MD }) {
            Column({ space: AppSpacing.XS }) {
              this.sectionHeading(tDynamic('bots.agentSwitch.changesHeading', undefined, 'Changes'))
              this.homeChatContinuesBullet()
              this.bulletRow(this.newChatsUseText())
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)

            Divider()
              .color($r('app.color.orca_separator'))
              .strokeWidth(0.5)

            Column({ space: AppSpacing.XS }) {
              this.sectionHeading(tDynamic('bots.agentSwitch.staysSameHeading', undefined, 'Stays the same'))
              this.bulletRow(tDynamic(
                'bots.agentSwitch.keptItems',
                undefined,
                'Home Chat history, memory, skills and tools'
              ))
              this.bulletRow(tDynamic(
                'bots.agentSwitch.otherChatsKeep',
                undefined,
                'Other chats keep their agent'
              ))
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
        }

        Column({ space: AppSpacing.SM }) {
          AppPrimaryButton({
            label: this.actionText(),
            isEnabled: !this.actionBusy,
            loading: this.actionBusy,
            onTap: () => {
              this.onConfirm();
            }
          })

          AppSecondaryButton({
            label: t('common.cancel'),
            isEnabled: !this.actionBusy,
            onTap: () => {
              this.onCancel();
            }
          })
        }
        .width('100%')
      }
      .width('100%')
      .padding({
        left: AppSpacing.LG,
        right: AppSpacing.LG,
        top: AppSpacing.MD,
        bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, AppSpacing.XL)
      })
    }
    .width('100%')
  }
}

@ComponentV2
export struct BotChatAppPeopleSheet {
  @Param connector: ChatAppConnectorSummary | null = null;
  @Param canFind: boolean = false;
  @Param searching: boolean = false;
  @Param actionBusy: boolean = false;
  @Param searchQuery: string = '';
  @Param candidates: ChatAppPersonCandidate[] = [];
  @Param errorMessage: string = '';
  @Event onQueryChange: (value: string) => void = () => {};
  @Event onSearch: (query: string) => void = () => {};
  @Event onAddCandidate: (candidate: ChatAppPersonCandidate) => void = () => {};
  @Event onClose: () => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();

  build() {
    Column() {
      AppSheetHeader({
        title: this.connector
          ? `${this.connector.serviceName} · ${this.connector.title}`
          : tDynamic('bots.whoCanAsk.title', undefined, 'Who can ask'),
        actionLabel: t('common.done'),
        onAction: () => {
          this.onClose();
        }
      })

      Column({ space: AppSpacing.MD }) {
        if (!this.canFind) {
          Text(tDynamic(
            'bots.whoCanAsk.updateDesktopHint',
            undefined,
            'Update Orca on the computer to search and add people from this device.'
          ))
            .width('100%')
            .fontSize($r('app.float.orca_rowsubtitle_size'))
            .fontColor($r('app.color.orca_muted'))
        } else {
            Row({ space: AppSpacing.SM }) {
              Column() {
                AppTextField({
                  value: this.searchQuery,
                  placeholder: tDynamic('bots.whoCanAsk.searchPeople', undefined, 'Search people'),
                  maxLength: 80,
                  fieldRadius: AppRadius.SURFACE,
                  fieldBg: $r('app.color.orca_accent'),
                  showClearButton: true,
                  onChange: (val: string) => {
                    this.onQueryChange(val);
                  }
                })
              }
              .layoutWeight(1)

              AppSecondaryButton({
                label: tDynamic('common.search', undefined, 'Search'),
                fullWidth: false,
                buttonHeight: 38,
                horizontalPadding: AppSpacing.MD,
                isEnabled: !this.actionBusy,
                onTap: () => {
                  this.onSearch(this.searchQuery);
                }
              })
            }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.errorMessage.length > 0) {
            Text(this.errorMessage)
              .width('100%')
              .fontSize($r('app.float.orca_meta_size'))
              .fontColor($r('app.color.orca_destructive'))
          }

          if (this.searching) {
            Text(tDynamic('common.loading', undefined, 'Loading…'))
              .width('100%')
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontColor($r('app.color.orca_muted'))
          } else if (this.candidates.length === 0) {
            Text(tDynamic('bots.whoCanAsk.noneYet', undefined, 'No one else to add yet'))
              .width('100%')
              .fontSize($r('app.float.orca_rowsubtitle_size'))
              .fontColor($r('app.color.orca_muted'))
          } else {
            Scroll() {
              AppGroupedCard({
                cardRadius: AppRadius.CARD,
                cardColor: $r('app.color.orca_sheet_group')
              }) {
                ForEach(this.candidates, (person: ChatAppPersonCandidate, idx: number) => {
                  Row({ space: AppSpacing.SM }) {
                    Column({ space: 2 }) {
                      Text(person.name)
                        .fontSize($r('app.float.orca_rowtitle_size'))
                        .fontColor($r('app.color.orca_foreground'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (person.handle.length > 0 || person.kind.length > 0) {
                        Text(person.handle || person.kind)
                          .fontSize($r('app.float.orca_meta_size'))
                          .fontColor($r('app.color.orca_muted'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    AppSecondaryButton({
                      label: tDynamic('common.add', undefined, 'Add'),
                      fullWidth: false,
                      buttonHeight: 34,
                      horizontalPadding: AppSpacing.MD,
                      isEnabled: !this.actionBusy,
                      onTap: () => {
                        this.onAddCandidate(person);
                      }
                    })
                  }
                  .width('100%')
                  .padding({
                    left: AppSpacing.LG,
                    right: AppSpacing.LG,
                    top: AppSpacing.SM,
                    bottom: AppSpacing.SM
                  })
                  .alignItems(VerticalAlign.Center)

                  if (idx < this.candidates.length - 1) {
                    Divider()
                      .color($r('app.color.orca_separator'))
                      .strokeWidth(0.5)
                      .margin({ left: AppSpacing.LG })
                  }
                }, (person: ChatAppPersonCandidate) => person.id)
              }
            }
            .align(Alignment.TopStart)
            .layoutWeight(1)
            .width('100%')
            .scrollBar(appScrollBarState(this.metrics.windowBreakpoint, this.metrics.is2in1))
            .scrollBarWidth(appScrollBarWidth(this.metrics.windowBreakpoint, this.metrics.is2in1))
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          }
        }
      }
      .layoutWeight(1)
      .width('100%')
      .padding({
        left: AppSpacing.LG,
        right: AppSpacing.LG,
        top: AppSpacing.MD,
        bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, AppSpacing.XL)
      })
    }
    .width('100%')
    .height('100%')
  }
}

@ComponentV2
export struct BotDetailSettingsTab {
  @Param isPaused: boolean = false;
  @Param actionBusy: boolean = false;
  @Param notifyNeedsPermission: boolean = true;
  @Param notifyTaskComplete: boolean = true;
  @Param notifyCouldNotFinish: boolean = true;
  @Param editName: string = '';
  @Param editAgent: string = '';
  @Param editModel: string = '';
  @Param agents: ChatAgent[] = [];
  @Param chatAppConnectors: ChatAppConnectorSummary[] = [];
  @Param canFindChatAppPeople: boolean = false;
  @Param windowBreakpoint: BreakpointType = 'sm';

  @Event onToggleActive: (active: boolean) => void = () => {};
  @Event onUpdateNotifications: (
    needsPermission: boolean,
    taskComplete: boolean,
    couldNotFinish: boolean,
    base: BotNotificationsPatchBase
  ) => void = () => {};
  @Event onEditNameChange: (value: string) => void = () => {};
  @Event onEditAgentChange: (agentId: string) => void = () => {};
  @Event onEditModelChange: (value: string) => void = () => {};
  @Event onSaveProfile: () => void = () => {};
  @Event onAddChatAppPerson: (connector: ChatAppConnectorSummary) => void = () => {};
  @Event onRemoveChatAppMember: (connector: ChatAppConnectorSummary, member: ChatAppMemberEntry) => void = () => {};
  @Event onDeleteBot: () => void = () => {};

  private readonly metrics: WindowMetricsState = getWindowMetrics();

  private currentBase(): BotNotificationsPatchBase {
    return {
      needsPermission: this.notifyNeedsPermission,
      taskComplete: this.notifyTaskComplete,
      couldNotFinish: this.notifyCouldNotFinish
    };
  }

  build() {
    Scroll() {
      Column({ space: AppSpacing.LG }) {
        AppGroupedCard({ cardRadius: AppRadius.CARD }) {
          AppToggleRow({
            title: t('bots.harmony.detailScreen.activeLabel'),
            subtitle: this.isPaused
              ? t('bots.harmony.detailScreen.pausedStatus')
              : t('bots.harmony.detailScreen.activeStatus'),
            isOn: !this.isPaused,
            grouped: true,
            isEnabled: !this.actionBusy,
            onChange: (isActive: boolean) => {
              this.onToggleActive(isActive);
            }
          })
        }

        AppGroupedCard({ cardRadius: AppRadius.CARD }) {
          Text(t('bots.harmony.detailScreen.notifications'))
            .width('100%')
            .fontSize($r('app.float.orca_sectionheader_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_muted'))
            .padding({ left: AppSpacing.LG, right: AppSpacing.LG, top: AppSpacing.MD, bottom: AppSpacing.XS })

          AppToggleRow({
            title: t('bots.harmony.detailScreen.notifyNeedsPermission'),
            subtitle: t('bots.harmony.detailScreen.notifyNeedsPermissionSub'),
            isOn: this.notifyNeedsPermission,
            grouped: true,
            showDivider: true,
            isEnabled: !this.actionBusy,
            onChange: (next: boolean) => {
              this.onUpdateNotifications(
                next,
                this.notifyTaskComplete,
                this.notifyCouldNotFinish,
                this.currentBase()
              );
            }
          })

          AppToggleRow({
            title: t('bots.harmony.detailScreen.notifyTaskComplete'),
            subtitle: t('bots.harmony.detailScreen.notifyTaskCompleteSub'),
            isOn: this.notifyTaskComplete,
            grouped: true,
            showDivider: true,
            isEnabled: !this.actionBusy,
            onChange: (next: boolean) => {
              this.onUpdateNotifications(
                this.notifyNeedsPermission,
                next,
                this.notifyCouldNotFinish,
                this.currentBase()
              );
            }
          })

          AppToggleRow({
            title: t('bots.harmony.detailScreen.notifyCouldNotFinish'),
            subtitle: t('bots.harmony.detailScreen.notifyCouldNotFinishSub'),
            isOn: this.notifyCouldNotFinish,
            grouped: true,
            showDivider: false,
            isEnabled: !this.actionBusy,
            onChange: (next: boolean) => {
              this.onUpdateNotifications(
                this.notifyNeedsPermission,
                this.notifyTaskComplete,
                next,
                this.currentBase()
              );
            }
          })
        }

        AppGroupedCard({ cardRadius: AppRadius.CARD, cardPadding: AppSpacing.LG }) {
          Column({ space: AppSpacing.MD }) {
            Text(t('bots.harmony.detailScreen.botProfile'))
              .width('100%')
              .fontSize($r('app.float.orca_sectionheader_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_muted'))

            AppTextField({
              value: this.editName,
              label: t('bots.harmony.detailScreen.nameLabel'),
              placeholder: t('bots.harmony.detailScreen.namePlaceholder'),
              maxLength: 64,
              fieldRadius: AppRadius.SURFACE,
              fieldBg: $r('app.color.orca_accent'),
              onChange: (val: string) => {
                this.onEditNameChange(val);
              }
            })

            Text(t('bots.harmony.newSheet.agent'))
              .width('100%')
              .fontSize($r('app.float.orca_sectionheader_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_muted'))

            Flex({
              wrap: FlexWrap.Wrap,
              space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) }
            }) {
              ForEach(this.agents, (agent: ChatAgent) => {
                AppFilterChip({
                  label: agent.label,
                  selected: this.editAgent === agent.id,
                  onTap: () => {
                    this.onEditAgentChange(agent.id);
                  }
                })
              }, (agent: ChatAgent) => agent.id)
            }
            .width('100%')

            AppTextField({
              value: this.editModel,
              label: t('bots.harmony.detailScreen.modelLabel'),
              placeholder: t('bots.harmony.detailScreen.modelPlaceholder'),
              maxLength: 96,
              fieldRadius: AppRadius.SURFACE,
              fieldBg: $r('app.color.orca_accent'),
              onChange: (val: string) => {
                this.onEditModelChange(val);
              }
            })

            AppPrimaryButton({
              label: t('bots.harmony.detailScreen.saveChanges'),
              isEnabled: !this.actionBusy && this.editName.trim().length > 0,
              onTap: () => {
                this.onSaveProfile();
              }
            })
          }
          .width('100%')
        }

        if (this.chatAppConnectors.length > 0) {
          AppGroupedCard({ cardRadius: AppRadius.CARD, cardPadding: AppSpacing.LG }) {
            Column({ space: AppSpacing.MD }) {
              Text(tDynamic('bots.whoCanAsk.title', undefined, 'Who can ask'))
                .width('100%')
                .fontSize($r('app.float.orca_sectionheader_size'))
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.orca_muted'))

              ForEach(this.chatAppConnectors, (connector: ChatAppConnectorSummary, cIdx: number) => {
                Column({ space: AppSpacing.XS }) {
                  Row({ space: AppSpacing.SM }) {
                    Column({ space: 2 }) {
                      Text(`${connector.serviceName} · ${connector.title}`)
                        .fontSize($r('app.float.orca_rowtitle_size'))
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('app.color.orca_foreground'))
                      Text(
                        this.canFindChatAppPeople
                          ? tDynamic('bots.whoCanAsk.manageHint', undefined, 'Add or remove allowed people.')
                          : tDynamic('bots.whoCanAsk.updateDesktopHint', undefined, 'Update Orca on the computer to add people.')
                      )
                        .fontSize($r('app.float.orca_meta_size'))
                        .fontColor($r('app.color.orca_muted'))
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    if (this.canFindChatAppPeople) {
                      AppSecondaryButton({
                        label: tDynamic('common.add', undefined, 'Add'),
                        fullWidth: false,
                        buttonHeight: 34,
                        horizontalPadding: AppSpacing.MD,
                        isEnabled: !this.actionBusy,
                        onTap: () => {
                          this.onAddChatAppPerson(connector);
                        }
                      })
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (connector.listedMembers.length === 0) {
                    Text(tDynamic('bots.whoCanAsk.onlyYou', undefined, 'Only you can ask right now.'))
                      .width('100%')
                      .fontSize($r('app.float.orca_meta_size'))
                      .fontColor($r('app.color.orca_muted'))
                  } else {
                    ForEach(connector.listedMembers, (member: ChatAppMemberEntry) => {
                      Row({ space: AppSpacing.SM }) {
                        Text(member.kind ? `${member.name} (${member.kind})` : member.name)
                          .layoutWeight(1)
                          .fontSize($r('app.float.orca_rowsubtitle_size'))
                          .fontColor($r('app.color.orca_foreground'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        AppSecondaryButton({
                          label: tDynamic('common.remove', undefined, 'Remove'),
                          fullWidth: false,
                          buttonHeight: 32,
                          horizontalPadding: AppSpacing.MD,
                          destructive: true,
                          isEnabled: !this.actionBusy,
                          onTap: () => {
                            this.onRemoveChatAppMember(connector, member);
                          }
                        })
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)
                    }, (member: ChatAppMemberEntry) => `${connector.key}:${member.id}`)
                  }
                }
                .width('100%')

                if (cIdx < this.chatAppConnectors.length - 1) {
                  Divider()
                    .color($r('app.color.orca_separator'))
                    .strokeWidth(0.5)
                }
              }, (connector: ChatAppConnectorSummary) => connector.key)
            }
            .width('100%')
          }
        }

        Column({ space: AppSpacing.SM }) {
          AppSecondaryButton({
            label: t('bots.harmony.detailScreen.deleteTitle'),
            leadingSymbol: $r('sys.symbol.trash'),
            destructive: true,
            isEnabled: !this.actionBusy,
            a11yLabel: t('bots.harmony.detailScreen.deleteA11y'),
            onTap: () => {
              this.onDeleteBot();
            }
          })

          Text(t('bots.harmony.detailScreen.deleteHint'))
            .width('100%')
            .textAlign(TextAlign.Center)
            .fontSize($r('app.float.orca_meta_size'))
            .fontColor($r('app.color.orca_muted'))
        }
        .width('100%')
      }
      .width('100%')
      .padding({
        left: horizontalInset(this.metrics.windowBreakpoint),
        right: horizontalInset(this.metrics.windowBreakpoint),
        top: AppSpacing.MD,
        bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, AppSpacing.XXL)
      })
    }
    .align(Alignment.TopStart)
    .layoutWeight(1)
    .width('100%')
    .scrollBar(appScrollBarState(this.metrics.windowBreakpoint, this.metrics.is2in1))
    .scrollBarWidth(appScrollBarWidth(this.metrics.windowBreakpoint, this.metrics.is2in1))
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }
}
