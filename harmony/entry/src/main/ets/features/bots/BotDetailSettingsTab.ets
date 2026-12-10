import { LengthMetrics } from '@kit.ArkUI';
import { BotNotificationsPatchBase } from '../../application/bot-management-service';
import { t } from '../../i18n/harmony-i18n';
import { ChatAgent } from '../../mobile/orca-mobile';
import { BreakpointType } from '../../navigation/Routes';
import { getWindowMetrics, WindowMetricsState } from '../../state/WindowMetricsState';
import { OrcaToggleRow } from '../../ui/OrcaFormRows';
import {
  OrcaFilterChip,
  OrcaGroupedCard,
  OrcaPrimaryButton,
  OrcaSecondaryButton,
  OrcaTextField
} from '../../ui/OrcaPrimitives';
import {
  horizontalInset,
  OrcaRadius,
  OrcaSpacing,
  orcaScrollBarState,
  orcaScrollBarWidth,
  safeBottomInset
} from '../../ui/OrcaTheme';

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
      Column({ space: OrcaSpacing.LG }) {
        OrcaGroupedCard({ cardRadius: OrcaRadius.CARD }) {
          OrcaToggleRow({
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

        OrcaGroupedCard({ cardRadius: OrcaRadius.CARD }) {
          Text(t('bots.harmony.detailScreen.notifications'))
            .width('100%')
            .fontSize($r('app.float.orca_sectionheader_size'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.orca_muted'))
            .padding({ left: OrcaSpacing.LG, right: OrcaSpacing.LG, top: OrcaSpacing.MD, bottom: OrcaSpacing.XS })

          OrcaToggleRow({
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

          OrcaToggleRow({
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

          OrcaToggleRow({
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

        OrcaGroupedCard({ cardRadius: OrcaRadius.CARD, cardPadding: OrcaSpacing.LG }) {
          Column({ space: OrcaSpacing.MD }) {
            Text(t('bots.harmony.detailScreen.botProfile'))
              .width('100%')
              .fontSize($r('app.float.orca_sectionheader_size'))
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.orca_muted'))

            OrcaTextField({
              value: this.editName,
              label: t('bots.harmony.detailScreen.nameLabel'),
              placeholder: t('bots.harmony.detailScreen.namePlaceholder'),
              maxLength: 64,
              fieldRadius: OrcaRadius.SURFACE,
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
                OrcaFilterChip({
                  label: agent.label,
                  selected: this.editAgent === agent.id,
                  onTap: () => {
                    this.onEditAgentChange(agent.id);
                  }
                })
              }, (agent: ChatAgent) => agent.id)
            }
            .width('100%')

            OrcaTextField({
              value: this.editModel,
              label: t('bots.harmony.detailScreen.modelLabel'),
              placeholder: t('bots.harmony.detailScreen.modelPlaceholder'),
              maxLength: 96,
              fieldRadius: OrcaRadius.SURFACE,
              fieldBg: $r('app.color.orca_accent'),
              onChange: (val: string) => {
                this.onEditModelChange(val);
              }
            })

            OrcaPrimaryButton({
              label: t('bots.harmony.detailScreen.saveChanges'),
              isEnabled: !this.actionBusy && this.editName.trim().length > 0,
              onTap: () => {
                this.onSaveProfile();
              }
            })
          }
          .width('100%')
        }

        Column({ space: OrcaSpacing.SM }) {
          OrcaSecondaryButton({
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
        top: OrcaSpacing.MD,
        bottom: safeBottomInset(this.metrics.navIndicatorHeightVp, OrcaSpacing.XXL)
      })
    }
    .align(Alignment.TopStart)
    .layoutWeight(1)
    .width('100%')
    .scrollBar(orcaScrollBarState(this.metrics.windowBreakpoint, this.metrics.is2in1))
    .scrollBarWidth(orcaScrollBarWidth(this.metrics.windowBreakpoint, this.metrics.is2in1))
    .edgeEffect(EdgeEffect.Spring)
  }
}
